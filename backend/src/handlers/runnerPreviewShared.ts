import { HttpsError } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { db } from '../config';
import { getUserOrderByOrderId } from '../firestore/userOrders';

const RUNNER_APP_DOC = 'application';

export type RunnerPreviewContext = {
  order: OrderDoc;
  courierDocId: string;
  runnerUserId: string;
  firstName: string;
  selfieUrl: string | null;
};

export async function requireRunnerPreviewContext(
  orderId: string,
  callerUid: string
): Promise<RunnerPreviewContext | null> {
  const { data: order } = await getUserOrderByOrderId(orderId, callerUid);
  if (order.userId !== callerUid) {
    throw new HttpsError('permission-denied', 'Order owner only');
  }
  const assignedCourierDocId = order.assignedCourierId;
  if (!assignedCourierDocId) {
    return null;
  }

  const courierSnap = await db.collection(COLLECTIONS.couriers).doc(assignedCourierDocId).get();
  const courierUserId = courierSnap.data()?.userId as string | undefined;
  if (!courierUserId) {
    return null;
  }

  const userSnap = await db.collection(COLLECTIONS.users).doc(courierUserId).get();
  const u = userSnap.data() as Record<string, unknown> | undefined;
  let firstName = typeof u?.firstName === 'string' ? u.firstName.trim() : '';
  if (!firstName && typeof u?.displayName === 'string') {
    const t = u.displayName.trim().split(/\s+/)[0];
    if (t) firstName = t;
  }
  if (!firstName) firstName = 'Runner';

  const appSnap = await db
    .collection(COLLECTIONS.users)
    .doc(courierUserId)
    .collection('runner')
    .doc(RUNNER_APP_DOC)
    .get();
  const rawSelfie = (appSnap.data()?.selfieImageUrl as string | undefined)?.trim() || null;
  const selfieUrl = rawSelfie && rawSelfie.startsWith('https://') ? rawSelfie : null;

  return {
    order,
    courierDocId: assignedCourierDocId,
    runnerUserId: courierUserId,
    firstName,
    selfieUrl,
  };
}
