import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireCourier, resolveCourierDocId } from '../auth/verifyCourier';
import { db } from '../config';

export async function submitInterceptedCheckResponseHandler(
  request: CallableRequest<{ orderId: string; message: string }>
): Promise<{ success: true }> {
  await requireCourier(request);
  const uid = request.auth!.uid;

  const { orderId, message } = request.data ?? {};
  if (!orderId || typeof orderId !== 'string') {
    throw new HttpsError('invalid-argument', 'orderId is required');
  }
  if (!message || typeof message !== 'string' || message.trim().length === 0) {
    throw new HttpsError('invalid-argument', 'message is required');
  }

  const courierDocId = await resolveCourierDocId(uid);

  await db
    .collection(COLLECTIONS.couriers)
    .doc(courierDocId)
    .collection(COLLECTIONS.interceptedCheckResponses)
    .doc(orderId)
    .set({
      orderId,
      courierDocId,
      message: message.trim(),
      createdAt: FieldValue.serverTimestamp(),
    });

  return { success: true };
}
