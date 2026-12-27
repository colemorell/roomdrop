import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { rejectIfAnonymousUid, requireUid, userBypassesDropPayment } from '../auth/verifyAdmin';
import { assertDropPlacementAllowed } from '../services/dropPlacementCooldown';
import { newDropRequestsArePaused } from '../services/adminSettings';
import { DROP_REQUEST_FEE_USD } from '../services/dropRequestEmail';
import { getStripe } from '../services/stripeClient';

export type PrepareDropPaymentIntentResult = {
  clientSecret: string;
  paymentIntentId: string;
  publishableKey: string;
  amountCents: number;
  baseFeeAmountCents: number;
  currency: string;
};

export async function prepareDropPaymentIntentHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<PrepareDropPaymentIntentResult> {
  const uid = await requireUid(request);
  await rejectIfAnonymousUid(uid);
  await assertDropPlacementAllowed(uid);
  if (await newDropRequestsArePaused()) {
    throw new HttpsError(
      'failed-precondition',
      'New drop requests are temporarily paused. Try again later.'
    );
  }
  if (await userBypassesDropPayment(uid)) {
    throw new HttpsError(
      'failed-precondition',
      'This account skips the payment step — no PaymentIntent is needed.'
    );
  }

  const publishableKey = process.env.STRIPE_PUBLISHABLE_KEY?.trim();
  if (!publishableKey) {
    throw new HttpsError('failed-precondition', 'Stripe publishable key is not configured.');
  }

  const baseFeeAmountCents = Math.round(DROP_REQUEST_FEE_USD * 100);
  const stripe = getStripe();

  const pi = await stripe.paymentIntents.create({
    amount: baseFeeAmountCents,
    currency: 'usd',
    capture_method: 'manual',
    // Card also covers Apple Pay.
    payment_method_types: ['card'],
    payment_method_options: {
      card: { request_incremental_authorization: 'if_available' },
    },
    metadata: { firebaseUid: uid, baseFeeAmountCents: String(baseFeeAmountCents) },
  });

  if (!pi.client_secret) {
    throw new HttpsError('internal', 'Stripe did not return a client secret.');
  }

  return {
    clientSecret: pi.client_secret,
    paymentIntentId: pi.id,
    publishableKey,
    amountCents: baseFeeAmountCents,
    baseFeeAmountCents,
    currency: pi.currency,
  };
}
