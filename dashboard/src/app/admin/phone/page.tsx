'use client';

import { useEffect, useMemo, useRef, useState, useCallback } from 'react';
import {
  collection,
  collectionGroup,
  getDocs,
  limit,
  orderBy,
  query,
  startAfter,
  type QueryDocumentSnapshot,
} from 'firebase/firestore';
import { useVisibilitySnapshot } from '@/lib/useVisibilitySnapshot';
import {
  COLLECTIONS,
  formatPhoneInputDisplay,
  isTerminalStatus,
  normalizeE164ToCanonical,
  type OrderStatus,
} from '@roomdrop/shared';
import type { OrderDoc, TwilioNumberDoc } from '@roomdrop/shared';
import { getDbClient } from '@/lib/firebaseClient';
import { seedTwilioNumbers } from '@/lib/callable';
import { AdminMultiLineChart } from '@/components/admin-multi-line-chart';
import { Button } from '@/components/ui/button';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Loader2 } from 'lucide-react';

const LS_KEY = 'roomdrop-admin-phone-metrics-v1';
const CHART_MAX_POINTS = 160;
const MAX_RAW_HISTORY = 8000;
const SMS_PAGE_SIZE = 50;

type PhoneSample = {
  ts: number;
  active: number;
  awaiting: number;
  heading: number;
  running: number;
  reserved: number;
  pool: number;
  headroom: number;
};

type SampleIntervalMs = 5000 | 20000 | 60000 | 300000;
type LiveWindowMin = 15 | 30 | 60 | 240 | 1440;

function fmtTime(ts: number): string {
  return new Date(ts).toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' });
}

function ymdLocal(ts: number): string {
  const d = new Date(ts);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function downsample<T>(arr: T[], max: number): T[] {
  if (arr.length <= max) return arr;
  const step = (arr.length - 1) / (max - 1);
  const out: T[] = [];
  for (let i = 0; i < max; i++) {
    out.push(arr[Math.round(i * step)]);
  }
  return out;
}

function loadStoredHistory(): PhoneSample[] {
  if (typeof window === 'undefined') return [];
  try {
    const raw = localStorage.getItem(LS_KEY);
    if (!raw) return [];
    const parsed = JSON.parse(raw) as PhoneSample[];
    if (!Array.isArray(parsed)) return [];
    const cutoff = Date.now() - 8 * 24 * 60 * 60 * 1000;
    return parsed.filter((p) => p && typeof p.ts === 'number' && p.ts >= cutoff);
  } catch {
    return [];
  }
}

function saveStoredHistory(samples: PhoneSample[]) {
  if (typeof window === 'undefined') return;
  try {
    const sorted = [...samples].sort((a, b) => a.ts - b.ts);
    const pruned = sorted.slice(-MAX_RAW_HISTORY);
    localStorage.setItem(LS_KEY, JSON.stringify(pruned));
  } catch {}
}

function orderPipelineCounts(orders: Array<{ data: OrderDoc }>): {
  active: number;
  awaiting: number;
  heading: number;
  running: number;
} {
  let active = 0;
  let awaiting = 0;
  let heading = 0;
  let running = 0;
  for (const { data: o } of orders) {
    if (isTerminalStatus(o.status)) continue;
    active += 1;
    const s = o.status as OrderStatus;
    if (s === 'picked_up' || s === 'delivering' || s === 'delayed') {
      running += 1;
    } else if (s === 'courier_heading_to_pickup') {
      heading += 1;
    } else {
      awaiting += 1;
    }
  }
  return { active, awaiting, heading, running };
}

type RawMessageData = {
  from?: string;
  to?: string;
  body?: string;
  receivedAt?: unknown;
  orderId?: string;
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

export default function AdminPhonePage() {
  const [twilioRows, setTwilioRows] = useState<Array<{ id: string; data: TwilioNumberDoc }>>([]);
  const [orderRows, setOrderRows] = useState<Array<{ id: string; data: OrderDoc }>>([]);
  const [smsRows, setSmsRows] = useState<Array<{ id: string; data: RawMessageData }>>([]);
  const [smsLoading, setSmsLoading] = useState(true);
  const [smsPageIndex, setSmsPageIndex] = useState(0);
  const [smsHasNext, setSmsHasNext] = useState(false);
  const [smsSearch, setSmsSearch] = useState('');
  const smsPageEndCursorsRef = useRef<QueryDocumentSnapshot[]>([]);
  const [rawHistory, setRawHistory] = useState<PhoneSample[]>([]);
  const [sampleIntervalMs, setSampleIntervalMs] = useState<SampleIntervalMs>(20000);
  const [liveWindowMin, setLiveWindowMin] = useState<LiveWindowMin>(60);
  const [viewMode, setViewMode] = useState<'live' | 'day'>('live');
  const [calendarDay, setCalendarDay] = useState(() => ymdLocal(Date.now()));

  const [addInput, setAddInput] = useState('');
  const [addBusy, setAddBusy] = useState(false);
  const [addMsg, setAddMsg] = useState<string | null>(null);
  const [confirmAddOpen, setConfirmAddOpen] = useState(false);
  const [pendingE164, setPendingE164] = useState<string | null>(null);

  const orderRowsRef = useRef(orderRows);
  const twilioRowsRef = useRef(twilioRows);
  orderRowsRef.current = orderRows;
  twilioRowsRef.current = twilioRows;

  const saveDebounce = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    const merged = loadStoredHistory();
    if (merged.length) {
      setRawHistory((prev) => {
        const byTs = new Map<number, PhoneSample>();
        for (const p of merged) byTs.set(p.ts, p);
        for (const p of prev) byTs.set(p.ts, p);
        return [...byTs.values()].sort((a, b) => a.ts - b.ts).slice(-MAX_RAW_HISTORY);
      });
    }
  }, []);

  const twilioQuery = useCallback(
    () => query(collection(getDbClient(), COLLECTIONS.twilioNumbers)),
    []
  );
  const mapTwilioDocs = useCallback(
    (snap: { docs: Array<{ id: string; data: () => unknown }> }) => {
      const rows = snap.docs.map((d) => ({ id: d.id, data: d.data() as TwilioNumberDoc }));
      rows.sort((a, b) => a.id.localeCompare(b.id));
      return rows;
    },
    []
  );
  const { data: visTwilioRows } = useVisibilitySnapshot<{ id: string; data: TwilioNumberDoc }>(
    twilioQuery,
    mapTwilioDocs,
    []
  );
  useEffect(() => {
    setTwilioRows(visTwilioRows);
  }, [visTwilioRows]);

  const ordersQuery = useCallback(
    () =>
      query(
        collectionGroup(getDbClient(), COLLECTIONS.orders),
        orderBy('updatedAt', 'desc'),
        limit(500)
      ),
    []
  );
  const mapOrderDocs = useCallback(
    (snap: { docs: Array<{ id: string; data: () => unknown }> }) =>
      snap.docs.map((d) => ({ id: d.id, data: d.data() as OrderDoc })),
    []
  );
  const { data: visOrderRows } = useVisibilitySnapshot<{ id: string; data: OrderDoc }>(
    ordersQuery,
    mapOrderDocs,
    []
  );
  useEffect(() => {
    setOrderRows(visOrderRows);
  }, [visOrderRows]);

  const loadSmsPage = useCallback(async (targetPageIndex: number) => {
    setSmsLoading(true);
    try {
      if (targetPageIndex === 0) {
        smsPageEndCursorsRef.current = [];
      }
      const col = collection(getDbClient(), COLLECTIONS.rawMessages);
      let q = query(col, orderBy('receivedAt', 'desc'), limit(SMS_PAGE_SIZE));
      if (targetPageIndex > 0) {
        const anchor = smsPageEndCursorsRef.current[targetPageIndex - 1];
        if (!anchor) {
          setSmsLoading(false);
          return;
        }
        q = query(col, orderBy('receivedAt', 'desc'), startAfter(anchor), limit(SMS_PAGE_SIZE));
      }
      const snap = await getDocs(q);
      const rows: Array<{ id: string; data: RawMessageData }> = snap.docs.map((d) => ({
        id: d.id,
        data: d.data() as RawMessageData,
      }));
      setSmsRows(rows);
      setSmsPageIndex(targetPageIndex);
      setSmsHasNext(snap.docs.length === SMS_PAGE_SIZE);
      const last = snap.docs[snap.docs.length - 1];
      if (last) {
        const next = smsPageEndCursorsRef.current.slice(0, targetPageIndex);
        next[targetPageIndex] = last;
        smsPageEndCursorsRef.current = next;
      }
    } catch (e) {
      console.error(e);
      setSmsRows([]);
      setSmsHasNext(false);
    } finally {
      setSmsLoading(false);
    }
  }, []);

  useEffect(() => {
    void loadSmsPage(0);
  }, [loadSmsPage]);

  useEffect(() => {
    setSmsSearch('');
  }, [smsPageIndex]);

  const smsFilteredRows = useMemo(() => {
    const needle = smsSearch.trim().toLowerCase();
    if (!needle) return smsRows;
    return smsRows.filter((r) => {
      const body = (r.data.body ?? '').toLowerCase();
      const from = (r.data.from ?? '').toLowerCase();
      const to = (r.data.to ?? '').toLowerCase();
      const orderId = (r.data.orderId ?? '').toLowerCase();
      return (
        body.includes(needle) ||
        from.includes(needle) ||
        to.includes(needle) ||
        orderId.includes(needle) ||
        r.id.toLowerCase().includes(needle)
      );
    });
  }, [smsRows, smsSearch]);

  const poolMetrics = useMemo(() => {
    const pool = twilioRows.filter((r) => r.data.state !== 'inactive').length;
    const reserved = twilioRows.filter((r) => r.data.state === 'reserved').length;
    const headroom = Math.max(0, pool - reserved);
    return { pool, reserved, headroom };
  }, [twilioRows]);

  const pipelineNow = useMemo(() => orderPipelineCounts(orderRows), [orderRows]);

  const scheduleSave = useCallback((samples: PhoneSample[]) => {
    if (saveDebounce.current) clearTimeout(saveDebounce.current);
    saveDebounce.current = setTimeout(() => saveStoredHistory(samples), 1500);
  }, []);

  const takeSample = useCallback(() => {
    const pipe = orderPipelineCounts(orderRowsRef.current);
    const tw = twilioRowsRef.current;
    const pool = tw.filter((r) => r.data.state !== 'inactive').length;
    const reserved = tw.filter((r) => r.data.state === 'reserved').length;
    const headroom = Math.max(0, pool - reserved);
    const point: PhoneSample = {
      ts: Date.now(),
      active: pipe.active,
      awaiting: pipe.awaiting,
      heading: pipe.heading,
      running: pipe.running,
      reserved,
      pool,
      headroom,
    };
    setRawHistory((prev) => {
      const next = [...prev, point].slice(-MAX_RAW_HISTORY);
      scheduleSave(next);
      return next;
    });
  }, [scheduleSave]);

  const hasData = twilioRows.length > 0;
  useEffect(() => {
    if (!hasData) return;
    takeSample();
    const id = setInterval(takeSample, sampleIntervalMs);
    return () => clearInterval(id);
  }, [hasData, takeSample, sampleIntervalMs]);

  const displayHistory = useMemo(() => {
    let pts = [...rawHistory].sort((a, b) => a.ts - b.ts);
    const now = Date.now();
    pts = pts.filter((p) => p.ts <= now + 5000);
    if (viewMode === 'day') {
      pts = pts.filter((p) => ymdLocal(p.ts) === calendarDay);
    } else {
      const cutoff = now - liveWindowMin * 60 * 1000;
      pts = pts.filter((p) => p.ts >= cutoff);
    }
    return pts;
  }, [rawHistory, viewMode, calendarDay, liveWindowMin]);

  const chartHistory = useMemo(
    () => downsample(displayHistory, CHART_MAX_POINTS),
    [displayHistory]
  );

  const orderChartProps = useMemo(() => {
    const labels = chartHistory.map((h) => fmtTime(h.ts));
    return {
      xLabels: labels,
      series: [
        { label: 'Active orders (non-terminal)', values: chartHistory.map((h) => h.active) },
      ],
    };
  }, [chartHistory]);

  const poolChartProps = useMemo(() => {
    const labels = chartHistory.map((h) => fmtTime(h.ts));
    return {
      xLabels: labels,
      series: [
        { label: 'Lines reserved', values: chartHistory.map((h) => h.reserved) },
        { label: 'Headroom', values: chartHistory.map((h) => h.headroom) },
      ],
    };
  }, [chartHistory]);

  function openAddConfirm() {
    setAddMsg(null);
    const n = normalizeE164ToCanonical(addInput.trim());
    if (!n.startsWith('+') || n.replace(/\D/g, '').length < 10) {
      setAddMsg('Enter a valid phone number (E.164 or US digits).');
      return;
    }
    setPendingE164(n);
    setConfirmAddOpen(true);
  }

  async function confirmAddPoolNumber() {
    if (!pendingE164) return;
    setAddBusy(true);
    setAddMsg(null);
    try {
      const r = await seedTwilioNumbers([pendingE164]);
      if (r.created > 0) {
        setAddMsg(`Added ${pendingE164} to the pool.`);
      } else if (r.skipped > 0) {
        setAddMsg('This number is already in the pool (unchanged).');
      }
      setAddInput('');
      setConfirmAddOpen(false);
      setPendingE164(null);
    } catch (e: unknown) {
      setAddMsg(e instanceof Error ? e.message : 'Could not add number');
      setConfirmAddOpen(false);
      setPendingE164(null);
    } finally {
      setAddBusy(false);
    }
  }

  return (
    <div className="mx-auto w-full min-h-0 max-w-7xl space-y-8 text-left">
      <header>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">
          Phone numbers
        </h1>
        <p className="mt-1 max-w-3xl text-sm text-muted-foreground">
          Number pool, live usage and inbound texts.
        </p>
      </header>

      <section className="rounded-xl border border-border bg-card p-4 shadow-sm">
        <h2 className="text-sm font-semibold text-foreground">Add pool number</h2>
        <p className="mt-1 text-xs text-muted-foreground">
          Buy the number in Twilio first, then add it here to make it available for drops.
        </p>
        <div className="mt-3 flex max-w-md flex-col gap-3 sm:flex-row sm:items-end">
          <div className="min-w-0 flex-1 space-y-1.5">
            <Label htmlFor="add-twilio" className="text-xs text-muted-foreground">
              Phone number
            </Label>
            <Input
              id="add-twilio"
              type="tel"
              inputMode="tel"
              autoComplete="tel"
              value={addInput}
              onChange={(e) => setAddInput(formatPhoneInputDisplay(e.target.value))}
              placeholder="+1 (555) 123-4567"
              className="font-mono text-sm"
            />
          </div>
          <Button
            type="button"
            size="sm"
            className="shrink-0 rounded-full btn-cta"
            disabled={addBusy}
            onClick={openAddConfirm}
          >
            Add to pool
          </Button>
        </div>
        {addMsg && <p className="mt-3 text-sm text-muted-foreground">{addMsg}</p>}

        <Dialog
          open={confirmAddOpen}
          onOpenChange={(open) => {
            setConfirmAddOpen(open);
            if (!open) setPendingE164(null);
          }}
        >
          <DialogContent className="sm:max-w-md" aria-describedby="add-pool-confirm-desc">
            <DialogHeader>
              <DialogTitle>Add this number to the pool?</DialogTitle>
              <DialogDescription id="add-pool-confirm-desc" className="space-y-3 pt-1 text-left">
                <span className="block text-foreground/90">
                  Are you sure you want to add this number? This will go into effect immediately for
                  new sessions once the line is available.
                </span>
                {pendingE164 && (
                  <span className="block rounded-lg border border-border bg-muted/40 px-3 py-2 font-mono text-sm text-foreground">
                    {pendingE164}
                  </span>
                )}
              </DialogDescription>
            </DialogHeader>
            <DialogFooter className="gap-2 sm:gap-3">
              <Button
                type="button"
                variant="outline"
                className="rounded-full"
                disabled={addBusy}
                onClick={() => {
                  setConfirmAddOpen(false);
                  setPendingE164(null);
                }}
              >
                Cancel
              </Button>
              <Button
                type="button"
                className="rounded-full btn-cta"
                disabled={addBusy || !pendingE164}
                onClick={() => void confirmAddPoolNumber()}
              >
                {addBusy ? 'Adding…' : 'Add number'}
              </Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>
      </section>

      <section>
        <h2 className="mb-2 text-sm font-semibold text-foreground">Pool</h2>
        <div className="overflow-x-auto rounded-xl border border-border bg-card">
          <table className="w-full min-w-[560px] text-left text-sm">
            <thead className="border-b border-border bg-muted/50 text-xs text-muted-foreground">
              <tr>
                <th className="px-3 py-2">Number</th>
                <th className="px-3 py-2">State</th>
                <th className="px-3 py-2">Session</th>
              </tr>
            </thead>
            <tbody>
              {twilioRows.map((r) => (
                <tr key={r.id} className="border-b border-border last:border-0">
                  <td className="px-3 py-2 font-mono text-xs">{r.id}</td>
                  <td className="px-3 py-2">{r.data.state}</td>
                  <td className="px-3 py-2 font-mono text-xs">{r.data.sessionId ?? '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
          {twilioRows.length === 0 && (
            <p className="px-3 py-8 text-center text-sm text-muted-foreground">
              No pool numbers yet.
            </p>
          )}
        </div>
      </section>

      <section className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
        <KpiCard label="Pool size" value={poolMetrics.pool} hint="Active lines" />
        <KpiCard label="In use" value={poolMetrics.reserved} hint="Reserved" />
        <KpiCard label="Headroom" value={poolMetrics.headroom} hint="Pool − reserved" />
        <KpiCard label="Active orders" value={pipelineNow.active} hint="In progress now" />
      </section>

      <section className="space-y-4 rounded-xl border border-border bg-card p-4 shadow-sm">
        <div className="flex flex-col gap-3 lg:flex-row lg:flex-wrap lg:items-end lg:justify-between">
          <div>
            <h2 className="text-sm font-semibold text-foreground">Usage over time</h2>
            <p className="text-xs text-muted-foreground">
              Line charts. Set the sample interval, time range, and span (or pick a day) below.
            </p>
          </div>
          <div className="flex flex-col gap-3 sm:flex-row sm:flex-wrap sm:items-end">
            <div className="flex min-w-[10rem] flex-col gap-1.5">
              <Label htmlFor="phone-chart-interval" className="text-xs text-muted-foreground">
                Sample interval
              </Label>
              <select
                id="phone-chart-interval"
                value={sampleIntervalMs}
                onChange={(e) => setSampleIntervalMs(Number(e.target.value) as SampleIntervalMs)}
                className="rounded-md border border-input bg-background px-2 py-1.5 text-sm"
              >
                <option value={5000}>5 seconds</option>
                <option value={20000}>20 seconds</option>
                <option value={60000}>1 minute</option>
                <option value={300000}>5 minutes</option>
              </select>
            </div>
            <div className="flex min-w-[10rem] flex-col gap-1.5">
              <Label htmlFor="phone-chart-range" className="text-xs text-muted-foreground">
                Time range
              </Label>
              <select
                id="phone-chart-range"
                value={viewMode}
                onChange={(e) => setViewMode(e.target.value as 'live' | 'day')}
                className="rounded-md border border-input bg-background px-2 py-1.5 text-sm"
              >
                <option value="live">Rolling (recent)</option>
                <option value="day">One calendar day</option>
              </select>
            </div>
            {viewMode === 'live' ? (
              <div className="flex min-w-[10rem] flex-col gap-1.5">
                <Label htmlFor="phone-chart-span" className="text-xs text-muted-foreground">
                  Span
                </Label>
                <select
                  id="phone-chart-span"
                  value={liveWindowMin}
                  onChange={(e) => setLiveWindowMin(Number(e.target.value) as LiveWindowMin)}
                  className="rounded-md border border-input bg-background px-2 py-1.5 text-sm"
                >
                  <option value={15}>15 minutes</option>
                  <option value={30}>30 minutes</option>
                  <option value={60}>1 hour</option>
                  <option value={240}>4 hours</option>
                  <option value={1440}>24 hours</option>
                </select>
              </div>
            ) : (
              <div className="flex min-w-[10rem] flex-col gap-1.5">
                <Label htmlFor="phone-chart-day" className="text-xs text-muted-foreground">
                  Date (local)
                </Label>
                <Input
                  id="phone-chart-day"
                  type="date"
                  value={calendarDay}
                  onChange={(e) => setCalendarDay(e.target.value)}
                  className="h-9 w-[11rem] rounded-md text-sm"
                />
              </div>
            )}
          </div>
        </div>

        <div>
          <h3 className="mb-2 text-xs font-medium text-muted-foreground">Order pipeline</h3>
          <AdminMultiLineChart
            title="Order pipeline"
            xLabels={orderChartProps.xLabels}
            series={orderChartProps.series}
          />
        </div>
        <div>
          <h3 className="mb-2 text-xs font-medium text-muted-foreground">Twilio pool</h3>
          <AdminMultiLineChart
            title="Twilio pool usage"
            xLabels={poolChartProps.xLabels}
            series={poolChartProps.series}
          />
        </div>
      </section>

      <section>
        <div className="mb-3 flex flex-col gap-3 sm:flex-row sm:flex-wrap sm:items-end sm:justify-between">
          <div>
            <h2 className="text-sm font-semibold text-foreground">Inbound SMS</h2>
            <p className="mt-1 text-xs text-muted-foreground">
              {SMS_PAGE_SIZE} per page. Search applies to the loaded page only.
            </p>
          </div>
          <div className="flex w-full max-w-md flex-col gap-1.5 sm:w-auto">
            <Label htmlFor="sms-search" className="text-xs text-muted-foreground">
              Search this page
            </Label>
            <Input
              id="sms-search"
              value={smsSearch}
              onChange={(e) => setSmsSearch(e.target.value)}
              placeholder="Body, from, to, order id…"
              className="h-9 text-sm"
            />
          </div>
        </div>

        <div className="overflow-x-auto rounded-xl border border-border bg-card">
          {smsLoading ? (
            <div className="flex items-center justify-center gap-2 py-16 text-sm text-muted-foreground">
              <Loader2 className="h-5 w-5 animate-spin" aria-hidden />
              Loading messages…
            </div>
          ) : smsRows.length === 0 ? (
            <p className="px-3 py-8 text-center text-sm text-muted-foreground">
              No messages on this page.
            </p>
          ) : (
            <table className="w-full min-w-[640px] text-left text-sm">
              <thead className="border-b border-border bg-muted/50 text-xs text-muted-foreground">
                <tr>
                  <th className="px-3 py-2">Received</th>
                  <th className="px-3 py-2">From</th>
                  <th className="px-3 py-2">To</th>
                  <th className="px-3 py-2">Order</th>
                  <th className="px-3 py-2">Body</th>
                </tr>
              </thead>
              <tbody>
                {smsFilteredRows.length === 0 ? (
                  <tr>
                    <td colSpan={5} className="px-3 py-8 text-center text-sm text-muted-foreground">
                      No rows match your search.
                    </td>
                  </tr>
                ) : (
                  smsFilteredRows.map((r) => (
                    <tr key={r.id} className="border-b border-border align-top last:border-0">
                      <td className="whitespace-nowrap px-3 py-2 text-xs text-muted-foreground">
                        {tsLabel(r.data.receivedAt)}
                      </td>
                      <td className="max-w-[140px] truncate px-3 py-2 font-mono text-xs">
                        {r.data.from ?? '—'}
                      </td>
                      <td className="max-w-[140px] truncate px-3 py-2 font-mono text-xs">
                        {r.data.to ?? '—'}
                      </td>
                      <td className="max-w-[120px] truncate px-3 py-2 font-mono text-xs">
                        {r.data.orderId ?? '—'}
                      </td>
                      <td className="max-w-md px-3 py-2">
                        <InboundSmsBodyCell body={r.data.body ?? ''} />
                      </td>
                    </tr>
                  ))
                )}
              </tbody>
            </table>
          )}
        </div>

        <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
          <p className="text-xs text-muted-foreground">
            Page {smsPageIndex + 1}
            {smsSearch.trim()
              ? ` · showing ${smsFilteredRows.length} of ${smsRows.length} on this page`
              : ''}
          </p>
          <div className="flex flex-wrap items-center gap-2">
            <Button
              type="button"
              variant="outline"
              size="sm"
              className="rounded-full"
              disabled={smsLoading || smsPageIndex === 0}
              onClick={() => void loadSmsPage(smsPageIndex - 1)}
            >
              Previous
            </Button>
            <Button
              type="button"
              variant="outline"
              size="sm"
              className="rounded-full"
              disabled={smsLoading || !smsHasNext}
              onClick={() => void loadSmsPage(smsPageIndex + 1)}
            >
              Next
            </Button>
            <Button
              type="button"
              variant="secondary"
              size="sm"
              className="rounded-full"
              disabled={smsLoading}
              onClick={() => void loadSmsPage(smsPageIndex)}
            >
              Refresh page
            </Button>
          </div>
        </div>
      </section>
    </div>
  );
}

function InboundSmsBodyCell({ body }: { body: string }) {
  const [expanded, setExpanded] = useState(false);
  const long = body.length > 140;
  return (
    <div className="text-xs leading-snug text-foreground">
      <p className={expanded ? 'whitespace-pre-wrap break-words' : long ? 'line-clamp-4' : ''}>
        {!body ? '—' : expanded || !long ? body : `${body.slice(0, 140)}…`}
      </p>
      {long && (
        <button
          type="button"
          className="mt-1 font-medium text-primary hover:underline"
          onClick={() => setExpanded((e) => !e)}
        >
          {expanded ? 'Collapse' : 'Expand'}
        </button>
      )}
    </div>
  );
}

function KpiCard({ label, value, hint }: { label: string; value: number; hint: string }) {
  const display = Number.isInteger(value) ? String(value) : value.toFixed(1);
  return (
    <div className="rounded-xl border border-border bg-card p-4 shadow-sm">
      <p className="text-xs font-medium uppercase tracking-wide text-muted-foreground">{label}</p>
      <p className="mt-1 text-2xl font-semibold tabular-nums text-foreground">{display}</p>
      <p className="mt-1 text-[11px] text-muted-foreground">{hint}</p>
    </div>
  );
}
