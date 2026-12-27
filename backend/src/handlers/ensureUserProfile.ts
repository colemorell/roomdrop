import { FieldValue } from 'firebase-admin/firestore';
import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import { auth, db } from '../config';

export async function ensureUserProfileHandler(
  request: CallableRequest<Record<string, never>>
): Promise<{ created: boolean }> {
  if (!request.auth?.uid) {
    throw new HttpsError('unauthenticated', 'Sign in required');
  }
  const uid = request.auth.uid;
  const ref = db.collection(COLLECTIONS.users).doc(uid);
  const snap = await ref.get();
  if (snap.exists) {
    return { created: false };
  }
  const user = await auth.getUser(uid);
  await ref.set({
    uid,
    phoneE164: user.phoneNumber ?? '',
    displayName: user.displayName ?? '',
    role: 'user',
    accountState: 'active',
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  return { created: true };
}
