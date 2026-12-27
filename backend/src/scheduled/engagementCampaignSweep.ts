import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { db } from '../config';
import {
  collectFcmTokensForUids,
  resolveEngagementRecipientUids,
} from '../engagement/engagementAudience';
import type { EngagementAudience } from '../engagement/types';
import { sendEngagementMulticast } from '../services/push';

export async function engagementCampaignSweepHandler(): Promise<void> {
  const now = Timestamp.now();
  const snap = await db
    .collection(COLLECTIONS.engagementCampaigns)
    .where('status', '==', 'scheduled')
    .where('scheduledAt', '<=', now)
    .limit(5)
    .get();

  for (const doc of snap.docs) {
    const ref = doc.ref;
    const data = doc.data();
    const audience = data.audience as EngagementAudience | undefined;
    const pushTitle = data.pushTitle as string | undefined;
    const pushBody = data.pushBody as string | undefined;
    if (!audience || !pushTitle?.trim() || !pushBody?.trim()) {
      await ref.update({
        status: 'failed',
        errorMessage: 'Invalid campaign payload',
        updatedAt: FieldValue.serverTimestamp(),
      });
      continue;
    }

    const got = await db.runTransaction(async (tx) => {
      const fresh = await tx.get(ref);
      if (!fresh.exists) return null;
      const st = fresh.data()?.status as string | undefined;
      if (st !== 'scheduled') return null;
      tx.update(ref, {
        status: 'processing',
        updatedAt: FieldValue.serverTimestamp(),
      });
      return fresh.data();
    });
    if (!got) continue;

    const whatsNewId = got.whatsNewId as string | undefined;

    try {
      if (whatsNewId) {
        await db.collection(COLLECTIONS.whatsNew).doc(whatsNewId).update({
          published: true,
          updatedAt: FieldValue.serverTimestamp(),
        });
      }

      const { uids } = await resolveEngagementRecipientUids(db, audience);
      const tokens = await collectFcmTokensForUids(db, uids);
      const sendRes = await sendEngagementMulticast({
        tokens,
        title: pushTitle.trim(),
        body: pushBody.trim(),
        ...(whatsNewId ? { whatsNewId } : {}),
      });

      await ref.update({
        status: 'sent',
        sentAt: FieldValue.serverTimestamp(),
        pushAttempted: sendRes.attempted,
        pushFailures: sendRes.failures,
        updatedAt: FieldValue.serverTimestamp(),
      });
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      console.error('engagementCampaignSweep', doc.id, msg);
      await ref.update({
        status: 'failed',
        errorMessage: msg.slice(0, 500),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
  }
}
