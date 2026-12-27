'use client';

import Link from 'next/link';
import { useParams } from 'next/navigation';
import { useCallback, useEffect, useState } from 'react';
import { FirebaseError } from 'firebase/app';
import {
  collection,
  doc,
  getDoc,
  getDocs,
  limit,
  onSnapshot,
  orderBy,
  query,
  where,
} from 'firebase/firestore';
import { httpsCallable } from 'firebase/functions';
import { ArrowLeft, Crown, ExternalLink, Gift, RefreshCw } from 'lucide-react';
import { COLLECTIONS, isTerminalStatus } from '@roomdrop/shared';
import { getDbClient, getFunctionsClient } from '@/lib/firebaseClient';
import { Button } from '@/components/ui/button';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';

type LoyaltyStatus = {
  points: number;
  lifetimePoints: number;
  vipStatus: boolean;
  vipExpiresAtMs: number | null;
  freeOrdersAvailable: number;
};

type LoyaltyTx = {
  id: string;
  type: string;
  pointsDelta: number;
  balanceAfter: number;
  reason: string;
  createdAt?: { toDate?: () => Date; seconds?: number };
  metadata?: { orderId?: string; adminUid?: string; note?: string };
};

type UserDoc = Record<string, unknown> & { uid?: string };

type OrderRow = {
  id: string;
  status: string;
  merchantName?: string;
  dropBuildingLabel?: string;
  paymentComped?: boolean;
  loyaltyComped?: boolean;
  paymentAmountCents?: number;
  createdAt?: { toDate?: () => Date; seconds?: number };
  updatedAt?: { toDate?: () => Date; seconds?: number };
};

type CourierDoc = Record<string, unknown> & { id: string };

const LOYALTY_REASON_LABELS: Record<string, string> = {
  free_order_granted: 'Free drop earned',
  free_order_refunded: 'Free drop returned',
  vip_threshold_crossed: 'VIP unlocked',
  vip_period_ended: 'VIP ended',
  admin_adjustment: 'Adjusted by staff',
  points_exchanged_for_free_orders: 'Points exchanged for free drops',
};

function loyaltyReasonLabel(reason: string): string {
  return LOYALTY_REASON_LABELS[reason] ?? reason;
}

function tsToDate(ts: unknown): Date | null {
  if (!ts || typeof ts !== 'object') return null;
  const t = ts as { toDate?: () => Date; seconds?: number };
  if (typeof t.toDate === 'function') return t.toDate();
  if (typeof t.seconds === 'number') return new Date(t.seconds * 1000);
  return null;
}

function fmt(d: Date | null): string {
  if (!d) return '—';
  return d.toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' });
}

function fmtDateTime(d: Date | null): string {
  if (!d) return '—';
  return d.toLocaleString(undefined, {
    month: 'short',
    day: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
  });
}

function formatCallableError(e: unknown): string {
  if (e instanceof FirebaseError) {
    return `${e.code}: ${e.message}`;
  }
  if (e instanceof Error) return e.message;
  return 'Request failed';
}

function vipExpiryLabel(ms: number | null): string {
  if (!ms) return '—';
  return new Date(ms).toLocaleDateString(undefined, {
    year: 'numeric',
    month: 'short',
    day: 'numeric',
  });
}

type DropPlacementCooldownSnap = {
  cancelStreak: number;
  customerUntil: Date | null;
  staffUntil: Date | null;
};

function readDropPlacementCooldown(raw: unknown): DropPlacementCooldownSnap {
  if (!raw || typeof raw !== 'object') {
    return { cancelStreak: 0, customerUntil: null, staffUntil: null };
  }
  const o = raw as Record<string, unknown>;
  const streak = typeof o.cancelStreak === 'number' ? o.cancelStreak : 0;
  return {
    cancelStreak: streak,
    customerUntil: tsToDate(o.customerBlockedUntil),
    staffUntil: tsToDate(o.staffBlockedUntil),
  };
}

function maxDate(a: Date | null, b: Date | null): Date | null {
  if (!a) return b;
  if (!b) return a;
  return a.getTime() >= b.getTime() ? a : b;
}

function parseDatetimeLocal(s: string): number | null {
  const t = Date.parse(s);
  if (Number.isNaN(t)) return null;
  return t;
}

const STATUS_COLORS: Record<string, string> = {
  delivered: 'text-green-700 bg-green-50',
  canceled: 'text-red-700 bg-red-50',
  issue: 'text-orange-700 bg-orange-50',
  delivering: 'text-blue-700 bg-blue-50',
  picked_up: 'text-blue-600 bg-blue-50',
  courier_assigned: 'text-indigo-700 bg-indigo-50',
  courier_heading_to_pickup: 'text-indigo-600 bg-indigo-50',
};

function statusColor(s: string): string {
  return STATUS_COLORS[s] ?? 'text-gray-700 bg-gray-100';
}

function statusLabel(s: string): string {
  return s.replace(/_/g, ' ');
}

function SectionTitle({ children }: { children: React.ReactNode }) {
  return (
    <h2 className="text-xs font-semibold uppercase tracking-widest text-gray-400 mb-3">
      {children}
    </h2>
  );
}

function KV({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div>
      <p className="text-xs text-gray-500">{label}</p>
      <p className="text-sm font-medium text-gray-900 mt-0.5">{children}</p>
    </div>
  );
}

export default function AdminUserDetailPage() {
  const params = useParams();
  const userId = typeof params?.userId === 'string' ? params.userId : '';

  const [userDoc, setUserDoc] = useState<UserDoc | null>(null);
  const [orders, setOrders] = useState<OrderRow[]>([]);
  const [courierDoc, setCourierDoc] = useState<CourierDoc | null | 'none'>('none');
  const [loyalty, setLoyalty] = useState<LoyaltyStatus | null>(null);
  const [transactions, setTransactions] = useState<LoyaltyTx[]>([]);
  const [loyaltyLoading, setLoyaltyLoading] = useState(false);
  const [actionBusy, setActionBusy] = useState(false);
  const [msg, setMsg] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);

  const [adjPoints, setAdjPoints] = useState('0');
  const [adjFreeOrders, setAdjFreeOrders] = useState('0');
  const [adjNote, setAdjNote] = useState('');
  const [adjForceVip, setAdjForceVip] = useState<'grant' | 'revoke' | 'none'>('none');

  const [staffCooldownInput, setStaffCooldownInput] = useState('');
  const [cooldownBusy, setCooldownBusy] = useState(false);

  useEffect(() => {
    if (!userId) return;
    return onSnapshot(doc(getDbClient(), COLLECTIONS.users, userId), (s) => {
      setUserDoc(s.exists() ? ({ uid: s.id, ...s.data() } as UserDoc) : null);
    });
  }, [userId]);

  useEffect(() => {
    if (!userId) return;
    const q = query(
      collection(getDbClient(), COLLECTIONS.users, userId, COLLECTIONS.orders),
      orderBy('createdAt', 'desc'),
      limit(25)
    );
    return onSnapshot(q, (snap) => {
      const rows: OrderRow[] = [];
      snap.forEach((d) => {
        const data = d.data() as Record<string, unknown>;
        rows.push({
          id: d.id,
          status: (data.status as string) ?? '',
          merchantName: data.merchantName as string | undefined,
          dropBuildingLabel: data.dropBuildingLabel as string | undefined,
          paymentComped: data.paymentComped as boolean | undefined,
          loyaltyComped: data.loyaltyComped as boolean | undefined,
          paymentAmountCents: data.paymentAmountCents as number | undefined,
          createdAt: data.createdAt as OrderRow['createdAt'],
          updatedAt: data.updatedAt as OrderRow['updatedAt'],
        });
      });
      setOrders(rows);
    });
  }, [userId]);

  useEffect(() => {
    if (!userId) return;
    setCourierDoc('none');
    void (async () => {
      try {
        const db = getDbClient();
        const direct = await getDocs(
          query(collection(db, COLLECTIONS.couriers), where('userId', '==', userId), limit(1))
        );
        if (!direct.empty) {
          const d = direct.docs[0];
          setCourierDoc({ id: d.id, ...d.data() } as CourierDoc);
          return;
        }
        const snap = await getDoc(doc(db, COLLECTIONS.couriers, userId));
        if (snap.exists()) {
          setCourierDoc({ id: snap.id, ...snap.data() } as CourierDoc);
        } else {
          setCourierDoc(null);
        }
      } catch {
        setCourierDoc(null);
      }
    })();
  }, [userId]);

  useEffect(() => {
    if (!userId) return;
    const q = query(
      collection(getDbClient(), COLLECTIONS.users, userId, COLLECTIONS.loyaltyTransactions),
      orderBy('createdAt', 'desc'),
      limit(50)
    );
    return onSnapshot(q, (snap) => {
      const rows: LoyaltyTx[] = [];
      snap.forEach((d) => rows.push({ id: d.id, ...(d.data() as Omit<LoyaltyTx, 'id'>) }));
      setTransactions(rows);
    });
  }, [userId]);

  const loadLoyalty = useCallback(async () => {
    if (!userId) return;
    setLoyaltyLoading(true);
    setErr(null);
    try {
      const fn = httpsCallable<{ targetUid: string }, LoyaltyStatus>(
        getFunctionsClient(),
        'adminGetLoyalty'
      );
      const res = await fn({ targetUid: userId });
      setLoyalty(res.data);
    } catch (e) {
      setErr(formatCallableError(e));
    } finally {
      setLoyaltyLoading(false);
    }
  }, [userId]);

  useEffect(() => {
    loadLoyalty();
  }, [loadLoyalty]);

  const handleAdjust = async () => {
    if (!userId) return;
    const pts = parseInt(adjPoints, 10);
    const freeOrd = parseInt(adjFreeOrders, 10);
    const note = adjNote.trim();
    if (isNaN(pts)) {
      setErr('Points delta must be a number.');
      return;
    }
    if (!note) {
      setErr('A note is required.');
      return;
    }

    setActionBusy(true);
    setErr(null);
    setMsg(null);
    try {
      const fn = httpsCallable<
        {
          targetUid: string;
          pointsDelta: number;
          freeOrdersDelta?: number;
          forceVip?: boolean;
          note: string;
        },
        LoyaltyStatus
      >(getFunctionsClient(), 'adminUpdateLoyalty');
      const payload: Parameters<typeof fn>[0] = { targetUid: userId, pointsDelta: pts, note };
      if (!isNaN(freeOrd) && freeOrd !== 0) payload.freeOrdersDelta = freeOrd;
      if (adjForceVip === 'grant') payload.forceVip = true;
      if (adjForceVip === 'revoke') payload.forceVip = false;
      const res = await fn(payload);
      setLoyalty(res.data);
      setMsg('Loyalty updated successfully.');
      setAdjPoints('0');
      setAdjFreeOrders('0');
      setAdjNote('');
      setAdjForceVip('none');
    } catch (e) {
      setErr(formatCallableError(e));
    } finally {
      setActionBusy(false);
    }
  };

  const first = typeof userDoc?.firstName === 'string' ? userDoc.firstName.trim() : '';
  const last = typeof userDoc?.lastName === 'string' ? userDoc.lastName.trim() : '';
  const fullName = [first, last].filter(Boolean).join(' ');
  const displayName =
    fullName ||
    (userDoc?.displayName as string | undefined) ||
    (userDoc?.phoneE164 as string | undefined) ||
    userId;

  const activeOrders = orders.filter(
    (o) => !isTerminalStatus(o.status as Parameters<typeof isTerminalStatus>[0])
  );
  const pastOrders = orders.filter((o) =>
    isTerminalStatus(o.status as Parameters<typeof isTerminalStatus>[0])
  );
  const deliveredCount = orders.filter((o) => o.status === 'delivered').length;
  const canceledCount = orders.filter((o) => o.status === 'canceled').length;

  const courier = courierDoc !== 'none' ? courierDoc : undefined;
  const isRunner = courier !== null && courier !== undefined;
  const connectStatus = courier
    ? (courier.connectOnboardingStatus as string | undefined)
    : undefined;
  const payoutsEnabled = courier ? courier.stripePayoutsEnabled === true : false;

  const dropCd = readDropPlacementCooldown(userDoc?.dropPlacementCooldown);
  const effectiveDropBlock = maxDate(dropCd.customerUntil, dropCd.staffUntil);
  const now = new Date();
  const activelyBlocked =
    effectiveDropBlock !== null && effectiveDropBlock.getTime() > now.getTime();

  return (
    <div className="max-w-4xl mx-auto space-y-8 pb-16">
      <Link
        href="/admin/users"
        className="inline-flex items-center gap-1 text-sm text-gray-500 hover:text-black"
      >
        <ArrowLeft className="w-4 h-4" /> Users
      </Link>

      <div className="flex items-start justify-between gap-4 flex-wrap">
        <div>
          <h1 className="text-2xl font-bold text-gray-900">{displayName}</h1>
          <p className="text-xs font-mono text-gray-400 mt-1 select-all">{userId}</p>
          <div className="flex flex-wrap gap-2 mt-2">
            {loyalty?.vipStatus && (
              <span className="inline-flex items-center gap-1 text-xs font-bold text-white bg-red-600 px-2 py-0.5 rounded-full">
                <Crown className="w-3 h-3" /> VIP
              </span>
            )}
            {(loyalty?.freeOrdersAvailable ?? 0) > 0 && (
              <span className="inline-flex items-center gap-1 text-xs font-bold text-white bg-green-600 px-2 py-0.5 rounded-full">
                <Gift className="w-3 h-3" /> {loyalty!.freeOrdersAvailable} free
              </span>
            )}
            {typeof userDoc?.role === 'string' && userDoc.role !== 'user' && (
              <span className="text-xs border border-gray-300 text-gray-600 px-2 py-0.5 rounded">
                {userDoc.role as string}
              </span>
            )}
            {userDoc?.dev === true && (
              <span className="text-xs bg-yellow-100 text-yellow-800 border border-yellow-300 px-2 py-0.5 rounded">
                dev
              </span>
            )}
            {userDoc?.accountState === 'disabled' && (
              <span className="text-xs bg-red-100 text-red-700 border border-red-300 px-2 py-0.5 rounded">
                disabled
              </span>
            )}
            {isRunner && (
              <Link
                href={`/admin/runners/${courier!.id}`}
                className="inline-flex items-center gap-1 text-xs text-blue-600 hover:text-blue-800 border border-blue-200 px-2 py-0.5 rounded"
              >
                Runner profile <ExternalLink className="w-3 h-3" />
              </Link>
            )}
          </div>
        </div>

        <div className="flex gap-6 text-center text-sm shrink-0">
          <div>
            <p className="text-2xl font-bold text-gray-900">{orders.length}</p>
            <p className="text-xs text-gray-500">orders</p>
          </div>
          <div>
            <p className="text-2xl font-bold text-green-700">{deliveredCount}</p>
            <p className="text-xs text-gray-500">delivered</p>
          </div>
          <div>
            <p className="text-2xl font-bold text-red-600">{canceledCount}</p>
            <p className="text-xs text-gray-500">canceled</p>
          </div>
          <div>
            <p className="text-2xl font-bold text-gray-900">{loyalty?.points ?? '—'}</p>
            <p className="text-xs text-gray-500">pts</p>
          </div>
        </div>
      </div>

      <Card>
        <CardHeader>
          <CardTitle>Profile</CardTitle>
        </CardHeader>
        <CardContent>
          <div className="grid grid-cols-2 sm:grid-cols-3 gap-x-6 gap-y-4 text-sm">
            <KV label="Phone">{(userDoc?.phoneE164 as string | undefined) ?? '—'}</KV>
            <KV label="First name">{first || '—'}</KV>
            <KV label="Last name">{last || '—'}</KV>
            <KV label="Account state">{(userDoc?.accountState as string | undefined) ?? '—'}</KV>
            <KV label="Campus">{(userDoc?.campusId as string | undefined) ?? '—'}</KV>
            <KV label="Dorm / building">{(userDoc?.dormBuilding as string | undefined) ?? '—'}</KV>
            <KV label="Room">{(userDoc?.room as string | undefined) ?? '—'}</KV>
            <KV label="Drop-off preference">
              {(userDoc?.dropDeliveryPreference as string | undefined)?.replace(/_/g, ' ') ??
                'leave at door'}
            </KV>
            <KV label="Notify new orders">
              {userDoc?.notifyAvailableOrders === false ? 'Off' : 'On'}
            </KV>
            <KV label="Joined">{fmt(tsToDate(userDoc?.createdAt))}</KV>
          </div>
        </CardContent>
      </Card>

      {courierDoc !== 'none' && isRunner && courier && (
        <Card>
          <CardHeader>
            <CardTitle>Runner Profile</CardTitle>
            <CardDescription>
              <Link
                href={`/admin/runners/${courier.id}`}
                className="text-blue-600 hover:underline inline-flex items-center gap-1"
              >
                {courier.id} <ExternalLink className="w-3 h-3" />
              </Link>
            </CardDescription>
          </CardHeader>
          <CardContent>
            <div className="grid grid-cols-2 sm:grid-cols-3 gap-x-6 gap-y-4 text-sm">
              <KV label="Connect status">{connectStatus ?? '—'}</KV>
              <KV label="Payouts enabled">{payoutsEnabled ? 'Yes' : 'No'}</KV>
              <KV label="Account type">
                {(courier.stripeAccountType as string | undefined) ?? '—'}
              </KV>
              <KV label="Campus access">
                {Array.isArray(courier.campusIds)
                  ? (courier.campusIds as string[]).join(', ')
                  : ((courier.campusId as string | undefined) ?? '—')}
              </KV>
              <KV label="Keys">
                {Array.isArray(courier.heldKeyBuildingIds)
                  ? `${(courier.heldKeyBuildingIds as string[]).length} keys`
                  : '—'}
              </KV>
              <KV label="Lifetime earned">
                {typeof courier.runnerAccruedFromDeliveriesCents === 'number'
                  ? `$${(courier.runnerAccruedFromDeliveriesCents / 100).toFixed(2)}`
                  : '—'}
              </KV>
              <KV label="Runner banned">{courier.runnerBanned === true ? 'Yes' : 'No'}</KV>
            </div>
          </CardContent>
        </Card>
      )}

      <Card>
        <CardHeader>
          <CardTitle>Drop placement cooldown</CardTitle>
          <CardDescription>
            Customer escalations (after self-cancels) and optional staff holds.
          </CardDescription>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="grid grid-cols-2 sm:grid-cols-3 gap-4 text-sm">
            <KV label="Cancel streak (customer)">{dropCd.cancelStreak}</KV>
            <KV label="Customer block until">{fmtDateTime(dropCd.customerUntil)}</KV>
            <KV label="Staff hold until">{fmtDateTime(dropCd.staffUntil)}</KV>
            <KV label="Effective block until">{fmtDateTime(effectiveDropBlock)}</KV>
            <KV label="Status">{activelyBlocked ? 'Blocked' : 'Clear'}</KV>
          </div>
          <div className="flex flex-col sm:flex-row gap-3 sm:items-end">
            <div className="space-y-1 flex-1 min-w-0">
              <Label htmlFor="staff-cooldown-until">Staff hold until (local time)</Label>
              <Input
                id="staff-cooldown-until"
                type="datetime-local"
                value={staffCooldownInput}
                onChange={(e) => setStaffCooldownInput(e.target.value)}
              />
            </div>
            <div className="flex gap-2">
              <Button
                type="button"
                variant="default"
                disabled={cooldownBusy || !staffCooldownInput.trim()}
                onClick={async () => {
                  if (!userId) return;
                  const ms = parseDatetimeLocal(staffCooldownInput.trim());
                  if (ms === null) {
                    setErr('Enter a valid date and time.');
                    return;
                  }
                  setCooldownBusy(true);
                  setErr(null);
                  setMsg(null);
                  try {
                    const fn = httpsCallable<
                      { targetUid: string; staffBlockedUntilMs: number | null },
                      { ok: true }
                    >(getFunctionsClient(), 'adminSetDropPlacementCooldown');
                    await fn({ targetUid: userId, staffBlockedUntilMs: ms });
                    setMsg('Staff drop hold updated.');
                  } catch (e) {
                    setErr(formatCallableError(e));
                  } finally {
                    setCooldownBusy(false);
                  }
                }}
              >
                {cooldownBusy ? 'Saving…' : 'Apply staff hold'}
              </Button>
              <Button
                type="button"
                variant="outline"
                disabled={cooldownBusy}
                onClick={async () => {
                  if (!userId) return;
                  setCooldownBusy(true);
                  setErr(null);
                  setMsg(null);
                  try {
                    const fn = httpsCallable<
                      { targetUid: string; staffBlockedUntilMs: number | null },
                      { ok: true }
                    >(getFunctionsClient(), 'adminSetDropPlacementCooldown');
                    await fn({ targetUid: userId, staffBlockedUntilMs: null });
                    setStaffCooldownInput('');
                    setMsg('Staff hold cleared.');
                  } catch (e) {
                    setErr(formatCallableError(e));
                  } finally {
                    setCooldownBusy(false);
                  }
                }}
              >
                Clear staff hold
              </Button>
            </div>
          </div>
        </CardContent>
      </Card>

      {activeOrders.length > 0 && (
        <div>
          <SectionTitle>Active orders</SectionTitle>
          <div className="space-y-2">
            {activeOrders.map((o) => (
              <OrderRowCard key={o.id} order={o} />
            ))}
          </div>
        </div>
      )}

      <div>
        <SectionTitle>
          Order history ({pastOrders.length}
          {orders.length >= 25 ? '+' : ''})
        </SectionTitle>
        {orders.length === 0 ? (
          <p className="text-sm text-gray-500">No orders yet.</p>
        ) : (
          <div className="space-y-2">
            {pastOrders.map((o) => (
              <OrderRowCard key={o.id} order={o} />
            ))}
          </div>
        )}
      </div>

      <Card>
        <CardHeader>
          <div className="flex items-center justify-between">
            <CardTitle>RoomDrop Rewards</CardTitle>
            <Button
              variant="ghost"
              size="sm"
              onClick={loadLoyalty}
              disabled={loyaltyLoading}
              aria-label="Refresh"
            >
              <RefreshCw className={`w-4 h-4 ${loyaltyLoading ? 'animate-spin' : ''}`} />
            </Button>
          </div>
        </CardHeader>
        <CardContent>
          {loyalty ? (
            <div className="grid grid-cols-2 sm:grid-cols-3 gap-4 text-sm">
              <KV label="Balance">{loyalty.points} pts</KV>
              <KV label="Lifetime earned">{loyalty.lifetimePoints} pts</KV>
              <KV label="Free orders">{loyalty.freeOrdersAvailable}</KV>
              <KV label="VIP status">{loyalty.vipStatus ? 'Active' : 'No'}</KV>
              {loyalty.vipStatus && loyalty.vipExpiresAtMs && (
                <KV label="VIP expires">{vipExpiryLabel(loyalty.vipExpiresAtMs)}</KV>
              )}
            </div>
          ) : loyaltyLoading ? (
            <p className="text-sm text-gray-500">Loading…</p>
          ) : (
            <p className="text-sm text-gray-500">No loyalty data yet.</p>
          )}
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle>Adjust Loyalty</CardTitle>
          <CardDescription>All changes are logged and the user is notified.</CardDescription>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="grid grid-cols-2 gap-4">
            <div className="space-y-1">
              <Label htmlFor="adj-points">Points delta (+ add, − deduct)</Label>
              <Input
                id="adj-points"
                type="number"
                value={adjPoints}
                onChange={(e) => setAdjPoints(e.target.value)}
                placeholder="0"
              />
            </div>
            <div className="space-y-1">
              <Label htmlFor="adj-free">Free orders delta (+ grant, − revoke)</Label>
              <Input
                id="adj-free"
                type="number"
                value={adjFreeOrders}
                onChange={(e) => setAdjFreeOrders(e.target.value)}
                placeholder="0"
              />
            </div>
          </div>
          <div className="space-y-1">
            <Label>VIP override</Label>
            <div className="flex gap-2">
              {(['none', 'grant', 'revoke'] as const).map((v) => (
                <Button
                  key={v}
                  variant={adjForceVip === v ? 'default' : 'outline'}
                  size="sm"
                  onClick={() => setAdjForceVip(v)}
                >
                  {v === 'none' ? 'No change' : v === 'grant' ? 'Grant VIP' : 'Revoke VIP'}
                </Button>
              ))}
            </div>
          </div>
          <div className="space-y-1">
            <Label htmlFor="adj-note">Admin note (required)</Label>
            <Input
              id="adj-note"
              value={adjNote}
              onChange={(e) => setAdjNote(e.target.value)}
              placeholder="Reason for adjustment…"
            />
          </div>
          {err && <p className="text-sm text-red-600">{err}</p>}
          {msg && <p className="text-sm text-green-600">{msg}</p>}
          <Button onClick={handleAdjust} disabled={actionBusy}>
            {actionBusy ? 'Saving…' : 'Apply adjustment'}
          </Button>
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle>Loyalty History</CardTitle>
          <CardDescription>Last 50 transactions (newest first).</CardDescription>
        </CardHeader>
        <CardContent>
          {transactions.length === 0 ? (
            <p className="text-sm text-gray-500">No transactions yet.</p>
          ) : (
            <div className="divide-y divide-gray-100">
              {transactions.map((tx) => {
                const date = tsToDate(tx.createdAt);
                const sign = tx.pointsDelta > 0 ? '+' : '';
                const deltaColor =
                  tx.pointsDelta > 0
                    ? 'text-green-600'
                    : tx.pointsDelta < 0
                      ? 'text-red-600'
                      : 'text-gray-500';
                return (
                  <div key={tx.id} className="flex items-start justify-between py-3 gap-4">
                    <div className="flex-1 min-w-0">
                      <div className="flex items-center gap-2 flex-wrap">
                        <span className="text-xs font-medium uppercase tracking-wide text-gray-500">
                          {tx.type.replace(/_/g, ' ')}
                        </span>
                        <span className={`text-sm font-semibold ${deltaColor}`}>
                          {sign}
                          {tx.pointsDelta} pts
                        </span>
                      </div>
                      <p className="text-xs text-gray-500 truncate mt-0.5">
                        {loyaltyReasonLabel(tx.reason)}
                      </p>
                      {tx.metadata?.note && tx.metadata.note !== tx.reason && (
                        <p className="text-xs text-gray-400 italic">{tx.metadata.note}</p>
                      )}
                    </div>
                    <div className="text-right flex-shrink-0">
                      <p className="text-xs text-gray-400">{date?.toLocaleDateString() ?? '—'}</p>
                      {tx.balanceAfter >= 0 && (
                        <p className="text-xs text-gray-500 font-medium">→ {tx.balanceAfter} pts</p>
                      )}
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </CardContent>
      </Card>
    </div>
  );
}

function OrderRowCard({ order }: { order: OrderRow }) {
  const date = tsToDate(order.createdAt);
  const place = order.merchantName ?? order.dropBuildingLabel ?? '—';

  return (
    <Link
      href={`/admin/orders/${encodeURIComponent(order.id)}`}
      className="flex items-center gap-3 p-3 rounded-xl border border-black/10 bg-white hover:bg-gray-50 transition-colors"
    >
      <div className="flex-1 min-w-0">
        <div className="flex items-center gap-2 flex-wrap">
          <span className="text-sm font-medium text-gray-900 truncate">{place}</span>
          <span
            className={`text-xs px-1.5 py-0.5 rounded font-medium ${statusColor(order.status)}`}
          >
            {statusLabel(order.status)}
          </span>
          {order.loyaltyComped && (
            <span className="text-xs text-green-700 bg-green-50 px-1.5 py-0.5 rounded font-medium">
              free order
            </span>
          )}
          {order.paymentComped && !order.loyaltyComped && (
            <span className="text-xs text-gray-500 bg-gray-100 px-1.5 py-0.5 rounded">comped</span>
          )}
        </div>
        <p className="text-xs text-gray-400 mt-0.5 font-mono">{order.id.slice(0, 12)}…</p>
      </div>
      <div className="text-right shrink-0">
        <p className="text-xs text-gray-400">{date ? fmtDateTime(date) : '—'}</p>
        {typeof order.paymentAmountCents === 'number' && !order.paymentComped && (
          <p className="text-xs text-gray-500">${(order.paymentAmountCents / 100).toFixed(2)}</p>
        )}
      </div>
    </Link>
  );
}
