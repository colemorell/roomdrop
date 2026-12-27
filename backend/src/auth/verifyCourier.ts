import { FieldValue } from 'firebase-admin/firestore';
import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import type { OrderDoc } from '@roomdrop/shared';
import { db } from '../config';
import { COLLECTIONS } from '@roomdrop/shared';

const RUNNER_APPLICATION_DOC_ID = 'application';

function applicationAllowsPreApprovalPayoutSetup(status: string | undefined): boolean {
  if (!status) return false;
  if (status === 'rejected' || status === 'approved') return false;
  return status === 'pending_review' || status === 'draft';
}

export async function requireCourier(context: CallableRequest): Promise<string> {
  if (!context.auth?.uid) {
    throw new HttpsError('unauthenticated', 'Sign in required');
  }
  const uid = context.auth.uid;
  const snap = await db.collection(COLLECTIONS.users).doc(uid).get();
  const data = snap.data() as Record<string, unknown> | undefined;
  const role = data?.role as string | undefined;
  const runnerBanned = data?.runnerBanned === true;
  if (runnerBanned && role !== 'admin') {
    throw new HttpsError('permission-denied', 'Runner access has been suspended.');
  }
  if (role === 'courier' || role === 'admin') {
    return uid;
  }
  const direct = await db.collection(COLLECTIONS.couriers).doc(uid).get();
  if (direct.exists && (direct.data()?.userId as string | undefined) === uid) {
    return uid;
  }
  const q = await db.collection(COLLECTIONS.couriers).where('userId', '==', uid).limit(1).get();
  if (!q.empty) {
    return uid;
  }
  throw new HttpsError('permission-denied', 'Courier or admin only');
}

export async function requireCourierOrPendingRunnerApplicant(
  context: CallableRequest
): Promise<string> {
  if (!context.auth?.uid) {
    throw new HttpsError('unauthenticated', 'Sign in required');
  }
  const uid = context.auth.uid;
  const userSnap = await db.collection(COLLECTIONS.users).doc(uid).get();
  const data = userSnap.data() as Record<string, unknown> | undefined;
  const role = data?.role as string | undefined;
  const runnerBanned = data?.runnerBanned === true;
  if (runnerBanned && role !== 'admin') {
    throw new HttpsError('permission-denied', 'Runner access has been suspended.');
  }
  if (role === 'courier' || role === 'admin') {
    return uid;
  }
  const direct = await db.collection(COLLECTIONS.couriers).doc(uid).get();
  if (direct.exists && (direct.data()?.userId as string | undefined) === uid) {
    return uid;
  }
  const q = await db.collection(COLLECTIONS.couriers).where('userId', '==', uid).limit(1).get();
  if (!q.empty) {
    return uid;
  }
  const appSnap = await db
    .collection(COLLECTIONS.users)
    .doc(uid)
    .collection('runner')
    .doc(RUNNER_APPLICATION_DOC_ID)
    .get();
  const status = appSnap.data()?.status as string | undefined;
  if (applicationAllowsPreApprovalPayoutSetup(status)) {
    return uid;
  }
  throw new HttpsError('permission-denied', 'Courier or admin only');
}

export async function ensureCourierDocForStripeOnboarding(uid: string): Promise<string> {
  try {
    return await resolveCourierDocId(uid);
  } catch {}
  const appSnap = await db
    .collection(COLLECTIONS.users)
    .doc(uid)
    .collection('runner')
    .doc(RUNNER_APPLICATION_DOC_ID)
    .get();
  const status = appSnap.data()?.status as string | undefined;
  if (!applicationAllowsPreApprovalPayoutSetup(status)) {
    throw new HttpsError('failed-precondition', 'No courier profile for user');
  }

  const userSnap = await db.collection(COLLECTIONS.users).doc(uid).get();
  const u = userSnap.data() ?? {};
  const courierRef = db.collection(COLLECTIONS.couriers).doc(uid);
  const existed = (await courierRef.get()).exists;
  await courierRef.set(
    {
      userId: uid,
      displayName: (u.displayName as string) || '',
      phoneE164: (u.phoneE164 as string) || '',
      active: false,
      updatedAt: FieldValue.serverTimestamp(),
      ...(!existed ? { createdAt: FieldValue.serverTimestamp() } : {}),
    },
    { merge: true }
  );
  return uid;
}

export async function resolveCourierDocId(uid: string): Promise<string> {
  const q = await db.collection(COLLECTIONS.couriers).where('userId', '==', uid).limit(1).get();
  if (!q.empty) {
    return q.docs[0].id;
  }
  const direct = await db.collection(COLLECTIONS.couriers).doc(uid).get();
  if (direct.exists) {
    return uid;
  }
  throw new HttpsError('failed-precondition', 'No courier profile for user');
}

export async function runnerOwnsAssignedOrder(order: OrderDoc, authUid: string): Promise<boolean> {
  const raw = order.assignedCourierId;
  if (raw == null) return false;
  const assigned = typeof raw === 'string' ? raw.trim() : '';
  if (!assigned) return false;

  let courierDocId: string | undefined;
  try {
    courierDocId = await resolveCourierDocId(authUid);
  } catch {
    courierDocId = undefined;
  }
  if (courierDocId && assigned === courierDocId) return true;

  if (assigned === authUid) {
    const self = await db.collection(COLLECTIONS.couriers).doc(authUid).get();
    if (self.exists) return true;
  }

  const byAssignedId = await db.collection(COLLECTIONS.couriers).doc(assigned).get();
  const userIdOnDoc = byAssignedId.data()?.userId as string | undefined;
  return byAssignedId.exists && userIdOnDoc === authUid;
}

export async function assertRunnerOwnsAssignedOrder(
  order: OrderDoc,
  authUid: string
): Promise<void> {
  const ok = await runnerOwnsAssignedOrder(order, authUid);
  if (!ok) {
    throw new HttpsError('permission-denied', 'Order is not assigned to this runner.');
  }
}

export async function requireCourierRole(context: CallableRequest): Promise<string> {
  if (!context.auth?.uid) {
    throw new HttpsError('unauthenticated', 'Sign in required');
  }
  const uid = context.auth.uid;
  const snap = await db.collection(COLLECTIONS.users).doc(uid).get();
  const data = snap.data() as Record<string, unknown> | undefined;
  if (data?.runnerBanned === true) {
    throw new HttpsError('permission-denied', 'Runner access has been suspended.');
  }
  if (data?.role !== 'courier') {
    throw new HttpsError('permission-denied', 'Courier only');
  }
  return uid;
}
