import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS, isTerminalStatus } from '@roomdrop/shared';
import type { OrderDoc, OrderStatus } from '@roomdrop/shared';
import { requireCourierRole, resolveCourierDocId } from '../auth/verifyCourier';
import { db } from '../config';
import { userOrderRef } from '../firestore/userOrders';
import {
  courierCanAccessOrderBuilding,
  loadAccessEdgesForCampus,
  type CourierAccessFields,
} from '../services/campusAccess';
import { toCallablePlain } from '../utils/callableSerialization';
import { buildingOnlyLabel } from '../utils/dropLabel';

const OPEN_SET = new Set<OrderStatus>(['order_detected', 'eta_received', 'eta_updated', 'delayed']);

const LOG = 'listAvailableCourierOrders';

function isUnassignedForClaim(raw: OrderDoc): boolean {
  const id = raw.assignedCourierId;
  return id == null || (typeof id === 'string' && id.trim() === '');
}

function hasLinkedOrderText(raw: OrderDoc): boolean {
  if (raw.orderTextLinkedAt != null) return true;
  const st = raw.status;
  return st === 'order_detected' || st === 'eta_received' || st === 'eta_updated';
}

export async function listAvailableCourierOrdersHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{
  orders: Array<{ id: string; data: Record<string, unknown> }>;
}> {
  const uid = await requireCourierRole(request);

  let courierAccess: CourierAccessFields | null = null;
  const edgeCache = new Map<string, Awaited<ReturnType<typeof loadAccessEdgesForCampus>>>();
  try {
    const courierDocId = await resolveCourierDocId(uid);
    const cs = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
    courierAccess = (cs.data() ?? {}) as CourierAccessFields;
  } catch {
    courierAccess = null;
  }

  async function edgesFor(campusId: string) {
    if (!edgeCache.has(campusId)) {
      edgeCache.set(campusId, await loadAccessEdgesForCampus(campusId));
    }
    return edgeCache.get(campusId)!;
  }

  try {
    const sessSnap = await db
      .collection(COLLECTIONS.orderSessions)
      .where('status', '==', 'active')
      .limit(200)
      .get();

    console.log(`${LOG}: active sessions found`, { count: sessSnap.size });

    type Row = { id: string; data: Record<string, unknown>; updatedMs: number };
    const rows: Row[] = [];

    const chunkSize = 25;
    const sessions = sessSnap.docs;
    for (let i = 0; i < sessions.length; i += chunkSize) {
      const chunk = sessions.slice(i, i + chunkSize);
      const settled = await Promise.allSettled(
        chunk.map(async (sess) => {
          const sd = sess.data();
          const uid = sd.userId as string | undefined;
          const oid = sd.orderId as string | undefined;
          if (!uid || !oid) return null;
          const ref = userOrderRef(uid, oid);
          const snap = await ref.get();
          if (!snap.exists) return null;
          return { id: snap.id, data: snap.data() as OrderDoc };
        })
      );
      for (const r of settled) {
        if (r.status !== 'fulfilled' || !r.value) continue;
        const { id, data: raw } = r.value;
        const st = raw.status as OrderStatus;
        if (!OPEN_SET.has(st) || isTerminalStatus(st)) continue;
        if (!isUnassignedForClaim(raw)) continue;
        if (!hasLinkedOrderText(raw)) continue;
        if (courierAccess && raw.dropBuildingId && raw.campusId) {
          const eds = await edgesFor(raw.campusId as string);
          if (!courierCanAccessOrderBuilding(courierAccess, raw, eds)) {
            continue;
          }
        }
        const u = raw.updatedAt as { toMillis?: () => number } | undefined;
        const updatedMs = typeof u?.toMillis === 'function' ? u.toMillis() : 0;
        rows.push({
          id,
          data: toCallablePlain({
            status: raw.status,
            campusId: raw.campusId ?? null,
            dropBuildingId: raw.dropBuildingId ?? null,
            dropBuildingLabel: buildingOnlyLabel(raw.dropBuildingLabel),
            merchantName: raw.merchantName ?? null,
            etaText: raw.etaText ?? null,
            rushBonusCents: raw.rushBonusCents ?? null,
            customerIsVip: raw.customerIsVip === true,
            updatedAt: raw.updatedAt ?? null,
          }) as Record<string, unknown>,
          updatedMs,
        });
      }
    }

    rows.sort((a, b) => {
      const aVip = (a.data as Record<string, unknown>).customerIsVip === true ? 1 : 0;
      const bVip = (b.data as Record<string, unknown>).customerIsVip === true ? 1 : 0;
      if (bVip !== aVip) return bVip - aVip;
      return b.updatedMs - a.updatedMs;
    });
    const orders = rows.slice(0, 40).map(({ id, data }) => ({ id, data }));

    console.log(`${LOG}: ok`, {
      sessions: sessSnap.size,
      matched: rows.length,
      returned: orders.length,
    });
    return { orders };
  } catch (e: unknown) {
    const err = e as { message?: string; stack?: string };
    console.error(`${LOG}: failed`, {
      message: err.message ?? String(e),
      stack: err.stack,
    });
    if (e instanceof HttpsError) throw e;
    throw new HttpsError('internal', 'Could not load available drops.');
  }
}
