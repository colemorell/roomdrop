import { FieldValue } from 'firebase-admin/firestore';
import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireUid } from '../auth/verifyAdmin';
import { db } from '../config';
import { userOrderRef } from '../firestore/userOrders';
import { requireRunnerPreviewContext } from './runnerPreviewShared';

export async function submitRunnerRatingHandler(
  request: CallableRequest<{ orderId?: string; stars?: number }>
): Promise<{ ok: boolean }> {
  const orderId = request.data?.orderId;
  const starsRaw = request.data?.stars;
  if (!orderId || typeof starsRaw !== 'number' || !Number.isFinite(starsRaw)) {
    throw new HttpsError('invalid-argument', 'orderId and stars required');
  }
  const stars = Math.round(starsRaw);
  if (stars < 1 || stars > 5) {
    throw new HttpsError('invalid-argument', 'stars must be 1–5');
  }

  const uid = await requireUid(request);
  const ctx = await requireRunnerPreviewContext(orderId, uid);
  if (!ctx) {
    throw new HttpsError('failed-precondition', 'No runner on this order');
  }
  if (ctx.order.status !== 'delivered') {
    throw new HttpsError('failed-precondition', 'Order not delivered yet');
  }

  const ratingRef = db
    .collection(COLLECTIONS.users)
    .doc(ctx.runnerUserId)
    .collection('ratings')
    .doc(orderId);

  const existing = await ratingRef.get();
  const ts = FieldValue.serverTimestamp();
  if (existing.exists) {
    await ratingRef.update({
      stars,
      updatedAt: ts,
    });
  } else {
    await ratingRef.set({
      stars,
      fromUserId: uid,
      orderId,
      courierDocId: ctx.courierDocId,
      createdAt: ts,
      updatedAt: ts,
    });
  }

  await userOrderRef(uid, orderId).update({
    ratingReminderPushSent: true,
    updatedAt: ts,
  });

  return { ok: true };
}
