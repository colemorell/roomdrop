import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue, type DocumentReference } from 'firebase-admin/firestore';
import { COLLECTIONS, normalizeE164ToCanonical } from '@roomdrop/shared';
import { requireAdmin } from '../auth/verifyAdmin';
import { db } from '../config';

export async function seedTwilioNumbersHandler(
  request: CallableRequest<{ numbers?: string[] }>
): Promise<{ created: number; skipped: number }> {
  await requireAdmin(request);
  const fromBody = request.data?.numbers;
  const fromEnv = process.env.TWILIO_POOL_NUMBERS?.split(',')
    .map((s) => s.trim())
    .filter(Boolean);
  const rawList = fromBody?.length ? fromBody : fromEnv;
  if (!rawList?.length) {
    throw new HttpsError('invalid-argument', 'Pass numbers[] or set TWILIO_POOL_NUMBERS');
  }

  const seen = new Set<string>();
  const canonical: string[] = [];
  for (const raw of rawList) {
    const e164 = normalizeE164ToCanonical(typeof raw === 'string' ? raw.trim() : '');
    if (!e164.startsWith('+') || e164.length < 8) {
      throw new HttpsError('invalid-argument', `Invalid phone number: ${String(raw)}`);
    }
    if (seen.has(e164)) continue;
    seen.add(e164);
    canonical.push(e164);
  }
  if (canonical.length === 0) {
    throw new HttpsError('invalid-argument', 'No valid numbers after normalization');
  }

  let created = 0;
  let skipped = 0;
  const toCreate: Array<{ ref: DocumentReference; e164: string }> = [];
  for (const e164 of canonical) {
    const ref = db.collection(COLLECTIONS.twilioNumbers).doc(e164);
    const snap = await ref.get();
    if (snap.exists) {
      skipped += 1;
    } else {
      toCreate.push({ ref, e164 });
    }
  }

  const CHUNK = 450;
  for (let i = 0; i < toCreate.length; i += CHUNK) {
    const slice = toCreate.slice(i, i + CHUNK);
    const batch = db.batch();
    for (const { ref, e164 } of slice) {
      batch.set(ref, {
        e164,
        state: 'available',
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    created += slice.length;
  }

  return { created, skipped };
}
