import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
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

const LOG = 'listPendingDropsForRunner';

export async function listPendingDropsForRunnerHandler(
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

    type Row = { id: string; data: Record<string, unknown>; createdMs: number };
    const rows: Row[] = [];

    const chunkSize = 25;
    const sessions = sessSnap.docs;
    for (let i = 0; i < sessions.length; i += chunkSize) {
      const chunk = sessions.slice(i, i + chunkSize);
      const settled = await Promise.allSettled(
        chunk.map(async (sess) => {
          const sd = sess.data();
          const sessionUserId = sd.userId as string | undefined;
          const oid = sd.orderId as string | undefined;
          if (!sessionUserId || !oid) return null;
          const ref = userOrderRef(sessionUserId, oid);
          const snap = await ref.get();
          if (!snap.exists) return null;
          return { id: snap.id, data: snap.data() as OrderDoc };
        })
      );
      for (const r of settled) {
        if (r.status !== 'fulfilled' || !r.value) continue;
        const { id, data: raw } = r.value;

        if (raw.status !== 'awaiting_order_text') continue;

        const committed = raw.committedCourierId;
        if (typeof committed === 'string' && committed.trim().length > 0) continue;

        if (courierAccess && raw.dropBuildingId && raw.campusId) {
          const eds = await edgesFor(raw.campusId as string);
          if (!courierCanAccessOrderBuilding(courierAccess, raw, eds)) continue;
        }

        const c = raw.createdAt as { toMillis?: () => number } | undefined;
        const createdMs = typeof c?.toMillis === 'function' ? c.toMillis() : 0;

        const safeData: Record<string, unknown> = {};
        if (raw.campusId) safeData.campusId = raw.campusId;
        if (raw.dropBuildingId) safeData.dropBuildingId = raw.dropBuildingId;
        if (raw.dropBuildingLabel)
          safeData.dropBuildingLabel = buildingOnlyLabel(raw.dropBuildingLabel);
        safeData.status = raw.status;
        safeData.customerIsVip = raw.customerIsVip ?? false;
        safeData.createdAt = toCallablePlain(raw.createdAt);

        rows.push({ id, data: safeData, createdMs });
      }
    }

    rows.sort((a, b) => b.createdMs - a.createdMs);
    const orders = rows.slice(0, 10).map(({ id, data }) => ({ id, data }));

    console.log(`${LOG}: ok`, {
      sessions: sessSnap.size,
      matched: rows.length,
      returned: orders.length,
    });
    return { orders };
  } catch (e: unknown) {
    const err = e as { message?: string; stack?: string };
    console.error(`${LOG}: failed`, { message: err.message ?? String(e), stack: err.stack });
    if (e instanceof HttpsError) throw e;
    throw new HttpsError('internal', 'Could not load pending drops.');
  }
}
