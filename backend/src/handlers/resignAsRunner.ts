import { FieldValue } from 'firebase-admin/firestore';
import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireUid } from '../auth/verifyAdmin';
import { db } from '../config';
import { resolveCourierDocIdForUser } from './runnerAccountShared';

const RUNNER_APP_DOC = 'application';

export async function resignAsRunnerHandler(
  request: CallableRequest<Record<string, never>>
): Promise<{ ok: boolean }> {
  const uid = await requireUid(request);

  const userRef = db.collection(COLLECTIONS.users).doc(uid);
  const [userSnap, appSnap] = await Promise.all([
    userRef.get(),
    userRef.collection('runner').doc(RUNNER_APP_DOC).get(),
  ]);

  const role = (userSnap.data()?.role as string | undefined) ?? 'user';
  const appStatus = appSnap.data()?.status as string | undefined;

  const eligible = role === 'courier' || appStatus === 'approved';
  if (!eligible) {
    throw new HttpsError('failed-precondition', 'Not an active runner');
  }

  const courierDocId = await resolveCourierDocIdForUser(uid);
  if (!courierDocId) {
    throw new HttpsError('failed-precondition', 'Courier profile not found');
  }

  const batch = db.batch();

  if (role === 'courier') {
    batch.update(userRef, {
      role: 'user',
      updatedAt: FieldValue.serverTimestamp(),
    });
  }

  batch.update(db.collection(COLLECTIONS.couriers).doc(courierDocId), {
    active: false,
    updatedAt: FieldValue.serverTimestamp(),
  });

  batch.set(
    userRef.collection('runner').doc(RUNNER_APP_DOC),
    {
      status: 'withdrawn',
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  await batch.commit();
  return { ok: true };
}
