import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import type Stripe from 'stripe';
import { COLLECTIONS, type CourierPayoutQueueDoc } from '@roomdrop/shared';
import { requireCourier, resolveCourierDocId } from '../auth/verifyCourier';
import { db } from '../config';
import { getStripe } from '../services/stripeClient';

export type RunnerConnectEarningsPayoutRow = {
  id: string;
  amountCents: number;
  currency: string;
  status: string;
  arrivalDate: number | null;
};

export type GetRunnerConnectEarningsSummaryResult = {
  hasConnectAccount: boolean;
  stripePayoutsEnabled: boolean;
  stripeBalanceSnapshotOk: boolean;
  earnedFromDeliveriesCents: number;
  pendingStripeQueueCents: number;
  runnerPendingReleaseCents: number;
  runnerWithdrawableCents: number;
  availableBalanceCents: number;
  pendingBalanceCents: number;
  lifetimeEarningsCents: number;
  recentPayouts: RunnerConnectEarningsPayoutRow[];
};

function sumUsdCents(rows: Stripe.Balance['available']): number {
  return rows.filter((r) => r.currency === 'usd').reduce((s, r) => s + r.amount, 0);
}

export async function getRunnerConnectEarningsSummaryHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<GetRunnerConnectEarningsSummaryResult> {
  const uid = await requireCourier(request);

  let courierDocId: string;
  try {
    courierDocId = await resolveCourierDocId(uid);
  } catch {
    throw new HttpsError('failed-precondition', 'No courier profile.');
  }

  const ref = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  const snap = await ref.get();
  const data = snap.data();
  const accountId = data?.stripeConnectAccountId as string | undefined;
  const payoutsEnabledOnDoc = data?.stripePayoutsEnabled === true;
  const lifetimeRaw = data?.runnerLifetimeEarningsCents;
  const lifetimeEarningsCents =
    typeof lifetimeRaw === 'number' && Number.isFinite(lifetimeRaw) ? lifetimeRaw : 0;
  const accruedRaw = data?.runnerAccruedFromDeliveriesCents;
  const accruedFromDoc =
    typeof accruedRaw === 'number' && Number.isFinite(accruedRaw) ? Math.max(0, accruedRaw) : 0;
  const earnedFromDeliveriesCents = Math.max(accruedFromDoc, lifetimeEarningsCents);

  let pendingStripeQueueCents = 0;
  try {
    const queueSnap = await ref.collection('payoutQueue').get();
    for (const d of queueSnap.docs) {
      const x = d.data() as CourierPayoutQueueDoc;
      const c = x.runnerShareCents;
      if (typeof c === 'number' && Number.isFinite(c) && c > 0) pendingStripeQueueCents += c;
    }
  } catch (e) {
    console.error('getRunnerConnectEarningsSummary: payout queue sum', e);
  }

  const pendingReleaseRaw = data?.runnerPendingReleaseCents;
  const runnerPendingReleaseCents =
    typeof pendingReleaseRaw === 'number' && Number.isFinite(pendingReleaseRaw)
      ? Math.max(0, pendingReleaseRaw)
      : 0;
  const withdrawRaw = data?.runnerWithdrawableCents;
  const runnerWithdrawableCents =
    typeof withdrawRaw === 'number' && Number.isFinite(withdrawRaw) ? Math.max(0, withdrawRaw) : 0;

  if (!accountId?.startsWith('acct_')) {
    return {
      hasConnectAccount: false,
      stripePayoutsEnabled: false,
      stripeBalanceSnapshotOk: false,
      earnedFromDeliveriesCents,
      pendingStripeQueueCents,
      runnerPendingReleaseCents,
      runnerWithdrawableCents,
      availableBalanceCents: 0,
      pendingBalanceCents: 0,
      lifetimeEarningsCents,
      recentPayouts: [],
    };
  }

  const stripe = getStripe();
  let availableBalanceCents = 0;
  let pendingBalanceCents = 0;
  let stripeBalanceSnapshotOk = false;
  try {
    const balance = await stripe.balance.retrieve({ stripeAccount: accountId });
    availableBalanceCents = sumUsdCents(balance.available);
    pendingBalanceCents = sumUsdCents(balance.pending);
    stripeBalanceSnapshotOk = true;
  } catch (e) {
    console.error(
      'getRunnerConnectEarningsSummary: balance.retrieve (returning partial summary)',
      e
    );
  }

  let recentPayouts: RunnerConnectEarningsPayoutRow[] = [];
  try {
    const payoutsSnap = await ref
      .collection(COLLECTIONS.stripePayoutEvents)
      .orderBy('createdAt', 'desc')
      .limit(10)
      .get();
    recentPayouts = payoutsSnap.docs.map((d) => {
      const x = d.data() as {
        amountCents: number;
        currency: string;
        status: string;
        arrivalDate?: number | null;
      };
      return {
        id: d.id,
        amountCents: x.amountCents,
        currency: x.currency,
        status: x.status,
        arrivalDate: typeof x.arrivalDate === 'number' ? x.arrivalDate : null,
      };
    });
  } catch (e) {
    console.error('getRunnerConnectEarningsSummary: payout list', e);
  }

  return {
    hasConnectAccount: true,
    stripePayoutsEnabled: payoutsEnabledOnDoc,
    stripeBalanceSnapshotOk,
    earnedFromDeliveriesCents,
    pendingStripeQueueCents,
    runnerPendingReleaseCents,
    runnerWithdrawableCents,
    availableBalanceCents,
    pendingBalanceCents,
    lifetimeEarningsCents,
    recentPayouts,
  };
}
