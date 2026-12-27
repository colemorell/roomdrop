import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { db } from '../config';

export async function saveRawMessage(input: {
  twilioSid?: string;
  from: string;
  to: string;
  body: string;
  userId?: string;
  orderSessionId?: string;
  orderId?: string;
  parseResultSnapshot?: Record<string, unknown>;
}): Promise<string> {
  const ref = db.collection(COLLECTIONS.rawMessages).doc();
  const data: Record<string, unknown> = {
    from: input.from,
    to: input.to,
    body: input.body,
    receivedAt: FieldValue.serverTimestamp(),
  };
  if (input.twilioSid !== undefined) data.twilioSid = input.twilioSid;
  if (input.userId !== undefined) data.userId = input.userId;
  if (input.orderSessionId !== undefined) data.orderSessionId = input.orderSessionId;
  if (input.orderId !== undefined) data.orderId = input.orderId;
  if (input.parseResultSnapshot !== undefined) data.parseResultSnapshot = input.parseResultSnapshot;
  await ref.set(data);
  return ref.id;
}
