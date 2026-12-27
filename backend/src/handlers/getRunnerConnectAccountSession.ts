import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import Stripe from 'stripe';
import {
  ensureCourierDocForStripeOnboarding,
  requireCourierOrPendingRunnerApplicant,
} from '../auth/verifyCourier';
import { ensureExpressConnectedAccount } from '../services/stripeConnect';
import { getStripe } from '../services/stripeClient';

function mapError(err: unknown): never {
  if (err instanceof HttpsError) throw err;
  console.error('getRunnerConnectAccountSession: Stripe error', err);
  if (err instanceof Stripe.errors.StripeError) {
    const raw = (err.message ?? '').trim();
    throw new HttpsError(
      'failed-precondition',
      raw.length > 0 && raw.length < 280 ? raw : 'Could not start embedded payout setup.'
    );
  }
  throw new HttpsError(
    'failed-precondition',
    err instanceof Error ? err.message : 'Could not start embedded payout setup.'
  );
}

export async function getRunnerConnectAccountSessionHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{ clientSecret: string; publishableKey: string }> {
  const uid = await requireCourierOrPendingRunnerApplicant(request);
  const courierDocId = await ensureCourierDocForStripeOnboarding(uid);

  const publishableKey = process.env.STRIPE_PUBLISHABLE_KEY?.trim();
  if (!publishableKey) {
    throw new HttpsError('failed-precondition', 'Stripe publishable key is not configured.');
  }

  try {
    const accountId = await ensureExpressConnectedAccount(courierDocId, uid);
    const stripe = getStripe();
    const session = await stripe.accountSessions.create({
      account: accountId,
      components: {
        account_onboarding: {
          enabled: true,
        },
      },
    });
    const clientSecret = session.client_secret;
    if (!clientSecret || typeof clientSecret !== 'string') {
      throw new HttpsError('failed-precondition', 'Stripe did not return an account session.');
    }
    return { clientSecret, publishableKey };
  } catch (e: unknown) {
    mapError(e);
  }
}
