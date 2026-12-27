import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { db } from '../config';
import { userOrderRef } from '../firestore/userOrders';
import { appendOrderEvent } from './orderEvents';
import { releaseTwilioNumber } from '../twilio/pool';

export async function releaseOrderSessionResources(
  orderId: string,
  orderUserId: string
): Promise<void> {
  const orderSnap = await userOrderRef(orderUserId, orderId).get();
  if (!orderSnap.exists) return;
  const order = orderSnap.data() as OrderDoc;
  const sessionId = order.sessionId;
  if (!sessionId) return;

  const sessionRef = db.collection(COLLECTIONS.orderSessions).doc(sessionId);
  const sessionSnap = await sessionRef.get();
  if (!sessionSnap.exists) return;
  const twilio = sessionSnap.data()?.twilioNumberE164 as string | undefined;

  await sessionRef.update({
    status: 'completed',
    updatedAt: FieldValue.serverTimestamp(),
  });

  if (twilio) {
    await releaseTwilioNumber(twilio, sessionId);
  }

  const ownerUid = order.userId;
  if (!ownerUid) return;

  const releasedMessage =
    order.status === 'canceled'
      ? 'Order canceled; session completed and number released'
      : 'Order delivered; session completed and number released';

  await appendOrderEvent({
    orderId,
    userId: ownerUid,
    type: 'number_released',
    message: releasedMessage,
    metadata: { sessionId, twilioNumberE164: twilio },
  });
}
