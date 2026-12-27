import { FieldValue } from 'firebase-admin/firestore';
import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import type Stripe from 'stripe';
import { COLLECTIONS, type CourierPayoutQueueDoc } from '@roomdrop/shared';
import { requireAdmin } from '../auth/verifyAdmin';
import { db } from '../config';
import { syncConnectAccountToCourierDoc } from '../services/stripeConnect';
import { getStripe } from '../services/stripeClient';

function sumUsdCents(rows: Stripe.Balance['available']): number {
  return rows.filter((r) => r.currency === 'usd').reduce((s, r) => s + r.amount, 0);
}

function assertCourierIdArg(data: Record<string, unknown> | undefined): string {
  const id = typeof data?.courierDocId === 'string' ? data.courierDocId.trim() : '';
  if (!id) {
    throw new HttpsError('invalid-argument', 'courierDocId required');
  }
  return id;
}

function assertConfirmMatches(
  courierDocId: string,
  data: Record<string, unknown> | undefined
): void {
  const confirm =
    typeof data?.confirmCourierDocId === 'string' ? data.confirmCourierDocId.trim() : '';
  if (confirm !== courierDocId) {
    throw new HttpsError('invalid-argument', 'confirmCourierDocId must match courierDocId');
  }
}

const STRIPE_FIELDS_TO_CLEAR = [
  'stripeConnectAccountId',
  'stripeAccountType',
  'stripeChargesEnabled',
  'stripePayoutsEnabled',
  'stripeDetailsSubmitted',
  'stripeRequirementsPastDue',
  'connectOnboardingStatus',
  'primaryExternalAccount',
  'stripeConnectLastSyncedAt',
] as const;

export type AdminRunnerStripeDetail = {
  courierDocId: string;
  firestore: Record<string, unknown>;
  stripeBalance: {
    availableCents: number;
    pendingCents: number;
  } | null;
  payoutQueuePendingCents: number;
  stripeAccountLive: {
    id: string;
    type: string | null;
    payouts_enabled: boolean;
    charges_enabled: boolean;
    details_submitted: boolean;
    currently_due: string[];
    past_due: string[];
    disabled_reason: string | null;
  } | null;
};

export async function adminGetRunnerStripeDetailHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<AdminRunnerStripeDetail> {
  await requireAdmin(request);
  const courierDocId = assertCourierIdArg(request.data);

  const ref = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  const snap = await ref.get();
  if (!snap.exists) {
    throw new HttpsError('not-found', 'Courier not found');
  }
  const firestore = { id: snap.id, ...(snap.data() ?? {}) } as Record<string, unknown>;

  const accountId = firestore.stripeConnectAccountId as string | undefined;
  let payoutQueuePendingCents = 0;
  try {
    const queueSnap = await ref.collection('payoutQueue').get();
    for (const d of queueSnap.docs) {
      const x = d.data() as CourierPayoutQueueDoc;
      const c = x.runnerShareCents;
      if (typeof c === 'number' && Number.isFinite(c) && c > 0) payoutQueuePendingCents += c;
    }
  } catch (e) {
    console.error('adminGetRunnerStripeDetail: payout queue', e);
  }

  if (!accountId?.startsWith('acct_')) {
    return {
      courierDocId,
      firestore,
      stripeBalance: null,
      payoutQueuePendingCents,
      stripeAccountLive: null,
    };
  }

  const stripe = getStripe();
  let stripeBalance: AdminRunnerStripeDetail['stripeBalance'] = null;
  let stripeAccountLive: AdminRunnerStripeDetail['stripeAccountLive'] = null;

  try {
    const balance = await stripe.balance.retrieve({ stripeAccount: accountId });
    stripeBalance = {
      availableCents: sumUsdCents(balance.available),
      pendingCents: sumUsdCents(balance.pending),
    };
  } catch (e) {
    console.error('adminGetRunnerStripeDetail: balance', e);
  }

  try {
    const account = await stripe.accounts.retrieve(accountId);
    stripeAccountLive = {
      id: account.id,
      type: account.type ?? null,
      payouts_enabled: account.payouts_enabled === true,
      charges_enabled: account.charges_enabled === true,
      details_submitted: account.details_submitted === true,
      currently_due: account.requirements?.currently_due ?? [],
      past_due: account.requirements?.past_due ?? [],
      disabled_reason: account.requirements?.disabled_reason ?? null,
    };
  } catch (e) {
    console.error('adminGetRunnerStripeDetail: account retrieve', e);
  }

  return {
    courierDocId,
    firestore,
    stripeBalance,
    payoutQueuePendingCents,
    stripeAccountLive,
  };
}

export async function adminSyncRunnerStripeHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{ ok: boolean }> {
  await requireAdmin(request);
  const courierDocId = assertCourierIdArg(request.data);

  const ref = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  const snap = await ref.get();
  if (!snap.exists) {
    throw new HttpsError('not-found', 'Courier not found');
  }
  const accountId = snap.data()?.stripeConnectAccountId as string | undefined;
  if (!accountId?.startsWith('acct_')) {
    throw new HttpsError('failed-precondition', 'No Stripe connected account on this courier doc');
  }

  await syncConnectAccountToCourierDoc(accountId);
  return { ok: true };
}

async function assertStripeBalanceZero(
  stripe: ReturnType<typeof getStripe>,
  accountId: string
): Promise<void> {
  const balance = await stripe.balance.retrieve({ stripeAccount: accountId });
  const avail = sumUsdCents(balance.available);
  const pend = sumUsdCents(balance.pending);
  if (avail !== 0 || pend !== 0) {
    throw new HttpsError(
      'failed-precondition',
      `Stripe balance must be $0.00 before this action (available ${avail}¢, pending ${pend}¢).`
    );
  }
}

function patchClearStripeFields(): Record<string, unknown> {
  const o: Record<string, unknown> = { updatedAt: FieldValue.serverTimestamp() };
  for (const k of STRIPE_FIELDS_TO_CLEAR) {
    o[k] = FieldValue.delete();
  }
  return o;
}

export async function adminRemoveRunnerStripeConnectionHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{ ok: boolean }> {
  await requireAdmin(request);
  const courierDocId = assertCourierIdArg(request.data);
  assertConfirmMatches(courierDocId, request.data);

  const deleteInStripe = request.data?.deleteInStripe !== false;

  const ref = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  const snap = await ref.get();
  if (!snap.exists) {
    throw new HttpsError('not-found', 'Courier not found');
  }
  const accountId = snap.data()?.stripeConnectAccountId as string | undefined;

  if (deleteInStripe && accountId?.startsWith('acct_')) {
    const stripe = getStripe();
    await assertStripeBalanceZero(stripe, accountId);
    try {
      await stripe.accounts.del(accountId);
    } catch (e) {
      console.error('adminRemoveRunnerStripeConnection: accounts.del', e);
      throw new HttpsError(
        'failed-precondition',
        e instanceof Error ? e.message : 'Could not delete Stripe connected account'
      );
    }
  }

  await ref.update(patchClearStripeFields());
  return { ok: true };
}

export async function adminMigrateRunnerToCustomHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{ ok: boolean; accountId: string }> {
  await requireAdmin(request);
  const courierDocId = assertCourierIdArg(request.data);
  assertConfirmMatches(courierDocId, request.data);

  const ref = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  const snap = await ref.get();
  if (!snap.exists) {
    throw new HttpsError('not-found', 'Courier not found');
  }
  const data = snap.data() ?? {};
  const uid = typeof data.userId === 'string' ? data.userId.trim() : '';
  if (!uid) {
    throw new HttpsError('failed-precondition', 'Courier doc has no userId');
  }

  const existingType = data.stripeAccountType as string | undefined;
  const existingId = data.stripeConnectAccountId as string | undefined;

  if (existingType === 'custom' && existingId?.startsWith('acct_')) {
    throw new HttpsError('failed-precondition', 'Already a Custom connected account');
  }

  const stripe = getStripe();

  if (existingId?.startsWith('acct_')) {
    await assertStripeBalanceZero(stripe, existingId);
    try {
      await stripe.accounts.del(existingId);
    } catch (e) {
      console.error('adminMigrateRunnerToCustom: accounts.del', e);
      throw new HttpsError(
        'failed-precondition',
        e instanceof Error ? e.message : 'Could not remove existing Stripe account'
      );
    }
    await ref.update(patchClearStripeFields());
  }

  const account = await stripe.accounts.create({
    country: 'US',
    capabilities: {
      transfers: { requested: true },
      card_payments: { requested: true },
    },
    controller: {
      stripe_dashboard: { type: 'none' },
      fees: { payer: 'application' },
      losses: { payments: 'application' },
      requirement_collection: 'application',
    },
    metadata: { firebaseUid: uid, courierDocId },
  });

  await ref.set(
    {
      stripeConnectAccountId: account.id,
      stripeAccountType: 'custom',
      connectOnboardingStatus: 'pending',
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  await syncConnectAccountToCourierDoc(account.id);

  return { ok: true, accountId: account.id };
}
