import { createHash } from 'crypto';
import { Timestamp } from 'firebase-admin/firestore';
import { HttpsError } from 'firebase-functions/v2/https';
import { db } from '../config';

const RATE_LIMITS_COLLECTION = 'publicFormRateLimits';

export async function enforceIpRateLimit(opts: {
  scope: string;
  ip: string;
  limit: number;
  windowMs: number;
}): Promise<void> {
  const ipHash = createHash('sha256').update(opts.ip).digest('hex').slice(0, 40);
  const docRef = db.collection(RATE_LIMITS_COLLECTION).doc(`${opts.scope}_${ipHash}`);
  const now = Date.now();

  await db.runTransaction(async (tx) => {
    const data = (await tx.get(docRef)).data() as
      { count?: number; windowStartMs?: number } | undefined;
    const windowStartMs = data?.windowStartMs ?? 0;
    const withinWindow = now - windowStartMs < opts.windowMs;
    const count = withinWindow ? (data?.count ?? 0) : 0;

    if (count >= opts.limit) {
      throw new HttpsError(
        'resource-exhausted',
        'Too many requests from your network. Please try again tomorrow.'
      );
    }

    tx.set(docRef, {
      count: count + 1,
      windowStartMs: withinWindow ? windowStartMs : now,
      lastRequestAt: Timestamp.fromMillis(now),
    });
  });
}
