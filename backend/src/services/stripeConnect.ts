import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { HttpsError } from 'firebase-functions/v2/https';
import type Stripe from 'stripe';
import { COLLECTIONS } from '@roomdrop/shared';
import type {
  AdminSettingsDoc,
  CourierPayoutQueueDoc,
  OrderDoc,
  RunnerConnectOnboardingStatus,
} from '@roomdrop/shared';
import { db } from '../config';
import { userOrderRef } from '../firestore/userOrders';
import { getAdminSettings } from './adminSettings';
import { notifyRunnerStripePayoutsEnabled } from './push';
import { getStripe } from './stripeClient';
import { sendTipTransfer } from './tipTransfer';

const PAYOUT_QUEUE = 'payoutQueue';

export const RUNNER_RELEASE_HOLD_MS = 0;

export const MIN_RUNNER_BANK_PAYOUT_CENTS = 100;

export async function accrueRunnerDeliveryEarningsIfNeeded(
  courierDocId: string,
  orderId: string,
  runnerShareCents: number
): Promise<void> {
  if (runnerShareCents <= 0) return;
  const courierRef = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  const accrualRef = courierRef.collection(COLLECTIONS.deliveryEarningsAccruals).doc(orderId);
  await db.runTransaction(async (tx) => {
    const accSnap = await tx.get(accrualRef);
    if (accSnap.exists) return;
    tx.set(accrualRef, {
      runnerShareCents,
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.set(
      courierRef,
      {
        runnerAccruedFromDeliveriesCents: FieldValue.increment(runnerShareCents),
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  });
}

const DEFAULT_RUNNER_PAYOUT_STANDARD_CENTS = 300;

export function computeFixedRunnerPayout(
  capturedAmountCents: number,
  order: { rushBonusCents?: number },
  settings: Pick<AdminSettingsDoc, 'runnerPayoutStandardCents'>
): {
  runnerShareCents: number;
  platformShareCents: number;
  tier: 'standard';
} {
  const desired =
    (settings.runnerPayoutStandardCents ?? DEFAULT_RUNNER_PAYOUT_STANDARD_CENTS) +
    (order.rushBonusCents ?? 0);
  const runnerShareCents = Math.min(desired, capturedAmountCents);
  if (desired > capturedAmountCents) {
    console.warn('computeFixedRunnerPayout: runner share capped to capture', {
      desired,
      capturedAmountCents,
    });
  }
  const platformShareCents = Math.max(0, capturedAmountCents - runnerShareCents);
  return { runnerShareCents, platformShareCents, tier: 'standard' };
}

export async function isConnectPayoutsEnabled(): Promise<boolean> {
  if (process.env.ROOMDROP_CONNECT_PAYOUTS_ENABLED === 'true') {
    return true;
  }
  const s = await getAdminSettings();
  return s.features?.connectPayoutsEnabled === true;
}

export async function ensureExpressConnectedAccount(
  courierDocId: string,
  _firebaseUid: string
): Promise<string> {
  const ref = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  const snap = await ref.get();
  const existing = snap.data()?.stripeConnectAccountId as string | undefined;
  if (existing && typeof existing === 'string' && existing.startsWith('acct_')) {
    return existing;
  }

  throw new HttpsError(
    'failed-precondition',
    'Payout setup uses the in-app flow. Update RoomDrop to the latest version, then open Runs → Payouts.'
  );
}

export async function createRunnerAccountOnboardingLink(
  courierDocId: string,
  firebaseUid: string
): Promise<{ url: string }> {
  const stripe = getStripe();
  const accountId = await ensureExpressConnectedAccount(courierDocId, firebaseUid);
  const returnUrl =
    process.env.STRIPE_CONNECT_ACCOUNT_LINK_RETURN_URL?.trim() ||
    'https://roomdrop.example.com/runner/connect/return';
  const refreshUrl =
    process.env.STRIPE_CONNECT_ACCOUNT_LINK_REFRESH_URL?.trim() ||
    'https://roomdrop.example.com/runner/connect/refresh';

  const link = await stripe.accountLinks.create({
    account: accountId,
    refresh_url: refreshUrl,
    return_url: returnUrl,
    type: 'account_onboarding',
  });

  await db
    .collection(COLLECTIONS.couriers)
    .doc(courierDocId)
    .set(
      {
        connectOnboardingStatus: 'pending' as RunnerConnectOnboardingStatus,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

  return { url: link.url };
}

export async function syncConnectAccountToCourierDoc(accountId: string): Promise<void> {
  const stripe = getStripe();
  const account = await stripe.accounts.retrieve(accountId, {
    expand: ['external_accounts'],
  });

  const q = await db
    .collection(COLLECTIONS.couriers)
    .where('stripeConnectAccountId', '==', accountId)
    .limit(1)
    .get();

  if (q.empty) {
    console.warn('stripeConnect: no courier doc for account', accountId);
    return;
  }

  const docSnap = q.docs[0];
  const ref = docSnap.ref;
  const before = docSnap.data() ?? {};
  const prevPayoutsEnabled = before.stripePayoutsEnabled === true;

  const payoutsEnabled = account.payouts_enabled === true;
  const chargesEnabled = account.charges_enabled === true;
  const detailsSubmitted = account.details_submitted === true;
  const currentlyDue = account.requirements?.currently_due?.length ?? 0;
  const pastDue = (account.requirements?.past_due?.length ?? 0) > 0;

  let connectOnboardingStatus: RunnerConnectOnboardingStatus = 'pending';
  if (payoutsEnabled && detailsSubmitted) {
    connectOnboardingStatus = 'complete';
  } else if (account.requirements?.disabled_reason) {
    connectOnboardingStatus = 'restricted';
  }

  const acctType = account.type;
  let stripeAccountTypeFirestore: string | undefined;
  if (acctType === 'custom' || acctType === 'express') {
    stripeAccountTypeFirestore = acctType;
  } else if (acctType === 'none') {
    stripeAccountTypeFirestore = 'custom';
  }

  const primaryEa = (account.external_accounts?.data ?? [])[0] as
    Stripe.BankAccount | Stripe.Card | undefined;
  const primaryExternalAccountPayload = primaryEa
    ? {
        id: primaryEa.id,
        objectType: primaryEa.object,
        last4: primaryEa.last4 ?? '',
        bankName: (primaryEa as Stripe.BankAccount).bank_name ?? null,
        brand: (primaryEa as Stripe.Card).brand ?? null,
      }
    : FieldValue.delete();

  await ref.set(
    {
      stripeChargesEnabled: chargesEnabled,
      stripePayoutsEnabled: payoutsEnabled,
      stripeDetailsSubmitted: detailsSubmitted,
      stripeRequirementsPastDue: pastDue || currentlyDue > 0,
      connectOnboardingStatus,
      stripeConnectLastSyncedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
      ...(stripeAccountTypeFirestore ? { stripeAccountType: stripeAccountTypeFirestore } : {}),
      primaryExternalAccount: primaryExternalAccountPayload,
    },
    { merge: true }
  );

  if (payoutsEnabled && !prevPayoutsEnabled) {
    const uid =
      (typeof before.userId === 'string' && before.userId.length > 8 ? before.userId : null) ??
      (typeof account.metadata?.firebaseUid === 'string' && account.metadata.firebaseUid.length > 8
        ? account.metadata.firebaseUid
        : null);
    if (uid) {
      notifyRunnerStripePayoutsEnabled(uid).catch((err) => {
        console.error('syncConnectAccountToCourierDoc: notifyRunnerStripePayoutsEnabled', err);
      });
    }
  }

  if (payoutsEnabled) {
    await ensureManualPayoutSchedule(accountId);
    await processPayoutQueueForCourierDoc(ref.id);
  }
}

async function ensureManualPayoutSchedule(connectAccountId: string): Promise<void> {
  try {
    const stripe = getStripe();
    const acct = await stripe.accounts.retrieve(connectAccountId);
    const interval = acct.settings?.payouts?.schedule?.interval;
    if (interval === 'manual') return;
    await stripe.accounts.update(connectAccountId, {
      settings: {
        payouts: {
          schedule: {
            interval: 'manual',
          },
        },
      },
    });
  } catch (e) {
    console.error('stripeConnect: ensureManualPayoutSchedule', connectAccountId, e);
  }
}

async function finalizeAccrualAfterTransferPosted(
  courierDocId: string,
  orderId: string,
  runnerShareCents: number,
  transferId: string
): Promise<void> {
  const releaseAt = Timestamp.fromMillis(Date.now() + RUNNER_RELEASE_HOLD_MS);
  const accrualRef = db
    .collection(COLLECTIONS.couriers)
    .doc(courierDocId)
    .collection(COLLECTIONS.deliveryEarningsAccruals)
    .doc(orderId);
  const courierRef = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  await db.runTransaction(async (tx) => {
    tx.set(
      accrualRef,
      {
        stripeRunnerTransferId: transferId,
        transferPostedAt: FieldValue.serverTimestamp(),
        releaseAt,
        releaseStatus: 'pending',
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    tx.set(
      courierRef,
      {
        runnerPendingReleaseCents: FieldValue.increment(runnerShareCents),
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  });
}

async function processPayoutQueueForCourierDoc(courierDocId: string): Promise<void> {
  const queueRef = db.collection(COLLECTIONS.couriers).doc(courierDocId).collection(PAYOUT_QUEUE);
  const snap = await queueRef.get();
  for (const doc of snap.docs) {
    const data = doc.data() as CourierPayoutQueueDoc;
    const { customerUserId, runnerShareCents, platformShareCents } = data;
    const orderId = data.orderId ?? doc.id;
    try {
      if (data.type === 'tip') {
        if (await sendTipTransfer(customerUserId, orderId, courierDocId, runnerShareCents)) {
          await doc.ref.delete();
        }
        continue;
      }
      const ord = await userOrderRef(customerUserId, orderId).get();
      const ordData = ord.data() as
        { runnerPayoutTier?: string; stripeChargeId?: string } | undefined;
      const tier = (ordData?.runnerPayoutTier as 'standard' | 'rush' | undefined) ?? 'standard';
      const ch =
        typeof ordData?.stripeChargeId === 'string' && ordData.stripeChargeId.startsWith('ch_')
          ? ordData.stripeChargeId
          : null;
      await createRunnerTransferCore({
        orderUserId: customerUserId,
        orderId,
        courierDocId,
        runnerShareCents,
        platformShareCents,
        runnerPayoutTier: tier,
        sourceChargeId: ch,
      });
      await doc.ref.delete();
    } catch (e) {
      console.error('stripeConnect: payout queue item failed', orderId, e);
    }
  }
}

export type AllocateRunnerTransferParams = {
  orderUserId: string;
  orderId: string;
  order: OrderDoc & {
    stripePaymentIntentId?: string | null;
    paymentComped?: boolean;
    paymentAmountCents?: number;
  };
  courierDocId: string;
  stripeChargeId?: string | null;
};

export async function allocateRunnerTransferAfterCapture(
  params: AllocateRunnerTransferParams
): Promise<void> {
  if (!(await isConnectPayoutsEnabled())) {
    return;
  }

  const { orderUserId, orderId, order, courierDocId, stripeChargeId } = params;

  if (order.paymentComped === true) {
    return;
  }
  const piId = order.stripePaymentIntentId;
  if (!piId || typeof piId !== 'string') {
    return;
  }

  const amountCents = order.paymentAmountCents;
  if (typeof amountCents !== 'number' || amountCents <= 0) {
    console.warn('allocateRunnerTransferAfterCapture: bad paymentAmountCents', orderId);
    return;
  }

  const settings = await getAdminSettings();
  const { runnerShareCents, platformShareCents, tier } = computeFixedRunnerPayout(
    amountCents,
    order,
    settings
  );

  if (runnerShareCents <= 0) {
    return;
  }

  const totalRunnerCents = runnerShareCents;

  await accrueRunnerDeliveryEarningsIfNeeded(courierDocId, orderId, totalRunnerCents);

  const courierRef = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  const courierSnap = await courierRef.get();
  const courier = courierSnap.data() as
    | {
        stripeConnectAccountId?: string;
        stripePayoutsEnabled?: boolean;
      }
    | undefined;

  const accountId = courier?.stripeConnectAccountId;
  if (!accountId || courier?.stripePayoutsEnabled !== true) {
    await queuePayoutForCourier(
      courierDocId,
      orderUserId,
      orderId,
      totalRunnerCents,
      platformShareCents
    );
    await userOrderRef(orderUserId, orderId).set(
      {
        runnerShareCents: totalRunnerCents,
        platformShareCents,
        runnerPayoutTier: tier,
        runnerTransferStatus: 'pending_connect',
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    return;
  }

  await createRunnerTransferCore({
    orderUserId,
    orderId,
    courierDocId,
    runnerShareCents: totalRunnerCents,
    platformShareCents,
    runnerPayoutTier: tier,
    sourceChargeId:
      typeof stripeChargeId === 'string' && stripeChargeId.startsWith('ch_')
        ? stripeChargeId
        : null,
  });
}

async function queuePayoutForCourier(
  courierDocId: string,
  customerUserId: string,
  orderId: string,
  runnerShareCents: number,
  platformShareCents: number
): Promise<void> {
  const ref = db
    .collection(COLLECTIONS.couriers)
    .doc(courierDocId)
    .collection(PAYOUT_QUEUE)
    .doc(orderId);
  await ref.set({
    customerUserId,
    runnerShareCents,
    platformShareCents,
    createdAt: FieldValue.serverTimestamp(),
  });
}

async function createRunnerTransferCore(opts: {
  orderUserId: string;
  orderId: string;
  courierDocId: string;
  runnerShareCents: number;
  platformShareCents: number;
  runnerPayoutTier: 'standard' | 'rush';
  sourceChargeId?: string | null;
}): Promise<void> {
  const {
    orderUserId,
    orderId,
    courierDocId,
    runnerShareCents,
    platformShareCents,
    runnerPayoutTier,
    sourceChargeId,
  } = opts;

  const orderRef = userOrderRef(orderUserId, orderId);
  const snap = await orderRef.get();
  if (!snap.exists) {
    return;
  }
  const existing = snap.data() as { stripeRunnerTransferId?: string };
  if (existing.stripeRunnerTransferId && typeof existing.stripeRunnerTransferId === 'string') {
    return;
  }

  const courierSnap = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
  const accountId = courierSnap.data()?.stripeConnectAccountId as string | undefined;
  if (!accountId) {
    throw new Error('createRunnerTransferCore: missing stripeConnectAccountId');
  }

  const stripe = getStripe();
  const idempotencyKey = `transfer_order_${orderId}`;

  await orderRef.set(
    {
      runnerShareCents,
      platformShareCents,
      runnerPayoutTier,
      runnerTransferStatus: 'pending',
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  // Funded from the platform balance so the transfer does not wait for the charge to settle.
  const transferBody: Stripe.TransferCreateParams = {
    amount: runnerShareCents,
    currency: 'usd',
    destination: accountId,
    metadata: {
      orderId,
      orderUserId,
      courierDocId,
      ...(sourceChargeId ? { sourceChargeId } : {}),
    },
  };

  let transfer: Stripe.Response<Stripe.Transfer>;
  try {
    transfer = await stripe.transfers.create(transferBody, { idempotencyKey });
  } catch (e) {
    await orderRef.set(
      {
        runnerTransferStatus: 'failed',
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    throw e;
  }

  await orderRef.set(
    {
      stripeRunnerTransferId: transfer.id,
      runnerTransferStatus: 'posted',
      runnerTransferCreatedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  await db
    .collection(COLLECTIONS.couriers)
    .doc(courierDocId)
    .set(
      {
        runnerLifetimeEarningsCents: FieldValue.increment(runnerShareCents),
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

  await finalizeAccrualAfterTransferPosted(courierDocId, orderId, runnerShareCents, transfer.id);
}

export async function recordStripePayoutFromWebhook(
  stripeAccountId: string,
  payout: Stripe.Payout
): Promise<void> {
  const q = await db
    .collection(COLLECTIONS.couriers)
    .where('stripeConnectAccountId', '==', stripeAccountId)
    .limit(1)
    .get();
  if (q.empty) {
    console.warn('stripeConnect: payout webhook — no courier for account', stripeAccountId);
    return;
  }
  const courierRef = q.docs[0].ref;
  await courierRef
    .collection(COLLECTIONS.stripePayoutEvents)
    .doc(payout.id)
    .set(
      {
        amountCents: payout.amount,
        currency: payout.currency,
        status: payout.status ?? 'unknown',
        arrivalDate: typeof payout.arrival_date === 'number' ? payout.arrival_date : null,
        createdAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

  const st = payout.status ?? '';
  if (st === 'failed' || st === 'canceled') {
    const reqQ = await courierRef
      .collection(COLLECTIONS.runnerPayoutRequests)
      .where('stripePayoutId', '==', payout.id)
      .limit(1)
      .get();
    if (!reqQ.empty) {
      const reqDoc = reqQ.docs[0];
      const amt = reqDoc.data()?.amountCents;
      if (typeof amt === 'number' && amt > 0) {
        await db.runTransaction(async (tx) => {
          const current = await tx.get(reqDoc.ref);
          if (current.data()?.status === 'failed') return;
          tx.set(
            courierRef,
            {
              runnerWithdrawableCents: FieldValue.increment(amt),
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
          tx.set(
            reqDoc.ref,
            { status: 'failed', updatedAt: FieldValue.serverTimestamp() },
            { merge: true }
          );
        });
      }
    }
  }
}

export async function reconcileTransferFromStripeObject(transfer: Stripe.Transfer): Promise<void> {
  if (transfer.reversed !== true) {
    return;
  }
  const orderId = transfer.metadata?.orderId;
  const orderUserId = transfer.metadata?.orderUserId;
  const courierDocId = transfer.metadata?.courierDocId;
  if (!orderId || !orderUserId || typeof orderId !== 'string' || typeof orderUserId !== 'string') {
    return;
  }

  await userOrderRef(orderUserId, orderId).set(
    { runnerTransferStatus: 'reversed', updatedAt: FieldValue.serverTimestamp() },
    { merge: true }
  );

  if (!courierDocId || typeof courierDocId !== 'string') {
    console.warn(
      'reconcileTransferFromStripeObject: no courierDocId in metadata, skipping counter clawback',
      orderId
    );
    return;
  }

  const reversedAmount = transfer.amount;
  const courierRef = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  const accrualRef = courierRef.collection(COLLECTIONS.deliveryEarningsAccruals).doc(orderId);

  try {
    await db.runTransaction(async (tx) => {
      const accrualSnap = await tx.get(accrualRef);
      const releaseStatus = (accrualSnap.data() as { releaseStatus?: string } | undefined)
        ?.releaseStatus;

      if (releaseStatus === 'reversed') return;

      const balanceField =
        releaseStatus === 'released' ? 'runnerWithdrawableCents' : 'runnerPendingReleaseCents';

      tx.set(
        courierRef,
        {
          [balanceField]: FieldValue.increment(-reversedAmount),
          runnerAccruedFromDeliveriesCents: FieldValue.increment(-reversedAmount),
          runnerLifetimeEarningsCents: FieldValue.increment(-reversedAmount),
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );

      if (accrualSnap.exists) {
        tx.set(
          accrualRef,
          { releaseStatus: 'reversed', updatedAt: FieldValue.serverTimestamp() },
          { merge: true }
        );
      }
    });
  } catch (e) {
    console.error(
      'reconcileTransferFromStripeObject: counter clawback failed',
      courierDocId,
      orderId,
      e
    );
  }
}

export type LoyaltyCompRunnerTransferParams = {
  orderUserId: string;
  orderId: string;
  order: OrderDoc & { rushBonusCents?: number; loyaltyComped?: boolean };
  courierDocId: string;
};

export async function allocateLoyaltyCompRunnerTransfer(
  params: LoyaltyCompRunnerTransferParams
): Promise<void> {
  if (!(await isConnectPayoutsEnabled())) {
    return;
  }

  const { orderUserId, orderId, order, courierDocId } = params;

  const settings = await getAdminSettings();
  const standardCents = settings.runnerPayoutStandardCents ?? DEFAULT_RUNNER_PAYOUT_STANDARD_CENTS;
  const runnerShareCents = standardCents + (order.rushBonusCents ?? 0);
  const platformShareCents = 0;

  await accrueRunnerDeliveryEarningsIfNeeded(courierDocId, orderId, runnerShareCents);

  const courierRef = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  const courierSnap = await courierRef.get();
  const courier = courierSnap.data() as
    | {
        stripeConnectAccountId?: string;
        stripePayoutsEnabled?: boolean;
      }
    | undefined;

  const accountId = courier?.stripeConnectAccountId;
  if (!accountId || courier?.stripePayoutsEnabled !== true) {
    await queuePayoutForCourier(
      courierDocId,
      orderUserId,
      orderId,
      runnerShareCents,
      platformShareCents
    );
    await userOrderRef(orderUserId, orderId).set(
      {
        runnerShareCents,
        platformShareCents,
        runnerPayoutTier: 'standard',
        runnerTransferStatus: 'pending_connect',
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
    return;
  }

  await createRunnerTransferCore({
    orderUserId,
    orderId,
    courierDocId,
    runnerShareCents,
    platformShareCents,
    runnerPayoutTier: 'standard',
    sourceChargeId: null,
  });
}

export async function courierRequiresPayoutSetupToRun(
  courierDocId: string
): Promise<{ blocked: boolean; payoutsEnabled: boolean }> {
  const settings = await getAdminSettings();
  if (settings.features?.requireRunnerPayoutSetupToAcceptOrders !== true) {
    return { blocked: false, payoutsEnabled: true };
  }
  const snap = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
  const payoutsEnabled = snap.data()?.stripePayoutsEnabled === true;
  return { blocked: !payoutsEnabled, payoutsEnabled };
}
