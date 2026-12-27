import type { CallableRequest } from 'firebase-functions/v2/https';
import { requireUid } from '../auth/verifyAdmin';
import { getLoyaltyData } from '../services/loyalty';

export type LoyaltyStatusResult = {
  points: number;
  lifetimePoints: number;
  vipStatus: boolean;
  vipExpiresAtMs: number | null;
  freeOrdersAvailable: number;
};

export async function getLoyaltyStatusHandler(
  request: CallableRequest
): Promise<LoyaltyStatusResult> {
  const uid = await requireUid(request);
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
