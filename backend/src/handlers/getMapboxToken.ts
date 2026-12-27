import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { mapboxAccessToken } from '../params';
import { requireUid } from '../auth/verifyAdmin';

export async function getMapboxTokenHandler(
  request: CallableRequest<Record<string, never>>
): Promise<{ token: string }> {
  await requireUid(request);
  const token = mapboxAccessToken.value();
  if (!token || token.trim().length === 0) {
    throw new HttpsError('failed-precondition', 'Map token is not configured.');
  }
  return { token: token.trim() };
}
