import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { requireCourierRole } from '../auth/verifyCourier';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { db } from '../config';
import { getUserOrderByOrderId } from '../firestore/userOrders';
import { toCallablePlain } from '../utils/callableSerialization';

const LOG = 'listCourierOrders';

async function resolveCourierDocIdForUid(uid: string): Promise<string> {
  const q = await db.collection(COLLECTIONS.couriers).where('userId', '==', uid).limit(1).get();
  if (!q.empty) {
    return q.docs[0].id;
  }
  const direct = await db.collection(COLLECTIONS.couriers).doc(uid).get();
  if (direct.exists) {
    return uid;
  }
  throw new HttpsError('failed-precondition', 'No courier profile');
}

export async function listCourierOrdersHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{
  orders: Array<{ id: string; data: Record<string, unknown> }>;
}> {
  const uid = await requireCourierRole(request);
  console.log(`${LOG}: start`, { uidPrefix: uid.slice(0, 8) });

  let courierDocId: string;
  try {
    courierDocId = await resolveCourierDocIdForUid(uid);
  } catch (e) {
    console.error(`${LOG}: resolveCourierDocId failed`, {
      uidPrefix: uid.slice(0, 8),
      isHttpsError: e instanceof HttpsError,
      message: e instanceof Error ? e.message : String(e),
    });
    if (e instanceof HttpsError) throw e;
    throw new HttpsError('failed-precondition', 'No courier profile');
  }
  console.log(`${LOG}: courier resolved`, { courierDocIdPrefix: courierDocId.slice(0, 8) });

  try {
    const assignSnap = await db
      .collection(COLLECTIONS.assignments)
      .where('courierId', '==', courierDocId)
      .limit(200)
      .get();

    const orderIds = [
      ...new Set(
        assignSnap.docs
          .map((d) => d.data().orderId)
          .filter((id): id is string => typeof id === 'string' && id.length > 0)
      ),
    ];

    console.log(`${LOG}: assignments ok`, {
      assignmentCount: assignSnap.size,
      uniqueOrderIds: orderIds.length,
      courierDocIdPrefix: courierDocId.slice(0, 8),
    });

    type Row = { id: string; data: Record<string, unknown>; updatedMs: number };
    const rows: Row[] = [];

    const chunkSize = 25;
    for (let i = 0; i < orderIds.length; i += chunkSize) {
      const chunk = orderIds.slice(i, i + chunkSize);
      const settled = await Promise.allSettled(
        chunk.map((orderId) => getUserOrderByOrderId(orderId))
      );
      for (let j = 0; j < settled.length; j += 1) {
        const r = settled[j];
        if (r.status !== 'fulfilled') continue;
        const { ref, data: raw } = r.value;
        const order = raw as OrderDoc;
        if (order.assignedCourierId !== courierDocId) continue;
        const u = order.updatedAt as { toMillis?: () => number } | undefined;
        const updatedMs = typeof u?.toMillis === 'function' ? u.toMillis() : 0;
        rows.push({
          id: ref.id,
          data: toCallablePlain(order) as Record<string, unknown>,
          updatedMs,
        });
      }
    }

    rows.sort((a, b) => b.updatedMs - a.updatedMs);
    const orders = rows.slice(0, 80).map(({ id, data }) => ({ id, data }));
    console.log(`${LOG}: returning`, { orderCount: orders.length });
    return { orders };
  } catch (e: unknown) {
    const err = e as { message?: string; code?: number; stack?: string };
    console.error(`${LOG}: query or serialize failed`, {
      uidPrefix: uid.slice(0, 8),
      courierDocIdPrefix: courierDocId.slice(0, 8),
      message: err.message ?? String(e),
      code: err.code,
      stack: err.stack,
    });
    if (e instanceof HttpsError) throw e;
    throw new HttpsError('internal', 'Could not load orders.');
  }
}
