'use client';

import Link from 'next/link';
import { useEffect, useState } from 'react';
import {
  collection,
  collectionGroup,
  getDocs,
  onSnapshot,
  query,
  Timestamp,
  where,
} from 'firebase/firestore';
import { ArrowUpRight, BadgeCheck, BadgeX, CircleDollarSign, Package, Zap } from 'lucide-react';
import { COLLECTIONS } from '@roomdrop/shared';
import { useAuth } from '@/lib/authContext';
import { getDbClient } from '@/lib/firebaseClient';
import { LoadingSpinner } from '@/components/loading-spinner';
import { Button } from '@/components/ui/button';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';

type CourierDoc = Record<string, unknown> & { id: string };

const money = new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD' });
function centsToUsd(cents: number | undefined | null): string {
  if (typeof cents !== 'number' || !Number.isFinite(cents)) return '$0.00';
  return money.format(cents / 100);
}

const STATUS_LABELS: Record<string, string> = {
  number_assigned: 'Waiting for order',
  awaiting_order_text: 'Waiting for tracking',
  order_detected: 'Order detected',
  eta_received: 'ETA received',
  eta_updated: 'ETA updated',
  courier_assigned: 'Assigned to you',
  courier_heading_to_pickup: 'Heading to pick up',
  picked_up: 'Picked up',
  delivering: 'Delivering',
  delivered: 'Delivered',
  delayed: 'Delayed',
  canceled: 'Canceled',
  issue: 'Issue',
};

type ActiveRun = {
  orderId: string;
  status: string;
  merchantName?: string;
  dropBuildingLabel?: string;
  etaText?: string;
};

export default function RunnerOverviewPage() {
  const { user, loading } = useAuth();
  const [courier, setCourier] = useState<CourierDoc | null | undefined>(undefined);
  const [activeRun, setActiveRun] = useState<ActiveRun | null>(null);
  const [completedToday, setCompletedToday] = useState<number | null>(null);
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
    if (!courier) return;
    const ACTIVE_STATUSES = [
      'courier_assigned',
      'courier_heading_to_pickup',
      'picked_up',
      'delivering',
    ];
    const q = query(
      collectionGroup(db, COLLECTIONS.orders),
      where('assignedCourierId', '==', courier.id),
      where('status', 'in', ACTIVE_STATUSES)
    );
    return onSnapshot(q, (snap) => {
      if (snap.empty) {
        setActiveRun(null);
        return;
      }
      const d = snap.docs[0].data();
      setActiveRun({
        orderId: snap.docs[0].id,
        status: d.status as string,
        merchantName: d.merchantName as string | undefined,
        dropBuildingLabel: d.dropBuildingLabel as string | undefined,
        etaText: d.etaText as string | undefined,
      });
    });
  }, [courier, db]);

  useEffect(() => {
    if (!courier) return;
    const today = new Date();
    today.setHours(0, 0, 0, 0);
    const q = query(
      collectionGroup(db, COLLECTIONS.orders),
      where('assignedCourierId', '==', courier.id),
      where('status', '==', 'delivered'),
      where('updatedAt', '>=', Timestamp.fromDate(today))
    );
    void getDocs(q)
      .then((snap) => setCompletedToday(snap.size))
      .catch(() => setCompletedToday(null));
  }, [courier, db]);

  if (loading || courier === undefined) {
    return (
      <div className="flex min-h-[40vh] items-center justify-center">
        <LoadingSpinner />
      </div>
    );
  }

  if (!courier) {
    return (
      <div className="space-y-4">
        <h1 className="text-xl font-bold text-foreground">Runner Dashboard</h1>
        <p className="text-sm text-muted-foreground">
          No courier profile found linked to your account. Contact support if this is unexpected.
        </p>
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
  const onboardingStatus =
    typeof courier.connectOnboardingStatus === 'string'
      ? courier.connectOnboardingStatus
      : 'not_started';
  const active = courier.active === true;
  const banned = courier.runnerBanned === true || courier.runnerBanned === 'true';
  const displayName = typeof courier.displayName === 'string' ? courier.displayName : '';

  return (
    <div className="space-y-6 sm:space-y-8">
      <header>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">
          {displayName ? `Hey, ${displayName.split(' ')[0]}` : 'Runner Dashboard'}
        </h1>
        <p className="mt-1 text-sm text-muted-foreground">Your delivery overview and earnings.</p>
      </header>

      {banned && (
        <div className="rounded-lg border border-destructive/30 bg-destructive/10 px-4 py-3 text-sm text-destructive">
          Your runner access is currently suspended. Contact support for help.
        </div>
      )}

      <section aria-label="Current run">
        <Card>
          <CardHeader className="pb-3">
            <CardTitle className="flex items-center gap-2 text-base">
              <Package className="size-4" />
              Current Run
            </CardTitle>
          </CardHeader>
          <CardContent>
            {activeRun ? (
              <div className="space-y-2">
                <span className="inline-flex items-center gap-1.5 rounded-full bg-emerald-100 px-2.5 py-0.5 text-xs font-medium text-emerald-800 dark:bg-emerald-900/30 dark:text-emerald-300">
                  <Zap className="size-3" />
                  {STATUS_LABELS[activeRun.status] ?? activeRun.status}
                </span>
                {activeRun.merchantName && (
                  <p className="text-sm font-medium text-foreground">{activeRun.merchantName}</p>
                )}
                {activeRun.dropBuildingLabel && (
                  <p className="text-sm text-muted-foreground">
                    Dropping at: {activeRun.dropBuildingLabel}
                  </p>
                )}
                {activeRun.etaText && (
                  <p className="text-sm text-muted-foreground">ETA: {activeRun.etaText}</p>
                )}
              </div>
            ) : (
              <p className="text-sm text-muted-foreground">No active run right now.</p>
            )}
          </CardContent>
        </Card>
      </section>

      <section aria-label="Earnings">
        <Card>
          <CardHeader className="pb-3">
            <div className="flex items-start justify-between gap-3">
              <div>
                <CardTitle className="flex items-center gap-2 text-base">
                  <CircleDollarSign className="size-4" />
                  Earnings
                </CardTitle>
                <CardDescription>Your delivery earnings summary.</CardDescription>
              </div>
              <Button asChild size="sm" variant="outline" className="shrink-0 rounded-full">
                <Link href="/runner/earnings" className="inline-flex items-center gap-1">
                  Details
                  <ArrowUpRight className="size-3.5" />
                </Link>
              </Button>
            </div>
          </CardHeader>
          <CardContent>
            <div className="grid gap-3 sm:grid-cols-3">
              <div className="rounded-xl border border-border bg-muted/30 p-3">
                <p className="text-xs text-muted-foreground">Lifetime accrued</p>
                <p className="mt-1 text-2xl font-semibold tabular-nums text-foreground">
                  {centsToUsd(accrued)}
                </p>
              </div>
              <div className="rounded-xl border border-border bg-muted/30 p-3">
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
      </section>

      <section className="grid gap-4 sm:grid-cols-2" aria-label="Stats">
        <Card>
          <CardHeader className="pb-2">
            <CardTitle className="text-sm font-medium text-muted-foreground">
              Today&apos;s runs
            </CardTitle>
          </CardHeader>
          <CardContent>
            <p className="text-3xl font-semibold tabular-nums text-foreground">
              {completedToday === null ? '—' : completedToday}
            </p>
            <p className="mt-1 text-xs text-muted-foreground">Delivered today</p>
          </CardContent>
        </Card>

        <Card>
          <CardHeader className="pb-2">
            <CardTitle className="text-sm font-medium text-muted-foreground">
              Runner status
            </CardTitle>
          </CardHeader>
          <CardContent className="space-y-2">
            <div className="flex items-center gap-2 text-sm">
              {active ? (
                <BadgeCheck className="size-4 text-emerald-600 dark:text-emerald-400" />
              ) : (
                <BadgeX className="size-4 text-muted-foreground" />
              )}
              <span>{active ? 'Active' : 'Inactive'}</span>
            </div>
            <div className="flex items-center gap-2 text-sm">
              {payoutsEnabled ? (
                <BadgeCheck className="size-4 text-emerald-600 dark:text-emerald-400" />
              ) : (
                <BadgeX className="size-4 text-amber-600 dark:text-amber-400" />
              )}
              <span>Payouts {payoutsEnabled ? 'enabled' : 'not yet enabled'}</span>
            </div>
            {!payoutsEnabled && onboardingStatus !== 'complete' && (
              <p className="text-xs text-muted-foreground">
                Complete Stripe onboarding in the iOS app to enable payouts.
              </p>
            )}
          </CardContent>
        </Card>
      </section>

      <section className="grid gap-4 sm:grid-cols-2" aria-label="Quick links">
        <Card>
          <CardHeader className="pb-2">
            <CardTitle className="text-base">Run History</CardTitle>
            <CardDescription>View all your past deliveries.</CardDescription>
          </CardHeader>
          <CardContent>
            <Button asChild size="sm" className="rounded-full">
              <Link href="/runner/runs" className="inline-flex items-center gap-1">
                View runs
                <ArrowUpRight className="size-3.5" />
              </Link>
            </Button>
          </CardContent>
        </Card>

        <Card>
          <CardHeader className="pb-2">
            <CardTitle className="text-base">Earnings & Payouts</CardTitle>
            <CardDescription>Detailed breakdown and payout history.</CardDescription>
          </CardHeader>
          <CardContent>
            <Button asChild size="sm" className="rounded-full">
              <Link href="/runner/earnings" className="inline-flex items-center gap-1">
                View earnings
                <ArrowUpRight className="size-3.5" />
              </Link>
            </Button>
          </CardContent>
        </Card>
      </section>
    </div>
  );
}
