import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS, applyOrderTransition, isTerminalStatus } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { requireAdmin } from '../auth/verifyAdmin';
import { db } from '../config';
import { getUserOrderByOrderId } from '../firestore/userOrders';
import { closeAssignment } from '../services/assignments';
import { revokeOrderChatAccess } from '../services/orderChat';
import { appendOrderEvent } from '../services/orderEvents';
import { openTipWindow } from '../services/tipWindow';

export async function assignCourierToOrderHandler(
  request: CallableRequest<{ orderId: string; courierId: string }>
): Promise<{ assignmentId: string }> {
  const adminUid = await requireAdmin(request);
  const orderId = request.data?.orderId;
  const courierId = request.data?.courierId;
  if (!orderId || !courierId) {
    throw new HttpsError('invalid-argument', 'orderId and courierId required');
  }

  const { ref: orderRef, data: orderPre } = await getUserOrderByOrderId(orderId);
  const orderOwnerUid = orderPre.userId;
  if (!orderOwnerUid) {
    throw new HttpsError('failed-precondition', 'Order missing userId');
  }

  const courierRef = db.collection(COLLECTIONS.couriers).doc(courierId);

  const [orderSnap, courierSnap] = await Promise.all([orderRef.get(), courierRef.get()]);
  if (!orderSnap.exists) {
    throw new HttpsError('not-found', 'Order not found');
  }
  if (!courierSnap.exists) {
    throw new HttpsError('not-found', 'Courier not found');
  }
  const courier = courierSnap.data() as { active?: boolean; displayName?: string };
  if (courier.active === false) {
    throw new HttpsError('failed-precondition', 'Courier inactive');
  }

  const order = orderSnap.data() as OrderDoc;
  if (isTerminalStatus(order.status)) {
    throw new HttpsError('failed-precondition', 'Order is terminal');
  }

  const nextStatus = applyOrderTransition(order.status, 'courier_assigned', { forceManual: true });

  const assignedCourierDisplayName =
    typeof courier.displayName === 'string' && courier.displayName.trim().length > 0
      ? courier.displayName.trim()
      : undefined;

  const assignmentRef = db.collection(COLLECTIONS.assignments).doc();

  await db.runTransaction(async (tx) => {
    tx.set(assignmentRef, {
      orderId,
      courierId,
      state: 'active',
      createdByUid: adminUid,
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.update(orderRef, {
      assignedCourierId: courierId,
      assignmentId: assignmentRef.id,
      status: nextStatus,
      updatedAt: FieldValue.serverTimestamp(),
      ...(assignedCourierDisplayName ? { assignedCourierDisplayName } : {}),
    });
  });

  if (orderPre.assignmentId && orderPre.assignmentId !== assignmentRef.id) {
    await closeAssignment(orderPre.assignmentId, 'canceled');
    await revokeOrderChatAccess(orderId);
  }
  await openTipWindow(orderOwnerUid, orderId);

  await appendOrderEvent({
    orderId,
    userId: orderOwnerUid,
    type: 'courier_assigned',
    message: `Courier ${courierId}`,
    actorUid: adminUid,
    metadata: { assignmentId: assignmentRef.id, courierId },
  });

  return { assignmentId: assignmentRef.id };
}
