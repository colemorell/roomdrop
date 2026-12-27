import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderEventType } from '@roomdrop/shared';
import { db } from '../config';

const EVENT_TTL_DAYS = 30;

export async function appendOrderEvent(input: {
  orderId: string;
  userId: string;
  type: OrderEventType;
  message?: string;
  metadata?: Record<string, unknown>;
  actorUid?: string;
}): Promise<string> {
  const expireAt = Timestamp.fromMillis(Date.now() + EVENT_TTL_DAYS * 24 * 60 * 60 * 1000);
  const ref = db.collection(COLLECTIONS.orderEvents).doc();
  await ref.set({
    orderId: input.orderId,
    userId: input.userId,
    type: input.type,
    ...(input.message !== undefined ? { message: input.message } : {}),
    ...(input.metadata !== undefined ? { metadata: input.metadata } : {}),
    ...(input.actorUid !== undefined ? { actorUid: input.actorUid } : {}),
    createdAt: FieldValue.serverTimestamp(),
    expireAt,
  });
  return ref.id;
}
