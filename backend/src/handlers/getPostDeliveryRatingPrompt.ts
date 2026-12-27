import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { requireUid } from '../auth/verifyAdmin';
import {
  evaluatePostDeliveryRatingPrompt,
  type PostDeliveryRatingPromptResult,
} from './runnerRatingPromptShared';

export type { PostDeliveryRatingPromptResult };

export async function getPostDeliveryRatingPromptHandler(
  request: CallableRequest<{ orderId?: string }>
): Promise<PostDeliveryRatingPromptResult> {
  const orderId = request.data?.orderId;
  if (!orderId) {
    throw new HttpsError('invalid-argument', 'orderId required');
  }
  const uid = await requireUid(request);
  return evaluatePostDeliveryRatingPrompt(orderId, uid);
}
