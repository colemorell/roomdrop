import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { COLLECTIONS, normalizeE164ToCanonical } from '@roomdrop/shared';
import { rejectIfAnonymousUid, requireUid, userBypassesDropPayment } from '../auth/verifyAdmin';
import { assertDropPlacementAllowed } from '../services/dropPlacementCooldown';
import { auth, db } from '../config';
import {
  getSessionDurationFromSettings,
  newDropRequestsArePaused,
} from '../services/adminSettings';
import {
  DROP_REQUEST_FEE_USD,
  firstNameFromDisplay,
  sendDropRequestConfirmationEmail,
} from '../services/dropRequestEmail';
import { getStripe } from '../services/stripeClient';
import { appendOrderEvent } from '../services/orderEvents';
import { allocateAvailableTwilioNumber, reserveTwilioNumberInTransaction } from '../twilio/pool';

export async function createOrderSessionHandler(
  request: CallableRequest<{
    deliveryBuildingLabel?: string;
    paymentIntentId?: string;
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
  const bypassPayment = await userBypassesDropPayment(uid);
  const paymentIntentIdRaw =
    typeof request.data?.paymentIntentId === 'string' ? request.data.paymentIntentId.trim() : '';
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

  const userPrefSnap = await db.collection(COLLECTIONS.users).doc(uid).get();
  const userDocData = userPrefSnap.data() ?? {};
  const prefRaw = userDocData.dropDeliveryPreference;
  const dropDeliveryPreference = prefRaw === 'hand_to_me' ? 'hand_to_me' : 'leave_at_door';
  const customerIsVip = userDocData.loyalty?.vipStatus === true;

  const expectedHoldAmountCents = Math.round(DROP_REQUEST_FEE_USD * 100);
  const baseFeeAmountCents = expectedHoldAmountCents;
  let verifiedPaymentIntentId: string | null = null;

  if (!bypassPayment) {
    if (!paymentIntentIdRaw) {
      throw new HttpsError('failed-precondition', 'Complete payment before requesting a drop.');
    }
    const stripe = getStripe();
    const pi = await stripe.paymentIntents.retrieve(paymentIntentIdRaw);
    if (pi.metadata?.firebaseUid !== uid) {
      throw new HttpsError('permission-denied', 'This payment does not belong to your account.');
    }
    if (pi.amount !== expectedHoldAmountCents) {
      throw new HttpsError('failed-precondition', 'Payment amount does not match the drop fee.');
    }
    if (pi.currency !== 'usd') {
      throw new HttpsError('failed-precondition', 'Invalid payment currency.');
    }
    const ok = pi.status === 'requires_capture' || pi.status === 'processing';
    if (!ok) {
      throw new HttpsError(
        'failed-precondition',
        `Payment is not authorized (status: ${pi.status}).`
      );
    }
    verifiedPaymentIntentId = pi.id;
  }

  const result = await db.runTransaction(async (transaction) => {
    if (verifiedPaymentIntentId) {
      const reused = await transaction.get(
        db
          .collection(COLLECTIONS.users)
          .doc(uid)
          .collection(COLLECTIONS.orders)
          .where('stripePaymentIntentId', '==', verifiedPaymentIntentId)
          .limit(1)
      );
      if (!reused.empty) {
        throw new HttpsError('already-exists', 'This payment has already been used for a drop.');
      }
    }

    const allocated = await allocateAvailableTwilioNumber(transaction);
    if (!allocated) {
      throw new HttpsError(
        'resource-exhausted',
        'All drop numbers are in use right now. Try again in a few minutes.'
      );
    }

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
      // Stored as null because Firestore "== null" queries skip missing fields.
      assignedCourierId: null,
      dropDeliveryPreference,
      ...(deliveryBuildingLabel ? { dropBuildingLabel: deliveryBuildingLabel } : {}),
      ...(campusId ? { campusId } : {}),
      ...(dropBuildingId ? { dropBuildingId } : {}),
      customerIsVip,
      ...(bypassPayment
        ? {
            paymentComped: true,
            stripePaymentIntentId: null,
            stripePaymentStatus: 'comped',
          }
        : {
            stripePaymentIntentId: verifiedPaymentIntentId,
            stripePaymentStatus: 'authorized',
            paymentAmountCents: baseFeeAmountCents,
            paymentCurrency: 'usd',
            tipAmountCents: 0,
          }),
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });

    return {
      sessionId: sessionRef.id,
      orderId: orderRef.id,
      twilioNumberE164: twilioE164,
      reservedUntil,
    };
  });

  await appendOrderEvent({
    orderId: result.orderId,
    userId: uid,
    type: 'session_created',
    message: 'Order session started',
    metadata: { sessionId: result.sessionId, twilioNumberE164: result.twilioNumberE164 },
    actorUid: uid,
  });

  try {
    const userRecord = await auth.getUser(uid);
    const email = userRecord.email?.trim();
    const userSnap = await db.collection(COLLECTIONS.users).doc(uid).get();
    const userData = userSnap.data() as
      { emailReceiptsEnabled?: boolean; displayName?: string } | undefined;
    if (email && userData?.emailReceiptsEnabled !== false) {
      const firestoreName = userData?.displayName as string | undefined;
      const displayName = firestoreName?.trim() || userRecord.displayName?.trim();
      const first = firstNameFromDisplay(displayName);
      await sendDropRequestConfirmationEmail({
        to: email,
        firstName: first,
        orderId: result.orderId,
        sessionId: result.sessionId,
        twilioNumberE164: result.twilioNumberE164,
        reservedUntilIso: result.reservedUntil.toDate().toISOString(),
        ...(deliveryBuildingLabel ? { dropBuildingLabel: deliveryBuildingLabel } : {}),
      });
    }
  } catch (e) {
    console.error('createOrderSession: drop request email failed', e);
  }

  return {
    sessionId: result.sessionId,
    orderId: result.orderId,
    twilioNumberE164: result.twilioNumberE164,
    reservedUntil: result.reservedUntil.toDate().toISOString(),
  };
}
