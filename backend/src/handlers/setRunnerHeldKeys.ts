import { type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireCourierRole, resolveCourierDocId } from '../auth/verifyCourier';
import { db } from '../config';

export async function setRunnerHeldKeysHandler(
  request: CallableRequest<{ campusId?: string; heldKeyBuildingIds?: unknown }>
): Promise<{ ok: boolean }> {
  const uid = await requireCourierRole(request);
  const courierDocId = await resolveCourierDocId(uid);

  const campusId =
    typeof request.data?.campusId === 'string' ? request.data.campusId.trim().slice(0, 64) : '';
  const raw = request.data?.heldKeyBuildingIds;
  const heldKeyBuildingIds = Array.isArray(raw)
    ? raw
        .filter((x): x is string => typeof x === 'string')
        .map((s) => s.trim())
        .filter((s) => s.length > 0)
        .slice(0, 80)
    : [];

  const patch: Record<string, unknown> = {
    heldKeyBuildingIds,
    updatedAt: FieldValue.serverTimestamp(),
  };
  if (campusId) {
    patch.campusId = campusId;
  } else {
    patch.campusId = FieldValue.delete();
  }

  await db.collection(COLLECTIONS.couriers).doc(courierDocId).update(patch);

  return { ok: true };
}
