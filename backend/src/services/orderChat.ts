import { getDatabase } from 'firebase-admin/database';
import { db } from '../config';

const CHAT_RETENTION_MS = 30 * 24 * 60 * 60 * 1000;

export async function writeOrderChatMeta(
  orderId: string,
  customerUid: string,
  courierUid: string
): Promise<void> {
  const now = Date.now();
  const purgeAfterMs = now + CHAT_RETENTION_MS;
  await getDatabase().ref(`orderChats/${orderId}/meta`).set({
    customerUid,
    courierUid,
    updatedAt: now,
    purgeAfterMs,
  });
  await db.collection('orderChatMeta').doc(orderId).set({ purgeAfterMs }, { merge: true });
}

export async function revokeOrderChatAccess(orderId: string): Promise<void> {
  await getDatabase().ref(`orderChats/${orderId}/meta`).remove();
}
