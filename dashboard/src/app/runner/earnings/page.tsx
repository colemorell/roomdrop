'use client';

import Link from 'next/link';
import { useEffect, useState } from 'react';
import { collection, getDocs, limit, onSnapshot, orderBy, query, where } from 'firebase/firestore';
import { ArrowLeft, BadgeCheck, BadgeX } from 'lucide-react';
import { COLLECTIONS } from '@roomdrop/shared';
import { useAuth } from '@/lib/authContext';
import { getDbClient } from '@/lib/firebaseClient';
import { LoadingSpinner } from '@/components/loading-spinner';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';

type CourierDoc = Record<string, unknown> & { id: string };

type PayoutRequest = {
  id: string;
  amountCents?: number;
  status?: string;
  createdAt?: { toDate?: () => Date; seconds?: number };
};

type EarningsAccrual = {
  id: string;
  amountCents?: number;
  runnerShareCents?: number;
  createdAt?: { toDate?: () => Date; seconds?: number };
  orderId?: string;
  merchantName?: string;
};

const money = new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD' });
function centsToUsd(cents: number | undefined | null): string {
  if (typeof cents !== 'number' || !Number.isFinite(cents)) return '$0.00';
  return money.format(cents / 100);
}

function tsToDate(ts: unknown): Date | null {
  if (!ts || typeof ts !== 'object') return null;
  const t = ts as { toDate?: () => Date; seconds?: number };
  if (typeof t.toDate === 'function') return t.toDate();
  if (typeof t.seconds === 'number') return new Date(t.seconds * 1000);
  return null;
}

function fmtDate(ts: unknown): string {
  const d = tsToDate(ts);
  if (!d) return '—';
  return d.toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' });
}

const PAYOUT_STATUS_LABELS: Record<string, string> = {
  pending: 'Pending',
  processing: 'Processing',
  paid: 'Paid',
  failed: 'Failed',
  canceled: 'Canceled',
};

export default function RunnerEarningsPage() {
  const { user, loading } = useAuth();
  const [courier, setCourier] = useState<CourierDoc | null | undefined>(undefined);
  const [payouts, setPayouts] = useState<PayoutRequest[]>([]);
  const [accruals, setAccruals] = useState<EarningsAccrual[]>([]);
  const [loadingData, setLoadingData] = useState(true);
  const db = getDbClient();

  useEffect(() => {
    if (!user) return;
    const q = query(collection(db, COLLECTIONS.couriers), where('userId', '==', user.uid));
    return onSnapshot(q, (snap) => {
      if (snap.empty) {
        setCourier(null);
        return;
      }
      const d = snap.docs[0];
      setCourier({ id: d.id, ...d.data() } as CourierDoc);
    });
  }, [user, db]);

  useEffect(() => {
    if (!courier) {
      setLoadingData(false);
      return;
    }
    setLoadingData(true);
    async function load() {
      try {
        const payoutsRef = collection(
          db,
          COLLECTIONS.couriers,
          courier!.id,
          COLLECTIONS.runnerPayoutRequests
        );
        const payoutsQ = query(payoutsRef, orderBy('createdAt', 'desc'), limit(50));

        const accrualsRef = collection(
          db,
          COLLECTIONS.couriers,
          courier!.id,
          COLLECTIONS.deliveryEarningsAccruals
        );
        const accrualsQ = query(accrualsRef, orderBy('createdAt', 'desc'), limit(50));

        const [payoutsSnap, accrualsSnap] = await Promise.all([
          getDocs(payoutsQ).catch(() => null),
          getDocs(accrualsQ).catch(() => null),
        ]);

        setPayouts(
          (payoutsSnap?.docs ?? []).map((d) => ({
            id: d.id,
            ...(d.data() as Omit<PayoutRequest, 'id'>),
          }))
        );
        setAccruals(
          (accrualsSnap?.docs ?? []).map((d) => ({
            id: d.id,
            ...(d.data() as Omit<EarningsAccrual, 'id'>),
          }))
        );
      } finally {
        setLoadingData(false);
      }
    }
    void load();
  }, [courier, db]);

  if (loading || courier === undefined || loadingData) {
    return (
      <div className="flex min-h-[40vh] items-center justify-center">
        <LoadingSpinner />
      </div>
    );
  }

  if (!courier) {
    return (
      <div className="space-y-4">
        <Link
          href="/runner"
          className="inline-flex items-center gap-2 text-sm text-muted-foreground hover:text-foreground"
        >
          <ArrowLeft className="size-4" />
          Runner
        </Link>
        <p className="text-sm text-muted-foreground">No courier profile found.</p>
      </div>
    );
  }

  const accrued =
    typeof courier.runnerAccruedFromDeliveriesCents === 'number'
      ? courier.runnerAccruedFromDeliveriesCents
      : 0;
  const withdrawable =
    typeof courier.runnerWithdrawableCents === 'number' ? courier.runnerWithdrawableCents : 0;
  const pending =
    typeof courier.runnerPendingReleaseCents === 'number' ? courier.runnerPendingReleaseCents : 0;
  const payoutsEnabled = courier.stripePayoutsEnabled === true;
  const chargesEnabled = courier.stripeChargesEnabled === true;
  const onboardingStatus =
    typeof courier.connectOnboardingStatus === 'string'
      ? courier.connectOnboardingStatus
      : 'not_started';
  const accountId =
    typeof courier.stripeConnectAccountId === 'string' ? courier.stripeConnectAccountId : null;

  return (
    <div className="mx-auto max-w-3xl space-y-6 pb-16">
      <div>
        <Link
          href="/runner"
          className="mb-3 inline-flex items-center gap-2 text-sm text-muted-foreground hover:text-foreground"
        >
          <ArrowLeft className="size-4" />
          Runner
        </Link>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">
          Earnings & Payouts
        </h1>
        <p className="mt-1 text-sm text-muted-foreground">
          Your delivery earnings and payout history.
        </p>
      </div>

      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base">Balance</CardTitle>
          <CardDescription>Earnings accrued from completed deliveries.</CardDescription>
        </CardHeader>
        <CardContent>
          <div className="grid gap-3 sm:grid-cols-3">
            <div className="rounded-xl border border-border bg-muted/30 p-3">
              <p className="text-xs text-muted-foreground">Lifetime accrued</p>
              <p className="mt-1 text-2xl font-semibold tabular-nums text-foreground">
                {centsToUsd(accrued)}
              </p>
            </div>
            <div className="rounded-xl border border-border bg-emerald-50 dark:bg-emerald-950/20 p-3">
              <p className="text-xs text-muted-foreground">Withdrawable</p>
              <p className="mt-1 text-2xl font-semibold tabular-nums text-foreground">
                {centsToUsd(withdrawable)}
              </p>
            </div>
            <div className="rounded-xl border border-border bg-muted/30 p-3">
              <p className="text-xs text-muted-foreground">Pending release</p>
              <p className="mt-1 text-2xl font-semibold tabular-nums text-foreground">
                {centsToUsd(pending)}
              </p>
            </div>
          </div>
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base">Payout Account</CardTitle>
          <CardDescription>Your Stripe Connect status for receiving payouts.</CardDescription>
        </CardHeader>
        <CardContent className="space-y-3">
          <div className="grid gap-2 sm:grid-cols-2 text-sm">
            <div className="flex items-center gap-2">
              {payoutsEnabled ? (
                <BadgeCheck className="size-4 shrink-0 text-emerald-600 dark:text-emerald-400" />
              ) : (
                <BadgeX className="size-4 shrink-0 text-amber-600 dark:text-amber-400" />
              )}
              <span>Payouts {payoutsEnabled ? 'enabled' : 'not enabled'}</span>
            </div>
            <div className="flex items-center gap-2">
              {chargesEnabled ? (
                <BadgeCheck className="size-4 shrink-0 text-emerald-600 dark:text-emerald-400" />
              ) : (
                <BadgeX className="size-4 shrink-0 text-muted-foreground" />
              )}
              <span>Charges {chargesEnabled ? 'enabled' : 'not enabled'}</span>
            </div>
          </div>
          {accountId && (
            <p className="font-mono text-xs text-muted-foreground break-all">
              Account: {accountId}
            </p>
          )}
          {onboardingStatus !== 'complete' && !payoutsEnabled && (
            <p className="text-sm text-muted-foreground">
              Complete Stripe onboarding in the iOS app to enable payouts.
              {onboardingStatus !== 'not_started' && (
                <span className="ml-1 capitalize">Status: {onboardingStatus}</span>
              )}
            </p>
          )}
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base">Recent Delivery Earnings</CardTitle>
          <CardDescription>Earnings accrued per completed delivery (last 50).</CardDescription>
        </CardHeader>
        <CardContent>
          {accruals.length === 0 ? (
            <p className="text-sm text-muted-foreground">No delivery earnings recorded yet.</p>
          ) : (
            <div className="divide-y divide-border">
              {accruals.map((a) => (
                <div key={a.id} className="flex items-center justify-between py-2.5 text-sm">
                  <div>
                    <p className="font-medium text-foreground">Delivery {a.id.slice(-6)}</p>
                    <p className="text-xs text-muted-foreground">{fmtDate(a.createdAt)}</p>
                  </div>
                  <span className="font-semibold tabular-nums text-foreground">
                    {centsToUsd(a.runnerShareCents ?? a.amountCents)}
                  </span>
                </div>
              ))}
            </div>
          )}
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base">Payout History</CardTitle>
          <CardDescription>Your payout requests (last 50).</CardDescription>
        </CardHeader>
        <CardContent>
          {payouts.length === 0 ? (
            <p className="text-sm text-muted-foreground">No payout requests yet.</p>
          ) : (
            <div className="divide-y divide-border">
              {payouts.map((p) => (
                <div key={p.id} className="flex items-center justify-between py-2.5 text-sm">
                  <div>
                    <p className="font-medium text-foreground">
                      {PAYOUT_STATUS_LABELS[typeof p.status === 'string' ? p.status : ''] ??
                        p.status ??
                        '—'}
                    </p>
                    <p className="text-xs text-muted-foreground">{fmtDate(p.createdAt)}</p>
                  </div>
                  <span className="font-semibold tabular-nums text-foreground">
                    {centsToUsd(p.amountCents)}
                  </span>
                </div>
              ))}
            </div>
          )}
        </CardContent>
      </Card>
    </div>
  );
}
