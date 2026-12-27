import { COLLECTIONS } from '@roomdrop/shared';
import { db } from '../config';

export function tsToMillis(v: unknown): number | null {
  if (v == null) return null;
  if (
    typeof v === 'object' &&
    v !== null &&
    'toMillis' in v &&
    typeof (v as { toMillis: () => number }).toMillis === 'function'
  ) {
    try {
      return (v as { toMillis: () => number }).toMillis();
    } catch {
      return null;
    }
  }
  return null;
}

export async function resolveCourierDocIdForUser(uid: string): Promise<string | null> {
  const q = await db.collection(COLLECTIONS.couriers).where('userId', '==', uid).limit(1).get();
  if (!q.empty) {
    return q.docs[0].id;
  }
  const direct = await db.collection(COLLECTIONS.couriers).doc(uid).get();
  if (direct.exists) {
    return uid;
  }
  return null;
}

export type RunnerStatsBundle = {
  phoneE164: string;
  runningSinceMs: number | null;
  averageRating: number;
  ratingCount: number;
  completedDropsCount: number;
};

export async function buildRunnerStatsBundle(
  runnerUserId: string,
  courierDocId: string,
  courierSnapOverride?: FirebaseFirestore.DocumentSnapshot
): Promise<RunnerStatsBundle & { courierSnap: FirebaseFirestore.DocumentSnapshot }> {
  const [courierSnap, ratingsSnap] = await Promise.all([
    courierSnapOverride
      ? Promise.resolve(courierSnapOverride)
      : db.collection(COLLECTIONS.couriers).doc(courierDocId).get(),
    db.collection(COLLECTIONS.users).doc(runnerUserId).collection('ratings').limit(500).get(),
  ]);
  const c = courierSnap.data() as Record<string, unknown> | undefined;
  const phoneE164 = typeof c?.phoneE164 === 'string' ? c.phoneE164.trim() : '';
  const runningSinceMs = tsToMillis(c?.createdAt) ?? tsToMillis(c?.updatedAt);

  let sum = 0;
  let n = 0;
  for (const d of ratingsSnap.docs) {
    const s = d.data()?.stars;
    if (typeof s === 'number' && s >= 1 && s <= 5) {
      sum += s;
      n += 1;
    }
  }
  const averageRating = n > 0 ? Math.round((sum / n) * 10) / 10 : 0;

  const rawCount = c?.completedDropsCount;
  const fromDoc = typeof rawCount === 'number' ? rawCount : Number(rawCount);
  let completedDropsCount: number;
  if (Number.isFinite(fromDoc) && fromDoc >= 0) {
    completedDropsCount = Math.floor(fromDoc);
  } else {
    try {
      const snap = await db
        .collectionGroup(COLLECTIONS.orders)
        .where('assignedCourierId', '==', courierDocId)
        .where('status', '==', 'delivered')
        .limit(500)
        .get();
      completedDropsCount = snap.size;
    } catch (e) {
      console.error('buildRunnerStatsBundle: delivered orders count failed', courierDocId, e);
      completedDropsCount = 0;
    }
  }

  return {
    phoneE164: phoneE164 || '',
    runningSinceMs,
    averageRating,
    ratingCount: n,
    completedDropsCount,
    courierSnap,
  };
}
