import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { db } from '../config';
import { userOrderRef } from '../firestore/userOrders';
import { getStripe } from './stripeClient';

export async function sendTipTransfer(
  orderUserId: string,
  orderId: string,
  courierDocId: string,
  tipCents: number
): Promise<boolean> {
  const courierRef = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  const courier = (await courierRef.get()).data();
  const accountId = courier?.stripeConnectAccountId as string | undefined;
  if (!accountId || courier?.stripePayoutsEnabled !== true) return false;

  const transfer = await getStripe().transfers.create(
    {
      amount: tipCents,
      currency: 'usd',
      destination: accountId,
      metadata: { type: 'tip', tipOrderId: orderId, courierDocId },
    },
    { idempotencyKey: `transfer_tip_${orderId}` }
  );

  const orderRef = userOrderRef(orderUserId, orderId);
  await db.runTransaction(async (tx) => {
    const order = (await tx.get(orderRef)).data();
    if (order?.stripeTipTransferId === transfer.id) return;
    tx.set(
      orderRef,
      { stripeTipTransferId: transfer.id, updatedAt: FieldValue.serverTimestamp() },
      { merge: true }
    );
    tx.set(
      courierRef,
      {
        runnerWithdrawableCents: FieldValue.increment(tipCents),
        runnerLifetimeEarningsCents: FieldValue.increment(tipCents),
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  });
  return true;
}

export async function transferOrQueueTip(
  orderUserId: string,
  orderId: string,
  courierDocId: string,
  tipCents: number
): Promise<void> {
  try {
    if (await sendTipTransfer(orderUserId, orderId, courierDocId, tipCents)) return;
  } catch (e) {
    console.error('transferOrQueueTip: transfer failed, queueing', orderId, e);
  }
  await db
    .collection(COLLECTIONS.couriers)
    .doc(courierDocId)
    .collection('payoutQueue')
    .doc(`${orderId}_tip`)
    .set({
      type: 'tip',
      orderId,
      customerUserId: orderUserId,
      runnerShareCents: tipCents,
      platformShareCents: 0,
      createdAt: FieldValue.serverTimestamp(),
    });
}
