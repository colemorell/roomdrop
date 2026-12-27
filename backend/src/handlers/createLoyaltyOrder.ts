import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { COLLECTIONS, normalizeE164ToCanonical } from '@roomdrop/shared';
import { rejectIfAnonymousUid, requireUid } from '../auth/verifyAdmin';
import { db } from '../config';
import {
  getSessionDurationFromSettings,
  newDropRequestsArePaused,
} from '../services/adminSettings';
import { appendOrderEvent } from '../services/orderEvents';
import { allocateAvailableTwilioNumber, reserveTwilioNumberInTransaction } from '../twilio/pool';
import { consumeFreeOrderToken, restoreFreeOrderToken, getLoyaltyData } from '../services/loyalty';
import { assertDropPlacementAllowed } from '../services/dropPlacementCooldown';

export async function createLoyaltyOrderHandler(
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

  const loyalty = await getLoyaltyData(uid);
  if (loyalty.freeOrdersAvailable <= 0) {
    throw new HttpsError(
      'failed-precondition',
      'No free orders available. Earn more points to redeem another.'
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

  const userDocSnap = await db.collection(COLLECTIONS.users).doc(uid).get();
  const userData = userDocSnap.data() ?? {};
  const prefRaw = userData.dropDeliveryPreference;
  const dropDeliveryPreference = prefRaw === 'hand_to_me' ? 'hand_to_me' : 'leave_at_door';
  const customerIsVip = userData.loyalty?.vipStatus === true;

  await consumeFreeOrderToken(uid);

  let result: { sessionId: string; orderId: string; twilioNumberE164: string };
  try {
    result = await db.runTransaction(async (transaction) => {
      const allocated = await allocateAvailableTwilioNumber(transaction);
      if (!allocated) {
        throw new HttpsError(
          'resource-exhausted',
          'All drop numbers are in use right now. Try again in a few minutes.'
        );
      }

      const sessionRef = db.collection(COLLECTIONS.orderSessions).doc();
      const orderRef = db
        .collection(COLLECTIONS.users)
        .doc(uid)
        .collection(COLLECTIONS.orders)
        .doc();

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
        loyaltyComped: true,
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
  } catch (e) {
    await restoreFreeOrderToken(uid);
    throw e;
  }

  await appendOrderEvent({
    orderId: result.orderId,
    userId: uid,
    type: 'session_created',
    message: 'Loyalty order session started (free order redemption)',
    metadata: {
      sessionId: result.sessionId,
      twilioNumberE164: result.twilioNumberE164,
      loyaltyComped: true,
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
