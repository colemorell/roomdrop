import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { isTerminalStatus, type OrderStatus } from '@roomdrop/shared';
import { getUserRole, isAdminOrStaffUser, requireUid } from '../auth/verifyAdmin';
import { resolveCourierDocId } from '../auth/verifyCourier';
import { getUserOrderByOrderId } from '../firestore/userOrders';
import { setOrderStatus } from '../services/order';
import { applyCustomerCancelCooldown } from '../services/dropPlacementCooldown';

const COURIER_ALLOWED: OrderStatus[] = [
  'courier_heading_to_pickup',
  'picked_up',
  'delivering',
  'delivered',
  'issue',
];

export async function updateOrderStatusManualHandler(
  request: CallableRequest<{ orderId: string; nextStatus: OrderStatus }>
): Promise<{ ok: true }> {
  const orderId = request.data?.orderId;
  const nextStatus = request.data?.nextStatus;
  if (!orderId || !nextStatus) {
    throw new HttpsError('invalid-argument', 'orderId and nextStatus required');
  }

  const uid = await requireUid(request);
  const role = await getUserRole(uid);

  const { data: order } = await getUserOrderByOrderId(orderId, uid);
  const orderUserId = order.userId;
  if (!orderUserId) {
    throw new HttpsError('failed-precondition', 'Order missing userId');
  }

  if (await isAdminOrStaffUser(uid)) {
    await setOrderStatus(orderId, orderUserId, order.status, nextStatus, uid, {
      forceManual: true,
    });
    return { ok: true };
  }

  // Checked before the courier branch so a customer who is also a runner can cancel their own order.
  if (orderUserId === uid && nextStatus === 'canceled') {
    if (order.status === 'canceled') {
      return { ok: true };
    }
    if (isTerminalStatus(order.status)) {
      throw new HttpsError('failed-precondition', 'Order can no longer be canceled');
    }
    if (order.assignedCourierId) {
      throw new HttpsError('failed-precondition', 'A runner is already assigned.');
    }
    await setOrderStatus(orderId, orderUserId, order.status, 'canceled', uid, {
      forceManual: true,
    });
    try {
      await applyCustomerCancelCooldown(uid);
    } catch (e) {
      console.error('updateOrderStatusManual: applyCustomerCancelCooldown failed', uid, e);
    }
    return { ok: true };
  }

  if (role === 'courier') {
    if (!COURIER_ALLOWED.includes(nextStatus)) {
      throw new HttpsError('permission-denied', 'Courier cannot set this status');
    }
    const courierDocId = await resolveCourierDocId(uid);
    if (!order.assignedCourierId) {
      throw new HttpsError('failed-precondition', 'No courier assigned to this order');
    }
    if (order.assignedCourierId !== courierDocId) {
      throw new HttpsError('permission-denied', 'Not assigned to this order');
    }
    await setOrderStatus(orderId, orderUserId, order.status, nextStatus, uid, {
      forceManual: true,
    });
    return { ok: true };
  }

  throw new HttpsError('permission-denied', 'Not allowed');
}
