import { COLLECTIONS, computeAccessibleBuildingIds } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { db } from '../config';

export type AccessEdge = { fromBuildingId: string; toBuildingId: string };

export async function loadAccessEdgesForCampus(campusId: string): Promise<AccessEdge[]> {
  if (!campusId.trim()) return [];
  const snap = await db
    .collection(COLLECTIONS.campuses)
    .doc(campusId)
    .collection(COLLECTIONS.campusAccessEdges)
    .get();
  const out: AccessEdge[] = [];
  for (const d of snap.docs) {
    const x = d.data();
    const from = typeof x.fromBuildingId === 'string' ? x.fromBuildingId.trim() : '';
    const to = typeof x.toBuildingId === 'string' ? x.toBuildingId.trim() : '';
    if (from && to) out.push({ fromBuildingId: from, toBuildingId: to });
  }
  return out;
}

export type CourierAccessFields = {
  campusId?: string;
  heldKeyBuildingIds?: string[];
};

export function courierCanAccessOrderBuilding(
  courier: CourierAccessFields,
  order: Pick<OrderDoc, 'campusId' | 'dropBuildingId'>,
  edges: AccessEdge[]
): boolean {
  const bid = order.dropBuildingId?.trim();
  if (!bid) {
    return true;
  }
  const oc = order.campusId?.trim();
  if (!oc) {
    return true;
  }
  const cc = courier.campusId?.trim();
  if (cc && cc !== oc) {
    return false;
  }
  const held = courier.heldKeyBuildingIds?.filter(Boolean) ?? [];
  if (held.length === 0) {
    return false;
  }
  const accessible = computeAccessibleBuildingIds(held, edges);
  return accessible.has(bid);
}
