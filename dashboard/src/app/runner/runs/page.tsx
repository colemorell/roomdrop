'use client';

import Link from 'next/link';
import { useEffect, useState } from 'react';
import {
  collection,
  collectionGroup,
  getDocs,
  limit,
  onSnapshot,
  orderBy,
  query,
  where,
} from 'firebase/firestore';
import { ArrowLeft, CheckCircle2, XCircle } from 'lucide-react';
import { COLLECTIONS } from '@roomdrop/shared';
import { useAuth } from '@/lib/authContext';
import { getDbClient } from '@/lib/firebaseClient';
import { LoadingSpinner } from '@/components/loading-spinner';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';

type CourierDoc = Record<string, unknown> & { id: string };

type RunRow = {
  id: string;
  status: string;
  merchantName?: string;
  dropBuildingLabel?: string;
  runnerShareCents?: number;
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

export default function RunnerRunsPage() {
  const { user, loading } = useAuth();
  const [courier, setCourier] = useState<CourierDoc | null | undefined>(undefined);
  const [runs, setRuns] = useState<RunRow[]>([]);
  const [loadingRuns, setLoadingRuns] = useState(true);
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
      setLoadingRuns(false);
      return;
    }
    setLoadingRuns(true);
    const q = query(
      collectionGroup(db, COLLECTIONS.orders),
      where('assignedCourierId', '==', courier.id),
      orderBy('updatedAt', 'desc'),
      limit(100)
    );
    void getDocs(q)
      .then((snap) => {
        setRuns(
          snap.docs.map((d) => {
            const data = d.data();
            return {
              id: d.id,
              status: data.status as string,
              merchantName: data.merchantName as string | undefined,
              dropBuildingLabel: data.dropBuildingLabel as string | undefined,
              runnerShareCents: data.runnerShareCents as number | undefined,
              runnerPayoutTier: data.runnerPayoutTier as string | undefined,
              createdAt: data.createdAt as RunRow['createdAt'],
              updatedAt: data.updatedAt as RunRow['updatedAt'],
            };
          })
        );
      })
      .catch(() => setRuns([]))
      .finally(() => setLoadingRuns(false));
  }, [courier, db]);

  if (loading || courier === undefined || loadingRuns) {
    return (
      <div className="flex min-h-[40vh] items-center justify-center">
        <LoadingSpinner />
      </div>
    );
  }

  const delivered = runs.filter((r) => r.status === 'delivered');
  const totalEarned = delivered.reduce((sum, r) => sum + (r.runnerShareCents ?? 0), 0);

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
          Run History
        </h1>
        <p className="mt-1 text-sm text-muted-foreground">All your assigned deliveries.</p>
      </div>

      <div className="grid gap-3 sm:grid-cols-3">
        <div className="rounded-xl border border-border bg-muted/30 p-3">
          <p className="text-xs text-muted-foreground">Total runs</p>
          <p className="mt-1 text-2xl font-semibold tabular-nums text-foreground">{runs.length}</p>
        </div>
        <div className="rounded-xl border border-border bg-muted/30 p-3">
          <p className="text-xs text-muted-foreground">Completed</p>
          <p className="mt-1 text-2xl font-semibold tabular-nums text-foreground">
            {delivered.length}
          </p>
        </div>
        <div className="rounded-xl border border-border bg-muted/30 p-3">
          <p className="text-xs text-muted-foreground">Total earned</p>
          <p className="mt-1 text-2xl font-semibold tabular-nums text-foreground">
            {centsToUsd(totalEarned)}
          </p>
        </div>
      </div>

      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base">All Runs</CardTitle>
          <CardDescription>Most recent first (last 100).</CardDescription>
        </CardHeader>
        <CardContent>
          {runs.length === 0 ? (
            <p className="text-sm text-muted-foreground">No runs found.</p>
          ) : (
            <div className="divide-y divide-border">
              {runs.map((r) => (
                <div key={r.id} className="flex items-start justify-between gap-3 py-3">
                  <div className="flex min-w-0 items-start gap-2.5">
                    {r.status === 'delivered' ? (
                      <CheckCircle2 className="mt-0.5 size-4 shrink-0 text-emerald-600 dark:text-emerald-400" />
                    ) : (
                      <XCircle className="mt-0.5 size-4 shrink-0 text-muted-foreground" />
                    )}
                    <div className="min-w-0">
                      <p className="truncate text-sm font-medium text-foreground">
                        {r.merchantName ?? 'Unknown merchant'}
                      </p>
                      {r.dropBuildingLabel && (
                        <p className="text-xs text-muted-foreground">{r.dropBuildingLabel}</p>
                      )}
                      <p className="text-xs text-muted-foreground">
                        {STATUS_LABELS[r.status] ?? r.status} · {fmtDate(r.updatedAt)}
                      </p>
                    </div>
                  </div>
                  {r.runnerShareCents != null && r.status === 'delivered' && (
                    <span className="shrink-0 text-sm font-semibold tabular-nums text-foreground">
                      {centsToUsd(r.runnerShareCents)}
                    </span>
                  )}
                </div>
              ))}
            </div>
          )}
        </CardContent>
      </Card>
    </div>
  );
}
