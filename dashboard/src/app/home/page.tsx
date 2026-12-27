'use client';

import Link from 'next/link';
import { useEffect, useMemo, useState } from 'react';
import { useRouter } from 'next/navigation';
import { ArrowUpRight, CircleDollarSign, History, Package, Shield, User } from 'lucide-react';
import {
  Timestamp,
  collection,
  getCountFromServer,
  getDocs,
  query,
  where,
} from 'firebase/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { useAuth } from '@/lib/authContext';
import { LoadingSpinner } from '@/components/loading-spinner';
import { getDbClient } from '@/lib/firebaseClient';
import { Button } from '@/components/ui/button';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { LiveRunnersMap } from '@/components/live-runners-map';

function parseDateLike(input: unknown): Date | null {
  if (!input) return null;
  if (typeof input === 'object' && input !== null) {
    const withFns = input as { toDate?: () => Date; toMillis?: () => number };
    if (typeof withFns.toDate === 'function') {
      const d = withFns.toDate();
      return Number.isNaN(d.getTime()) ? null : d;
    }
    if (typeof withFns.toMillis === 'function') {
      const d = new Date(withFns.toMillis());
      return Number.isNaN(d.getTime()) ? null : d;
    }
  }
  if (typeof input === 'number') {
    const d = new Date(input);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  if (typeof input === 'string') {
    const d = new Date(input);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  return null;
}

type GrowthPoint = { label: string; value: number };

function dayKey(d: Date): string {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

function buildLast7DayBuckets(now: Date): { keys: string[]; labels: string[]; since: Date } {
  const keys: string[] = [];
  const labels: string[] = [];
  for (let i = 6; i >= 0; i--) {
    const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() - i);
    keys.push(dayKey(d));
    labels.push(
      d.toLocaleDateString(undefined, { weekday: 'short', month: 'numeric', day: 'numeric' })
    );
  }
  const since = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 6);
  return { keys, labels, since };
}

function SimpleGrowthChart({
  points,
  strokeClassName = 'text-primary',
  dotClassName = 'fill-primary',
}: {
  points: GrowthPoint[];
  strokeClassName?: string;
  dotClassName?: string;
}) {
  const w = 620;
  const h = 220;
  const padL = 28;
  const padR = 10;
  const padT = 14;
  const padB = 28;
  const max = Math.max(...points.map((p) => p.value), 1);
  const xStep = points.length > 1 ? (w - padL - padR) / (points.length - 1) : 1;
  const coords = points.map((p, i) => {
    const x = padL + i * xStep;
    const y = h - padB - (p.value / max) * (h - padT - padB);
    return { ...p, x, y };
  });
  const path = coords.map((c, i) => `${i === 0 ? 'M' : 'L'}${c.x},${c.y}`).join(' ');

  return (
    <svg viewBox={`0 0 ${w} ${h}`} className="h-52 w-full">
      <line
        x1={padL}
        y1={h - padB}
        x2={w - padR}
        y2={h - padB}
        stroke="currentColor"
        opacity="0.15"
      />
      <line x1={padL} y1={padT} x2={padL} y2={h - padB} stroke="currentColor" opacity="0.12" />
      <path
        d={path}
        fill="none"
        stroke="currentColor"
        strokeWidth={2.5}
        className={strokeClassName}
      />
      {coords.map((c, i) => (
        <circle key={`pt-${i}`} cx={c.x} cy={c.y} r={3.4} className={dotClassName} />
      ))}
      {coords.map((c, i) => (
        <text
          key={`lbl-${i}`}
          x={c.x}
          y={h - 8}
          textAnchor="middle"
          className="fill-muted-foreground text-[10px]"
        >
          {c.label}
        </text>
      ))}
      <text x={padL + 2} y={padT + 10} className="fill-muted-foreground text-[10px]">
        {max}
      </text>
    </svg>
  );
}

export default function HomePage() {
  const router = useRouter();
  const { user, role, staff, loading } = useAuth();
  const [totalUsers, setTotalUsers] = useState<number | null>(null);
  const [totalRunners, setTotalRunners] = useState<number | null>(null);
  const [userWeekPoints, setUserWeekPoints] = useState<GrowthPoint[]>([]);
  const [runnerWeekPoints, setRunnerWeekPoints] = useState<GrowthPoint[]>([]);
  const [overviewErr, setOverviewErr] = useState<string | null>(null);

  useEffect(() => {
    if (!loading && !user) {
      router.replace('/login');
    }
  }, [loading, user, router]);

  useEffect(() => {
    if (loading || !user || !(role === 'admin' || staff)) return;
    let cancelled = false;
    const db = getDbClient();
    void (async () => {
      try {
        const usersRef = collection(db, COLLECTIONS.users);
        const couriersRef = collection(db, COLLECTIONS.couriers);

        const now = new Date();
        const { keys: dayKeys, labels: dayLabels, since } = buildLast7DayBuckets(now);
        const sinceTs = Timestamp.fromDate(since);

        const [usersCountSnap, runnersCountSnap, usersSnap, couriersSnap] = await Promise.all([
          getCountFromServer(usersRef),
          getCountFromServer(couriersRef),
          getDocs(query(usersRef, where('createdAt', '>=', sinceTs))),
          getDocs(query(couriersRef, where('createdAt', '>=', sinceTs))),
        ]);

        if (cancelled) return;
        setTotalUsers(usersCountSnap.data().count);
        setTotalRunners(runnersCountSnap.data().count);

        const userDayCounts = new Map<string, number>(dayKeys.map((k) => [k, 0]));
        for (const d of usersSnap.docs) {
          const created = parseDateLike((d.data() as Record<string, unknown>).createdAt);
          if (!created) continue;
          const key = dayKey(created);
          if (userDayCounts.has(key)) userDayCounts.set(key, (userDayCounts.get(key) ?? 0) + 1);
        }
        setUserWeekPoints(
          dayKeys.map((k, i) => ({ label: dayLabels[i] ?? '', value: userDayCounts.get(k) ?? 0 }))
        );

        const runnerDayCounts = new Map<string, number>(dayKeys.map((k) => [k, 0]));
        for (const d of couriersSnap.docs) {
          const raw = d.data() as Record<string, unknown>;
          const t = parseDateLike(raw.createdAt);
          if (!t) continue;
          const key = dayKey(t);
          if (runnerDayCounts.has(key))
            runnerDayCounts.set(key, (runnerDayCounts.get(key) ?? 0) + 1);
        }
        setRunnerWeekPoints(
          dayKeys.map((k, i) => ({ label: dayLabels[i] ?? '', value: runnerDayCounts.get(k) ?? 0 }))
        );

        setOverviewErr(null);
      } catch (e: unknown) {
        if (cancelled) return;
        setOverviewErr(e instanceof Error ? e.message : 'Could not load overview stats');
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [loading, user, role, staff]);

  const canViewOverview = useMemo(() => role === 'admin' || staff, [role, staff]);

  if (loading || !user) {
    return (
      <div className="flex min-h-[40vh] items-center justify-center">
        <LoadingSpinner />
      </div>
    );
  }

  return (
    <div className="space-y-6 sm:space-y-8" data-roomdrop-app>
      <header>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">Welcome</h1>
        <p className="mt-1 text-sm text-muted-foreground">
          RoomDrop operations and delivery coordination.
        </p>
      </header>

      {canViewOverview && (
        <section aria-label="Overview">
          <Card>
            <CardHeader className="pb-2">
              <CardTitle className="text-base">Overview</CardTitle>
              <CardDescription>
                Users, runners, and new signups vs new runners — last 7 days.
              </CardDescription>
            </CardHeader>
            <CardContent className="space-y-4">
              <div className="grid gap-3 sm:grid-cols-2">
                <div className="rounded-xl border border-border bg-muted/30 p-3">
                  <p className="text-xs text-muted-foreground">Total users</p>
                  <p className="mt-1 text-2xl font-semibold text-foreground">
                    {totalUsers === null ? '—' : totalUsers.toLocaleString()}
                  </p>
                </div>
                <div className="rounded-xl border border-border bg-muted/30 p-3">
                  <p className="text-xs text-muted-foreground">Total runners</p>
                  <p className="mt-1 text-2xl font-semibold text-foreground">
                    {totalRunners === null ? '—' : totalRunners.toLocaleString()}
                  </p>
                </div>
              </div>
              {userWeekPoints.length > 0 ? (
                <div className="grid gap-4 lg:grid-cols-2">
                  <div className="rounded-xl border border-border bg-background p-2">
                    <p className="mb-1 px-1 text-xs font-medium text-muted-foreground">
                      New users by day
                    </p>
                    <p className="mb-2 px-1 text-[11px] text-muted-foreground/90">
                      New signups per day, last 7 days
                    </p>
                    <SimpleGrowthChart points={userWeekPoints} />
                  </div>
                  <div className="rounded-xl border border-border bg-background p-2">
                    <p className="mb-1 px-1 text-xs font-medium text-muted-foreground">
                      New runners by day
                    </p>
                    <p className="mb-2 px-1 text-[11px] text-muted-foreground/90">
                      New runners per day, last 7 days
                    </p>
                    {runnerWeekPoints.length > 0 ? (
                      <SimpleGrowthChart
                        points={runnerWeekPoints}
                        strokeClassName="text-emerald-600 dark:text-emerald-400"
                        dotClassName="fill-emerald-600 dark:fill-emerald-400"
                      />
                    ) : (
                      <p className="px-1 py-8 text-sm text-muted-foreground">No runner data.</p>
                    )}
                  </div>
                </div>
              ) : (
                <p className="text-sm text-muted-foreground">No growth data yet.</p>
              )}
              {overviewErr ? <p className="text-sm text-destructive">{overviewErr}</p> : null}
            </CardContent>
          </Card>
        </section>
      )}

      {canViewOverview && (
        <section aria-label="Live runners map">
          <Card>
            <CardHeader className="pb-2">
              <CardTitle className="text-base">Runner locations</CardTitle>
              <CardDescription>
                Runners with an active assignment (updates about every 5 seconds).
              </CardDescription>
            </CardHeader>
            <CardContent>
              <LiveRunnersMap />
            </CardContent>
          </Card>
        </section>
      )}

      {(role === 'admin' || staff) && (
        <section className="grid gap-4 sm:grid-cols-2" aria-label="Quick access">
          <Card>
            <CardHeader className="pb-2">
              <CardTitle className="flex items-center gap-2 text-base">
                <Shield className="size-4" />
                Admin
              </CardTitle>
              <CardDescription>Active orders, couriers, and manual status.</CardDescription>
            </CardHeader>
            <CardContent>
              <Button asChild size="sm" className="rounded-full btn-cta">
                <Link href="/admin" className="inline-flex items-center gap-1">
                  Open admin
                  <ArrowUpRight className="size-3.5" />
                </Link>
              </Button>
            </CardContent>
          </Card>
        </section>
      )}

      {role === 'courier' && (
        <section className="grid gap-4 sm:grid-cols-3" aria-label="Runner quick access">
          <Card>
            <CardHeader className="pb-2">
              <CardTitle className="flex items-center gap-2 text-base">
                <Package className="size-4" />
                My Runs
              </CardTitle>
              <CardDescription>Current assignment and delivery status.</CardDescription>
            </CardHeader>
            <CardContent>
              <Button asChild size="sm" className="rounded-full btn-cta">
                <Link href="/runner" className="inline-flex items-center gap-1">
                  Runner dashboard
                  <ArrowUpRight className="size-3.5" />
                </Link>
              </Button>
            </CardContent>
          </Card>
          <Card>
            <CardHeader className="pb-2">
              <CardTitle className="flex items-center gap-2 text-base">
                <CircleDollarSign className="size-4" />
                Earnings
              </CardTitle>
              <CardDescription>Your delivery earnings and payout history.</CardDescription>
            </CardHeader>
            <CardContent>
              <Button asChild size="sm" variant="outline" className="rounded-full">
                <Link href="/runner/earnings" className="inline-flex items-center gap-1">
                  View earnings
                  <ArrowUpRight className="size-3.5" />
                </Link>
              </Button>
            </CardContent>
          </Card>
          <Card>
            <CardHeader className="pb-2">
              <CardTitle className="flex items-center gap-2 text-base">
                <History className="size-4" />
                Run History
              </CardTitle>
              <CardDescription>All past deliveries you&apos;ve completed.</CardDescription>
            </CardHeader>
            <CardContent>
              <Button asChild size="sm" variant="outline" className="rounded-full">
                <Link href="/runner/runs" className="inline-flex items-center gap-1">
                  View history
                  <ArrowUpRight className="size-3.5" />
                </Link>
              </Button>
            </CardContent>
          </Card>
        </section>
      )}

      {role === 'user' && !staff && (
        <section className="grid gap-4 sm:grid-cols-2" aria-label="User quick access">
          <Card>
            <CardHeader className="pb-2">
              <CardTitle className="flex items-center gap-2 text-base">
                <User className="size-4" />
                My Account
              </CardTitle>
              <CardDescription>Your profile, loyalty points, and rewards.</CardDescription>
            </CardHeader>
            <CardContent>
              <Button asChild size="sm" className="rounded-full btn-cta">
                <Link href="/account" className="inline-flex items-center gap-1">
                  View account
                  <ArrowUpRight className="size-3.5" />
                </Link>
              </Button>
            </CardContent>
          </Card>
          <Card>
            <CardHeader className="pb-2">
              <CardTitle className="flex items-center gap-2 text-base">
                <Package className="size-4" />
                My Drops
              </CardTitle>
              <CardDescription>Track current and past deliveries.</CardDescription>
            </CardHeader>
            <CardContent>
              <Button asChild size="sm" variant="outline" className="rounded-full">
                <Link href="/account/drops" className="inline-flex items-center gap-1">
                  View drops
                  <ArrowUpRight className="size-3.5" />
                </Link>
              </Button>
            </CardContent>
          </Card>
        </section>
      )}
    </div>
  );
}
