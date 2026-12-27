import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { db } from '../config';
import { userOrderRef } from '../firestore/userOrders';
import { getAdminSettings } from './adminSettings';
import { notifyRunnerDropCompleted } from './push';
import { getStripe } from './stripeClient';
import { transferOrQueueTip } from './tipTransfer';
import { allocateRunnerTransferAfterCapture, computeFixedRunnerPayout } from './stripeConnect';
import { awardLoyaltyPointsForOrder } from './loyalty';

type OrderWithStripe = OrderDoc & {
  stripePaymentIntentId?: string;
  tipAmountCents?: number;
  captureAttempts?: number;
};

const MAX_CAPTURE_ATTEMPTS = 5;

async function runnerAuthUidForCourierDoc(courierDocId: string): Promise<string | undefined> {
  const snap = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
  const uid = snap.data()?.userId as string | undefined;
  return uid && uid.length > 0 ? uid : undefined;
}

async function capturePayment(
  piId: string,
  baseFeeCents: number,
  tipCents: number
): Promise<{ tipCents: number; chargeId: string | null }> {
  const stripe = getStripe();
  let capturedTipCents = tipCents;

  if (tipCents > 0) {
    try {
      await stripe.paymentIntents.incrementAuthorization(piId, { amount: baseFeeCents + tipCents });
    } catch (e) {
      console.warn('applyStripeCapture: could not add tip, capturing base fee only', piId, e);
      capturedTipCents = 0;
    }
  }

  const pi = await stripe.paymentIntents.capture(piId, {
    amount_to_capture: baseFeeCents + capturedTipCents,
  });
  const charge = pi.latest_charge;
  return {
    tipCents: capturedTipCents,
    chargeId: typeof charge === 'string' ? charge : (charge?.id ?? null),
  };
}

export async function applyStripeCapture(
  orderUserId: string,
  orderId: string,
  order: OrderWithStripe
): Promise<void> {
  const ref = userOrderRef(orderUserId, orderId);

  const closed = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) return false;
    const current = snap.data() as { tipWindowStatus?: string };
    if (current.tipWindowStatus === 'closed') return false;
    tx.set(
      ref,
      { tipWindowStatus: 'closed', updatedAt: FieldValue.serverTimestamp() },
      { merge: true }
    );
    return true;
  });

  if (!closed) return;

  const piId = order.stripePaymentIntentId;
  if (!piId) {
    console.warn('applyStripeCapture: no stripePaymentIntentId', orderId);
    return;
  }

  const baseFeeCents = order.paymentAmountCents ?? 399;
  let captured: { tipCents: number; chargeId: string | null };
  try {
    captured = await capturePayment(piId, baseFeeCents, order.tipAmountCents ?? 0);
  } catch (e) {
    const attempts = (order.captureAttempts ?? 0) + 1;
    console.error('applyStripeCapture: capture failed', orderId, piId, attempts, e);
    await ref.set(
      {
        tipWindowStatus: attempts >= MAX_CAPTURE_ATTEMPTS ? 'failed' : 'open',
        captureAttempts: attempts,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    throw e;
  }

  const { tipCents, chargeId } = captured;
  await ref.set(
    {
      stripePaymentStatus: 'captured',
      paymentAmountCents: baseFeeCents + tipCents,
      tipAmountCents: tipCents,
      ...(chargeId ? { stripeChargeId: chargeId } : {}),
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  const courierDocId = order.assignedCourierId;
  if (courierDocId) {
    try {
      await allocateRunnerTransferAfterCapture({
        orderUserId,
        orderId,
        courierDocId,
        order: { ...order, paymentAmountCents: baseFeeCents },
        stripeChargeId: chargeId,
      });
    } catch (e) {
      console.error('applyStripeCapture: runner transfer failed', orderId, e);
    }
    if (tipCents > 0) {
      await transferOrQueueTip(orderUserId, orderId, courierDocId, tipCents).catch((e) =>
        console.error('applyStripeCapture: tip could not be queued', orderId, e)
      );
    }

    const runnerUid = await runnerAuthUidForCourierDoc(courierDocId);
    if (runnerUid) {
      const settings = await getAdminSettings();
      const { runnerShareCents } = computeFixedRunnerPayout(baseFeeCents, order, settings);
      await notifyRunnerDropCompleted({
        runnerAuthUid: runnerUid,
        orderId,
        runnerShareCents: runnerShareCents + tipCents,
      }).catch((e) => console.error('applyStripeCapture: runner notification failed', orderId, e));
    }
  }

  await awardLoyaltyPointsForOrder(orderUserId, orderId).catch((e) =>
    console.error('applyStripeCapture: awardLoyaltyPointsForOrder failed', orderId, e)
  );
}
