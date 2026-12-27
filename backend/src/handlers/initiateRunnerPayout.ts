import { FieldValue } from 'firebase-admin/firestore';
import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import type Stripe from 'stripe';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireCourier, resolveCourierDocId } from '../auth/verifyCourier';
import { db } from '../config';
import { notifyRunnerPayoutInitiated } from '../services/push';
import { getStripe } from '../services/stripeClient';
import { MIN_RUNNER_BANK_PAYOUT_CENTS } from '../services/stripeConnect';

export type InitiateRunnerPayoutResult = {
  stripePayoutId: string;
  status: string;
  method: string;
};

function mapStripeError(err: unknown): never {
  if (err instanceof HttpsError) throw err;
  console.error('initiateRunnerPayout: Stripe error', err);
  if (err instanceof Error) {
    const raw = err.message.trim();
    throw new HttpsError(
      'failed-precondition',
      raw.length > 0 && raw.length < 280 ? raw : 'Could not create payout. Try again.'
    );
  }
  throw new HttpsError('failed-precondition', 'Could not create payout. Try again.');
}

export async function initiateRunnerPayoutHandler(
  request: CallableRequest<{ amountCents?: unknown; clientRequestId?: unknown; instant?: unknown }>
): Promise<InitiateRunnerPayoutResult> {
  const uid = await requireCourier(request);
  let courierDocId: string;
  try {
    courierDocId = await resolveCourierDocId(uid);
  } catch {
    throw new HttpsError('failed-precondition', 'No courier profile.');
  }

  const amountRaw = request.data?.amountCents;
  const amountCents =
    typeof amountRaw === 'number' && Number.isFinite(amountRaw) ? Math.floor(amountRaw) : 0;
  const clientIdRaw = request.data?.clientRequestId;
  const clientRequestId =
    typeof clientIdRaw === 'string' && clientIdRaw.length >= 8 && clientIdRaw.length <= 128
      ? clientIdRaw
      : '';
  const instant = request.data?.instant === true;

  if (amountCents < MIN_RUNNER_BANK_PAYOUT_CENTS) {
    throw new HttpsError(
      'invalid-argument',
      `Minimum payout is $${(MIN_RUNNER_BANK_PAYOUT_CENTS / 100).toFixed(2)}.`
    );
  }
  if (!clientRequestId) {
    throw new HttpsError('invalid-argument', 'clientRequestId is required.');
  }

  const courierRef = db.collection(COLLECTIONS.couriers).doc(courierDocId);
  const snap = await courierRef.get();
  const data = snap.data();
  const accountId = data?.stripeConnectAccountId as string | undefined;
  const payoutsEnabled = data?.stripePayoutsEnabled === true;

  if (!accountId?.startsWith('acct_')) {
    throw new HttpsError('failed-precondition', 'Set up payouts first.');
  }
  if (!payoutsEnabled) {
    throw new HttpsError('failed-precondition', 'Stripe is still verifying your payout account.');
  }

  const requestRef = courierRef.collection(COLLECTIONS.runnerPayoutRequests).doc(clientRequestId);
  const existing = await requestRef.get();
  if (existing.exists) {
    const ex = existing.data() as { stripePayoutId?: string; status?: string; method?: string };
    if (typeof ex.stripePayoutId === 'string' && ex.stripePayoutId.startsWith('po_')) {
      return {
        stripePayoutId: ex.stripePayoutId,
        status: ex.status ?? 'duplicate',
        method: ex.method ?? 'standard',
      };
    }
    throw new HttpsError('already-exists', 'A payout with this request id is already in progress.');
  }

  let stripe: ReturnType<typeof getStripe>;
  try {
    stripe = getStripe();
  } catch (e) {
    console.error('initiateRunnerPayout: Stripe not configured', e);
    throw new HttpsError('failed-precondition', 'Payments not configured.');
  }

  try {
    await db.runTransaction(async (tx) => {
      const [c, priorRequest] = await Promise.all([tx.get(courierRef), tx.get(requestRef)]);
      if (priorRequest.exists) {
        throw new HttpsError(
          'already-exists',
          'A payout with this request id is already in progress.'
        );
      }
      const cdata = c.data() as { runnerWithdrawableCents?: number } | undefined;
      const avail =
        typeof cdata?.runnerWithdrawableCents === 'number' ? cdata.runnerWithdrawableCents : 0;
      if (avail < amountCents) {
        throw new Error('INSUFFICIENT_WITHDRAWABLE');
      }
      tx.set(
        courierRef,
        {
          runnerWithdrawableCents: FieldValue.increment(-amountCents),
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      tx.set(requestRef, {
        amountCents,
        status: 'processing',
        instant,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
  } catch (e) {
    if (e instanceof Error && e.message === 'INSUFFICIENT_WITHDRAWABLE') {
      throw new HttpsError(
        'failed-precondition',
        'That amount exceeds what you can cash out right now. Pending earnings unlock after a short hold.'
      );
    }
    throw e;
  }

  const idempotencyKey = `runner_payout_${courierDocId}_${clientRequestId}`;

  let payout: Stripe.Response<Stripe.Payout>;
  try {
    payout = await stripe.payouts.create(
      {
        amount: amountCents,
        currency: 'usd',
        ...(instant ? { method: 'instant' as const } : {}),
        metadata: {
          courierDocId,
          clientRequestId,
          firebaseUid: uid,
        },
      },
      { stripeAccount: accountId, idempotencyKey }
    );
  } catch (e) {
    await db.runTransaction(async (tx) => {
      tx.set(
        courierRef,
        {
          runnerWithdrawableCents: FieldValue.increment(amountCents),
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      tx.set(
        requestRef,
        { status: 'failed', updatedAt: FieldValue.serverTimestamp() },
        { merge: true }
      );
    });
    mapStripeError(e);
  }

  await requestRef.set(
    {
      stripePayoutId: payout.id,
      status: payout.status ?? 'pending',
      requestedMethod: instant ? 'instant' : 'standard',
      method: payout.method ?? (instant ? 'instant' : 'standard'),
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  await notifyRunnerPayoutInitiated({ runnerAuthUid: uid, amountCents, instant }).catch((err) => {
    console.error('initiateRunnerPayout: push notification failed', err);
  });

  return {
    stripePayoutId: payout.id,
    status: payout.status ?? 'pending',
    method: payout.method ?? (instant ? 'instant' : 'standard'),
  };
}
