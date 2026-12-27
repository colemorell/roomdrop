import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { requireUid } from '../auth/verifyAdmin';
import { buildRunnerStatsBundle } from './runnerAccountShared';
import { requireRunnerPreviewContext } from './runnerPreviewShared';

export type RunnerProfileForCustomerResult = {
  firstName: string;
  selfieUrl: string | null;
  phoneE164: string;
  averageRating: number;
  ratingCount: number;
  runningSinceMs: number | null;
  completedDropsCount: number;
  campusId?: string | null;
  heldKeyBuildingIds?: string[];
};

export async function getRunnerProfileForCustomerHandler(
  request: CallableRequest<{ orderId?: string }>
): Promise<RunnerProfileForCustomerResult> {
  const orderId = request.data?.orderId;
  if (!orderId) {
    throw new HttpsError('invalid-argument', 'orderId required');
  }
  const uid = await requireUid(request);
  const ctx = await requireRunnerPreviewContext(orderId, uid);
  if (!ctx) {
    throw new HttpsError('failed-precondition', 'No runner on this order');
  }

  const stats = await buildRunnerStatsBundle(ctx.runnerUserId, ctx.courierDocId);

  return {
    firstName: ctx.firstName,
    selfieUrl: ctx.selfieUrl,
    phoneE164: stats.phoneE164,
    averageRating: stats.averageRating,
    ratingCount: stats.ratingCount,
    runningSinceMs: stats.runningSinceMs,
    completedDropsCount: stats.completedDropsCount,
  };
}
