import type { CallableRequest } from 'firebase-functions/v2/https';
import { requireUid } from '../auth/verifyAdmin';
import { getAdminSettings } from '../services/adminSettings';

export async function getNewDropRequestsPausedHandler(
  request: CallableRequest<Record<string, never>>
): Promise<{ newDropRequestsPaused: boolean; welcomeOfferEnabled: boolean }> {
  await requireUid(request);
  const s = await getAdminSettings();
  return {
    newDropRequestsPaused: s.features?.newDropRequestsPaused === true,
    welcomeOfferEnabled: s.features?.welcomeOfferEnabled === true,
  };
}
