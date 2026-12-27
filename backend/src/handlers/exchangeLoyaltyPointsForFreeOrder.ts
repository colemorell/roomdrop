import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { requireUid } from '../auth/verifyAdmin';
import { exchangeLoyaltyPointsForFreeOrders, getLoyaltyData } from '../services/loyalty';
import type { LoyaltyStatusResult } from './getLoyaltyStatus';

export async function exchangeLoyaltyPointsForFreeOrderHandler(
  request: CallableRequest
): Promise<LoyaltyStatusResult> {
  const uid = await requireUid(request);
  try {
    await exchangeLoyaltyPointsForFreeOrders(uid);
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    if (msg === 'loyalty/insufficient-points') {
      throw new HttpsError(
        'failed-precondition',
        'You need at least 100 points to redeem a free delivery.'
      );
    }
    throw e instanceof HttpsError ? e : new HttpsError('internal', msg);
  }

  const loyalty = await getLoyaltyData(uid);
  const vipExpiresAtMs =
    loyalty.vipExpiresAt &&
    typeof loyalty.vipExpiresAt === 'object' &&
    'toMillis' in loyalty.vipExpiresAt
      ? (loyalty.vipExpiresAt as { toMillis(): number }).toMillis()
      : null;

  return {
    points: loyalty.points,
    lifetimePoints: loyalty.lifetimePoints,
    vipStatus: loyalty.vipStatus,
    vipExpiresAtMs,
    freeOrdersAvailable: loyalty.freeOrdersAvailable,
  };
}
