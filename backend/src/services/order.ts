import { FieldValue } from 'firebase-admin/firestore';
import {
  applyOrderTransition,
  canTransition,
  isTerminalStatus,
  parseInboundSms,
  type OrderStatus,
} from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { userOrderRef } from '../firestore/userOrders';
import { closeAssignment } from './assignments';
import { appendOrderEvent } from './orderEvents';
import { releaseOrderSessionResources } from './orderCompletion';
import { applyStripePaymentForTerminalTransition } from './stripeOrderPayment';
import { refundLoyaltyFreeOrderTokenIfNeeded } from './loyalty';
import { resetCustomerCooldownAfterDelivery } from './dropPlacementCooldown';

export async function updateOrderFromParse(
  orderId: string,
  rawMessageId: string,
  current: OrderDoc,
  body: string
): Promise<{ previousStatus: OrderStatus; nextStatus: OrderStatus }> {
  const parsed = parseInboundSms(body, current.status);
  const uid = current.userId;
  if (!uid) {
    throw new Error('updateOrderFromParse: order missing userId');
  }
  const previousStatus = current.status;
  const ref = userOrderRef(uid, orderId);
  const updates: Record<string, unknown> = {
    lastRawMessageId: rawMessageId,
    updatedAt: FieldValue.serverTimestamp(),
    parserConfidence: parsed.overallConfidence,
  };
  if (parsed.trackingUrl) updates.trackingUrl = parsed.trackingUrl;
  if (parsed.customerName) updates.customerNameHint = parsed.customerName;
  if (parsed.etaText) updates.etaText = parsed.etaText;
  if (parsed.merchantName) updates.merchantName = parsed.merchantName;

  let nextStatus = current.status;
  if (
    parsed.suggestedStatusTransition &&
    // Anyone can text a pool number, so an SMS may never complete or cancel an order.
    !isTerminalStatus(parsed.suggestedStatusTransition) &&
    canTransition(current.status, parsed.suggestedStatusTransition)
  ) {
    nextStatus = applyOrderTransition(current.status, parsed.suggestedStatusTransition);
  }

  updates.status = nextStatus;
  if (nextStatus === 'order_detected' && previousStatus === 'awaiting_order_text') {
    updates.orderTextLinkedAt = FieldValue.serverTimestamp();
  }

  await ref.update(updates);

  if (nextStatus !== current.status) {
    await appendOrderEvent({
      orderId,
      userId: uid,
      type: 'status_changed',
      message: `${current.status} -> ${nextStatus}`,
      metadata: {
        from: current.status,
        to: nextStatus,
        source: 'sms',
        parserConfidence: parsed.overallConfidence,
        suggested: parsed.suggestedStatusTransition,
        flags: parsed.flags,
        messageType: parsed.messageType,
      },
    });
  }

  return { previousStatus, nextStatus };
}

export async function setOrderStatus(
  orderId: string,
  orderUserId: string,
  from: OrderStatus,
  to: OrderStatus,
  actorUid: string,
  opts?: { forceManual?: boolean }
): Promise<void> {
  const ref = userOrderRef(orderUserId, orderId);
  const beforeSnap = await ref.get();
  if (!beforeSnap.exists) {
    throw new Error('setOrderStatus: order not found');
  }
  const orderBefore = beforeSnap.data() as OrderDoc & {
    stripePaymentIntentId?: string;
    paymentComped?: boolean;
  };

  const next = applyOrderTransition(from, to, { forceManual: opts?.forceManual });
  const patch: Record<string, unknown> = {
    status: next,
    updatedAt: FieldValue.serverTimestamp(),
  };
  if (next === 'delivering') {
    patch.deliveringStartedAt = FieldValue.serverTimestamp();
  }
  await ref.update(patch);
  await appendOrderEvent({
    orderId,
    userId: orderUserId,
    type: 'manual_update',
    message: `Status ${from} -> ${next}`,
    actorUid,
    metadata: { from, to: next },
  });

  await applyStripePaymentForTerminalTransition(orderBefore, orderUserId, orderId, next);

  if (next === 'canceled') {
    await refundLoyaltyFreeOrderTokenIfNeeded(
      orderBefore as OrderDoc & { loyaltyComped?: boolean; loyaltyFreeOrderRefunded?: boolean },
      orderUserId,
      orderId
    );
  }

  if (next === 'delivered') {
    try {
      await resetCustomerCooldownAfterDelivery(orderUserId);
    } catch (e) {
      console.error('setOrderStatus: resetCustomerCooldownAfterDelivery failed', orderUserId, e);
    }
  }

  if (next === 'delivered' || next === 'canceled') {
    await releaseOrderSessionResources(orderId, orderUserId);
    if (orderBefore.assignmentId) {
      await closeAssignment(
        orderBefore.assignmentId,
        next === 'delivered' ? 'completed' : 'canceled'
      );
    }
  }
}
