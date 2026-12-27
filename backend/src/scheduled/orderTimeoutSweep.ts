import { FieldValue, Timestamp, type QueryDocumentSnapshot } from 'firebase-admin/firestore';
import {
  COLLECTIONS,
  applyOrderTransition,
  isTerminalStatus,
  type OrderDoc,
  type OrderStatus,
} from '@roomdrop/shared';
import { db } from '../config';
import { appendOrderEvent } from '../services/orderEvents';
import { applyStripePaymentForTerminalTransition } from '../services/stripeOrderPayment';
import { releaseOrderSessionResources } from '../services/orderCompletion';
import { refundLoyaltyFreeOrderTokenIfNeeded } from '../services/loyalty';
import { sendPushToUserTokens } from '../services/push';

const SYSTEM_ACTOR = 'system_order_timeout';

const TWENTY_MIN_MS = 20 * 60 * 1000;
const FIFTEEN_MIN_MS = 15 * 60 * 1000;

const NO_RUNNER_STATUSES = new Set<OrderStatus>([
  'order_detected',
  'eta_received',
  'eta_updated',
  'delayed',
]);

function tsMs(v: unknown): number | null {
  if (v == null) return null;
  if (typeof (v as { toMillis?: () => number }).toMillis === 'function') {
    return (v as Timestamp).toMillis();
  }
  return null;
}

export async function orderTimeoutSweepHandler(): Promise<void> {
  const now = Date.now();
  const createdCutoff = Timestamp.fromMillis(now - TWENTY_MIN_MS);
  const linkedCutoff = Timestamp.fromMillis(now - FIFTEEN_MIN_MS);

  const noSmsSnap = await db
    .collectionGroup(COLLECTIONS.orders)
    .where('status', '==', 'awaiting_order_text')
    .where('createdAt', '<=', createdCutoff)
    .limit(30)
    .get();

  for (const doc of noSmsSnap.docs) {
    await tryCancelForTimeout(doc, 'no_sms', now);
  }

  const noRunnerSnap = await db
    .collectionGroup(COLLECTIONS.orders)
    .where('assignedCourierId', '==', null)
    .where('status', 'in', [...NO_RUNNER_STATUSES])
    .where('orderTextLinkedAt', '<=', linkedCutoff)
    .limit(50)
    .get();

  for (const doc of noRunnerSnap.docs) {
    await tryCancelForTimeout(doc, 'no_runner', now);
  }
}

async function tryCancelForTimeout(
  doc: QueryDocumentSnapshot,
  kind: 'no_sms' | 'no_runner',
  now: number
): Promise<void> {
  const segments = doc.ref.path.split('/');
  if (
    segments.length < 4 ||
    segments[0] !== COLLECTIONS.users ||
    segments[2] !== COLLECTIONS.orders
  ) {
    return;
  }
  const orderUserId = segments[1];
  const orderId = segments[3];

  type TxResult = { before: OrderDoc } | null;

  const txResult = await db.runTransaction(async (tx): Promise<TxResult> => {
    const snap = await tx.get(doc.ref);
    if (!snap.exists) return null;
    const o = snap.data() as OrderDoc;
    if (isTerminalStatus(o.status)) return null;
    if (o.assignedCourierId) return null;

    if (kind === 'no_sms') {
      if (o.status !== 'awaiting_order_text') return null;
      const createdMs = tsMs(o.createdAt);
      if (createdMs == null || createdMs > now - TWENTY_MIN_MS) return null;
    } else {
      if (!NO_RUNNER_STATUSES.has(o.status)) return null;
      const linkedMs = tsMs(o.orderTextLinkedAt);
      if (linkedMs == null || linkedMs > now - FIFTEEN_MIN_MS) return null;
    }

    const next = applyOrderTransition(o.status, 'canceled');
    tx.update(doc.ref, {
      status: next,
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { before: o };
  });

  if (!txResult) return;

  const orderBefore = txResult.before;

  await appendOrderEvent({
    orderId,
    userId: orderUserId,
    type: 'manual_update',
    message:
      kind === 'no_sms'
        ? 'Order canceled (timeout: no order text within 20 minutes)'
        : 'Order canceled (timeout: no runner within 15 minutes of linked text)',
    actorUid: SYSTEM_ACTOR,
    metadata: { from: orderBefore.status, to: 'canceled', reason: kind },
  });

  await applyStripePaymentForTerminalTransition(
    {
      ...orderBefore,
      stripePaymentIntentId: orderBefore.stripePaymentIntentId ?? undefined,
    },
    orderUserId,
    orderId,
    'canceled'
  );
  await refundLoyaltyFreeOrderTokenIfNeeded(
    orderBefore as OrderDoc & { loyaltyComped?: boolean; loyaltyFreeOrderRefunded?: boolean },
    orderUserId,
    orderId
  );
  await releaseOrderSessionResources(orderId, orderUserId);

  const title = kind === 'no_sms' ? 'Order canceled' : 'No runner available';
  const body =
    kind === 'no_sms'
      ? "We never received a text from your delivery app. We've canceled and refunded your order."
      : "We're sorry we couldn't find anyone to deliver your order.";

  try {
    await sendPushToUserTokens(orderUserId, {
      title,
      body,
      data: {
        type: kind === 'no_sms' ? 'order_timeout_no_order_text' : 'order_timeout_no_runner',
        orderId,
      },
      apnsCategory: 'ROOMDROP_ORDER',
    });
  } catch (e) {
    console.error('orderTimeoutSweep: customer push failed', orderId, e);
  }
}
