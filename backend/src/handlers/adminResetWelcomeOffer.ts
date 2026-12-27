import { FieldValue } from 'firebase-admin/firestore';
import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireAdmin } from '../auth/verifyAdmin';
import { db } from '../config';

export async function adminResetWelcomeOfferHandler(
  request: CallableRequest<{ targetUid?: string }>
): Promise<{ ok: true }> {
  const staffUid = await requireAdmin(request);
  const targetUid = request.data?.targetUid?.trim();
  if (!targetUid) {
    throw new HttpsError('invalid-argument', 'targetUid is required.');
  }

  const userRef = db.collection(COLLECTIONS.users).doc(targetUid);
  const snap = await userRef.get();
  if (!snap.exists) {
    throw new HttpsError('not-found', 'User not found.');
  }

  await userRef.set(
    {
      welcomeFreeDropClaimed: false,
      welcomeOfferStaffResetActive: true,
      welcomeOfferStaffResetAt: FieldValue.serverTimestamp(),
      welcomeOfferStaffResetByUid: staffUid,
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  return { ok: true };
}
