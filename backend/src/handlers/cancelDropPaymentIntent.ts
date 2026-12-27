import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireUid } from '../auth/verifyAdmin';
import { db } from '../config';
import { getStripe } from '../services/stripeClient';

export type CancelDropPaymentIntentResult = {
  ok: true;
  skipped?: boolean;
};

export async function cancelDropPaymentIntentHandler(
  request: CallableRequest<{ paymentIntentId?: unknown }>
): Promise<CancelDropPaymentIntentResult> {
  const uid = await requireUid(request);
  const raw = request.data?.paymentIntentId;
  const paymentIntentId = typeof raw === 'string' ? raw.trim() : '';
  if (!paymentIntentId.startsWith('pi_')) {
    throw new HttpsError('invalid-argument', 'paymentIntentId is required.');
  }

  const stripe = getStripe();
  const existing = await stripe.paymentIntents.retrieve(paymentIntentId);
  if (existing.metadata?.firebaseUid !== uid) {
    throw new HttpsError('permission-denied', 'This payment does not belong to your account.');
  }

  const terminal = new Set(['succeeded', 'canceled']);
  if (terminal.has(existing.status)) {
    return { ok: true, skipped: true };
  }

  const orderSnap = await db
    .collection(COLLECTIONS.users)
    .doc(uid)
    .collection(COLLECTIONS.orders)
    .where('stripePaymentIntentId', '==', paymentIntentId)
    .limit(1)
    .get();
  if (!orderSnap.empty) {
    throw new HttpsError('failed-precondition', 'This payment is already attached to a drop.');
  }

  try {
    await stripe.paymentIntents.cancel(paymentIntentId);
    return { ok: true };
  } catch (e: unknown) {
    const err = e as { code?: string; message?: string };
    if (err.code === 'payment_intent_unexpected_state') {
      return { ok: true, skipped: true };
    }
    console.error('cancelDropPaymentIntent: Stripe error', err);
    throw new HttpsError('internal', err.message ?? 'Could not cancel payment intent.');
  }
}
