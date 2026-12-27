'use client';

import Link from 'next/link';
import { useEffect, useState } from 'react';
import { doc, onSnapshot } from 'firebase/firestore';
import { ArrowUpRight, Crown, Package, Star } from 'lucide-react';
import { COLLECTIONS } from '@roomdrop/shared';
import { useAuth } from '@/lib/authContext';
import { getDbClient } from '@/lib/firebaseClient';
import { LoadingSpinner } from '@/components/loading-spinner';
import { Button } from '@/components/ui/button';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';

type UserDoc = Record<string, unknown>;

type Loyalty = {
  points: number;
  lifetimePoints: number;
  vipStatus: boolean;
  freeOrdersAvailable: number;
  vipExpiresAt?: { toDate?: () => Date; seconds?: number } | null;
};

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

export default function AccountPage() {
  const { user, loading } = useAuth();
  const [userData, setUserData] = useState<UserDoc | null>(null);
  const db = getDbClient();

  useEffect(() => {
    if (!user) return;
    return onSnapshot(doc(db, COLLECTIONS.users, user.uid), (snap) => {
      setUserData(snap.exists() ? (snap.data() as UserDoc) : null);
    });
  }, [user, db]);

  if (loading || !user) {
    return (
      <div className="flex min-h-[40vh] items-center justify-center">
        <LoadingSpinner />
      </div>
    );
  }

  const displayName = typeof userData?.displayName === 'string' ? userData.displayName : '';
  const phone = typeof userData?.phoneE164 === 'string' ? userData.phoneE164 : '';
  const dormBuilding = typeof userData?.dormBuilding === 'string' ? userData.dormBuilding : '';
  const room = typeof userData?.room === 'string' ? userData.room : '';
  const campusId = typeof userData?.campusId === 'string' ? userData.campusId : '';
  const createdAt = userData?.createdAt;

  const loyalty = userData?.loyalty as Loyalty | undefined;
  const points = loyalty?.points ?? 0;
  const lifetimePoints = loyalty?.lifetimePoints ?? 0;
  const isVip = loyalty?.vipStatus === true;
  const freeOrders = loyalty?.freeOrdersAvailable ?? 0;
  const vipExpiresAt = loyalty?.vipExpiresAt;

  const deliveryPref =
    typeof userData?.dropDeliveryPreference === 'string'
      ? userData.dropDeliveryPreference
      : 'leave_at_door';

  const welcomeClaimed = userData?.welcomeFreeDropClaimed === true;

  return (
    <div className="mx-auto max-w-2xl space-y-6 pb-16">
      <header>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">
          {displayName ? `Hey, ${displayName.split(' ')[0]}` : 'My Account'}
        </h1>
        <p className="mt-1 text-sm text-muted-foreground">
          Your RoomDrop profile and loyalty info.
        </p>
      </header>

      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base">Profile</CardTitle>
        </CardHeader>
        <CardContent className="space-y-2 text-sm">
          <div className="grid gap-3 sm:grid-cols-2">
            {displayName && (
              <div>
                <p className="text-xs text-muted-foreground">Name</p>
                <p className="font-medium text-foreground">{displayName}</p>
              </div>
            )}
            {phone && (
              <div>
                <p className="text-xs text-muted-foreground">Phone</p>
                <p className="font-medium text-foreground font-mono">{phone}</p>
              </div>
            )}
            {dormBuilding && (
              <div>
                <p className="text-xs text-muted-foreground">Building</p>
                <p className="font-medium text-foreground">{dormBuilding}</p>
              </div>
            )}
            {room && (
              <div>
                <p className="text-xs text-muted-foreground">Room</p>
                <p className="font-medium text-foreground">{room}</p>
              </div>
            )}
            {campusId && (
              <div>
                <p className="text-xs text-muted-foreground">Campus</p>
                <p className="font-medium text-foreground">{campusId}</p>
              </div>
            )}
            <div>
              <p className="text-xs text-muted-foreground">Delivery preference</p>
              <p className="font-medium text-foreground capitalize">
                {deliveryPref === 'hand_to_me' ? 'Hand to me' : 'Leave at door'}
              </p>
            </div>
            {!!createdAt && (
              <div>
                <p className="text-xs text-muted-foreground">Member since</p>
                <p className="font-medium text-foreground">{fmtDate(createdAt)}</p>
              </div>
            )}
          </div>
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="pb-3">
          <div className="flex items-center justify-between gap-2">
            <CardTitle className="flex items-center gap-2 text-base">
              <Star className="size-4 text-amber-500" />
              Loyalty
              {isVip && (
                <span className="inline-flex items-center gap-1 rounded-full bg-amber-100 px-2 py-0.5 text-xs font-medium text-amber-800 dark:bg-amber-900/30 dark:text-amber-300">
                  <Crown className="size-3" />
                  VIP
                </span>
              )}
            </CardTitle>
          </div>
          <CardDescription>Your points and rewards.</CardDescription>
        </CardHeader>
        <CardContent>
          <div className="grid gap-3 sm:grid-cols-3">
            <div className="rounded-xl border border-border bg-muted/30 p-3">
              <p className="text-xs text-muted-foreground">Current points</p>
              <p className="mt-1 text-2xl font-semibold tabular-nums text-foreground">
                {points.toLocaleString()}
              </p>
            </div>
            <div className="rounded-xl border border-border bg-muted/30 p-3">
              <p className="text-xs text-muted-foreground">Lifetime points</p>
              <p className="mt-1 text-2xl font-semibold tabular-nums text-foreground">
                {lifetimePoints.toLocaleString()}
              </p>
            </div>
            <div className="rounded-xl border border-border bg-muted/30 p-3">
              <p className="text-xs text-muted-foreground">Free drops</p>
              <p className="mt-1 text-2xl font-semibold tabular-nums text-foreground">
                {freeOrders}
              </p>
            </div>
          </div>
          {isVip && vipExpiresAt && (
            <p className="mt-3 text-xs text-muted-foreground">
              VIP status expires {fmtDate(vipExpiresAt)}
            </p>
          )}
          {welcomeClaimed && (
            <p className="mt-3 text-xs text-muted-foreground">Welcome free drop used.</p>
          )}
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="pb-2">
          <CardTitle className="flex items-center gap-2 text-base">
            <Package className="size-4" />
            My Drops
          </CardTitle>
          <CardDescription>View your past and current deliveries.</CardDescription>
        </CardHeader>
        <CardContent>
          <Button asChild size="sm" className="rounded-full">
            <Link href="/account/drops" className="inline-flex items-center gap-1">
              View drops
              <ArrowUpRight className="size-3.5" />
            </Link>
          </Button>
        </CardContent>
      </Card>
    </div>
  );
}
