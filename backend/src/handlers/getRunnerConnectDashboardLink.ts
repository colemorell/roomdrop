import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import Stripe from 'stripe';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireCourier, resolveCourierDocId } from '../auth/verifyCourier';
import { db } from '../config';
import { getStripe } from '../services/stripeClient';

function mapStripeError(err: unknown): never {
  if (err instanceof HttpsError) throw err;
  console.error('getRunnerConnectDashboardLink: Stripe error', err);
  if (err instanceof Stripe.errors.StripeError) {
    const raw = (err.message ?? '').trim();
    throw new HttpsError(
      'failed-precondition',
      raw.length > 0 && raw.length < 280 ? raw : 'Could not open the payout dashboard. Try again.'
    );
  }
  throw new HttpsError('failed-precondition', 'Could not open the payout dashboard. Try again.');
}

export async function getRunnerConnectDashboardLinkHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{ url: string }> {
  const uid = await requireCourier(request);

  let courierDocId: string;
  try {
    courierDocId = await resolveCourierDocId(uid);
  } catch {
    throw new HttpsError('failed-precondition', 'No courier profile.');
  }

  const snap = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
  const data = snap.data();
  const accountId = data?.stripeConnectAccountId as string | undefined;
  if (!accountId?.startsWith('acct_')) {
    throw new HttpsError('failed-precondition', 'Set up payouts first.');
  }

  try {
    const stripe = getStripe();
    const link = await stripe.accounts.createLoginLink(accountId);
    return { url: link.url };
  } catch (e: unknown) {
    mapStripeError(e);
  }
}
