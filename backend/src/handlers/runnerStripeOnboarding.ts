import { getAuth } from 'firebase-admin/auth';
import { FieldValue } from 'firebase-admin/firestore';
import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import Stripe from 'stripe';
import { COLLECTIONS } from '@roomdrop/shared';
import {
  ensureCourierDocForStripeOnboarding,
  requireCourierOrPendingRunnerApplicant,
} from '../auth/verifyCourier';
import { db } from '../config';
import { getStripe } from '../services/stripeClient';
import { clientIp } from '../utils/clientIp';

const PLATFORM_BUSINESS_URL = 'https://roomdrop.example.com';
const PLATFORM_MCC = '4215';

function isValidEmail(email: string): boolean {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
}

async function resolveRunnerContact(
  uid: string
): Promise<{ email: string | null; phone: string | null }> {
  const [authUser, userSnap, appSnap] = await Promise.all([
    getAuth()
      .getUser(uid)
      .catch(() => null),
    db
      .collection(COLLECTIONS.users)
      .doc(uid)
      .get()
      .catch(() => null),
    db
      .collection(COLLECTIONS.users)
      .doc(uid)
      .collection('runner')
      .doc('application')
      .get()
      .catch(() => null),
  ]);
  const authEmail = authUser?.email?.trim() || null;
  const userDocEmail = (userSnap?.data()?.['email'] as string | undefined)?.trim() || null;
  const applicantEmail =
    (appSnap?.data()?.['applicantEmail'] as string | undefined)?.trim() || null;
  const email =
    [authEmail, userDocEmail, applicantEmail].find((e) => !!e && isValidEmail(e)) ?? null;
  const phone =
    (userSnap?.data()?.['phoneE164'] as string | undefined) ?? authUser?.phoneNumber ?? null;
  return { email, phone };
}

function mapStripeError(label: string, err: unknown): never {
  if (err instanceof HttpsError) throw err;
  console.error(`${label}:`, err);
  if (err instanceof Stripe.errors.StripeError) {
    const msg = err.message?.trim();
    throw new HttpsError('failed-precondition', msg?.length ? msg : 'Stripe error. Try again.');
  }
  const msg = err instanceof Error ? err.message : 'Unexpected error. Try again.';
  throw new HttpsError('internal', msg);
}

async function resolveCourierAndAccountId(uid: string): Promise<{
  courierDocId: string;
  accountId: string | null;
  data: FirebaseFirestore.DocumentData;
}> {
  const courierDocId = await ensureCourierDocForStripeOnboarding(uid);
  const snap = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
  if (!snap.exists) throw new HttpsError('not-found', 'Runner profile not found.');
  const data = snap.data()!;
  const raw = data.stripeConnectAccountId as string | undefined;
  const accountId = raw?.startsWith('acct_') ? raw : null;
  return { courierDocId, accountId, data };
}

export async function initStripeCustomAccountHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{ accountId: string }> {
  const uid = await requireCourierOrPendingRunnerApplicant(request);
  const stripe = getStripe();

  const { courierDocId, accountId: existing } = await resolveCourierAndAccountId(uid);

  if (existing) return { accountId: existing };

  const { email, phone } = await resolveRunnerContact(uid);
  if (!email) {
    throw new HttpsError(
      'failed-precondition',
      'Add an email to your runner application (or verify your email in the app) so Stripe can create your payout account.'
    );
  }

  try {
    const createParams: Stripe.AccountCreateParams = {
      country: 'US',
      business_type: 'individual',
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
      business_profile: {
        url: PLATFORM_BUSINESS_URL,
        mcc: PLATFORM_MCC,
        product_description: 'On-campus delivery courier',
      },
      metadata: { firebaseUid: uid, courierDocId },
      email,
      individual: {
        email,
        ...(phone ? { phone } : {}),
      },
    };
    const account = await stripe.accounts.create(createParams);

    await db.collection(COLLECTIONS.couriers).doc(courierDocId).set(
      {
        stripeConnectAccountId: account.id,
        stripeAccountType: 'custom',
        connectOnboardingStatus: 'pending',
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    return { accountId: account.id };
  } catch (e) {
    mapStripeError('initStripeCustomAccount', e);
  }
}

export type PersonalInfoPayload = {
  firstName: string;
  lastName: string;
  dobDay: number;
  dobMonth: number;
  dobYear: number;
  addressLine1: string;
  addressCity: string;
  addressState: string;
  addressZip: string;
  ssnLast4: string;
};

export async function submitStripePersonalInfoHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{ ok: true }> {
  const uid = await requireCourierOrPendingRunnerApplicant(request);

  const d = request.data as Partial<PersonalInfoPayload>;
  if (
    !d.firstName?.trim() ||
    !d.lastName?.trim() ||
    !d.dobDay ||
    !d.dobMonth ||
    !d.dobYear ||
    !d.addressLine1?.trim() ||
    !d.addressCity?.trim() ||
    !d.addressState?.trim() ||
    !d.addressZip?.trim() ||
    !d.ssnLast4
  ) {
    throw new HttpsError('invalid-argument', 'All personal info fields are required.');
  }
  if (!/^\d{4}$/.test(d.ssnLast4)) {
    throw new HttpsError('invalid-argument', 'SSN must be exactly 4 digits.');
  }

  const { courierDocId, accountId } = await resolveCourierAndAccountId(uid);
  if (!accountId) {
    throw new HttpsError('failed-precondition', 'Start payout setup first.');
  }

  const { email, phone } = await resolveRunnerContact(uid);
  if (!email) {
    throw new HttpsError(
      'failed-precondition',
      'Add an email to your runner application (or verify your email in the app) so Stripe can verify your identity.'
    );
  }
  const stripe = getStripe();
  try {
    const individual: Stripe.AccountUpdateParams['individual'] = {
      first_name: d.firstName.trim(),
      last_name: d.lastName.trim(),
      dob: { day: Number(d.dobDay), month: Number(d.dobMonth), year: Number(d.dobYear) },
      address: {
        line1: d.addressLine1.trim(),
        city: d.addressCity.trim(),
        state: d.addressState.trim().toUpperCase(),
        postal_code: d.addressZip.trim(),
        country: 'US',
      },
      ssn_last_4: d.ssnLast4.trim(),
      email,
    };
    if (phone) individual.phone = phone;

    const updateParams: Stripe.AccountUpdateParams = {
      business_type: 'individual',
      individual,
      email,
      business_profile: {
        url: PLATFORM_BUSINESS_URL,
        mcc: PLATFORM_MCC,
      },
    };

    await stripe.accounts.update(accountId, updateParams);
  } catch (e) {
    mapStripeError('submitStripePersonalInfo', e);
  }

  await db
    .collection(COLLECTIONS.couriers)
    .doc(courierDocId)
    .set(
      { connectDraft: { personalInfoDone: true }, updatedAt: FieldValue.serverTimestamp() },
      { merge: true }
    );

  return { ok: true };
}

export type BankAccountPayload = {
  routingNumber: string;
  accountNumber: string;
};

export async function attachStripeBankAccountHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{ ok: true }> {
  const uid = await requireCourierOrPendingRunnerApplicant(request);

  const d = request.data as Partial<BankAccountPayload>;
  if (!d.routingNumber?.trim() || !d.accountNumber?.trim()) {
    throw new HttpsError('invalid-argument', 'Routing and account numbers are required.');
  }
  if (!/^\d{9}$/.test(d.routingNumber.trim())) {
    throw new HttpsError('invalid-argument', 'Routing number must be 9 digits.');
  }

  const { courierDocId, accountId } = await resolveCourierAndAccountId(uid);
  if (!accountId) {
    throw new HttpsError('failed-precondition', 'Start payout setup first.');
  }

  const stripe = getStripe();
  try {
    const token = await stripe.tokens.create({
      bank_account: {
        country: 'US',
        currency: 'usd',
        routing_number: d.routingNumber.trim(),
        account_number: d.accountNumber.trim(),
        account_holder_type: 'individual',
      },
    });

    await (stripe.accounts.createExternalAccount as Function)(accountId, {
      external_account: token.id,
      default_for_currency: true,
    });
  } catch (e) {
    mapStripeError('attachStripeBankAccount', e);
  }

  await db
    .collection(COLLECTIONS.couriers)
    .doc(courierDocId)
    .set(
      {
        connectDraft: { externalAccountDone: true, payoutMethod: 'ach' },
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

  return { ok: true };
}

export type DebitCardPayload = {
  tokenId: string;
};

export async function attachStripeDebitCardHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{ ok: true }> {
  const uid = await requireCourierOrPendingRunnerApplicant(request);

  const d = request.data as Partial<DebitCardPayload>;
  if (!d.tokenId?.startsWith('tok_')) {
    throw new HttpsError('invalid-argument', 'A valid Stripe card token (tok_…) is required.');
  }

  const { courierDocId, accountId } = await resolveCourierAndAccountId(uid);
  if (!accountId) {
    throw new HttpsError('failed-precondition', 'Start payout setup first.');
  }

  const stripe = getStripe();
  try {
    await (stripe.accounts.createExternalAccount as Function)(accountId, {
      external_account: d.tokenId,
      default_for_currency: true,
    });
  } catch (e) {
    mapStripeError('attachStripeDebitCard', e);
  }

  await db
    .collection(COLLECTIONS.couriers)
    .doc(courierDocId)
    .set(
      {
        connectDraft: { externalAccountDone: true, payoutMethod: 'instant' },
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

  return { ok: true };
}

export async function acceptStripeTosHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{ ok: true }> {
  const uid = await requireCourierOrPendingRunnerApplicant(request);
  const { courierDocId, accountId } = await resolveCourierAndAccountId(uid);
  if (!accountId) {
    throw new HttpsError('failed-precondition', 'Start payout setup first.');
  }

  const callerIp = clientIp(request);
  const ip = callerIp === 'unknown' ? '0.0.0.0' : callerIp;

  const stripe = getStripe();
  try {
    await stripe.accounts.update(accountId, {
      tos_acceptance: {
        date: Math.floor(Date.now() / 1000),
        ip,
      },
    });
  } catch (e) {
    mapStripeError('acceptStripeTos', e);
  }

  await db
    .collection(COLLECTIONS.couriers)
    .doc(courierDocId)
    .set(
      {
        connectDraft: { tosDone: true },
        connectOnboardingStatus: 'pending',
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

  return { ok: true };
}

export type StripeExternalAccountInfo = {
  id: string;
  objectType: 'bank_account' | 'card';
  last4: string;
  bankName: string | null;
  brand: string | null;
};

export type StripeIndividualPrefill = {
  firstName: string | null;
  lastName: string | null;
  dobDay: number | null;
  dobMonth: number | null;
  dobYear: number | null;
  addressLine1: string | null;
  addressCity: string | null;
  addressState: string | null;
  addressZip: string | null;
};

export type StripeAccountStatusResult = {
  hasAccount: boolean;
  accountType: 'custom' | 'express' | 'standard' | null;
  payoutsEnabled: boolean;
  detailsSubmitted: boolean;
  currentlyDue: string[];
  pastDue: string[];
  disabledReason: string | null;
  externalAccounts: StripeExternalAccountInfo[];
  individualPrefill: StripeIndividualPrefill | null;
  recentPayouts: Array<{
    id: string;
    amountCents: number;
    currency: string;
    status: string;
    method: string;
    arrivalDate: number | null;
    created: number | null;
    description: string | null;
    failureMessage: string | null;
  }>;
};

export type SetRunnerPayoutPrimaryMethodPayload = {
  externalAccountId: string;
};

export async function getStripeAccountStatusHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<StripeAccountStatusResult> {
  const uid = await requireCourierOrPendingRunnerApplicant(request);
  const { accountId, data, courierDocId } = await resolveCourierAndAccountId(uid);

  if (!accountId) {
    return {
      hasAccount: false,
      accountType: null,
      payoutsEnabled: false,
      detailsSubmitted: false,
      currentlyDue: [],
      pastDue: [],
      disabledReason: null,
      externalAccounts: [],
      individualPrefill: null,
      recentPayouts: [],
    };
  }

  const stripe = getStripe();
  let account: Stripe.Account;
  try {
    account = await stripe.accounts.retrieve(accountId, {
      expand: ['external_accounts'],
    });
  } catch (e) {
    mapStripeError('getStripeAccountStatus', e);
  }

  const externalAccounts: StripeExternalAccountInfo[] = (
    (account.external_accounts?.data ?? []) as Array<Stripe.BankAccount | Stripe.Card>
  ).map((ea) => ({
    id: ea.id,
    objectType: ea.object as 'bank_account' | 'card',
    last4: ea.last4 ?? '',
    bankName: (ea as Stripe.BankAccount).bank_name ?? null,
    brand: (ea as Stripe.Card).brand ?? null,
  }));

  let recentPayouts: StripeAccountStatusResult['recentPayouts'] = [];
  try {
    const payouts = await stripe.payouts.list({ limit: 20 }, { stripeAccount: accountId });
    recentPayouts = payouts.data.map((p) => ({
      id: p.id,
      amountCents: p.amount ?? 0,
      currency: p.currency ?? 'usd',
      status: p.status ?? 'unknown',
      method: p.method ?? 'standard',
      arrivalDate: p.arrival_date ?? null,
      created: p.created ?? null,
      description: p.description ?? null,
      failureMessage: p.failure_message ?? null,
    }));
  } catch (e) {
    console.error('getStripeAccountStatus:payouts.list failed', e);
  }

  const payoutsEnabled = account.payouts_enabled === true;
  const detailsSubmitted = account.details_submitted === true;
  const currentlyDue = account.requirements?.currently_due ?? [];
  const pastDue = account.requirements?.past_due ?? [];
  let onboardingStatus: string = data.connectOnboardingStatus ?? 'pending';
  if (payoutsEnabled && detailsSubmitted) onboardingStatus = 'complete';
  else if (account.requirements?.disabled_reason) onboardingStatus = 'restricted';

  const primaryEa = (account.external_accounts?.data ?? [])[0] as
    Stripe.BankAccount | Stripe.Card | undefined;
  const primaryExternalAccount = primaryEa
    ? {
        id: primaryEa.id,
        objectType: primaryEa.object,
        last4: primaryEa.last4 ?? '',
        bankName: (primaryEa as Stripe.BankAccount).bank_name ?? null,
        brand: (primaryEa as Stripe.Card).brand ?? null,
      }
    : null;

  await db
    .collection(COLLECTIONS.couriers)
    .doc(courierDocId)
    .set(
      {
        stripePayoutsEnabled: payoutsEnabled,
        stripeDetailsSubmitted: detailsSubmitted,
        stripeRequirementsPastDue: pastDue.length + currentlyDue.length > 0,
        connectOnboardingStatus: onboardingStatus,
        ...(primaryExternalAccount ? { primaryExternalAccount } : {}),
        stripeConnectLastSyncedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

  const ind = account.individual;
  const individualPrefill: StripeIndividualPrefill | null = ind
    ? {
        firstName: ind.first_name ?? null,
        lastName: ind.last_name ?? null,
        dobDay: ind.dob?.day ?? null,
        dobMonth: ind.dob?.month ?? null,
        dobYear: ind.dob?.year ?? null,
        addressLine1: ind.address?.line1 ?? null,
        addressCity: ind.address?.city ?? null,
        addressState: ind.address?.state ?? null,
        addressZip: ind.address?.postal_code ?? null,
      }
    : null;

  return {
    hasAccount: true,
    accountType: (account.type as 'custom' | 'express' | 'standard') ?? null,
    payoutsEnabled,
    detailsSubmitted,
    currentlyDue,
    pastDue,
    disabledReason: account.requirements?.disabled_reason ?? null,
    externalAccounts,
    individualPrefill,
    recentPayouts,
  };
}

export async function setRunnerPayoutPrimaryMethodHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{ ok: true }> {
  const uid = await requireCourierOrPendingRunnerApplicant(request);
  const { accountId } = await resolveCourierAndAccountId(uid);
  if (!accountId) {
    throw new HttpsError('failed-precondition', 'Set up payouts first.');
  }

  const d = request.data as Partial<SetRunnerPayoutPrimaryMethodPayload>;
  const externalAccountId = (d.externalAccountId ?? '').trim();
  if (!externalAccountId || !/^ba_|^card_/.test(externalAccountId)) {
    throw new HttpsError('invalid-argument', 'A valid external account id is required.');
  }

  const stripe = getStripe();
  try {
    await (stripe.accounts.updateExternalAccount as unknown as Function)(
      accountId,
      externalAccountId,
      {
        default_for_currency: true,
      }
    );
  } catch (e) {
    mapStripeError('setRunnerPayoutPrimaryMethod', e);
  }
  return { ok: true };
}
