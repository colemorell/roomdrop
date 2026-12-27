import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS, computeAccessibleBuildingIds } from '@roomdrop/shared';
import { requireCourier, resolveCourierDocId } from '../auth/verifyCourier';
import { db } from '../config';
import { loadAccessEdgesForCampus } from '../services/campusAccess';

type AccessibleBuilding = {
  buildingId: string;
  title: string;
};

export type RunnerAccessibleBuildingsResult = {
  campusId: string | null;
  buildings: AccessibleBuilding[];
};

export async function getRunnerAccessibleBuildingsHandler(
  request: CallableRequest<Record<string, never>>
): Promise<RunnerAccessibleBuildingsResult> {
  const uid = await requireCourier(request);

  try {
    const courierDocId = await resolveCourierDocId(uid);
    const courierSnap = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
    const courier = courierSnap.data() as Record<string, unknown> | undefined;

    const campusRaw = typeof courier?.campusId === 'string' ? courier.campusId.trim() : '';
    const campusId = campusRaw.length > 0 ? campusRaw : null;
    if (!campusId) {
      return { campusId: null, buildings: [] };
    }

    const heldRaw = courier?.heldKeyBuildingIds;
    const held = Array.isArray(heldRaw)
      ? heldRaw
          .filter((x): x is string => typeof x === 'string')
          .map((s) => s.trim())
          .filter((s) => s.length > 0)
      : [];
    if (held.length === 0) {
      return { campusId, buildings: [] };
    }

    const edges = await loadAccessEdgesForCampus(campusId);
    const accessible = computeAccessibleBuildingIds(held, edges);
    if (accessible.size === 0) {
      return { campusId, buildings: [] };
    }

    const buildingsSnap = await db
      .collection(COLLECTIONS.campuses)
      .doc(campusId)
      .collection(COLLECTIONS.campusBuildings)
      .orderBy('sortIndex', 'asc')
      .get();

    const out: Array<AccessibleBuilding & { sortIndex: number }> = [];
    for (const doc of buildingsSnap.docs) {
      if (!accessible.has(doc.id)) continue;
      const data = doc.data() as Record<string, unknown>;
      const active = data.isActive as boolean | undefined;
      if (active === false) continue;
      const titleRaw = typeof data.title === 'string' ? data.title.trim() : '';
      const sortIndex =
        typeof data.sortIndex === 'number'
          ? data.sortIndex
          : typeof data.sortIndex === 'string'
            ? Number(data.sortIndex) || 0
            : 0;
      out.push({
        buildingId: doc.id,
        title: titleRaw.length > 0 ? titleRaw : doc.id,
        sortIndex,
      });
    }

    out.sort((a, b) => {
      if (a.sortIndex !== b.sortIndex) return a.sortIndex - b.sortIndex;
      return a.title.localeCompare(b.title, undefined, { sensitivity: 'base' });
    });

    return {
      campusId,
      buildings: out.map(({ buildingId, title }) => ({ buildingId, title })),
    };
  } catch (e: unknown) {
    if (e instanceof HttpsError) throw e;
    const msg = e instanceof Error ? e.message : String(e);
    throw new HttpsError('internal', `getRunnerAccessibleBuildings: ${msg}`);
  }
}
