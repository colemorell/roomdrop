import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc, OrderStatus } from '@roomdrop/shared';
import { db } from '../config';
import { userOrderRef } from '../firestore/userOrders';
import { getAdminSettings } from './adminSettings';
import { notifyRunnerDropCompleted } from './push';
import { getStripe } from './stripeClient';
import { allocateLoyaltyCompRunnerTransfer, computeFixedRunnerPayout } from './stripeConnect';
import { setTipWindowExpiry } from './tipWindow';

type OrderWithStripe = OrderDoc & {
  stripePaymentIntentId?: string;
  paymentComped?: boolean;
  loyaltyComped?: boolean;
  welcomeOfferComped?: boolean;
};

async function runnerAuthUidForCourierDoc(courierDocId: string): Promise<string | undefined> {
  const snap = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
  const uid = snap.data()?.userId as string | undefined;
  return uid && uid.length > 0 ? uid : undefined;
}

async function notifyRunnerIfDelivered(
  orderBefore: OrderWithStripe,
  orderId: string
): Promise<void> {
  const assigned = orderBefore.assignedCourierId;
  if (typeof assigned !== 'string' || assigned.length === 0) {
    return;
  }
  const runnerUid = await runnerAuthUidForCourierDoc(assigned);
  if (!runnerUid) {
    return;
  }
  const settings = await getAdminSettings();
  let shareCents: number;
  if (orderBefore.paymentComped === true) {
    shareCents =
      (settings.runnerPayoutStandardCents ?? 300) +
      ((orderBefore as { rushBonusCents?: number }).rushBonusCents ?? 0);
  } else if (
    typeof orderBefore.paymentAmountCents === 'number' &&
    orderBefore.paymentAmountCents > 0
  ) {
    shareCents = computeFixedRunnerPayout(
      orderBefore.paymentAmountCents,
      orderBefore,
      settings
    ).runnerShareCents;
  } else {
    shareCents = 0;
  }
  try {
    await notifyRunnerDropCompleted({
      runnerAuthUid: runnerUid,
      orderId,
      runnerShareCents: shareCents,
    });
  } catch (e) {
    console.error('notifyRunnerIfDelivered', orderId, e);
  }
}

export async function applyStripePaymentForTerminalTransition(
  orderBefore: OrderWithStripe,
  orderUserId: string,
  orderId: string,
  nextStatus: OrderStatus
): Promise<void> {
  if (orderBefore.loyaltyComped === true || orderBefore.welcomeOfferComped === true) {
    if (orderBefore.welcomeOfferComped === true) {
      const userRef = db.collection(COLLECTIONS.users).doc(orderUserId);
      if (nextStatus === 'delivered') {
        await userRef.set(
          {
            welcomeFreeDropClaimed: true,
            welcomeOfferInProgress: false,
            welcomeOfferStaffResetActive: false,
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
      } else if (nextStatus === 'canceled') {
        await userRef.set(
          {
            welcomeFreeDropClaimed: false,
            welcomeOfferInProgress: false,
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
      }
    }
    if (nextStatus === 'delivered') {
      const assigned = orderBefore.assignedCourierId;
      if (typeof assigned === 'string' && assigned.length > 0) {
        try {
          await allocateLoyaltyCompRunnerTransfer({
            orderUserId,
            orderId,
            courierDocId: assigned,
            order: orderBefore,
          });
        } catch (e) {
          console.error('allocateLoyaltyCompRunnerTransfer', orderId, e);
        }
      }
      await notifyRunnerIfDelivered(orderBefore, orderId);
    }
    return;
  }

  if (orderBefore.paymentComped === true) {
    if (nextStatus === 'delivered') {
      await notifyRunnerIfDelivered(orderBefore, orderId);
    }
    return;
  }

  const piId = orderBefore.stripePaymentIntentId;
  if (!piId || typeof piId !== 'string') {
    return;
  }

  let stripe: ReturnType<typeof getStripe>;
  try {
    stripe = getStripe();
  } catch (e) {
    console.error('applyStripePaymentForTerminalTransition: Stripe not configured', e);
    return;
  }

  const ref = userOrderRef(orderUserId, orderId);

  try {
    if (nextStatus === 'delivered') {
      try {
        await setTipWindowExpiry(orderUserId, orderId);
      } catch (e) {
        console.error(
          'applyStripePaymentForTerminalTransition: setTipWindowExpiry failed',
          orderId,
          e
        );
      }
      return;
    } else if (nextStatus === 'canceled') {
      try {
        await stripe.paymentIntents.cancel(piId);
        await ref.update({
          stripePaymentStatus: 'authorization_canceled',
          updatedAt: FieldValue.serverTimestamp(),
        });
      } catch (cancelErr: unknown) {
        const se = cancelErr as { code?: string };
        if (se?.code === 'intent_invalid_state') {
          const pi = await stripe.paymentIntents.retrieve(piId);
          if (pi.status === 'succeeded') {
            console.warn(
              'applyStripePaymentForTerminalTransition: PI already captured on cancel — issuing refund',
              orderId,
              piId
            );
            await stripe.refunds.create(
              { payment_intent: piId },
              { idempotencyKey: `refund_cancel_${orderId}` }
            );
            await ref.update({
              stripePaymentStatus: 'refunded',
              updatedAt: FieldValue.serverTimestamp(),
            });
          } else if (pi.status === 'canceled') {
            await ref.update({
              stripePaymentStatus: 'authorization_canceled',
              updatedAt: FieldValue.serverTimestamp(),
            });
          } else {
            throw cancelErr;
          }
        } else {
          throw cancelErr;
        }
      }
    }
  } catch (e) {
    console.error('applyStripePaymentForTerminalTransition failed', orderId, nextStatus, piId, e);
  }
}
