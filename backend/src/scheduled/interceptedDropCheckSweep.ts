import { Timestamp, FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { db } from '../config';
import { sendPushToUserTokens } from '../services/push';
import { writeStaffIssue, resolveRunnerInfo } from '../services/staffIssues';

const CHECK_DELAY_MS = 10 * 60 * 1000;

export async function interceptedDropCheckSweepHandler(): Promise<void> {
  const now = Date.now();
  const cutoff = Timestamp.fromMillis(now - CHECK_DELAY_MS);
  const oldest = Timestamp.fromMillis(now - 30 * 60 * 1000);

  const [byDeliveringStart, byUpdatedAt] = await Promise.all([
    db
      .collectionGroup(COLLECTIONS.orders)
      .where('status', '==', 'delivering')
      .where('deliveringStartedAt', '<=', cutoff)
      .where('deliveringStartedAt', '>=', oldest)
      .limit(50)
      .get(),
    db
      .collectionGroup(COLLECTIONS.orders)
      .where('status', '==', 'delivering')
      .where('updatedAt', '<=', cutoff)
      .where('updatedAt', '>=', oldest)
      .limit(50)
      .get(),
  ]);

  const seen = new Set<string>();
  const docs = [...byDeliveringStart.docs, ...byUpdatedAt.docs].filter((d) => {
    if (seen.has(d.id)) return false;
    seen.add(d.id);
    return true;
  });

  console.log(`interceptedDropCheckSweep: found ${docs.length} candidates`);

  await Promise.allSettled(
    docs.map(async (doc) => {
      const data = doc.data() as Record<string, unknown>;

      if (data.interceptedCheckPushSentAt != null) return;

      const courierDocId = data.assignedCourierId as string | undefined;
      if (!courierDocId) return;

      const orderId = doc.id;

      await doc.ref.update({
        interceptedCheckPushSentAt: FieldValue.serverTimestamp(),
      });

      let runnerAuthUid: string | null = null;
      const courierSnap = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
      if (courierSnap.exists) {
        const cd = courierSnap.data() as Record<string, unknown>;
        runnerAuthUid = (cd.userId as string | undefined) ?? null;
      }
      if (!runnerAuthUid) {
        runnerAuthUid = courierDocId;
      }

      await sendPushToUserTokens(runnerAuthUid, {
        title: 'Just checking in',
        body: 'You marked the order as intercepted but haven\u2019t delivered. We\u2019ll give you a call in a few minutes if you don\u2019t deliver.',
        data: { type: 'intercepted_check', orderId },
      }).catch((e: unknown) => {
        console.error('interceptedDropCheckSweep: push failed', { orderId, error: e });
      });

      const runnerInfo = await resolveRunnerInfo(runnerAuthUid);
      await writeStaffIssue({
        type: 'intercepted_check_response',
        severity: 'medium',
        orderId,
        runnerAuthUid,
        runnerFirstName: runnerInfo.firstName,
        runnerLastName: runnerInfo.lastName,
        runnerPhone: runnerInfo.phone,
        description:
          'Runner marked order as intercepted (delivering) but has not delivered after 10 minutes. Check-in push sent.',
        courierDocId,
      }).catch((e: unknown) => {
        console.error('interceptedDropCheckSweep: writeStaffIssue failed', { orderId, error: e });
      });

      console.log('interceptedDropCheckSweep: sent check-in push', { orderId, runnerAuthUid });
    })
  );
}
