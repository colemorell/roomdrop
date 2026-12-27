import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { requireUid } from '../auth/verifyAdmin';
import { requireRunnerPreviewContext } from './runnerPreviewShared';

export async function getOrderRunnerPreviewHandler(
  request: CallableRequest<{ orderId?: string }>
): Promise<{ firstName: string; selfieUrl: string | null }> {
  const orderId = request.data?.orderId;
  if (!orderId) {
    throw new HttpsError('invalid-argument', 'orderId required');
  }
  const uid = await requireUid(request);
  const ctx = await requireRunnerPreviewContext(orderId, uid);
  if (!ctx) {
    return { firstName: 'Runner', selfieUrl: null };
  }
  return { firstName: ctx.firstName, selfieUrl: ctx.selfieUrl };
}
