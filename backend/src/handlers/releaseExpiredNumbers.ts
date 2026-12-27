import { FieldValue } from 'firebase-admin/firestore';
import { Timestamp } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { db } from '../config';
import { findOrderBySessionId } from '../firestore/userOrders';
import { appendOrderEvent } from '../services/orderEvents';
import { releaseTwilioNumber } from '../twilio/pool';

export async function releaseExpiredNumbersHandler(): Promise<{ released: number }> {
  const now = Timestamp.now();
  const q = await db
    .collection(COLLECTIONS.orderSessions)
    .where('status', '==', 'active')
    .where('reservedUntil', '<', now)
    .get();

  let released = 0;
  for (const doc of q.docs) {
    const sessionId = doc.id;
    const data = doc.data() as { twilioNumberE164?: string; userId?: string };
    const twilioE164 = data.twilioNumberE164;
    if (!twilioE164) continue;

    const found = await findOrderBySessionId(sessionId);
    const orderId = found?.id;
    const orderUserId = found?.data.userId;

    await doc.ref.update({
      status: 'expired',
      updatedAt: FieldValue.serverTimestamp(),
    });

    await releaseTwilioNumber(twilioE164, sessionId);
    released++;

    if (orderId && orderUserId) {
      await appendOrderEvent({
        orderId,
        userId: orderUserId,
        type: 'session_expired',
        message: 'Session expired; Twilio number released',
        metadata: { sessionId },
      });
    }
  }

  return { released };
}
