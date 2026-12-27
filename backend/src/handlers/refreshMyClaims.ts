import { COLLECTIONS } from '@roomdrop/shared';
import type { CallableRequest } from 'firebase-functions/v2/https';
import { requireUid } from '../auth/verifyAdmin';
import { auth, db } from '../config';

export async function refreshMyClaimsHandler(request: CallableRequest): Promise<{ ok: boolean }> {
  const uid = await requireUid(request);
  const data = (await db.collection(COLLECTIONS.users).doc(uid).get()).data() ?? {};

  const claims: Record<string, unknown> = {};
  if (data.role === 'admin') claims.role = 'admin';
  if (data.staff === true) claims.staff = true;

  await auth.setCustomUserClaims(uid, claims);
  return { ok: true };
}
