import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import type { OrderDoc } from '@roomdrop/shared';
import { assertRunnerOwnsAssignedOrder, requireCourier } from '../auth/verifyCourier';
import { getUserOrderByOrderId, uidFromUsersOrdersDocumentRef } from '../firestore/userOrders';
import { db } from '../config';
import { COLLECTIONS } from '@roomdrop/shared';
import { notifyCustomerRunnerArrived } from '../services/push';

export async function markRunnerArrivedHandler(
  request: CallableRequest<{ orderId?: string }>
): Promise<{ ok: true }> {
  const uid = await requireCourier(request);
  const orderId = request.data?.orderId?.trim();
  if (!orderId) {
    throw new HttpsError('invalid-argument', 'orderId required');
  }

  const { ref, data: order } = await getUserOrderByOrderId(orderId);
  await assertRunnerOwnsAssignedOrder(order, uid);

  const withArrival = order as OrderDoc & { runnerArrived?: boolean; runnerArrivedAt?: unknown };
  if (withArrival.runnerArrived === true || withArrival.runnerArrivedAt != null) {
    return { ok: true };
  }

  if (order.status !== 'delivering') {
    throw new HttpsError('failed-precondition', 'Order must be delivering to mark arrival.');
  }
  if (order.dropDeliveryPreference !== 'hand_to_me') {
    throw new HttpsError('failed-precondition', 'Arrival tracking is only for hand-to-me orders.');
  }

  await ref.set(
    {
      runnerArrived: true,
      runnerArrivedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  const ownerUid = uidFromUsersOrdersDocumentRef(ref);
  if (ownerUid) {
    try {
      const runnerUser = await db.collection(COLLECTIONS.users).doc(uid).get();
      const firstRaw = (runnerUser.data()?.firstName as string | undefined)?.trim();
      const displayRaw = (runnerUser.data()?.displayName as string | undefined)?.trim();
      const first =
        (firstRaw && firstRaw.length > 0 ? firstRaw : displayRaw?.split(/\s+/)[0]) ?? 'Your runner';
      await notifyCustomerRunnerArrived({
        orderOwnerUid: ownerUid,
        orderId,
        runnerFirstName: first,
      });
    } catch (e) {
      console.error('markRunnerArrived: customer push failed', orderId, e);
    }
  }

  return { ok: true };
}
