import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireUid } from '../auth/verifyAdmin';
import { db } from '../config';

export async function registerFcmTokenHandler(
  request: CallableRequest<{ token?: string }>
): Promise<{ ok: true }> {
  const token = typeof request.data?.token === 'string' ? request.data.token.trim() : '';
  if (token.length < 20) {
    throw new HttpsError('invalid-argument', 'Valid FCM token required');
  }
  const uid = await requireUid(request);
  await db
    .collection(COLLECTIONS.users)
    .doc(uid)
    .set(
      {
        fcmTokens: FieldValue.arrayUnion(token),
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  return { ok: true };
}
