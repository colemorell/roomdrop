import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { getDatabase } from 'firebase-admin/database';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireUid } from '../auth/verifyAdmin';
import { db } from '../config';
import { writeOrderChatMeta } from '../services/orderChat';
import { getUserOrderByOrderId, uidFromUsersOrdersDocumentRef } from '../firestore/userOrders';

export async function ensureOrderChatMetaHandler(
  request: CallableRequest<{ orderId?: string }>
): Promise<{ ok: true }> {
  const orderId = request.data?.orderId;
  if (!orderId) {
    throw new HttpsError('invalid-argument', 'orderId required');
  }
  const uid = await requireUid(request);
  const rtdb = getDatabase();

  const existingMeta = await rtdb.ref(`orderChats/${orderId}/meta`).once('value');
  const meta = existingMeta.val() as { customerUid?: string; courierUid?: string } | null;
  if (meta?.customerUid && meta?.courierUid) {
    if (uid !== meta.customerUid && uid !== meta.courierUid) {
      throw new HttpsError('permission-denied', 'Not part of this order');
    }
    return { ok: true };
  }

  const { data: order, ref } = await getUserOrderByOrderId(orderId, uid);
  const pathOwnerUid = uidFromUsersOrdersDocumentRef(ref);
  const fromDoc = typeof order.userId === 'string' ? order.userId.trim() : '';
  const customerUid = (pathOwnerUid ?? fromDoc).trim();
  if (!customerUid) {
    throw new HttpsError('failed-precondition', 'Order missing userId');
  }
  const assignedCourierDocId = order.assignedCourierId;
  if (!assignedCourierDocId) {
    throw new HttpsError('failed-precondition', 'No runner assigned yet');
  }

  const courierSnap = await db.collection(COLLECTIONS.couriers).doc(assignedCourierDocId).get();
  const courierUserId = courierSnap.data()?.userId as string | undefined;
  if (!courierUserId) {
    throw new HttpsError('failed-precondition', 'Courier profile missing userId');
  }

  if (uid !== customerUid && uid !== courierUserId) {
    throw new HttpsError('permission-denied', 'Not part of this order');
  }

  await writeOrderChatMeta(orderId, customerUid, courierUserId);

  return { ok: true };
}
