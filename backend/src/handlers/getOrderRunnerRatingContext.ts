import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireUid } from '../auth/verifyAdmin';
import { db } from '../config';
import { getUserOrderByOrderId } from '../firestore/userOrders';
import { requireRunnerPreviewContext } from './runnerPreviewShared';

export type OrderRunnerRatingContextResult = {
  delivered: boolean;
  hasRunner: boolean;
  firstName: string;
  selfieUrl: string | null;
  stars: number | null;
};

export async function getOrderRunnerRatingContextHandler(
  request: CallableRequest<{ orderId?: string }>
): Promise<OrderRunnerRatingContextResult> {
  const orderId = request.data?.orderId;
  if (!orderId) {
    throw new HttpsError('invalid-argument', 'orderId required');
  }
  const uid = await requireUid(request);
  const ctx = await requireRunnerPreviewContext(orderId, uid);
  if (!ctx) {
    const { data: order } = await getUserOrderByOrderId(orderId, uid);
    return {
      delivered: order.status === 'delivered',
      hasRunner: false,
      firstName: '',
      selfieUrl: null,
      stars: null,
    };
  }

  const delivered = ctx.order.status === 'delivered';

  const ratingSnap = await db
    .collection(COLLECTIONS.users)
    .doc(ctx.runnerUserId)
    .collection('ratings')
    .doc(orderId)
    .get();

  let stars: number | null = null;
  if (ratingSnap.exists) {
    const s = ratingSnap.data()?.stars;
    if (typeof s === 'number' && s >= 1 && s <= 5) {
      stars = s;
    }
  }

  return {
    delivered,
    hasRunner: true,
    firstName: ctx.firstName,
    selfieUrl: ctx.selfieUrl,
    stars,
  };
}
