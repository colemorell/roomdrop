import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireCourier, resolveCourierDocId } from '../auth/verifyCourier';
import { db } from '../config';
import { getUserOrderByOrderId } from '../firestore/userOrders';
import { sendPushToUserTokens, notifyCouriersOrderReset } from '../services/push';
import { revokeOrderChatAccess } from '../services/orderChat';
import { appendOrderEvent } from '../services/orderEvents';
import { writeStaffIssue, resolveRunnerInfo } from '../services/staffIssues';

export type RunnerCancelReason =
  'something_came_up' | 'cant_find_location' | 'dont_want_to_do_order';

const STRIKE_REASONS = new Set<RunnerCancelReason>(['dont_want_to_do_order']);
const STRIKE_DURATION_MS = 30 * 24 * 60 * 60 * 1000;
const STRIKES_BEFORE_BLOCK = 3;
const RUSH_BONUS_CENTS = 50;

export async function cancelRunnerOrderHandler(
  request: CallableRequest<{
    orderId: string;
    reason: RunnerCancelReason;
    message: string;
  }>
): Promise<{ success: true; activeStrikes: number }> {
  await requireCourier(request);
  const uid = request.auth!.uid;

  const { orderId, reason, message } = request.data ?? {};
  if (!orderId || typeof orderId !== 'string') {
    throw new HttpsError('invalid-argument', 'orderId is required');
  }
  if (
    !reason ||
    !['something_came_up', 'cant_find_location', 'dont_want_to_do_order'].includes(reason)
  ) {
    throw new HttpsError('invalid-argument', 'Invalid cancel reason');
  }
  if (!message || typeof message !== 'string' || message.trim().length === 0) {
    throw new HttpsError('invalid-argument', 'message is required');
  }

  const courierDocId = await resolveCourierDocId(uid);

  const { ref: orderRef, data: orderData } = await getUserOrderByOrderId(orderId);
  const order = orderData as unknown as Record<string, unknown>;
  if (order.assignedCourierId !== courierDocId) {
    throw new HttpsError('permission-denied', 'This order is not assigned to you');
  }
  const currentStatus = order.status as string;
  if (currentStatus === 'delivered' || currentStatus === 'canceled') {
    throw new HttpsError('failed-precondition', 'Order is already in a terminal state');
  }

  const customerId = order.userId as string;
  const runnerFirstName = await resolveRunnerFirstName(uid);
  const runnerInfo = await resolveRunnerInfo(uid);

  const now = Timestamp.now();
  const batch = db.batch();

  const canceledRunRef = db
    .collection(COLLECTIONS.couriers)
    .doc(courierDocId)
    .collection(COLLECTIONS.canceledRuns)
    .doc();
  batch.set(canceledRunRef, {
    orderId,
    reason,
    message: message.trim(),
    courierDocId,
    customerId,
    createdAt: FieldValue.serverTimestamp(),
  });

  let activeStrikesAfter = 0;
  if (STRIKE_REASONS.has(reason)) {
    const strikeRef = db
      .collection(COLLECTIONS.couriers)
      .doc(courierDocId)
      .collection(COLLECTIONS.runnerStrikes)
      .doc();
    const expiresAt = Timestamp.fromMillis(Date.now() + STRIKE_DURATION_MS);
    batch.set(strikeRef, {
      reason,
      orderId,
      createdAt: FieldValue.serverTimestamp(),
      expiresAt,
    });
    const existingStrikesSnap = await db
      .collection(COLLECTIONS.couriers)
      .doc(courierDocId)
      .collection(COLLECTIONS.runnerStrikes)
      .where('expiresAt', '>', now)
      .get();
    activeStrikesAfter = existingStrikesSnap.size + 1;
  }

  batch.set(
    db.collection(COLLECTIONS.couriers).doc(courierDocId),
    { lastCancelAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() },
    { merge: true }
  );

  await batch.commit();

  await orderRef.update({
    status: 'order_detected',
    orderTextLinkedAt: FieldValue.serverTimestamp(),
    assignedCourierId: null,
    assignmentId: FieldValue.delete(),
    rushBonusCents: RUSH_BONUS_CENTS,
    runnerCanceledAt: FieldValue.serverTimestamp(),
    runnerCancelReason: reason,
    updatedAt: FieldValue.serverTimestamp(),
  });

  const assignmentSnap = await db
    .collection(COLLECTIONS.assignments)
    .where('orderId', '==', orderId)
    .where('courierId', '==', courierDocId)
    .limit(1)
    .get();
  if (!assignmentSnap.empty) {
    await assignmentSnap.docs[0].ref.delete();
  }

  await revokeOrderChatAccess(orderId).catch((e: unknown) => {
    console.error('cancelRunnerOrder: revokeOrderChatAccess failed', e);
  });

  await appendOrderEvent({
    orderId,
    userId: customerId,
    type: 'status_changed',
    message: `Runner canceled (${reason}), order reset to order_detected`,
    metadata: { from: currentStatus, to: 'order_detected', source: 'runner_cancel', reason },
  });

  await sendPushToUserTokens(customerId, {
    title: `We're so sorry — ${runnerFirstName} bailed on us`,
    body: "We're finding you a new runner ASAP.",
    data: { type: 'runner_cancel_finding_new', orderId },
  }).catch((e: unknown) => {
    console.error('cancelRunnerOrder: customer push failed', e);
  });

  const campusId =
    typeof order.campusId === 'string' && order.campusId.trim().length > 0
      ? order.campusId.trim()
      : undefined;
  const dropBuildingId =
    typeof order.dropBuildingId === 'string' && order.dropBuildingId.trim().length > 0
      ? order.dropBuildingId.trim()
      : undefined;

  await notifyCouriersOrderReset({
    orderId,
    excludeUid: uid,
    ...(campusId ? { campusId } : {}),
    ...(dropBuildingId ? { dropBuildingId } : {}),
  }).catch((e: unknown) => {
    console.error('cancelRunnerOrder: runner blast failed', e);
  });

  const issueType =
    reason === 'cant_find_location'
      ? 'runner_cancel_cant_find'
      : reason === 'dont_want_to_do_order'
        ? 'runner_cancel_unwilling'
        : null;
  if (issueType) {
    await writeStaffIssue({
      type: issueType,
      severity: reason === 'dont_want_to_do_order' ? 'medium' : 'low',
      orderId,
      runnerAuthUid: uid,
      runnerFirstName: runnerInfo.firstName,
      runnerLastName: runnerInfo.lastName,
      runnerPhone: runnerInfo.phone,
      description: message.trim(),
      courierDocId,
    }).catch((e: unknown) => {
      console.error('cancelRunnerOrder: writeStaffIssue failed', e);
    });
  }
  if (activeStrikesAfter >= STRIKES_BEFORE_BLOCK) {
    await writeStaffIssue({
      type: 'runner_strike_3',
      severity: 'high',
      orderId,
      runnerAuthUid: uid,
      runnerFirstName: runnerInfo.firstName,
      runnerLastName: runnerInfo.lastName,
      runnerPhone: runnerInfo.phone,
      description: `Runner has hit ${activeStrikesAfter} active strikes.`,
      courierDocId,
    }).catch((e: unknown) => {
      console.error('cancelRunnerOrder: writeStaffIssue (strike_3) failed', e);
    });
  }

  return { success: true, activeStrikes: activeStrikesAfter };
}

async function resolveRunnerFirstName(uid: string): Promise<string> {
  try {
    const snap = await db.collection(COLLECTIONS.users).doc(uid).get();
    const d = snap.data() as Record<string, unknown> | undefined;
    const first = d?.firstName;
    if (typeof first === 'string' && first.trim().length > 0) return first.trim();
    const display = d?.displayName;
    if (typeof display === 'string' && display.trim().length > 0) {
      return display.trim().split(/\s+/)[0] ?? 'Runner';
    }
  } catch {}
  return 'Runner';
}
