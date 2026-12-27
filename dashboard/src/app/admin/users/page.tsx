'use client';

import Link from 'next/link';
import { useEffect, useMemo, useState } from 'react';
import { collection, onSnapshot, orderBy, query } from 'firebase/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { getDbClient } from '@/lib/firebaseClient';
import { Input } from '@/components/ui/input';
import { cn } from '@/lib/utils';
import { ChevronRight, Crown, Gift } from 'lucide-react';

type UserRow = {
  uid: string;
  firstName?: string;
  lastName?: string;
  displayName?: string;
  phoneE164?: string;
  role?: string;
  accountState?: string;
  loyalty?: {
    points?: number;
    lifetimePoints?: number;
    vipStatus?: boolean;
    freeOrdersAvailable?: number;
  };
  createdAt?: { toDate?: () => Date; seconds?: number };
};

function normalize(s: string) {
  return s.toLowerCase().trim();
}

function resolveDisplayName(u: UserRow): string {
  const first = u.firstName?.trim() ?? '';
  const last = u.lastName?.trim() ?? '';
  const full = [first, last].filter(Boolean).join(' ');
  if (full) return full;
  if (u.displayName?.trim()) return u.displayName.trim();
  return u.phoneE164 ?? u.uid;
}

function tsToDate(ts: unknown): Date | null {
  if (!ts || typeof ts !== 'object') return null;
  const t = ts as { toDate?: () => Date; seconds?: number };
  if (typeof t.toDate === 'function') return t.toDate();
  if (typeof t.seconds === 'number') return new Date(t.seconds * 1000);
  return null;
}

export default function AdminUsersPage() {
  const [users, setUsers] = useState<UserRow[]>([]);
  const [search, setSearch] = useState('');

  useEffect(() => {
    const q = query(collection(getDbClient(), COLLECTIONS.users), orderBy('createdAt', 'desc'));
    return onSnapshot(q, (snap) => {
      const rows: UserRow[] = [];
      snap.forEach((d) => rows.push({ uid: d.id, ...(d.data() as Omit<UserRow, 'uid'>) }));
      setUsers(rows);
    });
  }, []);

  const filtered = useMemo(() => {
    if (!search.trim()) return users;
    const q = normalize(search);
    return users.filter((u) => {
      const full = normalize(resolveDisplayName(u));
      const first = normalize(u.firstName ?? '');
      const last = normalize(u.lastName ?? '');
      const phone = normalize(u.phoneE164 ?? '');
      const uid = normalize(u.uid);
      return (
        full.includes(q) ||
        first.includes(q) ||
        last.includes(q) ||
        phone.includes(q) ||
        uid.includes(q)
      );
    });
  }, [users, search]);

  return (
    <div className="mx-auto w-full min-h-0 max-w-7xl space-y-6 text-left">
      <header>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">Users</h1>
        <p className="mt-1 max-w-3xl text-sm text-muted-foreground">
          Search by name, phone, or UID. Open a user for orders and loyalty.
        </p>
      </header>

      <Input
        className="max-w-sm"
        placeholder="Search name, phone, or UID…"
        value={search}
        onChange={(e) => setSearch(e.target.value)}
      />

      <div className="space-y-2">
        {filtered.map((u) => {
          const pts = u.loyalty?.points ?? 0;
          const vip = u.loyalty?.vipStatus === true;
          const freeOrders = u.loyalty?.freeOrdersAvailable ?? 0;
          const createdDate = tsToDate(u.createdAt);

          return (
            <Link
              key={u.uid}
              href={`/admin/users/${u.uid}`}
              className={cn(
                'flex items-center gap-4 rounded-xl border border-border bg-card p-4 transition-colors',
                'hover:bg-muted/50'
              )}
            >
              <div className="flex-1 min-w-0">
                <div className="flex items-center gap-2 flex-wrap">
                  <span className="text-sm font-semibold text-foreground">
                    {resolveDisplayName(u)}
                  </span>
                  {vip && (
                    <span className="inline-flex items-center gap-1 rounded-full bg-primary px-2 py-0.5 text-xs font-semibold text-primary-foreground">
                      <Crown className="h-3 w-3" aria-hidden /> VIP
                    </span>
                  )}
                  {freeOrders > 0 && (
                    <span className="inline-flex items-center gap-1 rounded-full bg-green-600 px-2 py-0.5 text-xs font-semibold text-white">
                      <Gift className="h-3 w-3" aria-hidden /> {freeOrders} free
                    </span>
                  )}
                  {u.role && u.role !== 'user' && (
                    <span className="rounded-md border border-border px-1.5 py-0.5 text-xs text-muted-foreground">
                      {u.role}
                    </span>
                  )}
                </div>
                <div className="mt-0.5 space-x-2 text-xs text-muted-foreground">
                  {u.phoneE164 && <span>{u.phoneE164}</span>}
                  <span className="text-muted-foreground/40">·</span>
                  <span>{pts} pts</span>
                  {createdDate && (
                    <>
                      <span className="text-muted-foreground/40">·</span>
                      <span>Joined {createdDate.toLocaleDateString()}</span>
                    </>
                  )}
                </div>
              </div>
              <ChevronRight className="h-4 w-4 shrink-0 text-muted-foreground" aria-hidden />
            </Link>
          );
        })}

        {filtered.length === 0 && (
          <p className="py-8 text-center text-sm text-muted-foreground">No users found.</p>
        )}
      </div>
    </div>
  );
}
