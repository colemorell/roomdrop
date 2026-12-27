import type { Request, Response } from 'express';
import type { DocumentReference } from 'firebase-admin/firestore';
import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS, normalizeE164ToCanonical, applyOrderTransition } from '@roomdrop/shared';
import type { OrderDoc, OrderSessionDoc } from '@roomdrop/shared';
import { db } from '../config';
import { appendOrderEvent } from '../services/orderEvents';
import { saveRawMessage } from '../services/rawMessages';
import { updateOrderFromParse } from '../services/order';
import {
  notifyCouriersOrderTextLinked,
  notifyCustomerOrderTextLinked,
  sendPushToUserTokens,
} from '../services/push';
import { openTipWindow } from '../services/tipWindow';
import { findActiveSessionByTwilioNumber, validateSessionNotExpired } from '../twilio/pool';
import { buildingOnlyLabel } from '../utils/dropLabel';
import { validateTwilioSignature } from '../twilio/webhook';
import {
  findOrderBySessionId,
  uidFromUsersOrdersDocumentRef,
  userOrderRef,
} from '../firestore/userOrders';

const COMMIT_STALE_MS = 30 * 60 * 1000;

async function tryAutoAssignCommittedCourier(
  orderId: string,
  orderRef: DocumentReference,
  orderOwnerUid: string,
  committedCourierUid: string,
  committedCourierDocId: string,
  buildingLabel: string
): Promise<boolean> {
  try {
    const assignmentsSnap = await db
      .collection(COLLECTIONS.assignments)
      .where('courierId', '==', committedCourierDocId)
      .limit(50)
      .get();
    for (const doc of assignmentsSnap.docs) {
      const state = doc.data()?.state as string | undefined;
      if (state === 'active' || state == null) {
        console.log('tryAutoAssignCommittedCourier: committed runner has active run', {
          orderId,
          committedCourierDocId,
        });
        return false;
      }
    }

    const courierUserSnap = await db.collection(COLLECTIONS.users).doc(committedCourierUid).get();
    const courierUserData = courierUserSnap.data() as
      { firstName?: string; displayName?: string } | undefined;
    const displayNameRaw =
      courierUserData?.firstName?.trim() || courierUserData?.displayName?.trim() || '';
    const runnerFirst = displayNameRaw.split(/\s+/)[0] || 'Your runner';

    const courierDocSnap = await db
      .collection(COLLECTIONS.couriers)
      .doc(committedCourierDocId)
      .get();
    const courierDisplayName = (courierDocSnap.data()?.displayName as string | undefined)?.trim();

    type TxOutcome = 'claimed' | 'conflict';
    const assignmentRef = db.collection(COLLECTIONS.assignments).doc();

    const outcome = await db.runTransaction(async (tx): Promise<TxOutcome> => {
      const snap = await tx.get(orderRef);
      if (!snap.exists) return 'conflict';
      const order = snap.data() as OrderDoc;

      if (order.status !== 'order_detected') return 'conflict';

      const existingId =
        typeof order.assignedCourierId === 'string' ? order.assignedCourierId.trim() : '';
      if (existingId.length > 0) return 'conflict';

      const existingAssignmentsQuery = db
        .collection(COLLECTIONS.assignments)
        .where('orderId', '==', orderId)
        .limit(5);
      const existingAssignments = await tx.get(existingAssignmentsQuery);
      const hasActive = existingAssignments.docs.some((d) => {
        const st = d.data()?.state as string | undefined;
        return st === 'active' || st == null;
      });
      if (hasActive) return 'conflict';

      const nextStatus = applyOrderTransition(order.status, 'courier_assigned', {
        forceManual: true,
      });

      tx.set(assignmentRef, {
        orderId,
        courierId: committedCourierDocId,
        state: 'active',
        createdByUid: committedCourierUid,
        createdAt: FieldValue.serverTimestamp(),
      });
      tx.update(orderRef, {
        assignedCourierId: committedCourierDocId,
        assignmentId: assignmentRef.id,
        status: nextStatus,
        updatedAt: FieldValue.serverTimestamp(),
        committedCourierId: FieldValue.delete(),
        committedCourierDocId: FieldValue.delete(),
        committedAt: FieldValue.delete(),
        ...(courierDisplayName ? { assignedCourierDisplayName: courierDisplayName } : {}),
      });

      return 'claimed';
    });

    if (outcome !== 'claimed') {
      console.log('tryAutoAssignCommittedCourier: transaction conflict', { orderId });
      return false;
    }

    console.log('tryAutoAssignCommittedCourier: assigned', { orderId, committedCourierDocId });

    await appendOrderEvent({
      orderId,
      userId: orderOwnerUid,
      type: 'courier_assigned',
      message: `Courier ${committedCourierDocId} auto-assigned from pre-commit`,
      actorUid: committedCourierUid,
      metadata: {
        assignmentId: assignmentRef.id,
        courierId: committedCourierDocId,
        source: 'pre_commit_auto_assign',
      },
    });

    await openTipWindow(orderOwnerUid, orderId).catch((e) =>
      console.error('tryAutoAssignCommittedCourier: openTipWindow failed', orderId, e)
    );

    await sendPushToUserTokens(orderOwnerUid, {
      title: 'RoomDrop',
      body: `${runnerFirst} is ready to pick up your order at ${buildingLabel || 'campus'}.`,
      data: { type: 'courier_accepted_drop', orderId },
      apnsCategory: 'ROOMDROP_ORDER',
    }).catch((e) =>
      console.error('tryAutoAssignCommittedCourier: customer push failed', orderId, e)
    );

    await sendPushToUserTokens(committedCourierUid, {
      title: 'Your committed order is confirmed',
      body: `Head to ${buildingLabel || 'campus'} — the order is on its way.`,
      data: { type: 'order_text_linked', orderId },
      apnsCategory: 'ROOMDROP_ORDER',
    }).catch((e) => console.error('tryAutoAssignCommittedCourier: runner push failed', orderId, e));

    return true;
  } catch (e) {
    console.error('tryAutoAssignCommittedCourier: unexpected error', orderId, e);
    return false;
  }
}

async function resolveOrderForActiveSession(session: {
  id: string;
  data: OrderSessionDoc;
}): Promise<{ ref: DocumentReference; data: OrderDoc; id: string } | null> {
  const orderId = session.data.orderId;
  const userId = session.data.userId;
  if (orderId && userId) {
    const ref = userOrderRef(userId, orderId);
    const snap = await ref.get();
    if (snap.exists) {
      return { ref, data: snap.data() as OrderDoc, id: snap.id };
    }
  }
  return findOrderBySessionId(session.id);
}

function parseFormBody(body: string): Record<string, string> {
  const params = new URLSearchParams(body);
  const out: Record<string, string> = {};
  params.forEach((value, key) => {
    out[key] = value;
  });
  return out;
}

function publicWebhookUrl(req: Request): string {
  const fromEnv = process.env.TWILIO_WEBHOOK_PUBLIC_URL?.trim();
  if (fromEnv) return fromEnv;
  const proto = (req.get('x-forwarded-proto') || req.protocol || 'https').split(',')[0].trim();
  const host = req.get('x-forwarded-host') || req.get('host') || '';
  return `${proto}://${host}${req.originalUrl}`;
}

function encodedBodyForSignature(req: Request): string {
  const raw = (req as Request & { rawBody?: Buffer }).rawBody?.toString?.();
  if (raw != null) return raw;
  const b = req.body as string | Record<string, string> | Buffer | null | undefined;
  if (typeof b === 'string') return b;
  if (b != null && typeof b === 'object' && !Buffer.isBuffer(b)) {
    return new URLSearchParams(b as Record<string, string>).toString();
  }
  if (Buffer.isBuffer(b)) return b.toString('utf8');
  return '';
}

export async function twilioInboundSmsWebhookHandler(req: Request, res: Response): Promise<void> {
  if (req.method !== 'POST') {
    res.status(405).send('Method Not Allowed');
    return;
  }

  const authToken = process.env.TWILIO_AUTH_TOKEN?.trim();
  if (!authToken) {
    res.status(500).send('Server configuration error');
    return;
  }

  const signature = req.get('X-Twilio-Signature');
  const rawBody = encodedBodyForSignature(req);

  let params: Record<string, string>;
  if (
    typeof req.body === 'object' &&
    req.body !== null &&
    !Buffer.isBuffer(req.body) &&
    typeof req.body !== 'string'
  ) {
    params = Object.fromEntries(
      Object.entries(req.body as Record<string, string>).map(([k, v]) => [k, String(v)])
    );
  } else {
    params = parseFormBody(rawBody);
  }

  const publicUrl = publicWebhookUrl(req);

  if (!validateTwilioSignature(authToken, signature, publicUrl, params)) {
    res.status(403).send('Invalid signature');
    return;
  }

  const fromRaw = params.From || '';
  const toRaw = params.To || '';
  const from = normalizeE164ToCanonical(fromRaw);
  const to = normalizeE164ToCanonical(toRaw);
  const bodyText = params.Body || '';
  const messageSid = params.MessageSid;

  const session = await findActiveSessionByTwilioNumber(to);
  const parseSnapshot: Record<string, unknown> = {
    matchedSession: !!session,
    toRaw,
    toNormalized: to,
  };

  const rawId = await saveRawMessage({
    twilioSid: messageSid,
    from,
    to,
    body: bodyText,
    orderSessionId: session?.id,
    parseResultSnapshot: parseSnapshot,
  });

  if (!session) {
    await db
      .collection(COLLECTIONS.rawMessages)
      .doc(rawId)
      .update({
        parseResultSnapshot: { ...parseSnapshot, note: 'no_active_session' },
      });
    res.status(200).type('text/xml').send('<Response></Response>');
    return;
  }

  if (!validateSessionNotExpired(session.data)) {
    console.warn(
      'twilioInboundSms: session expired sessionId=%s reservedUntil=%o',
      session.id,
      session.data.reservedUntil
    );
    await db
      .collection(COLLECTIONS.rawMessages)
      .doc(rawId)
      .update({
        parseResultSnapshot: {
          ...parseSnapshot,
          note: 'session_expired',
          sessionId: session.id,
        },
      });
    res.status(200).type('text/xml').send('<Response></Response>');
    return;
  }

  const found = await resolveOrderForActiveSession(session);
  if (!found) {
    console.warn(
      'twilioInboundSms: no order doc for session=%s session.orderId=%s (check sessionId index or backfill orderId on session)',
      session.id,
      session.data.orderId ?? ''
    );
    res.status(200).type('text/xml').send('<Response></Response>');
    return;
  }

  const orderRef = found.ref;
  const orderId = found.id;
  const orderData = found.data;
  const pathUid = uidFromUsersOrdersDocumentRef(orderRef);
  const fieldUid = typeof orderData.userId === 'string' ? orderData.userId.trim() : '';
  const sessionUid = typeof session.data.userId === 'string' ? session.data.userId.trim() : '';
  const ownerUid = sessionUid || pathUid || fieldUid;
  if (!ownerUid) {
    console.error(
      'twilioInboundSms: order %s — could not resolve customer uid (session/path/field)',
      orderId
    );
    res.status(200).type('text/xml').send('<Response></Response>');
    return;
  }
  if (sessionUid && pathUid && sessionUid !== pathUid) {
    console.error('twilioInboundSms: session userId != order path uid', {
      orderId,
      sessionUid,
      pathUid,
    });
  }
  if (fieldUid && pathUid && fieldUid !== pathUid) {
    console.error('twilioInboundSms: order userId field != path uid', {
      orderId,
      fieldUid,
      pathUid,
    });
  }

  await db.collection(COLLECTIONS.rawMessages).doc(rawId).update({
    orderId,
    orderSessionId: session.id,
    userId: ownerUid,
    parseResultSnapshot: parseSnapshot,
  });

  await appendOrderEvent({
    orderId,
    userId: ownerUid,
    type: 'sms_received',
    message: bodyText.slice(0, 200),
    metadata: { rawMessageId: rawId, from, to },
  });

  try {
    const orderDataForParse = { ...orderData, userId: ownerUid } as OrderDoc;
    const { previousStatus, nextStatus } = await updateOrderFromParse(
      orderId,
      rawId,
      orderDataForParse,
      bodyText
    );
    if (previousStatus === 'awaiting_order_text' && nextStatus === 'order_detected') {
      const refreshed = await orderRef.get();
      const after = refreshed.data() as OrderDoc;
      const building = buildingOnlyLabel(after.dropBuildingLabel) || 'Campus';
      const hint = typeof after.customerNameHint === 'string' ? after.customerNameHint.trim() : '';

      const committedCourierId =
        typeof after.committedCourierId === 'string' ? after.committedCourierId.trim() : '';
      const committedCourierDocId =
        typeof after.committedCourierDocId === 'string' ? after.committedCourierDocId.trim() : '';
      const committedAtMs = (() => {
        const v = after.committedAt as { toMillis?: () => number } | undefined;
        return typeof v?.toMillis === 'function' ? v.toMillis() : 0;
      })();
      const commitIsRecent = committedAtMs > 0 && Date.now() - committedAtMs < COMMIT_STALE_MS;

      let autoAssigned = false;
      if (committedCourierId && committedCourierDocId && commitIsRecent) {
        autoAssigned = await tryAutoAssignCommittedCourier(
          orderId,
          orderRef,
          ownerUid,
          committedCourierId,
          committedCourierDocId,
          building
        );
      }

      if (!autoAssigned) {
        await notifyCouriersOrderTextLinked({
          orderId,
          buildingLabel: building,
          excludeOrderOwnerUid: ownerUid,
          ...(hint.length > 0 ? { deliveryRecipientFirstName: hint } : {}),
          ...(typeof after.campusId === 'string' && after.campusId.trim()
            ? { campusId: after.campusId.trim() }
            : {}),
          ...(typeof after.dropBuildingId === 'string' && after.dropBuildingId.trim()
            ? { dropBuildingId: after.dropBuildingId.trim() }
            : {}),
        }).catch((e) => console.error('notifyCouriersOrderTextLinked', e));
        await notifyCustomerOrderTextLinked({
          orderOwnerUid: ownerUid,
          orderId,
        }).catch((e) => console.error('notifyCustomerOrderTextLinked', e));
      }
    }
  } catch (e) {
    console.error('twilioInboundSms: updateOrderFromParse failed orderId=%s', orderId, e);
  }

  res.status(200).type('text/xml').send('<Response></Response>');
}
