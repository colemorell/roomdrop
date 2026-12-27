'use client';

import Link from 'next/link';
import { useEffect, useState } from 'react';
import { collection, limit, onSnapshot, orderBy, query } from 'firebase/firestore';
import { ArrowLeft, CheckCircle2, Clock, XCircle } from 'lucide-react';
import { COLLECTIONS } from '@roomdrop/shared';
import { useAuth } from '@/lib/authContext';
import { getDbClient } from '@/lib/firebaseClient';
import { LoadingSpinner } from '@/components/loading-spinner';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';

type OrderRow = {
  id: string;
  status: string;
  merchantName?: string;
  dropBuildingLabel?: string;
  paymentAmountCents?: number;
  paymentComped?: boolean;
  loyaltyComped?: boolean;
  assignedCourierDisplayName?: string;
  etaText?: string;
  createdAt?: { toDate?: () => Date; seconds?: number };
  updatedAt?: { toDate?: () => Date; seconds?: number };
};

const money = new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD' });
function centsToUsd(cents: number | undefined | null): string {
  if (typeof cents !== 'number' || !Number.isFinite(cents)) return '—';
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

const ACTIVE_STATUSES = new Set([
  'number_assigned',
  'awaiting_order_text',
  'order_detected',
  'eta_received',
  'eta_updated',
  'courier_assigned',
  'courier_heading_to_pickup',
  'picked_up',
  'delivering',
  'delayed',
]);

const STATUS_LABELS: Record<string, string> = {
  number_assigned: 'Setting up',
  awaiting_order_text: 'Waiting for tracking',
  order_detected: 'Order placed',
  eta_received: 'On the way',
  eta_updated: 'On the way',
  courier_assigned: 'Runner assigned',
  courier_heading_to_pickup: 'Runner heading to pick up',
  picked_up: 'Picked up',
  delivering: 'Out for delivery',
  delivered: 'Delivered',
  delayed: 'Delayed',
  canceled: 'Canceled',
  issue: 'Issue',
};

function StatusIcon({ status }: { status: string }) {
  if (status === 'delivered')
    return <CheckCircle2 className="size-4 shrink-0 text-emerald-600 dark:text-emerald-400" />;
  if (status === 'canceled') return <XCircle className="size-4 shrink-0 text-muted-foreground" />;
  if (ACTIVE_STATUSES.has(status)) return <Clock className="size-4 shrink-0 text-blue-500" />;
  return <XCircle className="size-4 shrink-0 text-muted-foreground" />;
}

export default function AccountDropsPage() {
  const { user, loading } = useAuth();
  const [orders, setOrders] = useState<OrderRow[]>([]);
  const [loadingOrders, setLoadingOrders] = useState(true);
  const db = getDbClient();

  useEffect(() => {
    if (!user) return;
    setLoadingOrders(true);
    const q = query(
      collection(db, COLLECTIONS.users, user.uid, COLLECTIONS.orders),
      orderBy('createdAt', 'desc'),
      limit(100)
    );
    const unsub = onSnapshot(
      q,
      (snap) => {
        setOrders(
          snap.docs.map((d) => {
            const data = d.data();
            return {
              id: d.id,
              status: data.status as string,
              merchantName: data.merchantName as string | undefined,
              dropBuildingLabel: data.dropBuildingLabel as string | undefined,
              paymentAmountCents: data.paymentAmountCents as number | undefined,
              paymentComped: data.paymentComped as boolean | undefined,
              loyaltyComped: data.loyaltyComped as boolean | undefined,
              assignedCourierDisplayName: data.assignedCourierDisplayName as string | undefined,
              etaText: data.etaText as string | undefined,
              createdAt: data.createdAt as OrderRow['createdAt'],
              updatedAt: data.updatedAt as OrderRow['updatedAt'],
            };
          })
        );
        setLoadingOrders(false);
      },
      () => setLoadingOrders(false)
    );
    return unsub;
  }, [user, db]);

  if (loading || !user || loadingOrders) {
    return (
      <div className="flex min-h-[40vh] items-center justify-center">
        <LoadingSpinner />
      </div>
    );
  }

  const active = orders.filter((o) => ACTIVE_STATUSES.has(o.status));
  const past = orders.filter((o) => !ACTIVE_STATUSES.has(o.status));

  return (
    <div className="mx-auto max-w-2xl space-y-6 pb-16">
      <div>
        <Link
          href="/account"
          className="mb-3 inline-flex items-center gap-2 text-sm text-muted-foreground hover:text-foreground"
        >
          <ArrowLeft className="size-4" />
          Account
        </Link>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">My Drops</h1>
        <p className="mt-1 text-sm text-muted-foreground">Your delivery history.</p>
      </div>

      {active.length > 0 && (
        <Card>
          <CardHeader className="pb-3">
            <CardTitle className="text-base">Active</CardTitle>
            <CardDescription>Drops currently in progress.</CardDescription>
          </CardHeader>
          <CardContent>
            <div className="divide-y divide-border">
              {active.map((o) => (
                <div key={o.id} className="flex items-start justify-between gap-3 py-3">
                  <div className="flex min-w-0 items-start gap-2.5">
                    <StatusIcon status={o.status} />
                    <div className="min-w-0">
                      <p className="truncate text-sm font-medium text-foreground">
                        {o.merchantName ?? 'Your drop'}
                      </p>
                      <p className="text-xs text-muted-foreground">
                        {STATUS_LABELS[o.status] ?? o.status}
                      </p>
                      {o.assignedCourierDisplayName && (
                        <p className="text-xs text-muted-foreground">
                          Runner: {o.assignedCourierDisplayName}
                        </p>
                      )}
                      {o.etaText && (
                        <p className="text-xs text-muted-foreground">ETA: {o.etaText}</p>
                      )}
                      {o.dropBuildingLabel && (
                        <p className="text-xs text-muted-foreground">To: {o.dropBuildingLabel}</p>
                      )}
                    </div>
                  </div>
                  {o.paymentComped || o.loyaltyComped ? (
                    <span className="shrink-0 rounded-full bg-emerald-100 px-2 py-0.5 text-xs font-medium text-emerald-800 dark:bg-emerald-900/30 dark:text-emerald-300">
                      Free
                    </span>
                  ) : o.paymentAmountCents != null ? (
                    <span className="shrink-0 text-sm font-semibold tabular-nums text-foreground">
                      {centsToUsd(o.paymentAmountCents)}
                    </span>
                  ) : null}
                </div>
              ))}
            </div>
          </CardContent>
        </Card>
      )}

      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base">History</CardTitle>
          <CardDescription>
            {past.length === 0
              ? 'No completed drops yet.'
              : `${past.length} past drop${past.length === 1 ? '' : 's'}.`}
          </CardDescription>
        </CardHeader>
        <CardContent>
          {past.length === 0 ? (
            <p className="text-sm text-muted-foreground">
              {active.length === 0 ? "You haven't placed any drops yet." : 'No past drops yet.'}
            </p>
          ) : (
            <div className="divide-y divide-border">
              {past.map((o) => (
                <div key={o.id} className="flex items-start justify-between gap-3 py-3">
                  <div className="flex min-w-0 items-start gap-2.5">
                    <StatusIcon status={o.status} />
                    <div className="min-w-0">
                      <p className="truncate text-sm font-medium text-foreground">
                        {o.merchantName ?? 'Your drop'}
                      </p>
                      <p className="text-xs text-muted-foreground">
                        {STATUS_LABELS[o.status] ?? o.status} ·{' '}
                        {fmtDate(o.updatedAt ?? o.createdAt)}
                      </p>
                      {o.dropBuildingLabel && (
                        <p className="text-xs text-muted-foreground">{o.dropBuildingLabel}</p>
                      )}
                    </div>
                  </div>
                  {o.paymentComped || o.loyaltyComped ? (
                    <span className="shrink-0 rounded-full bg-emerald-100 px-2 py-0.5 text-xs font-medium text-emerald-800 dark:bg-emerald-900/30 dark:text-emerald-300">
                      Free
                    </span>
                  ) : o.paymentAmountCents != null ? (
                    <span className="shrink-0 text-sm font-semibold tabular-nums text-foreground">
                      {centsToUsd(o.paymentAmountCents)}
                    </span>
                  ) : null}
                </div>
              ))}
            </div>
          )}
        </CardContent>
      </Card>
    </div>
  );
}
