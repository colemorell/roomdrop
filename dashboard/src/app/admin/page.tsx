'use client';

import Link from 'next/link';
import { useEffect, useMemo, useState, useCallback } from 'react';
import {
  collection,
  collectionGroup,
  getDocs,
  orderBy,
  query,
  limit,
  where,
  documentId,
} from 'firebase/firestore';
import { COLLECTIONS, isTerminalStatus } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { getDbClient } from '@/lib/firebaseClient';
import { useVisibilitySnapshot } from '@/lib/useVisibilitySnapshot';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { cn } from '@/lib/utils';

type OrderRow = { id: string; data: OrderDoc };
type UserLite = { firstName?: string; lastName?: string; displayName?: string; phoneE164?: string };

function tsToDateString(ts: unknown): string {
  if (!ts || typeof ts !== 'object') return '';
  const t = ts as { toDate?: () => Date; toMillis?: () => number; seconds?: number };
  if (typeof t.toDate === 'function') {
    const d = t.toDate();
    return Number.isNaN(d.getTime()) ? '' : d.toLocaleDateString();
  }
  if (typeof t.toMillis === 'function') {
    const d = new Date(t.toMillis());
    return Number.isNaN(d.getTime()) ? '' : d.toLocaleDateString();
  }
  if (typeof t.seconds === 'number') {
    const d = new Date(t.seconds * 1000);
    return Number.isNaN(d.getTime()) ? '' : d.toLocaleDateString();
  }
  return '';
}

function normalize(s: string): string {
  return s.toLowerCase().trim();
}

function customerFirstName(u: UserLite | undefined): string {
  const f = u?.firstName?.trim();
  if (f) return f;
  const dn = u?.displayName?.trim();
  if (dn) return dn.split(/\s+/)[0] ?? 'Customer';
  return 'Customer';
}

type ListScope = 'active' | 'inactive';

export default function OrdersPage() {
  const [listScope, setListScope] = useState<ListScope>('active');
  const [search, setSearch] = useState('');
  const [usersById, setUsersById] = useState<Record<string, UserLite>>({});

  const ordersQuery = useCallback(
    () =>
      query(
        collectionGroup(getDbClient(), COLLECTIONS.orders),
        orderBy('updatedAt', 'desc'),
        limit(500)
      ),
    []
  );
  const mapOrders = useCallback((snap: { docs: Array<{ id: string; data: () => unknown }> }) => {
    const rows: OrderRow[] = [];
    snap.docs.forEach((d) => rows.push({ id: d.id, data: d.data() as OrderDoc }));
    return rows;
  }, []);
  const { data: orders, error: loadErr } = useVisibilitySnapshot<OrderRow>(
    ordersQuery,
    mapOrders,
    []
  );

  useEffect(() => {
    const ids = [...new Set(orders.map((o) => o.data.userId).filter((v): v is string => !!v))];
    if (ids.length === 0) {
      setUsersById({});
      return;
    }
    let cancelled = false;
    void (async () => {
      const next: Record<string, UserLite> = {};
      for (let i = 0; i < ids.length; i += 10) {
        const chunk = ids.slice(i, i + 10);
        const snap = await getDocs(
          query(collection(getDbClient(), COLLECTIONS.users), where(documentId(), 'in', chunk))
        );
        snap.forEach((d) => {
          next[d.id] = (d.data() ?? {}) as UserLite;
        });
      }
      if (!cancelled) setUsersById(next);
    })();
    return () => {
      cancelled = true;
    };
  }, [orders]);

  const ordersInScope = useMemo(() => {
    if (listScope === 'active') return orders.filter((r) => !isTerminalStatus(r.data.status));
    return orders.filter((r) => isTerminalStatus(r.data.status));
  }, [orders, listScope]);

  const filteredOrders = useMemo(() => {
    const q = normalize(search);
    if (!q) return ordersInScope;
    const tokens = q.split(/\s+/).filter(Boolean);
    const score = (o: OrderRow): number => {
      const u = o.data.userId ? usersById[o.data.userId] : undefined;
      const fullName = [u?.firstName?.trim(), u?.lastName?.trim()].filter(Boolean).join(' ');
      const hay = [
        o.id,
        o.data.status ?? '',
        o.data.userId ?? '',
        u?.phoneE164 ?? '',
        u?.displayName ?? '',
        fullName,
        customerFirstName(u),
        o.data.merchantName ?? '',
        o.data.etaText ?? '',
        tsToDateString((o.data as OrderDoc & { createdAt?: unknown }).createdAt),
        tsToDateString((o.data as OrderDoc & { updatedAt?: unknown }).updatedAt),
      ]
        .join(' ')
        .toLowerCase();
      let s = 0;
      for (const t of tokens) {
        if (hay.includes(t)) s += 1;
        if (o.id.toLowerCase().startsWith(t)) s += 2;
        if ((u?.phoneE164 ?? '').toLowerCase().includes(t)) s += 2;
        if (fullName.toLowerCase().includes(t)) s += 2;
      }
      return s;
    };
    return [...ordersInScope]
      .map((o) => ({ o, s: score(o) }))
      .filter((x) => x.s > 0)
      .sort((a, b) => b.s - a.s)
      .map((x) => x.o);
  }, [ordersInScope, search, usersById]);

  return (
    <div className="mx-auto w-full min-h-0 max-w-7xl space-y-6 text-left">
      <header className="text-left">
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">Orders</h1>
        <p className="mt-1 max-w-3xl text-sm text-muted-foreground">
          The 500 most recent orders, newest first. Open one for details and actions.
        </p>
      </header>

      {loadErr ? <p className="text-sm text-destructive">Orders could not be loaded.</p> : null}

      <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <div className="inline-flex rounded-full border border-border bg-muted/40 p-1">
          <Button
            type="button"
            variant={listScope === 'active' ? 'default' : 'ghost'}
            size="sm"
            className="rounded-full px-4"
            onClick={() => setListScope('active')}
          >
            Active
          </Button>
          <Button
            type="button"
            variant={listScope === 'inactive' ? 'default' : 'ghost'}
            size="sm"
            className="rounded-full px-4"
            onClick={() => setListScope('inactive')}
          >
            Inactive
          </Button>
        </div>
      </div>

      <div className="space-y-3">
        <Input
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          placeholder="Search by name, phone, order id, status, merchant…"
          className="h-11"
        />
        <p className="text-xs text-muted-foreground">
          Showing {filteredOrders.length} of {ordersInScope.length} {listScope} (loaded{' '}
          {orders.length} recent)
        </p>
      </div>

      <ul className="space-y-2">
        {filteredOrders.map((o) => {
          const u = o.data.userId ? usersById[o.data.userId] : undefined;
          const first = customerFirstName(u);
          return (
            <li key={o.id}>
              <Link
                href={`/admin/orders/${encodeURIComponent(o.id)}`}
                className={cn(
                  'block rounded-2xl border border-border bg-card p-4 text-left shadow-sm transition-colors',
                  'hover:bg-muted/40 active:bg-muted/60'
                )}
              >
                <div className="text-lg font-semibold leading-tight text-foreground">{first}</div>
                <div className="mt-1 text-sm text-muted-foreground">
                  {o.data.status}
                  <span className="mx-1.5 text-border">·</span>
                  <span className="font-mono text-xs">{o.id.slice(0, 10)}…</span>
                  {o.data.dropBuildingLabel ? (
                    <>
                      <span className="mx-1.5 text-border">·</span>
                      {o.data.dropBuildingLabel}
                    </>
                  ) : null}
                </div>
              </Link>
            </li>
          );
        })}
      </ul>

      {filteredOrders.length === 0 && !loadErr && (
        <p className="text-sm text-muted-foreground">
          No {listScope} orders match{search.trim() ? ' your search' : ''}.
        </p>
      )}
    </div>
  );
}
