import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { requireAdmin } from '../auth/verifyAdmin';
import { adminSetStaffDropCooldown } from '../services/dropPlacementCooldown';

export async function adminSetDropPlacementCooldownHandler(
  request: CallableRequest<{ targetUid?: string; staffBlockedUntilMs?: number | null }>
): Promise<{ ok: true }> {
  await requireAdmin(request);
  const targetUid = request.data?.targetUid?.trim();
  if (!targetUid) {
    throw new HttpsError('invalid-argument', 'targetUid is required.');
  }
  const raw = request.data?.staffBlockedUntilMs;
  if (raw === undefined) {
    throw new HttpsError(
      'invalid-argument',
      'staffBlockedUntilMs is required: epoch ms (number) or null to clear.'
    );
  }
  if (raw !== null && (typeof raw !== 'number' || !Number.isFinite(raw))) {
    throw new HttpsError(
      'invalid-argument',
      'staffBlockedUntilMs must be a number (epoch ms) or null.'
    );
  }
  return adminSetStaffDropCooldown({ targetUid, staffBlockedUntilMs: raw });
}
