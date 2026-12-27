import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS, isTerminalStatus } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import type { Timestamp } from 'firebase-admin/firestore';
import { requireAdmin } from '../auth/verifyAdmin';
import { db } from '../config';
import { getUserOrderByOrderId } from '../firestore/userOrders';
import { writeOrderChatMeta } from '../services/orderChat';
import { sendPushToUserTokens } from '../services/push';

export type StaffPushAudience = 'customer' | 'runner' | 'both';

const POST_COMPLETE_WINDOW_MS = 10 * 60 * 1000;

function orderAllowsStaffPush(order: OrderDoc): boolean {
  if (!isTerminalStatus(order.status)) return true;
  if (order.status === 'delivered') {
    const u = order.updatedAt as Timestamp | undefined;
    if (u && typeof u.toMillis === 'function') {
      return Date.now() - u.toMillis() <= POST_COMPLETE_WINDOW_MS;
    }
  }
  return false;
}

export async function sendStaffOrderPushHandler(
  request: CallableRequest<{
    orderId?: string;
    title?: string;
    body?: string;
    audience?: StaffPushAudience;
  }>
): Promise<{ ok: true; attempted: number; failures: number }> {
  await requireAdmin(request);
  const orderId = typeof request.data?.orderId === 'string' ? request.data.orderId.trim() : '';
  const title = typeof request.data?.title === 'string' ? request.data.title.trim() : '';
  const body = typeof request.data?.body === 'string' ? request.data.body.trim() : '';
  const audience = (request.data?.audience as StaffPushAudience) ?? 'both';
  if (!orderId || !title || !body) {
    throw new HttpsError('invalid-argument', 'orderId, title, and body required');
  }
  if (!['customer', 'runner', 'both'].includes(audience)) {
    throw new HttpsError('invalid-argument', 'audience must be customer, runner, or both');
  }

  const { data: order } = await getUserOrderByOrderId(orderId);
  if (!orderAllowsStaffPush(order)) {
    throw new HttpsError(
      'failed-precondition',
      'Order is outside the active window (must be in progress or delivered within 10 minutes)'
    );
  }

  const assignedCourierDocId = order.assignedCourierId;
  if (!assignedCourierDocId && (audience === 'runner' || audience === 'both')) {
    throw new HttpsError('failed-precondition', 'No runner assigned — cannot notify runner');
  }

  let courierUserId: string | undefined;
  if (assignedCourierDocId) {
    const cs = await db.collection(COLLECTIONS.couriers).doc(assignedCourierDocId).get();
    courierUserId = cs.data()?.userId as string | undefined;
  }

  const customerUid = order.userId;
  if (customerUid && courierUserId) {
    await writeOrderChatMeta(orderId, customerUid, courierUserId);
  }

  const dataPayload = {
    type: 'staff_chat',
    orderId,
  };

  let attempted = 0;
  let failures = 0;

  const send = async (uid: string) => {
    const r = await sendPushToUserTokens(uid, {
      title,
      body,
      data: dataPayload,
      apnsCategory: 'ROOMDROP_ORDER',
    });
    attempted += r.attempted;
    failures += r.failures;
  };

  if (audience === 'customer' || audience === 'both') {
    if (!customerUid) throw new HttpsError('failed-precondition', 'Order missing customer uid');
    await send(customerUid);
  }
  if (audience === 'runner' || audience === 'both') {
    if (!courierUserId) throw new HttpsError('failed-precondition', 'Runner uid missing');
    await send(courierUserId);
  }

  return { ok: true, attempted, failures };
}
