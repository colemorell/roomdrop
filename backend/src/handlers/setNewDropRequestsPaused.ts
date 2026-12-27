import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import { ADMIN_SETTINGS_DOC_ID, COLLECTIONS } from '@roomdrop/shared';
import { requireStaffOrAdmin } from '../auth/verifyAdmin';
import { db } from '../config';
import { getAdminSettings } from '../services/adminSettings';

export async function setNewDropRequestsPausedHandler(
  request: CallableRequest<{ paused?: boolean }>
): Promise<{ newDropRequestsPaused: boolean }> {
  await requireStaffOrAdmin(request);
  if (typeof request.data?.paused !== 'boolean') {
    throw new HttpsError('invalid-argument', 'Expected { paused: boolean }');
  }
  const paused = request.data.paused;
  await getAdminSettings();
  const ref = db.collection(COLLECTIONS.adminSettings).doc(ADMIN_SETTINGS_DOC_ID);
  try {
    await ref.update({
      'features.newDropRequestsPaused': paused,
      updatedAt: FieldValue.serverTimestamp(),
    });
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    console.error('setNewDropRequestsPaused: update failed', msg);
    throw new HttpsError('internal', 'Could not update settings');
  }
  return { newDropRequestsPaused: paused };
}
