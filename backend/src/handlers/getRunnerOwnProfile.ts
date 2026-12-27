import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireUid } from '../auth/verifyAdmin';
import { db } from '../config';
import { buildRunnerStatsBundle, resolveCourierDocIdForUser } from './runnerAccountShared';
import type { RunnerProfileForCustomerResult } from './getRunnerProfileForCustomer';

const RUNNER_APP_DOC = 'application';

export async function getRunnerOwnProfileHandler(
  request: CallableRequest<Record<string, never>>
): Promise<RunnerProfileForCustomerResult> {
  const uid = await requireUid(request);

  const [userSnap, appSnap, courierDocId] = await Promise.all([
    db.collection(COLLECTIONS.users).doc(uid).get(),
    db.collection(COLLECTIONS.users).doc(uid).collection('runner').doc(RUNNER_APP_DOC).get(),
    resolveCourierDocIdForUser(uid),
  ]);

  const u = userSnap.data() as Record<string, unknown> | undefined;
  if (u?.runnerBanned === true) {
    throw new HttpsError('permission-denied', 'Runner access has been suspended.');
  }
  const role = typeof u?.role === 'string' ? u.role : 'user';
  const appStatus = appSnap.data()?.status as string | undefined;

  if (!courierDocId) {
    throw new HttpsError('failed-precondition', 'Courier profile not found');
  }

  const hasRunnerProfile =
    role === 'courier' || appStatus === 'approved' || appStatus === 'withdrawn';
  if (!hasRunnerProfile) {
    throw new HttpsError('failed-precondition', 'Not an active runner');
  }

  let firstName = typeof u?.firstName === 'string' ? u.firstName.trim() : '';
  if (!firstName && typeof u?.displayName === 'string') {
    const t = u.displayName.trim().split(/\s+/)[0];
    if (t) firstName = t;
  }
  if (!firstName) firstName = 'Runner';

  const rawSelfie = (appSnap.data()?.selfieImageUrl as string | undefined)?.trim() || null;
  const selfieUrl = rawSelfie && rawSelfie.startsWith('https://') ? rawSelfie : null;

  const stats = await buildRunnerStatsBundle(uid, courierDocId);

  const courierSnap = stats.courierSnap;
  const cr = courierSnap.data() as Record<string, unknown> | undefined;
  const campusRaw = typeof cr?.campusId === 'string' ? cr.campusId.trim() : '';
  const campusId = campusRaw.length > 0 ? campusRaw : null;
  const heldRaw = cr?.heldKeyBuildingIds;
  const heldKeyBuildingIds = Array.isArray(heldRaw)
    ? heldRaw
        .filter((x): x is string => typeof x === 'string')
        .map((s) => s.trim())
        .filter((s) => s.length > 0)
    : [];

  return {
    firstName,
    selfieUrl,
    phoneE164: stats.phoneE164,
    averageRating: stats.averageRating,
    ratingCount: stats.ratingCount,
    runningSinceMs: stats.runningSinceMs,
    completedDropsCount: stats.completedDropsCount,
    campusId,
    heldKeyBuildingIds,
  };
}
