'use client';

import Link from 'next/link';
import { useParams } from 'next/navigation';
import { useEffect, useMemo, useState } from 'react';
import {
  collection,
  collectionGroup,
  doc,
  getDocs,
  onSnapshot,
  orderBy,
  query,
  limit,
  where,
} from 'firebase/firestore';
import {
  canTransition,
  COLLECTIONS,
  isTerminalStatus,
  ORDER_STATUSES,
  type OrderStatus,
} from '@roomdrop/shared';
import type { CourierDoc, OrderDoc } from '@roomdrop/shared';
import { getDbClient } from '@/lib/firebaseClient';
import { assignCourierToOrder, sendStaffOrderPush, updateOrderStatusManual } from '@/lib/callable';
import { Button } from '@/components/ui/button';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { cn } from '@/lib/utils';

type UserLite = {
  firstName?: string;
  lastName?: string;
  displayName?: string;
  phoneE164?: string;
};

function tsLabel(ts: unknown): string {
  if (!ts || typeof ts !== 'object') return '—';
  const t = ts as { toDate?: () => Date; toMillis?: () => number; seconds?: number };
  if (typeof t.toDate === 'function') {
    const d = t.toDate();
    return Number.isNaN(d.getTime()) ? '—' : d.toLocaleString();
  }
  if (typeof t.toMillis === 'function') {
    const d = new Date(t.toMillis());
    return Number.isNaN(d.getTime()) ? '—' : d.toLocaleString();
  }
  if (typeof t.seconds === 'number') {
    const d = new Date(t.seconds * 1000);
    return Number.isNaN(d.getTime()) ? '—' : d.toLocaleString();
  }
  return '—';
}

function telHref(phoneE164: string | undefined): string | null {
  if (!phoneE164?.trim()) return null;
  const d = phoneE164.replace(/\s/g, '');
  return `tel:${d}`;
}

export default function AdminOrderDetailPage() {
  const params = useParams();
  const orderId = typeof params.orderId === 'string' ? params.orderId : '';

  const [order, setOrder] = useState<OrderDoc | null>(null);
  const [orderMissing, setOrderMissing] = useState(false);
  const [customer, setCustomer] = useState<UserLite | null>(null);
  const [courier, setCourier] = useState<CourierDoc | null>(null);
  const [sessionTwilio, setSessionTwilio] = useState<string | null>(null);
  const [events, setEvents] = useState<Array<{ id: string; data: Record<string, unknown> }>>([]);
  const [raw, setRaw] = useState<Array<{ id: string; data: Record<string, unknown> }>>([]);
  const [couriers, setCouriers] = useState<Array<{ id: string; data: CourierDoc }>>([]);
  const [err, setErr] = useState<string | null>(null);

  const [pushTitle, setPushTitle] = useState('RoomDrop');
  const [pushBody, setPushBody] = useState('');
  const [pushAudience, setPushAudience] = useState<'customer' | 'runner' | 'both'>('both');
  const [pushBusy, setPushBusy] = useState(false);
  const [pushMsg, setPushMsg] = useState<string | null>(null);

  useEffect(() => {
    if (!orderId) return;
    const q = query(
      collectionGroup(getDbClient(), COLLECTIONS.orders),
      where('orderId', '==', orderId),
      limit(1)
    );
    return onSnapshot(
      q,
      (snap) => {
        if (snap.empty) {
          setOrder(null);
          setOrderMissing(true);
          return;
        }
        const d = snap.docs[0];
        setOrder(d.data() as OrderDoc);
        setOrderMissing(false);
      },
      (e) => setErr(e.message)
    );
  }, [orderId]);

  useEffect(() => {
    if (!order?.userId) {
      setCustomer(null);
      return;
    }
    const ref = doc(getDbClient(), COLLECTIONS.users, order.userId);
    return onSnapshot(ref, (s) => {
      setCustomer(s.exists() ? ((s.data() ?? {}) as UserLite) : null);
    });
  }, [order?.userId]);

  useEffect(() => {
    const cid = order?.assignedCourierId?.trim();
    if (!cid) {
      setCourier(null);
      return;
    }
    const ref = doc(getDbClient(), COLLECTIONS.couriers, cid);
    return onSnapshot(ref, (s) => {
      setCourier(s.exists() ? (s.data() as CourierDoc) : null);
    });
  }, [order?.assignedCourierId]);

  useEffect(() => {
    const q = query(collection(getDbClient(), COLLECTIONS.couriers), where('active', '==', true));
    return onSnapshot(q, (snap) => {
      const rows: Array<{ id: string; data: CourierDoc }> = [];
      snap.forEach((d) => rows.push({ id: d.id, data: d.data() as CourierDoc }));
      setCouriers(rows);
    });
  }, []);

  const [logRefreshKey, setLogRefreshKey] = useState(0);

  useEffect(() => {
    if (!orderId) return;
    let cancelled = false;

    const evQ = query(
      collection(getDbClient(), COLLECTIONS.orderEvents),
      where('orderId', '==', orderId),
      orderBy('createdAt', 'desc'),
      limit(50)
    );
    const rawQ = query(
      collection(getDbClient(), COLLECTIONS.rawMessages),
      where('orderId', '==', orderId),
      orderBy('receivedAt', 'desc'),
      limit(50)
    );

    Promise.all([getDocs(evQ), getDocs(rawQ)]).then(([evSnap, rawSnap]) => {
      if (cancelled) return;
      const evRows: Array<{ id: string; data: Record<string, unknown> }> = [];
      evSnap.forEach((d) => evRows.push({ id: d.id, data: d.data() }));
      setEvents(evRows);

      const rawRows: Array<{ id: string; data: Record<string, unknown> }> = [];
      rawSnap.forEach((d) => rawRows.push({ id: d.id, data: d.data() }));
      setRaw(rawRows);
    });

    return () => {
      cancelled = true;
    };
  }, [orderId, logRefreshKey]);

  useEffect(() => {
    if (!orderId || !order?.sessionId) {
      setSessionTwilio(null);
      return;
    }
    const sref = doc(getDbClient(), COLLECTIONS.orderSessions, order.sessionId);
    return onSnapshot(sref, (s) => {
      const t = s.data()?.twilioNumberE164 as string | undefined;
      setSessionTwilio(t ?? null);
    });
  }, [orderId, order?.sessionId]);

  const customerTel = useMemo(() => telHref(customer?.phoneE164), [customer?.phoneE164]);
  const runnerTel = useMemo(() => telHref(courier?.phoneE164), [courier?.phoneE164]);

  const customerName = useMemo(() => {
    const parts = [customer?.firstName?.trim(), customer?.lastName?.trim()].filter(Boolean);
    if (parts.length) return parts.join(' ');
    return customer?.displayName?.trim() || '—';
  }, [customer]);

  async function onAssign(courierDocId: string) {
    if (!orderId) return;
    setErr(null);
    try {
      await assignCourierToOrder(orderId, courierDocId);
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : 'Assign failed');
    }
  }

  async function onManualStatus(next: OrderStatus) {
    if (!orderId) return;
    setErr(null);
    try {
      await updateOrderStatusManual(orderId, next);
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : 'Update failed');
    }
  }

  async function onCancelOrder() {
    if (!orderId || !order) return;
    if (isTerminalStatus(order.status)) return;
    if (!window.confirm('Cancel this order? This cannot be undone from the dashboard.')) return;
    await onManualStatus('canceled');
  }

  async function onSendStaffPush() {
    const title = pushTitle.trim();
    const body = pushBody.trim();
    if (!orderId || !title || !body) {
      setPushMsg('Title and body are required');
      return;
    }
    setPushBusy(true);
    setPushMsg(null);
    try {
      const r = await sendStaffOrderPush({ orderId, title, body, audience: pushAudience });
      setPushMsg(
        r.attempted === 0
          ? 'No FCM tokens registered for the recipient(s).'
          : `Queued ${r.attempted} token(s)${r.failures ? ` (${r.failures} failed)` : ''}.`
      );
    } catch (e: unknown) {
      setPushMsg(e instanceof Error ? e.message : 'Push failed');
    } finally {
      setPushBusy(false);
    }
  }

  if (!orderId) {
    return (
      <div className="mx-auto w-full max-w-7xl text-left">
        <p className="text-muted-foreground">Invalid order.</p>
      </div>
    );
  }

  if (orderMissing) {
    return (
      <div className="mx-auto w-full max-w-7xl space-y-4 text-left">
        <Link href="/admin" className="text-sm text-primary underline">
          ← Orders
        </Link>
        <p className="text-muted-foreground">Order not found (check id).</p>
      </div>
    );
  }

  if (!order) {
    return (
      <div className="flex min-h-[40vh] items-center justify-center text-muted-foreground">
        Loading…
      </div>
    );
  }

  return (
    <div className="mx-auto w-full max-w-7xl space-y-6 pb-16 text-left">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 flex-1 text-left">
          <Link href="/admin" className="text-sm text-primary underline">
            ← Orders
          </Link>
          <h1 className="mt-2 text-2xl font-bold tracking-tight">{customerName}</h1>
          <p className="mt-1 font-mono text-xs text-muted-foreground">{orderId}</p>
        </div>
        <div className="flex shrink-0 flex-wrap justify-end gap-2">
          {customerTel ? (
            <Button type="button" variant="secondary" size="sm" className="rounded-full" asChild>
              <a href={customerTel}>Call customer</a>
            </Button>
          ) : null}
          {order.assignedCourierId && runnerTel ? (
            <Button type="button" variant="secondary" size="sm" className="rounded-full" asChild>
              <a href={runnerTel}>Call runner</a>
            </Button>
          ) : (
            <span className="inline-flex items-center rounded-full border border-border px-3 py-1.5 text-xs text-muted-foreground">
              No runner assigned
            </span>
          )}
        </div>
      </div>

      {err ? <p className="text-sm text-destructive">{err}</p> : null}

      <div className="grid gap-4 md:grid-cols-2">
        <Card>
          <CardHeader className="pb-2">
            <CardTitle className="text-base">Customer</CardTitle>
            <CardDescription>Receiver / order owner</CardDescription>
          </CardHeader>
          <CardContent className="space-y-1 text-sm">
            <div>
              <span className="text-muted-foreground">Name</span>
              <p className="font-medium">{customerName}</p>
            </div>
            <div>
              <span className="text-muted-foreground">Phone</span>
              <p>{customer?.phoneE164 ?? '—'}</p>
            </div>
            <div>
              <span className="text-muted-foreground">User id</span>
              <p className="break-all font-mono text-xs">{order.userId}</p>
            </div>
          </CardContent>
        </Card>

        <Card>
          <CardHeader className="pb-2">
            <CardTitle className="text-base">Runner</CardTitle>
            <CardDescription>Assigned courier</CardDescription>
          </CardHeader>
          <CardContent className="space-y-1 text-sm">
            {order.assignedCourierId ? (
              <>
                <div>
                  <span className="text-muted-foreground">Name</span>
                  <p className="font-medium">
                    {order.assignedCourierDisplayName ?? courier?.displayName ?? '—'}
                  </p>
                </div>
                <div>
                  <span className="text-muted-foreground">Phone</span>
                  <p>{courier?.phoneE164 ?? '—'}</p>
                </div>
                <div>
                  <span className="text-muted-foreground">Courier id</span>
                  <p className="break-all font-mono text-xs">{order.assignedCourierId}</p>
                </div>
              </>
            ) : (
              <p className="text-muted-foreground">Unassigned</p>
            )}
          </CardContent>
        </Card>
      </div>

      <Card>
        <CardHeader className="pb-2">
          <CardTitle className="text-base">Order</CardTitle>
        </CardHeader>
        <CardContent>
          <dl className="grid grid-cols-1 gap-3 text-sm sm:grid-cols-2">
            <div>
              <dt className="text-muted-foreground">Status</dt>
              <dd className="font-medium">{order.status}</dd>
            </div>
            <div>
              <dt className="text-muted-foreground">Session</dt>
              <dd className="break-all font-mono text-xs">{order.sessionId}</dd>
            </div>
            <div>
              <dt className="text-muted-foreground">Twilio line</dt>
              <dd>{sessionTwilio ?? '—'}</dd>
            </div>
            <div>
              <dt className="text-muted-foreground">Campus / building</dt>
              <dd>
                {[
                  order.campusId ?? '—',
                  order.dropBuildingId ?? order.dropBuildingLabel ?? '—',
                ].join(' · ')}
              </dd>
            </div>
            <div>
              <dt className="text-muted-foreground">Drop label</dt>
              <dd>{order.dropBuildingLabel ?? '—'}</dd>
            </div>
            <div>
              <dt className="text-muted-foreground">Merchant</dt>
              <dd>{order.merchantName ?? '—'}</dd>
            </div>
            <div>
              <dt className="text-muted-foreground">ETA</dt>
              <dd>{order.etaText ?? '—'}</dd>
            </div>
            <div>
              <dt className="text-muted-foreground">Tracking</dt>
              <dd className="truncate">
                {order.trackingUrl ? (
                  <a
                    href={order.trackingUrl}
                    className="text-primary underline"
                    target="_blank"
                    rel="noreferrer"
                  >
                    Open
                  </a>
                ) : (
                  '—'
                )}
              </dd>
            </div>
            <div>
              <dt className="text-muted-foreground">Payment</dt>
              <dd>
                {order.stripePaymentIntentId ?? '—'} ({order.stripePaymentStatus ?? '—'}){' '}
                {order.paymentComped ? <span className="text-muted-foreground">comped</span> : null}
              </dd>
            </div>
            <div>
              <dt className="text-muted-foreground">Updated</dt>
              <dd>{tsLabel(order.updatedAt)}</dd>
            </div>
          </dl>
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="pb-2">
          <CardTitle className="text-base">Assign runner</CardTitle>
          <CardDescription>Creates assignment + sets status when applicable</CardDescription>
        </CardHeader>
        <CardContent>
          <div className="flex flex-wrap gap-2">
            {couriers.map((c) => (
              <Button
                key={c.id}
                type="button"
                variant="secondary"
                size="sm"
                onClick={() => onAssign(c.id)}
              >
                {c.data.displayName}
              </Button>
            ))}
            {couriers.length === 0 ? (
              <p className="text-sm text-muted-foreground">No active couriers.</p>
            ) : null}
          </div>
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="pb-2">
          <CardTitle className="text-base">Manual status</CardTitle>
        </CardHeader>
        <CardContent>
          <div className="flex flex-wrap gap-2">
            {ORDER_STATUSES.filter((s) =>
              canTransition(order.status, s, { forceManual: true })
            ).map((s) => (
              <Button
                key={s}
                type="button"
                variant="secondary"
                size="sm"
                className="text-xs font-normal"
                onClick={() => onManualStatus(s)}
              >
                {s}
              </Button>
            ))}
          </div>
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="pb-2">
          <CardTitle className="text-base">Risk</CardTitle>
          <CardDescription>Cancel the order for logistics / support</CardDescription>
        </CardHeader>
        <CardContent>
          <Button
            type="button"
            variant="destructive"
            size="sm"
            className="rounded-full"
            disabled={isTerminalStatus(order.status)}
            onClick={() => void onCancelOrder()}
          >
            Cancel order
          </Button>
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="pb-2">
          <CardTitle className="text-base">Push notification</CardTitle>
          <CardDescription>
            Opens order context in the app when tokens are registered
          </CardDescription>
        </CardHeader>
        <CardContent className="space-y-3">
          <div className="grid gap-3 sm:grid-cols-2">
            <div className="space-y-1.5">
              <Label htmlFor="push-title">Title</Label>
              <Input
                id="push-title"
                value={pushTitle}
                onChange={(e) => setPushTitle(e.target.value)}
              />
            </div>
            <div className="space-y-1.5">
              <Label htmlFor="push-audience">Send to</Label>
              <select
                id="push-audience"
                value={pushAudience}
                onChange={(e) => setPushAudience(e.target.value as 'customer' | 'runner' | 'both')}
                className={cn(
                  'flex h-10 w-full rounded-lg border border-input bg-background px-3 py-2 text-sm',
                  'ring-offset-background focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2'
                )}
              >
                <option value="both">Customer and runner</option>
                <option value="customer">Customer only</option>
                <option value="runner">Runner only</option>
              </select>
            </div>
          </div>
          <div className="space-y-1.5">
            <Label htmlFor="push-body">Body</Label>
            <textarea
              id="push-body"
              value={pushBody}
              onChange={(e) => setPushBody(e.target.value)}
              rows={3}
              className={cn(
                'flex min-h-[80px] w-full rounded-lg border border-input bg-background px-3 py-2 text-sm',
                'ring-offset-background placeholder:text-muted-foreground focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2'
              )}
            />
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <Button
              type="button"
              size="sm"
              className="rounded-full"
              disabled={pushBusy}
              onClick={() => void onSendStaffPush()}
            >
              {pushBusy ? 'Sending…' : 'Send push'}
            </Button>
            {pushMsg ? <span className="text-sm text-muted-foreground">{pushMsg}</span> : null}
          </div>
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="flex flex-row items-center justify-between pb-2">
          <CardTitle className="text-base">Timeline</CardTitle>
          <Button
            type="button"
            variant="outline"
            size="sm"
            className="rounded-full"
            onClick={() => setLogRefreshKey((k) => k + 1)}
          >
            Refresh
          </Button>
        </CardHeader>
        <CardContent>
          <ul className="max-h-56 space-y-1 overflow-auto text-xs text-muted-foreground">
            {events.map((e) => (
              <li key={e.id}>
                {(e.data.type as string) ?? 'event'} — {String((e.data.message as string) ?? '')}
              </li>
            ))}
            {events.length === 0 ? <li>—</li> : null}
          </ul>
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="flex flex-row items-center justify-between pb-2">
          <CardTitle className="text-base">Raw SMS</CardTitle>
          <Button
            type="button"
            variant="outline"
            size="sm"
            className="rounded-full"
            onClick={() => setLogRefreshKey((k) => k + 1)}
          >
            Refresh
          </Button>
        </CardHeader>
        <CardContent>
          <ul className="max-h-56 space-y-2 overflow-auto text-xs">
            {raw.map((r) => (
              <li key={r.id} className="rounded-lg border border-border p-2">
                {String(r.data.body ?? '')}
              </li>
            ))}
            {raw.length === 0 ? <li className="text-muted-foreground">—</li> : null}
          </ul>
        </CardContent>
      </Card>
    </div>
  );
}
