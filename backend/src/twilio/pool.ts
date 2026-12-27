import type { DocumentReference, Transaction } from 'firebase-admin/firestore';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { COLLECTIONS, normalizeE164ToCanonical } from '@roomdrop/shared';
import type { OrderSessionDoc, TwilioNumberDoc } from '@roomdrop/shared';
import { db } from '../config';

export async function findActiveSessionByTwilioNumber(
  e164: string
): Promise<{ id: string; data: OrderSessionDoc } | null> {
  const canonical = normalizeE164ToCanonical(e164);
  const q = await db
    .collection(COLLECTIONS.orderSessions)
    .where('twilioNumberE164', '==', canonical)
    .where('status', '==', 'active')
    .limit(1)
    .get();
  if (q.empty) return null;
  const doc = q.docs[0];
  return { id: doc.id, data: doc.data() as OrderSessionDoc };
}

export function validateSessionNotExpired(session: OrderSessionDoc): boolean {
  const until = session.reservedUntil as Timestamp | undefined;
  if (!until || typeof until.toMillis !== 'function') {
    return false;
  }
  return until.toMillis() > Date.now();
}

function poolLineState(data: Record<string, unknown>): string {
  const raw = data.state ?? data.status;
  if (typeof raw !== 'string') return '';
  return raw.trim().toLowerCase();
}

function isPoolLineAvailable(data: Record<string, unknown>): boolean {
  const s = poolLineState(data);
  return s === 'available' || s === 'avail';
}

export async function allocateAvailableTwilioNumber(
  transaction: Transaction,
  poolReadLimit = 128
): Promise<{ id: string; ref: DocumentReference; data: TwilioNumberDoc } | null> {
  const q = db.collection(COLLECTIONS.twilioNumbers).limit(poolReadLimit);
  const snap = await transaction.get(q);
  if (snap.empty) {
    console.warn('allocateAvailableTwilioNumber: twilioNumbers collection has no documents');
    return null;
  }
  for (const doc of snap.docs) {
    const data = doc.data() as Record<string, unknown>;
    if (isPoolLineAvailable(data)) {
      return { id: doc.id, ref: doc.ref, data: data as unknown as TwilioNumberDoc };
    }
  }
  console.warn(
    'allocateAvailableTwilioNumber: no available line (expected state/status available). docs=%s',
    snap.docs
      .map((d) => ({ id: d.id, state: d.data().state, status: d.data().status }))
      .slice(0, 20)
  );
  return null;
}

export function reserveTwilioNumberInTransaction(
  transaction: Transaction,
  ref: DocumentReference,
  sessionId: string,
  reservedUntil: Timestamp
): void {
  transaction.update(ref, {
    state: 'reserved',
    status: FieldValue.delete(),
    sessionId,
    reservedUntil,
    lastAssignedAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
}

export async function releaseTwilioNumber(e164: string, sessionId?: string): Promise<void> {
  const ref = db.collection(COLLECTIONS.twilioNumbers).doc(normalizeE164ToCanonical(e164));
  const snap = await ref.get();
  if (!snap.exists) return;
  const data = snap.data() as TwilioNumberDoc;
  if (sessionId && data.sessionId && data.sessionId !== sessionId) {
    return;
  }
  await ref.update({
    state: 'available',
    sessionId: FieldValue.delete(),
    reservedUntil: FieldValue.delete(),
    updatedAt: FieldValue.serverTimestamp(),
  });
}
