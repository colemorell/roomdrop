import type { CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { requireUid } from '../auth/verifyAdmin';
import { db } from '../config';
import { evaluatePostDeliveryRatingPrompt } from './runnerRatingPromptShared';

export type HomePendingRunnerRatingResult = {
  show: boolean;
  orderId: string | null;
  firstName: string;
  selfieUrl: string | null;
};

export async function getHomePendingRunnerRatingHandler(
  request: CallableRequest<Record<string, never>>
): Promise<HomePendingRunnerRatingResult> {
  const uid = await requireUid(request);

  const snap = await db
    .collection(COLLECTIONS.users)
    .doc(uid)
    .collection(COLLECTIONS.orders)
    .orderBy('updatedAt', 'desc')
    .limit(40)
    .get();

  for (const doc of snap.docs) {
    const data = doc.data() as OrderDoc;
    if (data.status !== 'delivered') continue;

    const r = await evaluatePostDeliveryRatingPrompt(doc.id, uid);
    if (r.shouldPrompt) {
      return {
        show: true,
        orderId: doc.id,
        firstName: r.firstName,
        selfieUrl: r.selfieUrl,
      };
    }
  }

  return { show: false, orderId: null, firstName: '', selfieUrl: null };
}
