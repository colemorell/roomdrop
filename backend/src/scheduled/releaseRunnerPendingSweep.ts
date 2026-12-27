import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { db } from '../config';

export async function releaseRunnerPendingSweepHandler(): Promise<void> {
  const now = Timestamp.now();
  let snap;
  try {
    snap = await db
      .collectionGroup(COLLECTIONS.deliveryEarningsAccruals)
      .where('releaseStatus', '==', 'pending')
      .where('releaseAt', '<=', now)
      .limit(400)
      .get();
  } catch (e) {
    console.error('releaseRunnerPendingSweep: query', e);
    return;
  }

  for (const doc of snap.docs) {
    const parent = doc.ref.parent.parent;
    if (!parent) continue;
    const courierDocId = parent.id;
    const data = doc.data() as {
      runnerShareCents?: number;
      releaseStatus?: string;
    };
    const cents = typeof data.runnerShareCents === 'number' ? data.runnerShareCents : 0;
    if (cents <= 0) continue;

    const courierRef = db.collection(COLLECTIONS.couriers).doc(courierDocId);
    try {
      await db.runTransaction(async (tx) => {
        const fresh = await tx.get(doc.ref);
        if (!fresh.exists) return;
        const d = fresh.data() as { releaseStatus?: string; runnerShareCents?: number };
        if (d.releaseStatus !== 'pending') return;
        const c = typeof d.runnerShareCents === 'number' ? d.runnerShareCents : 0;
        if (c <= 0) return;

        tx.set(
          doc.ref,
          {
            releaseStatus: 'released',
            releasedAt: FieldValue.serverTimestamp(),
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
        tx.set(
          courierRef,
          {
            runnerPendingReleaseCents: FieldValue.increment(-c),
            runnerWithdrawableCents: FieldValue.increment(c),
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
      });
    } catch (e) {
      console.error('releaseRunnerPendingSweep: doc', doc.ref.path, e);
    }
  }
}
