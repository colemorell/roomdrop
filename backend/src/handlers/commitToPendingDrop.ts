import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS, isTerminalStatus } from '@roomdrop/shared';
import type { OrderDoc, OrderStatus } from '@roomdrop/shared';
import { requireCourierRole, resolveCourierDocId } from '../auth/verifyCourier';
import { db } from '../config';
import { getUserOrderByOrderId } from '../firestore/userOrders';
import {
  courierCanAccessOrderBuilding,
  loadAccessEdgesForCampus,
  type CourierAccessFields,
} from '../services/campusAccess';
import { appendOrderEvent } from '../services/orderEvents';

const LOG = 'commitToPendingDrop';

async function courierHasActiveRun(courierDocId: string): Promise<boolean> {
  const snap = await db
    .collection(COLLECTIONS.assignments)
    .where('courierId', '==', courierDocId)
    .limit(50)
    .get();
  for (const doc of snap.docs) {
    const oid = doc.data().orderId as string | undefined;
    if (!oid) continue;
    try {
      const { ref } = await getUserOrderByOrderId(oid);
      const orderSnap = await ref.get();
      if (!orderSnap.exists) continue;
      const status = (orderSnap.data() as OrderDoc).status;
      if (!isTerminalStatus(status as OrderStatus)) return true;
    } catch {
      continue;
    }
  }
  return false;
}

export async function commitToPendingDropHandler(
  request: CallableRequest<{ orderId?: unknown }>
): Promise<{ committed: boolean }> {
  const uid = await requireCourierRole(request);

  const orderIdRaw = request.data?.orderId;
  const orderId = typeof orderIdRaw === 'string' ? orderIdRaw.trim() : '';
  if (!orderId || orderId.includes('/') || orderId.length > 128) {
    throw new HttpsError('invalid-argument', 'orderId is required and must be a valid document id');
  }

  const courierDocId = await resolveCourierDocId(uid);

  const courierSnap = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
  const courierData = courierSnap.data() as
    (CourierAccessFields & { lastCancelAt?: { toMillis(): number } }) | undefined;
  const lastCancelAt = courierData?.lastCancelAt;
  if (lastCancelAt) {
    const cooldownEndMs = lastCancelAt.toMillis() + 30 * 60 * 1000;
    if (Date.now() < cooldownEndMs) {
      const minutesLeft = Math.ceil((cooldownEndMs - Date.now()) / 60000);
      throw new HttpsError(
        'failed-precondition',
        `You cancelled a recent order. Wait ${minutesLeft} more minute${minutesLeft === 1 ? '' : 's'}.`
      );
    }
  }

  if (await courierHasActiveRun(courierDocId)) {
    throw new HttpsError(
      'failed-precondition',
      'Finish your current drop before committing to another.'
    );
  }

  const { ref: orderRef, data: orderPre } = await getUserOrderByOrderId(orderId);

  if (orderPre.userId === uid) {
    throw new HttpsError('failed-precondition', 'You cannot deliver your own drop.');
  }

  if (courierData && orderPre.campusId && orderPre.dropBuildingId) {
    const edges = await loadAccessEdgesForCampus(orderPre.campusId);
    if (!courierCanAccessOrderBuilding(courierData, orderPre, edges)) {
      throw new HttpsError(
        'failed-precondition',
        'You do not have key access for this building. Update your keys in the Runs tab.'
      );
    }
  }

  type TxOutcome = 'committed' | 'idempotent' | 'already_taken' | 'wrong_status';

  const outcome = await db.runTransaction(async (tx): Promise<TxOutcome> => {
    const snap = await tx.get(orderRef);
    if (!snap.exists) throw new HttpsError('not-found', 'Order not found');

    const order = snap.data() as OrderDoc;

    if (order.status !== 'awaiting_order_text') return 'wrong_status';

    const existingCommit =
      typeof order.committedCourierId === 'string' ? order.committedCourierId.trim() : '';

    if (existingCommit.length > 0) {
      if (existingCommit === uid || existingCommit === courierDocId) return 'idempotent';
      return 'already_taken';
    }

    tx.update(orderRef, {
      committedCourierId: uid,
      committedCourierDocId: courierDocId,
      committedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });

    return 'committed';
  });

  console.log(`${LOG}: outcome=${outcome}`, { orderId, uid, courierDocId });

  if (outcome === 'wrong_status') {
    throw new HttpsError('failed-precondition', 'This order is no longer pending confirmation.');
  }
  if (outcome === 'already_taken') {
    throw new HttpsError('failed-precondition', 'Another runner already committed to this order.');
  }

  if (outcome === 'committed') {
    const orderOwnerUid = orderPre.userId;
    if (orderOwnerUid) {
      await appendOrderEvent({
        orderId,
        userId: orderOwnerUid,
        type: 'status_changed',
        message: `Courier ${courierDocId} committed to pending drop`,
        actorUid: uid,
        metadata: { courierDocId, source: 'commitToPendingDrop' },
      });
    }
  }

  return { committed: true };
}
