import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import {
  COLLECTIONS,
  normalizeE164ToCanonical,
  isTerminalStatus,
  type OrderStatus,
} from '@roomdrop/shared';
import { rejectIfAnonymousUid, requireUid } from '../auth/verifyAdmin';
import { assertDropPlacementAllowed } from '../services/dropPlacementCooldown';
import { db } from '../config';
import {
  getAdminSettings,
  getSessionDurationFromSettings,
  newDropRequestsArePaused,
} from '../services/adminSettings';
import { appendOrderEvent } from '../services/orderEvents';
import { allocateAvailableTwilioNumber, reserveTwilioNumberInTransaction } from '../twilio/pool';

export async function createWelcomeCompedOrderHandler(
  request: CallableRequest<{
    deliveryBuildingLabel?: string;
    campusId?: string;
    dropBuildingId?: string;
  }>
): Promise<{
  sessionId: string;
  orderId: string;
  twilioNumberE164: string;
  reservedUntil: string;
}> {
  const uid = await requireUid(request);
  await rejectIfAnonymousUid(uid);
  await assertDropPlacementAllowed(uid);

  if (await newDropRequestsArePaused()) {
    throw new HttpsError(
      'failed-precondition',
      'New drop requests are temporarily paused. Try again later.'
    );
  }

  const settings = await getAdminSettings();
  if (settings.features?.welcomeOfferEnabled !== true) {
    throw new HttpsError('failed-precondition', 'Welcome offer is not available right now.');
  }

  const userRef = db.collection(COLLECTIONS.users).doc(uid);
  const userDocSnap = await userRef.get();
  const userData = userDocSnap.data() ?? {};
  const welcomeStaffResetActive = userData.welcomeOfferStaffResetActive === true;

  const ordersSnap = await db
    .collection(COLLECTIONS.users)
    .doc(uid)
    .collection(COLLECTIONS.orders)
    .get();
  let hasDeliveredOrder = false;
  let hasInProgressWelcomeOffer = false;
  for (const d of ordersSnap.docs) {
    const o = d.data() as { status?: string; welcomeOfferComped?: boolean };
    const st = o.status;
    if (st === 'delivered') {
      if (o.welcomeOfferComped === true && welcomeStaffResetActive) {
        continue;
      }
      hasDeliveredOrder = true;
      break;
    }
    if (o.welcomeOfferComped === true) {
      if (!st) {
        hasInProgressWelcomeOffer = true;
      } else if (!isTerminalStatus(st as OrderStatus)) {
        hasInProgressWelcomeOffer = true;
      }
    }
  }
  if (hasDeliveredOrder) {
    throw new HttpsError(
      'failed-precondition',
      'Welcome offer is for your first completed RoomDrop. You already have a delivered order.'
    );
  }
  if (hasInProgressWelcomeOffer) {
    throw new HttpsError(
      'failed-precondition',
      'You already have a welcome drop in progress. Finish or cancel it first.'
    );
  }

  const deliveryBuildingLabel =
    typeof request.data?.deliveryBuildingLabel === 'string'
      ? request.data.deliveryBuildingLabel.trim().slice(0, 200)
      : '';
  const campusId =
    typeof request.data?.campusId === 'string' ? request.data.campusId.trim().slice(0, 64) : '';
  const dropBuildingId =
    typeof request.data?.dropBuildingId === 'string'
      ? request.data.dropBuildingId.trim().slice(0, 128)
      : '';

  const durationMs = await getSessionDurationFromSettings();
  const reservedUntil = Timestamp.fromMillis(Date.now() + durationMs);

  if (userData.welcomeFreeDropClaimed === true) {
    throw new HttpsError(
      'failed-precondition',
      "You've already used your welcome drop (completed delivery)."
    );
  }

  const prefRaw = userData.dropDeliveryPreference;
  const dropDeliveryPreference = prefRaw === 'hand_to_me' ? 'hand_to_me' : 'leave_at_door';
  const customerIsVip = userData.loyalty?.vipStatus === true;

  const result = await db.runTransaction(async (transaction) => {
    const freshUser = await transaction.get(userRef);
    const freshData = freshUser.data() ?? {};
    if (freshData.welcomeFreeDropClaimed === true) {
      throw new HttpsError('failed-precondition', 'You have already used your welcome drop.');
    }
    if (freshData.welcomeOfferInProgress === true) {
      throw new HttpsError('failed-precondition', 'You already have a welcome drop in progress.');
    }
    const allocated = await allocateAvailableTwilioNumber(transaction);
    if (!allocated) {
      throw new HttpsError(
        'resource-exhausted',
        'All drop numbers are in use right now. Try again in a few minutes.'
      );
    }

    transaction.update(userRef, { welcomeOfferInProgress: true });

    const sessionRef = db.collection(COLLECTIONS.orderSessions).doc();
    const orderRef = db.collection(COLLECTIONS.users).doc(uid).collection(COLLECTIONS.orders).doc();

    const twilioE164 = normalizeE164ToCanonical(allocated.id);

    reserveTwilioNumberInTransaction(transaction, allocated.ref, sessionRef.id, reservedUntil);

    transaction.set(sessionRef, {
      userId: uid,
      orderId: orderRef.id,
      twilioNumberE164: twilioE164,
      reservedUntil,
      status: 'active',
      createdAt: FieldValue.serverTimestamp(),
    });

    transaction.set(orderRef, {
      orderId: orderRef.id,
      sessionId: sessionRef.id,
      userId: uid,
      status: 'awaiting_order_text',
      assignedCourierId: null,
      dropDeliveryPreference,
      ...(deliveryBuildingLabel ? { dropBuildingLabel: deliveryBuildingLabel } : {}),
      ...(campusId ? { campusId } : {}),
      ...(dropBuildingId ? { dropBuildingId } : {}),
      paymentComped: true,
      welcomeOfferComped: true,
      loyaltyComped: false,
      stripePaymentIntentId: null,
      stripePaymentStatus: 'comped',
      customerIsVip,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });

    return {
      sessionId: sessionRef.id,
      orderId: orderRef.id,
      twilioNumberE164: twilioE164,
    };
  });

  await appendOrderEvent({
    orderId: result.orderId,
    userId: uid,
    type: 'session_created',
    message: 'Welcome offer session started (comped first drop)',
    metadata: {
      sessionId: result.sessionId,
      twilioNumberE164: result.twilioNumberE164,
      welcomeOfferComped: true,
    },
    actorUid: uid,
  });

  return {
    sessionId: result.sessionId,
    orderId: result.orderId,
    twilioNumberE164: result.twilioNumberE164,
    reservedUntil: reservedUntil.toDate().toISOString(),
  };
}
