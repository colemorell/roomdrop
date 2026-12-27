import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import { assertRunnerOwnsAssignedOrder, requireCourier } from '../auth/verifyCourier';
import { db } from '../config';
import { getUserOrderByOrderId, uidFromUsersOrdersDocumentRef } from '../firestore/userOrders';
import { sendPushToUserTokens } from '../services/push';

type NotifyRunnerCanHeadOutRequest = {
  orderId?: string;
  customerFirstName?: string;
};

function cleanFirstName(raw: unknown): string {
  if (typeof raw !== 'string') return 'customer';
  const token = raw.trim().split(/\s+/)[0] ?? '';
  return token.length > 0 ? token : 'customer';
}

export async function notifyRunnerCanHeadOutHandler(
  request: CallableRequest<NotifyRunnerCanHeadOutRequest>
): Promise<{ sent: boolean }> {
  const uid = await requireCourier(request);
  const orderId = request.data?.orderId?.trim();
  if (!orderId) {
    throw new HttpsError('invalid-argument', 'orderId required');
  }

  const { ref, data: order } = await getUserOrderByOrderId(orderId);
  await assertRunnerOwnsAssignedOrder(order, uid);
  if (order.status === 'delivered' || order.status === 'canceled') {
    return { sent: false };
  }
  if (order.dropDeliveryPreference !== 'hand_to_me') {
    return { sent: false };
  }

  let firstName = cleanFirstName(request.data?.customerFirstName);
  if (firstName === 'customer') {
    const ownerUid = uidFromUsersOrdersDocumentRef(ref);
    if (ownerUid) {
      try {
        const userSnap = await db.collection(COLLECTIONS.users).doc(ownerUid).get();
        firstName = cleanFirstName(userSnap.data()?.firstName);
      } catch (e) {
        console.error('notifyRunnerCanHeadOut: owner lookup failed', ownerUid, e);
      }
    }
  }

  await sendPushToUserTokens(uid, {
    title: "You're good to head out",
    body: `Looks like ${firstName} didn't come out. Can you snap a picture of the order and you'll be good to go.`,
    data: {
      type: 'runner_hand_to_me_wait_complete',
      orderId,
    },
    apnsCategory: 'ROOMDROP_ORDER',
  });

  return { sent: true };
}
