'use client';

import Link from 'next/link';
import { useEffect, useMemo, useState } from 'react';
import { collection, onSnapshot, query, where } from 'firebase/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { getDbClient } from '@/lib/firebaseClient';
import { ChevronRight } from 'lucide-react';

type CourierLite = {
  userId?: string;
  displayName?: string;
  phoneE164?: string;
  active?: boolean;
  runnerBanned?: boolean;
  stripeAccountType?: string;
  stripePayoutsEnabled?: boolean;
  stripeConnectAccountId?: string;
};

type AssignmentLite = {
  courierId?: string;
  state?: string;
};

type UserLite = {
  firstName?: string;
  lastName?: string;
  displayName?: string;
  runnerBanned?: boolean;
};

export default function AdminRunnersPage() {
  const [couriers, setCouriers] = useState<Array<{ id: string; data: CourierLite }>>([]);
  const [assignments, setAssignments] = useState<Array<{ id: string; data: AssignmentLite }>>([]);
  const [usersById, setUsersById] = useState<Record<string, UserLite>>({});

  useEffect(() => {
    return onSnapshot(collection(getDbClient(), COLLECTIONS.couriers), (snap) => {
      const rows: Array<{ id: string; data: CourierLite }> = [];
      snap.forEach((d) => rows.push({ id: d.id, data: (d.data() ?? {}) as CourierLite }));
      rows.sort((a, b) =>
        (a.data.displayName ?? a.data.phoneE164 ?? a.id).localeCompare(
          b.data.displayName ?? b.data.phoneE164 ?? b.id
        )
      );
      setCouriers(rows);
    });
  }, []);

  useEffect(() => {
    const q = query(
      collection(getDbClient(), COLLECTIONS.assignments),
      where('state', '==', 'active')
    );
    return onSnapshot(q, (snap) => {
      const rows: Array<{ id: string; data: AssignmentLite }> = [];
      snap.forEach((d) => rows.push({ id: d.id, data: (d.data() ?? {}) as AssignmentLite }));
      setAssignments(rows);
    });
  }, []);

  useEffect(() => {
    const userIds = [
      ...new Set(couriers.map((c) => c.data.userId).filter((v): v is string => !!v)),
    ];
    if (userIds.length === 0) {
      setUsersById({});
      return;
    }
    const unsubs: Array<() => void> = [];
    const next: Record<string, UserLite> = {};
    for (let i = 0; i < userIds.length; i += 10) {
      const chunk = userIds.slice(i, i + 10);
      const q = query(collection(getDbClient(), COLLECTIONS.users), where('__name__', 'in', chunk));
      const unsub = onSnapshot(q, (snap) => {
        for (const d of snap.docs) {
          next[d.id] = (d.data() ?? {}) as UserLite;
        }
        setUsersById((prev) => ({ ...prev, ...next }));
      });
      unsubs.push(unsub);
    }
    return () => unsubs.forEach((u) => u());
  }, [couriers]);

  const activeCountByCourierId = useMemo(() => {
    const m = new Map<string, number>();
    for (const a of assignments) {
      if (!a.data.courierId) continue;
      m.set(a.data.courierId, (m.get(a.data.courierId) ?? 0) + 1);
    }
    return m;
  }, [assignments]);

  const isRunnerBanned = (c: { id: string; data: CourierLite }): boolean => {
    const uid = c.data.userId;
    if (c.data.runnerBanned === true) return true;
    if (uid && usersById[uid]?.runnerBanned === true) return true;
    return false;
  };

  const runnerLabel = (c: { id: string; data: CourierLite }): string => {
    const uid = c.data.userId;
    const u = uid ? usersById[uid] : undefined;
    const first = u?.firstName?.trim() ?? '';
    const last = u?.lastName?.trim() ?? '';
    const full = [first, last].filter(Boolean).join(' ');
    if (full) return full;
    if (u?.displayName?.trim()) return u.displayName.trim();
    if (c.data.displayName?.trim()) return c.data.displayName.trim();
    return c.id;
  };

  const stripeTypeLabel = (c: CourierLite): string => {
    const t = c.stripeAccountType;
    if (t === 'custom' || t === 'express') return t;
    if (c.stripeConnectAccountId?.startsWith('acct_')) return 'express';
    return '—';
  };

  return (
    <div className="mx-auto max-w-7xl space-y-4">
      <header>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">Runners</h1>
        <p className="mt-1 text-sm text-muted-foreground">
          Operational list — open a runner for full profile, Stripe Connect, and application
          details.
        </p>
      </header>

      <div className="overflow-x-auto rounded-xl border border-border bg-card">
        <table className="w-full text-left text-sm">
          <thead className="border-b border-border bg-muted/50 text-muted-foreground">
            <tr>
              <th className="px-3 py-2">Runner</th>
              <th className="px-3 py-2">Phone</th>
              <th className="px-3 py-2">Stripe</th>
              <th className="px-3 py-2">Payouts</th>
              <th className="px-3 py-2">Ban</th>
              <th className="px-3 py-2">Active runs</th>
              <th className="px-3 py-2 w-28" />
            </tr>
          </thead>
          <tbody>
            {couriers.map((c) => (
              <tr key={c.id} className="border-b border-border last:border-0">
                <td className="px-3 py-2">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="font-medium">{runnerLabel(c)}</span>
                    {isRunnerBanned(c) ? (
                      <span className="rounded-full bg-destructive/15 px-2 py-0.5 text-[11px] font-semibold uppercase tracking-wide text-destructive">
                        Banned
                      </span>
                    ) : null}
                  </div>
                  <div className="text-xs text-muted-foreground">{c.data.userId ?? '—'}</div>
                </td>
                <td className="px-3 py-2 font-mono text-xs">{c.data.phoneE164 ?? '—'}</td>
                <td className="px-3 py-2 text-xs">{stripeTypeLabel(c.data)}</td>
                <td className="px-3 py-2">{c.data.stripePayoutsEnabled === true ? 'On' : '—'}</td>
                <td className="px-3 py-2 text-muted-foreground">
                  {isRunnerBanned(c) ? 'Suspended' : '—'}
                </td>
                <td className="px-3 py-2">{activeCountByCourierId.get(c.id) ?? 0}</td>
                <td className="px-3 py-2 text-right">
                  <Link
                    href={`/admin/runners/${encodeURIComponent(c.id)}`}
                    className="inline-flex items-center gap-1 rounded-full border border-border bg-background px-2.5 py-1 text-xs font-medium text-foreground hover:bg-muted"
                  >
                    Manage
                    <ChevronRight className="size-3.5 opacity-70" />
                  </Link>
                </td>
              </tr>
            ))}
            {couriers.length === 0 && (
              <tr>
                <td className="px-3 py-6 text-muted-foreground" colSpan={8}>
                  No runners found.
                </td>
              </tr>
            )}
          </tbody>
        </table>
      </div>
    </div>
  );
}
