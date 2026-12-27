import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue, type QueryDocumentSnapshot, type Timestamp } from 'firebase-admin/firestore';
import { COLLECTIONS, applyOrderTransition, isTerminalStatus } from '@roomdrop/shared';
import type { OrderDoc, OrderStatus } from '@roomdrop/shared';
import { requireCourierRole, resolveCourierDocId } from '../auth/verifyCourier';
import { db } from '../config';
import { getUserOrderByOrderId } from '../firestore/userOrders';
import { appendOrderEvent } from '../services/orderEvents';
import { sendPushToUserTokens } from '../services/push';
import { courierRequiresPayoutSetupToRun } from '../services/stripeConnect';
import {
  courierCanAccessOrderBuilding,
  loadAccessEdgesForCampus,
  type CourierAccessFields,
} from '../services/campusAccess';
import { openTipWindow } from '../services/tipWindow';

const CLAIMABLE_STATUSES = new Set<OrderStatus>([
  'order_detected',
  'eta_received',
  'eta_updated',
  'delayed',
]);

const ORDER_APNS_CATEGORY = 'ROOMDROP_ORDER';

async function runnerFirstNameForNotification(courierAuthUid: string): Promise<string> {
  const snap = await db.collection(COLLECTIONS.users).doc(courierAuthUid).get();
  const d = snap.data() as Record<string, unknown> | undefined;
  if (!d) return 'A runner';
  const first = d.firstName;
  if (typeof first === 'string' && first.trim().length > 0) {
    return first.trim();
  }
  const displayName = d.displayName;
  if (typeof displayName === 'string' && displayName.trim().length > 0) {
    const token = displayName.trim().split(/\s+/)[0];
    if (token.length > 0) return token;
  }
  return 'A runner';
}

async function courierHasNonTerminalAssignedOrder(courierDocId: string): Promise<boolean> {
  const snap = await db
    .collection(COLLECTIONS.assignments)
    .where('courierId', '==', courierDocId)
    .limit(50)
    .get();
  for (const doc of snap.docs) {
    const oid = doc.data().orderId as string | undefined;
    if (!oid) continue;
    try {
      const { data } = await getUserOrderByOrderId(oid);
      if (!isTerminalStatus(data.status as OrderStatus)) {
        return true;
      }
    } catch {
      continue;
    }
  }
  return false;
}

export async function acceptOrderForCourierHandler(
  request: CallableRequest<{ orderId?: string }>
): Promise<{ assignmentId: string }> {
  const uid = await requireCourierRole(request);
  const orderId = request.data?.orderId;
  if (!orderId) {
    throw new HttpsError('invalid-argument', 'orderId required');
  }
  const courierDocId = await resolveCourierDocId(uid);

  const courierSnap = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
  const lastCancelAt = courierSnap.data()?.lastCancelAt as Timestamp | undefined;
  if (lastCancelAt) {
    const cooldownEndMs = lastCancelAt.toMillis() + 30 * 60 * 1000;
    if (Date.now() < cooldownEndMs) {
      const minutesLeft = Math.ceil((cooldownEndMs - Date.now()) / 60000);
      throw new HttpsError(
        'failed-precondition',
        `You cancelled a recent order. Wait ${minutesLeft} more minute${minutesLeft === 1 ? '' : 's'} before accepting new drops.`
      );
    }
  }

  const payoutGate = await courierRequiresPayoutSetupToRun(courierDocId);
  if (payoutGate.blocked) {
    throw new HttpsError(
      'failed-precondition',
      'Complete payout setup in the Runs tab before accepting orders.'
    );
  }

  if (await courierHasNonTerminalAssignedOrder(courierDocId)) {
    throw new HttpsError(
      'failed-precondition',
      'Finish your current drop before accepting another.'
    );
  }

  const { ref: orderRef, data: orderPre } = await getUserOrderByOrderId(orderId);
  const orderOwnerUid = orderPre.userId;
  if (!orderOwnerUid) {
    throw new HttpsError('failed-precondition', 'Order missing userId');
  }
  if (orderOwnerUid === uid) {
    throw new HttpsError('failed-precondition', 'You cannot deliver your own drop.');
  }

  const courierData = courierSnap.data() as
    ({ displayName?: string } & CourierAccessFields) | undefined;
  const assignedCourierDisplayName =
    typeof courierData?.displayName === 'string' && courierData.displayName.trim().length > 0
      ? courierData.displayName.trim()
      : undefined;

  const oc = orderPre.campusId?.trim();
  const ob = orderPre.dropBuildingId?.trim();
  if (oc && ob && courierData) {
    const edges = await loadAccessEdgesForCampus(oc);
    if (!courierCanAccessOrderBuilding(courierData, orderPre, edges)) {
      throw new HttpsError(
        'failed-precondition',
        'You do not have key access for this building. Update your keys in the Runs tab.'
      );
    }
  }

  type TxOutcome =
    { kind: 'claimed'; assignmentId: string } | { kind: 'idempotent'; assignmentId: string };

  const txOutcome = await db.runTransaction(async (tx): Promise<TxOutcome> => {
    const orderSnap = await tx.get(orderRef);
    if (!orderSnap.exists) {
      throw new HttpsError('not-found', 'Order not found');
    }
    let order = orderSnap.data() as OrderDoc;
    if (isTerminalStatus(order.status)) {
      throw new HttpsError('failed-precondition', 'Order is no longer available');
    }

    const assignmentsQuery = db
      .collection(COLLECTIONS.assignments)
      .where('orderId', '==', orderId)
      .limit(20);
    const assignmentsSnap = await tx.get(assignmentsQuery);

    const isAssignmentActive = (d: QueryDocumentSnapshot): boolean => {
      const st = d.data()?.state as string | undefined;
      return st === 'active' || st === undefined || st === null;
    };

    const activeRows = assignmentsSnap.docs.filter(isAssignmentActive);
    const activeForSomeoneElse = activeRows.find(
      (d) => (d.data()?.courierId as string) !== courierDocId
    );
    if (activeForSomeoneElse) {
      throw new HttpsError('failed-precondition', 'Order already assigned');
    }

    const activeForMe = activeRows.find((d) => (d.data()?.courierId as string) === courierDocId);
    if (activeForMe) {
      return { kind: 'idempotent', assignmentId: activeForMe.id };
    }

    const assignedId = order.assignedCourierId as string | undefined;
    if (assignedId && assignedId.trim().length > 0) {
      const stillLinked = activeRows.some((d) => (d.data()?.courierId as string) === assignedId);
      if (!stillLinked) {
        tx.update(orderRef, {
          assignedCourierId: null,
          assignmentId: FieldValue.delete(),
          status: 'order_detected',
          updatedAt: FieldValue.serverTimestamp(),
        });
        order = {
          ...order,
          assignedCourierId: undefined,
          assignmentId: undefined,
          status: 'order_detected',
        } as OrderDoc;
      } else {
        throw new HttpsError('failed-precondition', 'Order already assigned');
      }
    }

    if (!CLAIMABLE_STATUSES.has(order.status) || !order.orderTextLinkedAt) {
      throw new HttpsError('failed-precondition', 'Order is not ready for a runner yet');
    }

    const nextStatus = applyOrderTransition(order.status, 'courier_assigned', {
      forceManual: true,
    });
    const assignmentRef = db.collection(COLLECTIONS.assignments).doc();

    tx.set(assignmentRef, {
      orderId,
      courierId: courierDocId,
      state: 'active',
      createdByUid: uid,
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.update(orderRef, {
      assignedCourierId: courierDocId,
      assignmentId: assignmentRef.id,
      status: nextStatus,
      updatedAt: FieldValue.serverTimestamp(),
      ...(assignedCourierDisplayName ? { assignedCourierDisplayName } : {}),
    });

    return { kind: 'claimed', assignmentId: assignmentRef.id };
  });

  if (txOutcome.kind === 'claimed') {
    await appendOrderEvent({
      orderId,
      userId: orderOwnerUid,
      type: 'courier_assigned',
      message: `Courier ${courierDocId} accepted`,
      actorUid: uid,
      metadata: {
        assignmentId: txOutcome.assignmentId,
        courierId: courierDocId,
        source: 'courier_accept',
      },
    });

    await openTipWindow(orderOwnerUid, orderId).catch((e) => {
      console.error('acceptOrderForCourier: openTipWindow failed', orderId, e);
    });

    const runnerFirst = await runnerFirstNameForNotification(uid);
    try {
      const push = await sendPushToUserTokens(orderOwnerUid, {
        title: 'RoomDrop',
        body: `${runnerFirst} accepted your drop request.`,
        data: {
          type: 'courier_accepted_drop',
          orderId,
        },
        apnsCategory: ORDER_APNS_CATEGORY,
      });
      if (push.attempted > 0 && push.failures > 0) {
        console.warn('acceptOrderForCourier: order-owner push partial failure', {
          orderId,
          attempted: push.attempted,
          failures: push.failures,
        });
      }
    } catch (e) {
      console.error('acceptOrderForCourier: order-owner push failed', e);
    }
  }

  return { assignmentId: txOutcome.assignmentId };
}
