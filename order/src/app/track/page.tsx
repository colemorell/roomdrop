'use client';

import { Suspense, useEffect, useRef, useState } from 'react';
import { useRouter, useSearchParams } from 'next/navigation';
import { doc, onSnapshot, getDoc } from 'firebase/firestore';
import { ref as dbRef, onValue, push } from 'firebase/database';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { getDbClient, getRtdbClient } from '@/lib/firebaseClient';
import { ensureOrderChatMeta, recordTip } from '@/lib/callable';
import { useAuth } from '@/lib/authContext';
import { NavHeader } from '@/components/nav-header';
import { LoadingSpinner } from '@/components/loading-spinner';
import { cn, formatE164Display, orderStatusLabel } from '@/lib/utils';
import {
  DEFAULT_MAP_CENTER,
  DEFAULT_MAP_ZOOM,
  loadMapbox,
  mapboxgl,
  MAPBOX_LIGHT_STYLE,
} from '@/lib/mapbox';

const LOCATION_RETRY_MS = 3000;

type RunnerLoc = { lat: number; lng: number; heading?: number };
type ChatMessage = { id: string; senderUid: string; text: string; createdAt: number };
type Building = { lat: number; lng: number; title: string };

const TIP_OPTIONS: { label: string; cents: 0 | 100 | 200 | 300 }[] = [
  { label: 'No tip', cents: 0 },
  { label: '$1', cents: 100 },
  { label: '$2', cents: 200 },
  { label: '$3', cents: 300 },
];

function TipModal({
  orderId,
  runnerFirstName,
  onClose,
}: {
  orderId: string;
  runnerFirstName: string;
  onClose: () => void;
}) {
  const [selected, setSelected] = useState<0 | 100 | 200 | 300 | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const [submitted, setSubmitted] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit() {
    if (selected === null || submitting) return;
    setSubmitting(true);
    setError(null);
    try {
      const result = await recordTip({ orderId, tipAmountCents: selected });
      if (!result.success) {
        setError('Tipping has closed for this order.');
        return;
      }
      setSubmitted(true);
      setTimeout(onClose, 800);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Something went wrong');
    } finally {
      setSubmitting(false);
    }
  }

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-black/40 sm:items-center"
      onClick={onClose}
    >
      <div
        className="w-full max-w-sm rounded-t-2xl sm:rounded-2xl bg-white px-5 pb-8 pt-5 shadow-2xl"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="mb-5 text-center">
          <p className="text-lg font-bold text-gray-900">Tip {runnerFirstName}</p>
          <p className="mt-1 text-sm text-gray-500">100% goes directly to your runner.</p>
        </div>

        <div className="space-y-2.5 mb-5">
          {TIP_OPTIONS.map((opt) => (
            <button
              key={opt.cents}
              type="button"
              onClick={() => setSelected(opt.cents)}
              className={cn(
                'flex w-full items-center justify-between rounded-xl border px-4 py-3.5 text-sm font-medium transition-colors',
                selected === opt.cents
                  ? 'border-[#e10000]/40 bg-[#e10000]/6 text-gray-900'
                  : 'border-gray-200 bg-white text-gray-700 hover:bg-gray-50'
              )}
            >
              <span>{opt.label}</span>
              <span
                className={cn(
                  'flex h-5 w-5 items-center justify-center rounded-full border-2',
                  selected === opt.cents ? 'border-[#e10000] bg-[#e10000]' : 'border-gray-300'
                )}
              >
                {selected === opt.cents && (
                  <svg width="10" height="10" viewBox="0 0 10 10" fill="none">
                    <path
                      d="M2 5l2 2 4-4"
                      stroke="#fff"
                      strokeWidth="1.5"
                      strokeLinecap="round"
                      strokeLinejoin="round"
                    />
                  </svg>
                )}
              </span>
            </button>
          ))}
        </div>

        {error && (
          <p className="mb-3 rounded-xl border border-[#e10000]/20 bg-[#e10000]/5 px-4 py-2 text-sm text-[#e10000]">
            {error}
          </p>
        )}

        <button
          type="button"
          disabled={selected === null || submitting || submitted}
          onClick={() => void submit()}
          className="flex w-full items-center justify-center rounded-full bg-[#e10000] py-3.5 text-[15px] font-semibold text-white transition-[filter] hover:brightness-90 disabled:opacity-40"
        >
          {submitted
            ? 'Tip sent!'
            : submitting
              ? 'Sending…'
              : selected === null
                ? 'Select an amount'
                : selected === 0
                  ? 'Confirm — no tip'
                  : `Tip $${(selected / 100).toFixed(2)}`}
        </button>
        <button
          type="button"
          onClick={onClose}
          className="mt-3 block w-full text-center text-sm text-gray-400 hover:text-gray-700"
        >
          Cancel
        </button>
      </div>
    </div>
  );
}

function TipCard({ runnerFirstName, onTip }: { runnerFirstName: string; onTip: () => void }) {
  return (
    <button
      type="button"
      onClick={onTip}
      className="flex w-full items-center gap-3 rounded-2xl border border-gray-200 bg-white px-5 py-4 text-left transition-colors hover:bg-gray-50"
    >
      <span className="text-[#e10000] text-xl">♥</span>
      <div className="flex-1">
        <p className="text-[15px] font-semibold text-gray-900">Tip {runnerFirstName}</p>
        <p className="text-xs text-gray-500">100% goes to your runner.</p>
      </div>
      <svg width="14" height="14" viewBox="0 0 14 14" fill="none" className="text-gray-400">
        <path
          d="M5 2l5 5-5 5"
          stroke="currentColor"
          strokeWidth="1.5"
          strokeLinecap="round"
          strokeLinejoin="round"
        />
      </svg>
    </button>
  );
}

const STATUS_STEPS = [
  {
    label: 'Order placed',
    statuses: ['awaiting_order_text', 'order_detected', 'eta_received', 'eta_updated'],
  },
  { label: 'Runner assigned', statuses: ['courier_assigned', 'courier_heading_to_pickup'] },
  { label: 'Picked up', statuses: ['picked_up', 'delivering'] },
  { label: 'Delivered', statuses: ['delivered'] },
] as const;

function statusStepIndex(status: string, hasRunner: boolean): number {
  for (let i = 0; i < STATUS_STEPS.length; i++) {
    if ((STATUS_STEPS[i]!.statuses as readonly string[]).includes(status)) return i;
  }
  return hasRunner ? 1 : 0;
}

async function requestNotificationPermission() {
  if (typeof window === 'undefined' || !('Notification' in window)) return;
  if (Notification.permission === 'default') {
    await Notification.requestPermission();
  }
}

function sendNotification(title: string, body: string) {
  if (typeof window === 'undefined' || !('Notification' in window)) return;
  if (Notification.permission !== 'granted') return;
  new Notification(title, {
    body,
    icon: '/icon.png',
    badge: '/icon.png',
  });
}

function createRunnerMarkerElement(initials: string): HTMLDivElement {
  const el = document.createElement('div');
  Object.assign(el.style, {
    width: '40px',
    height: '40px',
    borderRadius: '50%',
    background: '#111827',
    color: '#ffffff',
    display: 'flex',
    alignItems: 'center',
    justifyContent: 'center',
    fontFamily: 'system-ui, sans-serif',
    fontSize: '14px',
    fontWeight: '700',
    border: '3px solid #ffffff',
    boxShadow: '0 2px 10px rgba(0,0,0,0.35)',
    userSelect: 'none',
    letterSpacing: '0.5px',
  });
  el.textContent = initials || '?';
  return el;
}

function TrackMap({
  building,
  runnerLoc,
  runnerInitials,
}: {
  building: Building | null;
  runnerLoc: RunnerLoc | null;
  runnerInitials: string;
}) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<mapboxgl.Map | null>(null);
  const runnerMarkerRef = useRef<mapboxgl.Marker | null>(null);
  const [ready, setReady] = useState(false);
  const buildingRef = useRef(building);
  const runnerLocRef = useRef(runnerLoc);
  const runnerInitialsRef = useRef(runnerInitials);

  useEffect(() => {
    buildingRef.current = building;
  }, [building]);
  useEffect(() => {
    runnerLocRef.current = runnerLoc;
  }, [runnerLoc]);
  useEffect(() => {
    runnerInitialsRef.current = runnerInitials;
  }, [runnerInitials]);

  function buildingGeoJSON(b: Building | null): object {
    return {
      type: 'FeatureCollection',
      features: b
        ? [
            {
              type: 'Feature',
              geometry: { type: 'Point', coordinates: [b.lng, b.lat] },
              properties: { title: b.title },
            },
          ]
        : [],
    };
  }

  useEffect(() => {
    let cancelled = false;
    loadMapbox()
      .then(() => {
        if (cancelled || !containerRef.current || mapRef.current) return;
        const b = buildingRef.current;
        const center: [number, number] = b ? [b.lng, b.lat] : DEFAULT_MAP_CENTER;
        const map = new mapboxgl.Map({
          container: containerRef.current,
          style: MAPBOX_LIGHT_STYLE,
          center,
          zoom: b ? 15 : DEFAULT_MAP_ZOOM,
          attributionControl: false,
        });
        map.on('load', () => {
          if (cancelled) return;

          map.addSource('building', {
            type: 'geojson',
            data: buildingGeoJSON(buildingRef.current) as Parameters<
              typeof map.addSource
            >[1] extends { type: 'geojson'; data: infer D }
              ? D
              : never,
          });
          map.addLayer({
            id: 'building-circle',
            type: 'circle',
            source: 'building',
            paint: {
              'circle-radius': 10,
              'circle-color': '#e10000',
              'circle-stroke-width': 3,
              'circle-stroke-color': '#ffffff',
              'circle-pitch-alignment': 'map',
            },
          });

          const rl = runnerLocRef.current;
          if (rl) {
            const el = createRunnerMarkerElement(runnerInitialsRef.current);
            runnerMarkerRef.current = new mapboxgl.Marker({ element: el })
              .setLngLat([rl.lng, rl.lat])
              .addTo(map);
          }

          setReady(true);
        });
        mapRef.current = map;
      })
      .catch(() => {});
    return () => {
      cancelled = true;
      runnerMarkerRef.current?.remove();
      runnerMarkerRef.current = null;
      mapRef.current?.remove();
      mapRef.current = null;
      setReady(false);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    if (!ready || !mapRef.current) return;
    const src = mapRef.current.getSource('building') as
      { setData: (d: object) => void } | undefined;
    src?.setData(buildingGeoJSON(building));
    if (building) mapRef.current.jumpTo({ center: [building.lng, building.lat], zoom: 15 });
  }, [ready, building]);

  useEffect(() => {
    if (!ready || !mapRef.current) return;
    if (!runnerLoc) {
      runnerMarkerRef.current?.remove();
      runnerMarkerRef.current = null;
      return;
    }
    if (!runnerMarkerRef.current) {
      const el = createRunnerMarkerElement(runnerInitials);
      runnerMarkerRef.current = new mapboxgl.Marker({ element: el })
        .setLngLat([runnerLoc.lng, runnerLoc.lat])
        .addTo(mapRef.current);
    } else {
      runnerMarkerRef.current.setLngLat([runnerLoc.lng, runnerLoc.lat]);
    }
  }, [ready, runnerLoc, runnerInitials]);

  useEffect(() => {
    if (!ready || !mapRef.current || !building || !runnerLoc) return;
    const bounds = new mapboxgl.LngLatBounds();
    bounds.extend([building.lng, building.lat]);
    bounds.extend([runnerLoc.lng, runnerLoc.lat]);
    mapRef.current.fitBounds(bounds, { padding: 80, maxZoom: 17, duration: 600 });
  }, [ready, building, runnerLoc]);

  return <div ref={containerRef} className="h-full w-full bg-gray-100" />;
}

function ChatPanel({ orderId, uid, ready }: { orderId: string; uid: string; ready: boolean }) {
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [draft, setDraft] = useState('');
  const [sending, setSending] = useState(false);
  const scrollRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!ready) return;
    const msgRef = dbRef(getRtdbClient(), `orderChats/${orderId}/messages`);
    const unsub = onValue(
      msgRef,
      (snap) => {
        const val = snap.val() as Record<
          string,
          { senderUid: string; text: string; createdAt: number }
        > | null;
        if (!val) {
          setMessages([]);
          return;
        }
        const parsed: ChatMessage[] = Object.entries(val).map(([id, m]) => ({
          id,
          senderUid: m.senderUid,
          text: m.text,
          createdAt: m.createdAt ?? 0,
        }));
        parsed.sort((a, b) => a.createdAt - b.createdAt);
        setMessages(parsed);
      },
      (e) => console.error('Chat listener failed', e)
    );
    return () => unsub();
  }, [orderId, ready]);

  useEffect(() => {
    if (scrollRef.current) {
      scrollRef.current.scrollTop = scrollRef.current.scrollHeight;
    }
  }, [messages.length]);

  async function sendMessage() {
    const text = draft.trim();
    if (!text || sending) return;
    setSending(true);
    setDraft('');
    try {
      const msgRef = dbRef(getRtdbClient(), `orderChats/${orderId}/messages`);
      await push(msgRef, {
        senderUid: uid,
        text,
        createdAt: Date.now(),
      });
    } catch {
      setDraft(text);
    } finally {
      setSending(false);
    }
  }

  return (
    <div className="flex flex-col rounded-2xl border border-gray-200 bg-white overflow-hidden">
      <div className="px-4 py-3 border-b border-gray-100">
        <p className="text-xs font-medium uppercase tracking-wide text-gray-400">Messages</p>
      </div>

      <div
        ref={scrollRef}
        className="flex flex-col gap-2 overflow-y-auto px-4 py-3"
        style={{ maxHeight: 280, minHeight: 80 }}
      >
        {messages.length === 0 ? (
          <p className="text-sm text-gray-400">No messages yet. Say hi to your runner.</p>
        ) : (
          messages.map((m) => {
            const mine = m.senderUid === uid;
            return (
              <div key={m.id} className={cn('flex', mine ? 'justify-end' : 'justify-start')}>
                <span
                  className={cn(
                    'max-w-[75%] rounded-2xl px-3 py-2 text-sm',
                    mine ? 'bg-[#e10000]/10 text-gray-900' : 'bg-gray-100 text-gray-900'
                  )}
                >
                  {m.text}
                </span>
              </div>
            );
          })
        )}
      </div>

      <div className="flex items-end gap-2 border-t border-gray-100 px-3 py-2.5">
        <input
          type="text"
          disabled={!ready}
          placeholder={ready ? 'Message your runner…' : 'Available once runner is assigned'}
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter' && !e.shiftKey && ready) {
              e.preventDefault();
              void sendMessage();
            }
          }}
          className="flex-1 rounded-full border border-gray-200 bg-gray-50 px-4 py-2 text-sm outline-none focus:border-gray-900 focus:ring-2 focus:ring-gray-900/10 disabled:cursor-not-allowed disabled:opacity-50"
        />
        <button
          type="button"
          disabled={!draft.trim() || sending || !ready}
          onClick={() => void sendMessage()}
          className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-[#e10000] text-white transition-[filter] hover:brightness-90 disabled:opacity-40"
        >
          {sending ? (
            <LoadingSpinner size={14} />
          ) : (
            <svg width="16" height="16" viewBox="0 0 16 16" fill="currentColor">
              <path
                d="M8 2.5a.5.5 0 0 1 .5.5v8.793l2.646-2.647a.5.5 0 1 1 .708.708l-3.5 3.5a.5.5 0 0 1-.708 0l-3.5-3.5a.5.5 0 1 1 .708-.708L7.5 11.793V3a.5.5 0 0 1 .5-.5z"
                transform="rotate(180 8 8)"
              />
            </svg>
          )}
        </button>
      </div>
    </div>
  );
}

function StatusProgress({ status, hasRunner }: { status: string; hasRunner: boolean }) {
  if (status === 'canceled') return null;
  const currentStep = statusStepIndex(status, hasRunner);
  return (
    <div className="flex items-center gap-0">
      {STATUS_STEPS.map((step, i) => {
        const done = i < currentStep;
        const active = i === currentStep;
        return (
          <div key={step.label} className="flex flex-1 flex-col items-center gap-1.5 relative">
            {i > 0 && (
              <div
                className={cn(
                  'absolute left-0 right-1/2 top-[9px] h-0.5 -translate-y-px',
                  done || active ? 'bg-[#e10000]' : 'bg-gray-200'
                )}
              />
            )}
            {i < STATUS_STEPS.length - 1 && (
              <div
                className={cn(
                  'absolute left-1/2 right-0 top-[9px] h-0.5 -translate-y-px',
                  done ? 'bg-[#e10000]' : 'bg-gray-200'
                )}
              />
            )}
            <div
              className={cn(
                'relative z-10 h-[18px] w-[18px] rounded-full border-2 transition-colors',
                done
                  ? 'border-[#e10000] bg-[#e10000]'
                  : active
                    ? 'border-[#e10000] bg-white'
                    : 'border-gray-200 bg-white'
              )}
            >
              {active && (
                <span className="absolute inset-0 flex items-center justify-center">
                  <span className="h-2 w-2 rounded-full bg-[#e10000]" />
                </span>
              )}
              {done && (
                <span className="absolute inset-0 flex items-center justify-center">
                  <svg width="10" height="10" viewBox="0 0 10 10" fill="none">
                    <path
                      d="M2 5l2 2 4-4"
                      stroke="#fff"
                      strokeWidth="1.5"
                      strokeLinecap="round"
                      strokeLinejoin="round"
                    />
                  </svg>
                </span>
              )}
            </div>
            <p
              className={cn(
                'text-center text-[10px] leading-tight',
                active ? 'font-semibold text-[#e10000]' : done ? 'text-gray-500' : 'text-gray-300'
              )}
            >
              {step.label}
            </p>
          </div>
        );
      })}
    </div>
  );
}

export default function TrackPage() {
  return (
    <Suspense
      fallback={
        <div className="flex min-h-screen flex-col bg-white">
          <NavHeader />
          <div className="flex flex-1 items-center justify-center">
            <LoadingSpinner size={24} />
          </div>
        </div>
      }
    >
      <TrackContent />
    </Suspense>
  );
}

function useIsDesktop(): boolean {
  const [isDesktop, setIsDesktop] = useState(false);
  useEffect(() => {
    const media = window.matchMedia('(min-width: 1024px)');
    const update = () => setIsDesktop(media.matches);
    update();
    media.addEventListener('change', update);
    return () => media.removeEventListener('change', update);
  }, []);
  return isDesktop;
}

function TrackContent() {
  const router = useRouter();
  const searchParams = useSearchParams();
  const orderId = searchParams.get('orderId');
  const { user, loading: authLoading } = useAuth();

  const [order, setOrder] = useState<OrderDoc | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [twilioNumber, setTwilioNumber] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);
  const [building, setBuilding] = useState<Building | null>(null);
  const [runnerLoc, setRunnerLoc] = useState<RunnerLoc | null>(null);
  const [tipWindowStatus, setTipWindowStatus] = useState<string>('');
  const [tipAmountCents, setTipAmountCents] = useState<number>(0);
  const [showTipModal, setShowTipModal] = useState(false);
  const prevStatusRef = useRef<string | null>(null);
  const notifPermissionAsked = useRef(false);
  const [chatReady, setChatReady] = useState(false);
  const isDesktop = useIsDesktop();

  const sessionId = order?.sessionId;
  const campusId = order?.campusId;
  const buildingId = order?.dropBuildingId;
  const courierId = order?.assignedCourierId;
  const orderEnded = order?.status === 'delivered' || order?.status === 'canceled';

  useEffect(() => {
    if (!authLoading && !user) router.replace('/login');
  }, [authLoading, user, router]);

  useEffect(() => {
    if (notifPermissionAsked.current) return;
    notifPermissionAsked.current = true;
    void requestNotificationPermission();
  }, []);

  useEffect(() => {
    if (!user || !orderId) return;
    const orderRef = doc(getDbClient(), COLLECTIONS.users, user.uid, COLLECTIONS.orders, orderId);
    const unsub = onSnapshot(
      orderRef,
      (snap) => {
        if (!snap.exists()) {
          setLoadError('Order not found.');
          return;
        }
        const data = snap.data() as OrderDoc;
        setOrder(data);

        setTipWindowStatus((data.tipWindowStatus as string) ?? '');
        setTipAmountCents(typeof data.tipAmountCents === 'number' ? data.tipAmountCents : 0);

        const prev = prevStatusRef.current;
        const curr = data.status;
        if (prev && prev !== curr) {
          const runnerFirst = data.assignedCourierDisplayName?.split(' ')[0] ?? 'Your runner';
          if (curr === 'courier_assigned')
            sendNotification('Runner assigned', `${runnerFirst} is heading to pick up your order.`);
          else if (curr === 'picked_up')
            sendNotification('Order picked up', `${runnerFirst} is on the way to you!`);
          else if (curr === 'delivering')
            sendNotification('On the way', `${runnerFirst} is delivering your order now.`);
          else if (curr === 'delivered')
            sendNotification('Delivered!', 'Your order has been delivered. Enjoy!');
        }
        prevStatusRef.current = curr;
      },
      (err) => {
        console.error(err);
        setLoadError('Failed to load order.');
      }
    );
    return () => unsub();
  }, [user, orderId]);

  useEffect(() => {
    if (!sessionId) return;
    let cancelled = false;
    getDoc(doc(getDbClient(), COLLECTIONS.orderSessions, sessionId))
      .then((snap) => {
        const number = snap.data()?.twilioNumberE164 as string | undefined;
        if (!cancelled && number) setTwilioNumber(number);
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [sessionId]);

  useEffect(() => {
    if (!campusId || !buildingId) return;
    let cancelled = false;
    getDoc(
      doc(getDbClient(), COLLECTIONS.campuses, campusId, COLLECTIONS.campusBuildings, buildingId)
    )
      .then((snap) => {
        const data = snap.data();
        const map = data?.map as { lat: number; lng: number } | undefined;
        if (cancelled || !map) return;
        setBuilding({ lat: map.lat, lng: map.lng, title: (data?.title as string) ?? '' });
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [campusId, buildingId]);

  // Chat rules read this meta node, so it must exist before messages can load.
  useEffect(() => {
    setChatReady(false);
    if (!orderId || !courierId) return;
    let cancelled = false;
    ensureOrderChatMeta({ orderId })
      .then(() => {
        if (!cancelled) setChatReady(true);
      })
      .catch((e) => console.error('Chat setup failed', e));
    return () => {
      cancelled = true;
    };
  }, [orderId, courierId]);

  useEffect(() => {
    setRunnerLoc(null);
    if (!orderId || !courierId || orderEnded) return;
    const locRef = dbRef(getRtdbClient(), `courierOrderLocations/${orderId}/location`);
    let unsub: (() => void) | undefined;
    let retry: number | undefined;
    const attach = () => {
      unsub = onValue(
        locRef,
        (snap) => {
          const val = snap.val() as RunnerLoc | null;
          setRunnerLoc(val?.lat && val?.lng ? val : null);
        },
        () => {
          setRunnerLoc(null);
          retry = window.setTimeout(attach, LOCATION_RETRY_MS);
        }
      );
    };
    attach();
    return () => {
      window.clearTimeout(retry);
      unsub?.();
    };
  }, [orderId, courierId, orderEnded]);

  function copyNumber() {
    if (!twilioNumber) return;
    void navigator.clipboard.writeText(twilioNumber).then(() => {
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    });
  }

  if (authLoading || (!order && !loadError)) {
    return (
      <div className="flex h-screen flex-col bg-white">
        <NavHeader />
        <div className="flex flex-1 items-center justify-center">
          <LoadingSpinner size={24} />
        </div>
      </div>
    );
  }

  if (loadError || !order) {
    return (
      <div className="flex min-h-screen flex-col bg-white">
        <NavHeader />
        <main className="mx-auto w-full max-w-lg px-4 pt-10">
          <p className="text-sm text-[#e10000]">{loadError ?? 'Something went wrong.'}</p>
          <button
            type="button"
            onClick={() => router.push('/order')}
            className="mt-6 rounded-full bg-[#e10000] px-6 py-3 text-sm font-semibold text-white"
          >
            Place a new order
          </button>
        </main>
      </div>
    );
  }

  const isDelivered = order.status === 'delivered';
  const isCanceled = order.status === 'canceled';
  const isFree = !!(order.loyaltyComped || order.welcomeOfferComped || order.paymentComped);
  const tipCharged = order.stripePaymentStatus === 'captured' && tipAmountCents > 0;
  const isDone = isDelivered || isCanceled;
  const isWaiting = order.status === 'awaiting_order_text';
  const runnerName = order.assignedCourierDisplayName ?? null;
  const buildingLabel = order.dropBuildingLabel ?? null;
  const showMap = !isCanceled;
  const runnerInitials = runnerName
    ? runnerName
        .trim()
        .split(/\s+/)
        .slice(0, 2)
        .map((w) => w[0]?.toUpperCase() ?? '')
        .join('')
    : '?';

  return (
    <div className="flex h-screen flex-col bg-white overflow-hidden">
      <NavHeader />

      {showTipModal && orderId && runnerName && (
        <TipModal
          orderId={orderId}
          runnerFirstName={runnerName.trim().split(/\s+/)[0] ?? 'your runner'}
          onClose={() => setShowTipModal(false)}
        />
      )}

      <div className="flex flex-1 flex-col overflow-hidden lg:flex-row">
        <div className="flex w-full flex-col overflow-y-auto lg:w-[420px] lg:shrink-0 lg:border-r lg:border-gray-100">
          {showMap && !isDesktop && (
            <div className="h-[240px] shrink-0">
              <TrackMap building={building} runnerLoc={runnerLoc} runnerInitials={runnerInitials} />
            </div>
          )}

          <div className="flex flex-1 flex-col gap-5 p-5">
            <div className="flex items-start justify-between gap-4">
              <div>
                <div className="flex items-center gap-2">
                  {!isDone && (
                    <span className="relative flex h-2.5 w-2.5 shrink-0">
                      <span className="absolute inline-flex h-full w-full animate-ping rounded-full bg-[#e10000] opacity-50" />
                      <span className="relative inline-flex h-2.5 w-2.5 rounded-full bg-[#e10000]" />
                    </span>
                  )}
                  <h1
                    className={cn(
                      'text-xl font-bold',
                      isCanceled ? 'text-gray-400' : 'text-gray-900'
                    )}
                  >
                    {orderStatusLabel(order.status)}
                  </h1>
                </div>
                {buildingLabel && <p className="mt-1 text-sm text-gray-500">{buildingLabel}</p>}
              </div>
              {order.etaText && !isDone && (
                <div className="shrink-0 rounded-xl border border-gray-200 px-3 py-2 text-right">
                  <p className="text-[10px] font-medium uppercase tracking-wide text-gray-400">
                    ETA
                  </p>
                  <p className="text-sm font-semibold text-gray-900">{order.etaText}</p>
                </div>
              )}
            </div>

            {!isCanceled && (
              <div className="rounded-2xl border border-gray-200 bg-white px-4 py-5">
                <StatusProgress status={order.status} hasRunner={!!courierId} />
              </div>
            )}

            {isWaiting && twilioNumber && (
              <div className="rounded-2xl border border-gray-200 bg-white p-5 space-y-3">
                <p className="text-sm font-medium text-gray-900">
                  Waiting for the delivery app to text us
                </p>
                <p className="text-sm text-gray-500">
                  Make sure you entered this number as the gift recipient.
                </p>
                <button
                  type="button"
                  onClick={copyNumber}
                  className="flex w-full items-center justify-between rounded-xl border border-gray-200 px-4 py-3 text-left transition-colors hover:bg-gray-50"
                >
                  <span className="text-lg font-semibold tabular-nums text-gray-900">
                    {formatE164Display(twilioNumber)}
                  </span>
                  <span className="rounded-full border border-gray-200 px-3 py-1 text-sm font-medium text-gray-500">
                    {copied ? 'Copied' : 'Copy'}
                  </span>
                </button>
                <div className="flex items-center gap-2 text-sm text-gray-400">
                  <LoadingSpinner size={14} />
                  Waiting for first message…
                </div>
              </div>
            )}

            {runnerName && !isCanceled && (
              <div className="rounded-2xl border border-gray-200 bg-white px-5 py-4 space-y-0.5">
                <p className="text-[10px] font-medium uppercase tracking-wide text-gray-400">
                  Your runner
                </p>
                <p className="text-[15px] font-semibold text-gray-900">{runnerName}</p>
              </div>
            )}

            {tipWindowStatus === 'open' &&
              !isFree &&
              tipAmountCents === 0 &&
              runnerName &&
              orderId && (
                <TipCard
                  runnerFirstName={runnerName.trim().split(/\s+/)[0] ?? 'your runner'}
                  onTip={() => setShowTipModal(true)}
                />
              )}

            {isDelivered && order.deliveryPhotoUrl && (
              <div className="rounded-2xl overflow-hidden border border-gray-200">
                {/* eslint-disable-next-line @next/next/no-img-element */}
                <img
                  src={order.deliveryPhotoUrl}
                  alt="Delivery photo"
                  className="w-full object-cover"
                  style={{ maxHeight: 260 }}
                />
                <div className="px-4 py-2.5">
                  <p className="text-xs text-gray-400">Delivery photo from your runner</p>
                </div>
              </div>
            )}

            {order.paymentAmountCents != null && (
              <div className="rounded-2xl border border-gray-200 bg-white px-5 py-4 space-y-0.5">
                <p className="text-[10px] font-medium uppercase tracking-wide text-gray-400">
                  {tipCharged ? 'Total with tip' : 'Drop fee'}
                </p>
                <p className="text-[15px] font-semibold text-gray-900">
                  {isFree ? 'Free' : `$${(order.paymentAmountCents / 100).toFixed(2)}`}
                </p>
              </div>
            )}

            {!isCanceled && orderId && user && (
              <ChatPanel orderId={orderId} uid={user.uid} ready={chatReady} />
            )}

            <div className="space-y-3">
              {isDone && (
                <button
                  type="button"
                  onClick={() => router.push('/order')}
                  className="flex w-full items-center justify-center rounded-full bg-[#e10000] py-3.5 text-[15px] font-semibold text-white transition-[filter] hover:brightness-90"
                >
                  Place a new order
                </button>
              )}
              <button
                type="button"
                onClick={() => router.push('/history')}
                className="flex w-full items-center justify-center rounded-full border border-gray-200 py-3.5 text-[15px] font-semibold text-gray-700 transition-colors hover:bg-gray-50"
              >
                Order history
              </button>
            </div>

            <p className="pb-4 text-center text-xs text-gray-400">
              Need help?{' '}
              <a
                href="https://roomdrop.example.com/faq"
                target="_blank"
                rel="noopener noreferrer"
                className="underline underline-offset-2 hover:text-gray-700"
              >
                FAQ
              </a>
            </p>
          </div>
        </div>

        {showMap && isDesktop && (
          <div className="relative flex-1">
            <TrackMap building={building} runnerLoc={runnerLoc} runnerInitials={runnerInitials} />
          </div>
        )}
      </div>
    </div>
  );
}
