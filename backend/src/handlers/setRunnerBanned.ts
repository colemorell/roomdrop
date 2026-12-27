import { FieldValue } from 'firebase-admin/firestore';
import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireStaffOrAdmin } from '../auth/verifyAdmin';
import { db } from '../config';
import { resolveCourierDocIdForUser } from './runnerAccountShared';

const RUNNER_APP_DOC = 'application';

export type SetRunnerBannedPayload = {
  userId?: string;
  banned?: boolean;
};

export async function setRunnerBannedHandler(
  request: CallableRequest<SetRunnerBannedPayload>
): Promise<{ ok: boolean }> {
  await requireStaffOrAdmin(request);

  const userId = typeof request.data?.userId === 'string' ? request.data.userId.trim() : '';
  const banned = request.data?.banned === true;
  if (!userId) {
    throw new HttpsError('invalid-argument', 'userId required');
  }

  const userRef = db.collection(COLLECTIONS.users).doc(userId);
  const userSnap = await userRef.get();
  if (!userSnap.exists) {
    throw new HttpsError('not-found', 'User not found');
  }

  const role = (userSnap.data()?.role as string | undefined) ?? 'user';
  if (role === 'admin') {
    throw new HttpsError(
      'failed-precondition',
      'Cannot change runner suspension for admin accounts.'
    );
  }

  const courierDocId = await resolveCourierDocIdForUser(userId);
  const appSnap = await userRef.collection('runner').doc(RUNNER_APP_DOC).get();
  const appStatus = appSnap.data()?.status as string | undefined;

  const batch = db.batch();

  if (banned) {
    batch.update(userRef, {
      runnerBanned: true,
      runnerBannedAt: FieldValue.serverTimestamp(),
      role: 'user',
      updatedAt: FieldValue.serverTimestamp(),
    });
    if (courierDocId) {
      batch.update(db.collection(COLLECTIONS.couriers).doc(courierDocId), {
        active: false,
        runnerBanned: true,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
  } else {
    const userPatch: Record<string, unknown> = {
      runnerBanned: FieldValue.delete(),
      runnerBannedAt: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (appStatus === 'approved') {
      userPatch.role = 'courier';
    }
    batch.update(userRef, userPatch);
    if (courierDocId) {
      batch.update(db.collection(COLLECTIONS.couriers).doc(courierDocId), {
        active: appStatus === 'approved',
        runnerBanned: false,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
  }

  await batch.commit();
  return { ok: true };
}
