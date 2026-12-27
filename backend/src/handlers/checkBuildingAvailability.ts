import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS, computeAccessibleBuildingIds } from '@roomdrop/shared';
import { requireUid } from '../auth/verifyAdmin';
import { db } from '../config';
import { loadAccessEdgesForCampus } from '../services/campusAccess';

export async function checkBuildingAvailabilityHandler(
  request: CallableRequest<{ campusId?: unknown; buildingId?: unknown }>
): Promise<{ available: boolean }> {
  await requireUid(request);

  const campusId = typeof request.data?.campusId === 'string' ? request.data.campusId.trim() : '';
  const buildingId =
    typeof request.data?.buildingId === 'string' ? request.data.buildingId.trim() : '';

  if (!campusId || !buildingId) {
    return { available: true };
  }

  try {
    const edges = await loadAccessEdgesForCampus(campusId);

    const couriersSnap = await db
      .collection(COLLECTIONS.couriers)
      .where('active', '==', true)
      .where('campusId', '==', campusId)
      .get();

    for (const doc of couriersSnap.docs) {
      const data = doc.data();
      const held: string[] = Array.isArray(data.heldKeyBuildingIds)
        ? (data.heldKeyBuildingIds as unknown[]).filter(
            (x): x is string => typeof x === 'string' && x.trim().length > 0
          )
        : [];

      if (held.length === 0) continue;

      const accessible = computeAccessibleBuildingIds(held, edges);
      if (accessible.has(buildingId)) {
        return { available: true };
      }
    }

    return { available: false };
  } catch (e: unknown) {
    const msg = e instanceof Error ? e.message : String(e);
    console.error('checkBuildingAvailability: error', { campusId, buildingId, msg });
    if (e instanceof HttpsError) throw e;
    return { available: true };
  }
}
