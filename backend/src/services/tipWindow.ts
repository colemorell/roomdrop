import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { db } from '../config';
import { userOrderRef } from '../firestore/userOrders';
import { notifyCustomerTipReminder } from './push';
import { applyStripeCapture } from './tipWindowCapture';

export const TIP_WINDOW_DURATION_MS = 5 * 60 * 1000;

export const TIP_REMINDER_DELAY_MS = 60 * 1000;

export const VALID_TIP_AMOUNTS_CENTS = [0, 100, 200, 300] as const;
export type TipAmountCents = (typeof VALID_TIP_AMOUNTS_CENTS)[number];

export async function openTipWindow(orderUserId: string, orderId: string): Promise<void> {
  const ref = userOrderRef(orderUserId, orderId);
  await ref.set(
    {
      tipWindowStatus: 'open',
      tipWindowOpenAt: FieldValue.serverTimestamp(),
      tipAmountCents: 0,
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );
}

export async function setTipWindowExpiry(orderUserId: string, orderId: string): Promise<void> {
  const expiresAt = Timestamp.fromMillis(Date.now() + TIP_WINDOW_DURATION_MS);
  const ref = userOrderRef(orderUserId, orderId);
  await ref.set(
    {
      tipWindowExpiresAt: expiresAt,
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );
}

export async function recordCustomerTip(
  orderUserId: string,
  orderId: string,
  tipAmountCents: TipAmountCents
): Promise<{ success: boolean; reason?: string }> {
  const ref = userOrderRef(orderUserId, orderId);
  const snap = await ref.get();
  if (!snap.exists) {
    return { success: false, reason: 'order_not_found' };
  }
  const order = snap.data() as OrderDoc & {
    tipWindowStatus?: string;
    tipWindowExpiresAt?: Timestamp;
    stripePaymentIntentId?: string;
  };
  if (!order.stripePaymentIntentId) {
    return { success: false, reason: 'free_order' };
  }
  if (order.tipWindowStatus !== 'open') {
    return { success: false, reason: 'window_closed' };
  }
  const expiry = order.tipWindowExpiresAt;
  if (expiry && expiry.toMillis() < Date.now()) {
    return { success: false, reason: 'window_expired' };
  }
  await ref.set(
    {
      tipAmountCents,
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );
  return { success: true };
}

export async function tipWindowSweepHandler(): Promise<void> {
  const now = Timestamp.now();

  const expiredSnap = await db
    .collectionGroup(COLLECTIONS.orders)
    .where('tipWindowStatus', '==', 'open')
    .where('tipWindowExpiresAt', '<=', now)
    .limit(20)
    .get();

  await Promise.all(
    expiredSnap.docs.map(async (doc) => {
      const order = doc.data() as OrderDoc & {
        tipAmountCents?: number;
        stripePaymentIntentId?: string;
        tipWindowStatus?: string;
      };
      const orderUserId = order.userId;
      const orderId = doc.id;
      if (!orderUserId || !orderId) return;

      try {
        await applyStripeCapture(orderUserId, orderId, order);
      } catch (e) {
        console.error('tipWindowSweep: capture failed', orderId, e);
      }
    })
  );

  const reminderSnap = await db
    .collectionGroup(COLLECTIONS.orders)
    .where('tipWindowStatus', '==', 'open')
    .where('tipAmountCents', '==', 0)
    .where('tipWindowExpiresAt', '>', now)
    .where(
      'tipWindowExpiresAt',
      '<=',
      Timestamp.fromMillis(Date.now() + TIP_WINDOW_DURATION_MS - TIP_REMINDER_DELAY_MS)
    )
    .limit(20)
    .get();

  await Promise.all(
    reminderSnap.docs.map(async (doc) => {
      const order = doc.data() as OrderDoc & { tipReminderSentAt?: Timestamp };
      if (order.tipReminderSentAt) return;

      const orderUserId = order.userId;
      const orderId = doc.id;
      if (!orderUserId || !orderId) return;

      const runnerName = order.assignedCourierDisplayName ?? '';
      const runnerFirst = runnerName.trim().split(/\s+/)[0] || 'your runner';

      try {
        await notifyCustomerTipReminder({
          orderOwnerUid: orderUserId,
          orderId,
          runnerFirstName: runnerFirst,
        });
        await userOrderRef(orderUserId, orderId).set(
          {
            tipReminderSentAt: FieldValue.serverTimestamp(),
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
      } catch (e) {
        console.error('tipWindowSweep: tip reminder push failed', orderId, e);
      }
    })
  );
}
