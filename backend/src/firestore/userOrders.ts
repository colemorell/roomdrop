import type { DocumentReference } from 'firebase-admin/firestore';
import { HttpsError } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { db } from '../config';

export function userOrderRef(uid: string, orderId: string): DocumentReference {
  return db.collection(COLLECTIONS.users).doc(uid).collection(COLLECTIONS.orders).doc(orderId);
}

export function uidFromUsersOrdersDocumentRef(ref: { path: string }): string | null {
  const parts = ref.path.split('/');
  if (parts.length >= 4 && parts[0] === COLLECTIONS.users && parts[2] === COLLECTIONS.orders) {
    return parts[1] || null;
  }
  return null;
}

export async function getUserOrderByOrderId(
  orderId: string,
  callerUid?: string
): Promise<{
  ref: DocumentReference;
  data: OrderDoc;
}> {
  if (callerUid) {
    const ref = userOrderRef(callerUid, orderId);
    const direct = await ref.get();
    if (direct.exists) {
      return { ref, data: direct.data() as OrderDoc };
    }
  }

  const snap = await db
    .collectionGroup(COLLECTIONS.orders)
    .where('orderId', '==', orderId)
    .limit(1)
    .get();
  if (!snap.empty) {
    const doc = snap.docs[0];
    return { ref: doc.ref, data: doc.data() as OrderDoc };
  }

  throw new HttpsError('not-found', 'Order not found');
}

export async function findOrderBySessionId(sessionId: string): Promise<{
  ref: DocumentReference;
  data: OrderDoc;
  id: string;
} | null> {
  const snap = await db
    .collectionGroup(COLLECTIONS.orders)
    .where('sessionId', '==', sessionId)
    .limit(1)
    .get();
  if (snap.empty) return null;
  const doc = snap.docs[0];
  return { ref: doc.ref, data: doc.data() as OrderDoc, id: doc.id };
}
