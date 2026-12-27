'use client';

import { useEffect, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import {
  collection,
  query,
  orderBy,
  limit,
  getDocs,
  doc,
  setDoc,
  onSnapshot,
  serverTimestamp,
} from 'firebase/firestore';
import { loadStripe, type Stripe } from '@stripe/stripe-js';
import { Elements } from '@stripe/react-stripe-js';
import { COLLECTIONS } from '@roomdrop/shared';
import { getDbClient } from '@/lib/firebaseClient';
import { useAuth } from '@/lib/authContext';
import {
  prepareDropPaymentIntent,
  createOrderSession,
  createLoyaltyOrder,
  getLoyaltyStatus,
  getNewDropRequestsPaused,
  cancelDropPaymentIntent,
  checkBuildingAvailability,
  type LoyaltyStatusResult,
  type CreateOrderSessionResult,
} from '@/lib/callable';
import { NavHeader } from '@/components/nav-header';
import { LoadingSpinner } from '@/components/loading-spinner';
import { StripeCardForm } from '@/components/stripe-card-form';
import { cn, formatE164Display, orderStatusLabel } from '@/lib/utils';
import {
  DEFAULT_MAP_CENTER,
  DEFAULT_MAP_ZOOM,
  loadMapbox,
  mapboxgl,
  MAPBOX_LIGHT_STYLE,
} from '@/lib/mapbox';

type Campus = { id: string; name: string };
type Building = { id: string; title: string; lat: number; lng: number; streetLine?: string };
type SavedAddress = {
  id: string;
  campusId?: string;
  buildingKey: string;
  buildingDisplayName: string;
  room: string;
};
type Step = 'location' | 'review' | 'payment' | 'placed';
type PaymentChoice = 'card' | 'loyalty';
type ActiveDrop = {
  orderId: string;
  status: string;
  dropBuildingLabel: string | null;
  etaText: string | null;
};

const TERMINAL_STATUSES = new Set(['delivered', 'canceled']);

function buildingsGeoJSON(buildings: Building[], selectedId: string | null): object {
  return {
    type: 'FeatureCollection',
    features: buildings.map((b) => ({
      type: 'Feature',
      geometry: { type: 'Point', coordinates: [b.lng, b.lat] },
      properties: { id: b.id, title: b.title, selected: b.id === selectedId },
    })),
  };
}

function OrderMap({
  buildings,
  selectedId,
  onSelect,
}: {
  buildings: Building[];
  selectedId: string | null;
  onSelect: (b: Building) => void;
}) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<mapboxgl.Map | null>(null);
  const onSelectRef = useRef(onSelect);
  const buildingsRef = useRef(buildings);
  const selectedIdRef = useRef(selectedId);
  const [ready, setReady] = useState(false);

  useEffect(() => {
    onSelectRef.current = onSelect;
  }, [onSelect]);
  useEffect(() => {
    buildingsRef.current = buildings;
  }, [buildings]);
  useEffect(() => {
    selectedIdRef.current = selectedId;
  }, [selectedId]);

  useEffect(() => {
    let cancelled = false;
    loadMapbox()
      .then(() => {
        if (cancelled || !containerRef.current || mapRef.current) return;
        const first = buildings[0];
        const center: [number, number] = first ? [first.lng, first.lat] : DEFAULT_MAP_CENTER;
        const map = new mapboxgl.Map({
          container: containerRef.current,
          style: MAPBOX_LIGHT_STYLE,
          center,
          zoom: first ? 15 : DEFAULT_MAP_ZOOM,
          attributionControl: false,
        });

        map.on('load', () => {
          if (cancelled) return;

          map.addSource('buildings', {
            type: 'geojson',
            data: buildingsGeoJSON(buildingsRef.current, selectedIdRef.current) as Parameters<
              typeof map.addSource
            >[1] extends { type: 'geojson'; data: infer D }
              ? D
              : never,
          });
          map.addLayer({
            id: 'buildings-circles',
            type: 'circle',
            source: 'buildings',
            paint: {
              'circle-radius': ['case', ['==', ['get', 'selected'], true], 9, 6],
              'circle-color': ['case', ['==', ['get', 'selected'], true], '#e10000', '#ffffff'],
              'circle-stroke-width': 2.5,
              'circle-stroke-color': [
                'case',
                ['==', ['get', 'selected'], true],
                '#ffffff',
                '#e10000',
              ],
              'circle-pitch-alignment': 'map',
            },
          });

          map.on('click', 'buildings-circles', (e) => {
            const id = e.features?.[0]?.properties?.id as string | undefined;
            const b = buildingsRef.current.find((x) => x.id === id);
            if (b) onSelectRef.current(b);
          });
          map.on('mouseenter', 'buildings-circles', () => {
            map.getCanvas().style.cursor = 'pointer';
          });
          map.on('mouseleave', 'buildings-circles', () => {
            map.getCanvas().style.cursor = '';
          });

          map.addSource('user-loc', {
            type: 'geojson',
            data: { type: 'FeatureCollection', features: [] } as Parameters<
              typeof map.addSource
            >[1] extends { type: 'geojson'; data: infer D }
              ? D
              : never,
          });
          map.addLayer({
            id: 'user-loc-circle',
            type: 'circle',
            source: 'user-loc',
            paint: {
              'circle-radius': 8,
              'circle-color': '#e10000',
              'circle-stroke-width': 2.5,
              'circle-stroke-color': '#ffffff',
              'circle-pitch-alignment': 'map',
            },
          });

          navigator.geolocation?.getCurrentPosition(
            (pos) => {
              if (cancelled) return;
              const src = map.getSource('user-loc') as { setData: (d: object) => void } | undefined;
              src?.setData({
                type: 'FeatureCollection',
                features: [
                  {
                    type: 'Feature',
                    geometry: {
                      type: 'Point',
                      coordinates: [pos.coords.longitude, pos.coords.latitude],
                    },
                    properties: {},
                  },
                ],
              });
            },
            () => {},
            { enableHighAccuracy: false, timeout: 10_000 }
          );

          setReady(true);
        });

        mapRef.current = map;
      })
      .catch(() => {});
    return () => {
      cancelled = true;
      mapRef.current?.remove();
      mapRef.current = null;
      setReady(false);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [buildings.map((b) => b.id).join(',')]);

  useEffect(() => {
    if (!ready || !mapRef.current) return;
    const src = mapRef.current.getSource('buildings') as
      { setData: (d: object) => void } | undefined;
    src?.setData(buildingsGeoJSON(buildings, selectedId));
  }, [ready, buildings, selectedId]);

  useEffect(() => {
    if (!ready || !mapRef.current || !selectedId) return;
    const b = buildings.find((x) => x.id === selectedId);
    if (b) mapRef.current.flyTo({ center: [b.lng, b.lat], zoom: 16, duration: 500 });
  }, [ready, selectedId, buildings]);

  return <div ref={containerRef} className="h-full w-full bg-gray-100" />;
}

function ActiveDropCard({ drop, onView }: { drop: ActiveDrop; onView: () => void }) {
  const label = orderStatusLabel(drop.status);
  return (
    <div className="flex flex-col gap-4">
      <div>
        <h1 className="text-2xl font-bold text-gray-900">You have an active drop</h1>
        <p className="mt-1 text-sm text-gray-500">
          Track your current order or wait for it to finish before placing a new one.
        </p>
      </div>

      <div className="rounded-2xl border border-gray-200 bg-white overflow-hidden">
        <div className="flex items-center gap-3 px-5 py-4 border-b border-gray-100">
          <span className="relative flex h-2.5 w-2.5 shrink-0">
            <span className="absolute inline-flex h-full w-full animate-ping rounded-full bg-[#e10000] opacity-50" />
            <span className="relative inline-flex h-2.5 w-2.5 rounded-full bg-[#e10000]" />
          </span>
          <span className="text-[15px] font-semibold text-gray-900">{label}</span>
          {drop.etaText && (
            <span className="ml-auto shrink-0 rounded-xl border border-gray-200 px-3 py-1.5 text-right">
              <span className="block text-[10px] font-medium uppercase tracking-wide text-gray-400">
                ETA
              </span>
              <span className="block text-sm font-semibold text-gray-900 leading-none">
                {drop.etaText}
              </span>
            </span>
          )}
        </div>

        {drop.dropBuildingLabel && (
          <div className="px-5 py-3.5">
            <p className="text-[10px] font-medium uppercase tracking-wide text-gray-400">
              Delivering to
            </p>
            <p className="mt-0.5 text-[15px] font-medium text-gray-900">{drop.dropBuildingLabel}</p>
          </div>
        )}
      </div>

      <button
        type="button"
        onClick={onView}
        className="flex w-full items-center justify-center gap-2 rounded-full bg-[#e10000] py-3.5 text-[15px] font-semibold text-white transition-[filter] hover:brightness-90"
      >
        View Drop
      </button>
    </div>
  );
}

export default function OrderPage() {
  const router = useRouter();
  const { user, loading: authLoading } = useAuth();

  const [campuses, setCampuses] = useState<Campus[]>([]);
  const [selectedCampus, setSelectedCampus] = useState<Campus | null>(null);
  const [buildings, setBuildings] = useState<Building[]>([]);
  const [selectedBuilding, setSelectedBuilding] = useState<Building | null>(null);
  const [room, setRoom] = useState('');
  const [loyalty, setLoyalty] = useState<LoyaltyStatusResult | null>(null);
  const [dropsPaused, setDropsPaused] = useState(false);
  const [runnersAvailable, setRunnersAvailable] = useState<boolean | null>(null);
  const [checkingRunners, setCheckingRunners] = useState(false);

  const [step, setStep] = useState<Step>('location');

  const [stripePromise, setStripePromise] = useState<Promise<Stripe | null> | null>(null);
  const [clientSecret, setClientSecret] = useState('');
  const [paymentIntentId, setPaymentIntentId] = useState('');
  const [stripeAmountCents, setStripeAmountCents] = useState(0);

  const [session, setSession] = useState<CreateOrderSessionResult | null>(null);

  const [activeDrop, setActiveDrop] = useState<ActiveDrop | null>(null);

  const [loadingInitial, setLoadingInitial] = useState(true);
  const [loadingBuildings, setLoadingBuildings] = useState(false);
  const [busyNext, setBusyNext] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const roomInputRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (!authLoading && !user) router.replace('/login');
  }, [authLoading, user, router]);

  useEffect(() => {
    if (!user) return;
    void loadInitial(user.uid);
  }, [user]);

  async function loadInitial(uid: string) {
    setLoadingInitial(true);
    try {
      const [campusSnap, addrSnap, loyaltyData, paused, ordersSnap] = await Promise.all([
        getDocs(
          query(collection(getDbClient(), COLLECTIONS.campuses), orderBy('sortIndex'), limit(20))
        ),
        getDocs(
          query(
            collection(getDbClient(), COLLECTIONS.users, uid, COLLECTIONS.userAddresses),
            orderBy('updatedAt', 'desc'),
            limit(1)
          )
        ),
        getLoyaltyStatus().catch(() => null),
        getNewDropRequestsPaused().catch(() => false),
        getDocs(
          query(
            collection(getDbClient(), COLLECTIONS.users, uid, COLLECTIONS.orders),
            orderBy('updatedAt', 'desc'),
            limit(10)
          )
        ).catch(() => null),
      ]);

      if (ordersSnap) {
        for (const d of ordersSnap.docs) {
          const data = d.data();
          const status = data.status as string;
          if (!TERMINAL_STATUSES.has(status)) {
            setActiveDrop({
              orderId: d.id,
              status,
              dropBuildingLabel: (data.dropBuildingLabel as string | undefined) ?? null,
              etaText: (data.etaText as string | undefined) ?? null,
            });
            break;
          }
        }
      }

      const loaded: Campus[] = campusSnap.docs
        .filter((d) => d.data().isLive === true)
        .map((d) => ({ id: d.id, name: (d.data().name as string) ?? d.id }));
      setCampuses(loaded);
      setLoyalty(loyaltyData);
      setDropsPaused(paused);

      if (!addrSnap.empty) {
        const d = addrSnap.docs[0]!;
        const data = d.data();
        const addr: SavedAddress = {
          id: d.id,
          campusId: data.campusId as string | undefined,
          buildingKey: data.buildingKey as string,
          buildingDisplayName: data.buildingDisplayName as string,
          room: data.room as string,
        };
        setRoom(addr.room ?? '');
        const matched = loaded.find((c) => c.id === addr.campusId) ?? null;
        if (matched) {
          setSelectedCampus(matched);
          const bldgs = await fetchBuildings(matched.id);
          const match = bldgs.find((b) => b.id === addr.buildingKey);
          if (match) setSelectedBuilding(match);
        } else if (loaded.length === 1) {
          setSelectedCampus(loaded[0]!);
          await fetchBuildings(loaded[0]!.id);
        }
      } else if (loaded.length === 1) {
        setSelectedCampus(loaded[0]!);
        await fetchBuildings(loaded[0]!.id);
      }
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : 'Failed to load');
    } finally {
      setLoadingInitial(false);
    }
  }

  async function fetchBuildings(campusId: string): Promise<Building[]> {
    const snap = await getDocs(
      query(
        collection(getDbClient(), COLLECTIONS.campuses, campusId, COLLECTIONS.campusBuildings),
        orderBy('sortIndex'),
        limit(50)
      )
    );
    const bldgs: Building[] = snap.docs
      .filter((d) => (d.data().isActive ?? true) === true)
      .map((d) => {
        const data = d.data();
        const map = (data.map as Record<string, number>) ?? {};
        return {
          id: d.id,
          title: (data.title as string) ?? d.id,
          lat: map.lat ?? 0,
          lng: map.lng ?? 0,
          streetLine: data.streetLine as string | undefined,
        };
      });
    setBuildings(bldgs);
    return bldgs;
  }

  async function onCampusChange(campusId: string) {
    const campus = campuses.find((c) => c.id === campusId) ?? null;
    setSelectedCampus(campus);
    setSelectedBuilding(null);
    setBuildings([]);
    setRunnersAvailable(null);
    if (!campus) return;
    setLoadingBuildings(true);
    try {
      await fetchBuildings(campus.id);
    } finally {
      setLoadingBuildings(false);
    }
  }

  function onBuildingChange(buildingId: string) {
    setSelectedBuilding(buildings.find((b) => b.id === buildingId) ?? null);
    setTimeout(() => roomInputRef.current?.focus(), 100);
  }

  const campusId = selectedCampus?.id;
  const buildingId = selectedBuilding?.id;
  useEffect(() => {
    setRunnersAvailable(null);
    if (!campusId || !buildingId) {
      setCheckingRunners(false);
      return;
    }
    let cancelled = false;
    setCheckingRunners(true);
    checkBuildingAvailability({ campusId, buildingId })
      .catch(() => true)
      .then((available) => {
        if (cancelled) return;
        setRunnersAvailable(available);
        setCheckingRunners(false);
      });
    return () => {
      cancelled = true;
    };
  }, [campusId, buildingId]);

  async function saveAddress() {
    if (!user || !selectedBuilding || !selectedCampus) return;
    const ref = doc(
      getDbClient(),
      COLLECTIONS.users,
      user.uid,
      COLLECTIONS.userAddresses,
      `${selectedCampus.id}_${selectedBuilding.id}`
    );
    await setDoc(ref, {
      campusId: selectedCampus.id,
      buildingKey: selectedBuilding.id,
      buildingDisplayName: selectedBuilding.title,
      room: room.trim(),
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }).catch(() => {});
  }

  async function proceedToReview() {
    setError(null);
    setStep('review');
  }

  async function proceedToPayment(choice: PaymentChoice) {
    setError(null);
    setBusyNext(true);
    try {
      if (choice === 'card') {
        const result = await prepareDropPaymentIntent();
        setStripePromise(loadStripe(result.publishableKey));
        setClientSecret(result.clientSecret);
        setPaymentIntentId(result.paymentIntentId);
        setStripeAmountCents(result.amountCents);
        setStep('payment');
      } else {
        await placeOrder(choice);
      }
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : 'Something went wrong');
    } finally {
      setBusyNext(false);
    }
  }

  async function onCardSuccess(id: string) {
    setError(null);
    setBusyNext(true);
    try {
      await placeOrder('card', id);
    } catch (e: unknown) {
      await cancelDropPaymentIntent({ paymentIntentId: id }).catch(() => {});
      setClientSecret('');
      setPaymentIntentId('');
      setStep('review');
      setError(e instanceof Error ? e.message : 'Failed to create order');
      setBusyNext(false);
    }
  }

  async function placeOrder(method: PaymentChoice, confirmedId?: string) {
    if (!selectedBuilding || !selectedCampus) return;
    const input = {
      deliveryBuildingLabel: `${selectedBuilding.title} · ${room.trim()}`,
      campusId: selectedCampus.id,
      dropBuildingId: selectedBuilding.id,
    };
    let result: CreateOrderSessionResult;
    if (method === 'card')
      result = await createOrderSession({
        ...input,
        paymentIntentId: confirmedId ?? paymentIntentId,
      });
    else result = await createLoyaltyOrder(input);
    setSession(result);
    void saveAddress();
    setStep('placed');
    setBusyNext(false);
  }

  useEffect(() => {
    if (step !== 'placed' || !session?.orderId || !user) return;
    const ref = doc(
      getDbClient(),
      COLLECTIONS.users,
      user.uid,
      COLLECTIONS.orders,
      session.orderId
    );
    const unsub = onSnapshot(ref, (snap) => {
      if (!snap.exists()) return;
      const data = snap.data();
      const status = data?.status as string | undefined;
      const lastRawMsg = data?.lastRawMessageId as string | undefined;
      if (status === 'canceled') return;
      const linked = !!lastRawMsg || (status !== 'awaiting_order_text' && !!status);
      if (linked) router.push(`/track?orderId=${session.orderId}`);
    });
    return () => unsub();
  }, [step, session?.orderId, user, router]);

  const showMap = step === 'location' && buildings.length > 0;
  const isNarrowStep = step === 'review' || step === 'payment' || step === 'placed';

  const noRunnersBlocking = runnersAvailable === false;
  const canContinue =
    !!selectedBuilding && !!room.trim() && !dropsPaused && !noRunnersBlocking && !checkingRunners;

  if (authLoading || loadingInitial) {
    return (
      <div className="flex h-screen flex-col bg-white">
        <NavHeader />
        <div className="flex flex-1 items-center justify-center">
          <LoadingSpinner size={24} />
        </div>
      </div>
    );
  }

  return (
    <div className="flex h-screen flex-col bg-white overflow-hidden">
      <NavHeader />

      {step === 'location' && (
        <div className="flex flex-1 overflow-hidden">
          <div className="flex w-full flex-col overflow-y-auto lg:w-[420px] lg:shrink-0 lg:border-r lg:border-gray-100">
            {activeDrop ? (
              <div className="flex flex-1 flex-col justify-center p-6">
                <ActiveDropCard
                  drop={activeDrop}
                  onView={() => router.push(`/track?orderId=${activeDrop.orderId}`)}
                />
              </div>
            ) : (
              <>
                <div className="flex flex-1 flex-col gap-5 p-6">
                  <div className="flex flex-col gap-2">
                    <label
                      htmlFor="campus-select"
                      className="text-xs font-medium uppercase tracking-wide text-gray-400"
                    >
                      University
                    </label>
                    <div className="relative">
                      <select
                        id="campus-select"
                        value={selectedCampus?.id ?? ''}
                        onChange={(e) => void onCampusChange(e.target.value)}
                        className="h-12 w-full appearance-none rounded-xl border border-gray-200 bg-white pl-4 pr-10 text-[15px] text-gray-900 outline-none transition-colors focus:border-gray-900 focus:ring-2 focus:ring-gray-900/10"
                      >
                        <option value="" disabled>
                          Select your university
                        </option>
                        {campuses.map((c) => (
                          <option key={c.id} value={c.id}>
                            {c.name}
                          </option>
                        ))}
                      </select>
                      <span className="pointer-events-none absolute right-4 top-1/2 -translate-y-1/2 text-gray-400">
                        ▾
                      </span>
                    </div>
                  </div>

                  {selectedCampus && (
                    <div className="flex flex-col gap-2">
                      <label
                        htmlFor="building-select"
                        className="text-xs font-medium uppercase tracking-wide text-gray-400"
                      >
                        Building
                      </label>
                      {loadingBuildings ? (
                        <div className="flex h-12 items-center gap-2 text-sm text-gray-400">
                          <LoadingSpinner size={16} />
                          Loading buildings…
                        </div>
                      ) : (
                        <div className="relative">
                          <select
                            id="building-select"
                            value={selectedBuilding?.id ?? ''}
                            onChange={(e) => onBuildingChange(e.target.value)}
                            className="h-12 w-full appearance-none rounded-xl border border-gray-200 bg-white pl-4 pr-10 text-[15px] text-gray-900 outline-none transition-colors focus:border-gray-900 focus:ring-2 focus:ring-gray-900/10"
                          >
                            <option value="" disabled>
                              Select your building
                            </option>
                            {buildings.map((b) => (
                              <option key={b.id} value={b.id}>
                                {b.title}
                              </option>
                            ))}
                          </select>
                          <span className="pointer-events-none absolute right-4 top-1/2 -translate-y-1/2 text-gray-400">
                            ▾
                          </span>
                        </div>
                      )}
                    </div>
                  )}

                  {selectedBuilding && (
                    <div className="flex flex-col gap-2">
                      <label
                        htmlFor="room-input"
                        className="text-xs font-medium uppercase tracking-wide text-gray-400"
                      >
                        Room number
                      </label>
                      <input
                        id="room-input"
                        ref={roomInputRef}
                        type="text"
                        inputMode="text"
                        autoComplete="off"
                        placeholder="e.g. 203"
                        value={room}
                        onChange={(e) => setRoom(e.target.value)}
                        className="h-12 w-full rounded-xl border border-gray-200 bg-white px-4 text-base outline-none transition-colors focus:border-gray-900 focus:ring-2 focus:ring-gray-900/10"
                      />
                    </div>
                  )}

                  {checkingRunners && selectedBuilding && (
                    <div className="flex items-center gap-2 text-sm text-gray-400">
                      <LoadingSpinner size={14} />
                      Checking availability…
                    </div>
                  )}

                  {!checkingRunners && noRunnersBlocking && (
                    <p className="rounded-xl border border-[#e10000]/20 bg-[#e10000]/5 px-4 py-3 text-sm text-[#e10000]">
                      No runners are available for this building right now. Try again later or pick
                      a different building.
                    </p>
                  )}

                  {dropsPaused && (
                    <p className="rounded-xl border border-gray-200 bg-gray-50 px-4 py-3 text-sm text-gray-500">
                      New drop requests are temporarily paused. Check back soon.
                    </p>
                  )}

                  {error && (
                    <p className="rounded-xl border border-[#e10000]/20 bg-[#e10000]/5 px-4 py-3 text-sm text-[#e10000]">
                      {error}
                    </p>
                  )}

                  <p className="text-center text-xs text-gray-400">
                    Don&apos;t see your campus?{' '}
                    <a
                      href="https://roomdrop.example.com/campuses"
                      target="_blank"
                      rel="noopener noreferrer"
                      className="underline underline-offset-2 hover:text-gray-600"
                    >
                      See where we operate
                    </a>
                  </p>
                </div>

                <div className="border-t border-gray-100 bg-white p-4">
                  <button
                    type="button"
                    disabled={!canContinue}
                    onClick={() => void proceedToReview()}
                    className="flex w-full items-center justify-center rounded-full bg-[#e10000] py-3.5 text-[15px] font-semibold text-white transition-[filter] hover:brightness-90 disabled:opacity-40"
                  >
                    Continue
                  </button>
                </div>
              </>
            )}
          </div>

          {showMap && (
            <div className="relative hidden flex-1 lg:block">
              <OrderMap
                buildings={buildings}
                selectedId={selectedBuilding?.id ?? null}
                onSelect={(b) => onBuildingChange(b.id)}
              />
            </div>
          )}
        </div>
      )}

      {isNarrowStep && (
        <div className="flex flex-1 flex-col overflow-y-auto">
          <div className="mx-auto w-full max-w-md px-6 py-8 space-y-6">
            {step === 'review' && selectedBuilding && (
              <ReviewStep
                campus={selectedCampus!}
                building={selectedBuilding}
                room={room}
                loyalty={loyalty}
                busy={busyNext}
                onBack={() => setStep('location')}
                onCard={() => void proceedToPayment('card')}
                onLoyalty={() => void proceedToPayment('loyalty')}
                error={error}
              />
            )}

            {step === 'payment' && stripePromise && clientSecret && (
              <Elements stripe={stripePromise} options={{ clientSecret }}>
                <PaymentStep
                  clientSecret={clientSecret}
                  amountCents={stripeAmountCents}
                  onSuccess={(id) => void onCardSuccess(id)}
                  onError={setError}
                  onBack={() => setStep('review')}
                  busy={busyNext}
                  error={error}
                />
              </Elements>
            )}

            {step === 'placed' && session && selectedBuilding && (
              <PlacedStep
                session={session}
                buildingTitle={selectedBuilding.title}
                room={room}
                onTrack={() => router.push(`/track?orderId=${session.orderId}`)}
              />
            )}
          </div>
        </div>
      )}
    </div>
  );
}

function ReviewStep({
  campus,
  building,
  room,
  loyalty,
  busy,
  onBack,
  onCard,
  onLoyalty,
  error,
}: {
  campus: Campus;
  building: Building;
  room: string;
  loyalty: LoyaltyStatusResult | null;
  busy: boolean;
  onBack: () => void;
  onCard: () => void;
  onLoyalty: () => void;
  error: string | null;
}) {
  const hasFreeOrder = (loyalty?.freeOrdersAvailable ?? 0) > 0;
  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-bold text-gray-900">Review</h1>
      </div>

      <div className="rounded-2xl border border-gray-200 bg-white divide-y divide-gray-100">
        <div className="px-5 py-4 space-y-0.5">
          <p className="text-xs font-medium uppercase tracking-wide text-gray-400">University</p>
          <p className="text-[15px] font-medium text-gray-900">{campus.name}</p>
        </div>
        <div className="px-5 py-4 space-y-0.5">
          <p className="text-xs font-medium uppercase tracking-wide text-gray-400">Delivering to</p>
          <p className="text-[15px] font-medium text-gray-900">
            {building.title}, Room {room}
          </p>
        </div>
        <div className="flex items-center justify-between px-5 py-4">
          <p className="text-[15px] text-gray-900">Drop fee</p>
          <p className="text-[15px] font-semibold text-gray-900">
            {hasFreeOrder ? <span className="text-green-700">Free</span> : 'See next step'}
          </p>
        </div>
      </div>

      {loyalty && loyalty.points > 0 && (
        <p className="text-sm text-gray-500">
          {loyalty.points} point{loyalty.points !== 1 ? 's' : ''}
          {hasFreeOrder
            ? ` · ${loyalty.freeOrdersAvailable} free drop${loyalty.freeOrdersAvailable !== 1 ? 's' : ''} available`
            : ''}
        </p>
      )}

      {error && (
        <p className="rounded-xl border border-[#e10000]/20 bg-[#e10000]/5 px-4 py-3 text-sm text-[#e10000]">
          {error}
        </p>
      )}

      <div className="space-y-3">
        {hasFreeOrder && (
          <button
            type="button"
            disabled={busy}
            onClick={onLoyalty}
            className="flex w-full items-center justify-center gap-2 rounded-full bg-[#e10000] py-3.5 text-[15px] font-semibold text-white transition-[filter] hover:brightness-90 disabled:opacity-50"
          >
            {busy && <LoadingSpinner size={16} />}
            Use a free drop
          </button>
        )}
        <button
          type="button"
          disabled={busy}
          onClick={onCard}
          className={cn(
            'flex w-full items-center justify-center gap-2 rounded-full py-3.5 text-[15px] font-semibold transition-[filter] disabled:opacity-50',
            hasFreeOrder
              ? 'border border-gray-200 bg-white text-gray-900 hover:bg-gray-50'
              : 'bg-[#e10000] text-white hover:brightness-90'
          )}
        >
          {busy && <LoadingSpinner size={16} />}
          {hasFreeOrder ? 'Pay with card instead' : 'Continue to payment'}
        </button>
      </div>

      <button
        type="button"
        onClick={onBack}
        className="block w-full text-center text-sm text-gray-400 hover:text-gray-700"
      >
        Back
      </button>
    </div>
  );
}

function PaymentStep({
  clientSecret,
  amountCents,
  onSuccess,
  onError,
  onBack,
  busy,
  error,
}: {
  clientSecret: string;
  amountCents: number;
  onSuccess: (id: string) => void;
  onError: (msg: string) => void;
  onBack: () => void;
  busy: boolean;
  error: string | null;
}) {
  return (
    <div className="space-y-6">
      <h1 className="text-2xl font-bold text-gray-900">Payment</h1>

      <div className="rounded-2xl border border-gray-200 bg-white p-5 space-y-4">
        <div className="flex items-center justify-between">
          <p className="text-[15px] text-gray-900">Drop fee</p>
          <p className="text-[15px] font-semibold text-gray-900">
            ${(amountCents / 100).toFixed(2)}
          </p>
        </div>
        <div className="border-t border-gray-100 pt-4">
          <StripeCardForm
            clientSecret={clientSecret}
            amountCents={amountCents}
            onSuccess={onSuccess}
            onError={onError}
            disabled={busy}
          />
        </div>
      </div>

      {error && (
        <p className="rounded-xl border border-[#e10000]/20 bg-[#e10000]/5 px-4 py-3 text-sm text-[#e10000]">
          {error}
        </p>
      )}

      <button
        type="button"
        onClick={onBack}
        className="block w-full text-center text-sm text-gray-400 hover:text-gray-700"
      >
        Back
      </button>

      <p className="text-center text-xs text-gray-400">
        A ${(amountCents / 100).toFixed(2)} hold will appear on your card. A tip is only charged if
        you add one after delivery.
      </p>
    </div>
  );
}

function PlacedStep({
  session,
  buildingTitle,
  room,
  onTrack,
}: {
  session: CreateOrderSessionResult;
  buildingTitle: string;
  room: string;
  onTrack: () => void;
}) {
  const [copied, setCopied] = useState(false);
  const displayNumber = formatE164Display(session.twilioNumberE164);

  function copyNumber() {
    void navigator.clipboard.writeText(session.twilioNumberE164).then(() => {
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    });
  }

  return (
    <div className="space-y-6">
      <div>
        <p className="text-xs font-medium uppercase tracking-wide text-gray-400 mb-1">
          Order placed
        </p>
        <h1 className="text-2xl font-bold text-gray-900">One more step</h1>
        <p className="mt-2 text-[15px] text-gray-500">
          Use this number as the gift recipient&apos;s phone in your delivery app. We&apos;ll
          receive the status texts and assign a runner.
        </p>
      </div>

      <div className="rounded-2xl border border-gray-200 bg-white px-5 py-4">
        <p className="text-xs font-medium uppercase tracking-wide text-gray-400">Delivering to</p>
        <p className="mt-0.5 text-[15px] font-medium text-gray-900">
          {buildingTitle}, Room {room}
        </p>
      </div>

      <button
        type="button"
        onClick={copyNumber}
        className="flex w-full items-center justify-between rounded-2xl border border-gray-200 bg-white px-5 py-4 text-left transition-colors hover:bg-gray-50"
      >
        <span className="text-xl font-semibold tabular-nums text-gray-900">{displayNumber}</span>
        <span className="ml-4 rounded-full border border-gray-200 px-3 py-1 text-sm font-medium text-gray-500">
          {copied ? 'Copied' : 'Copy'}
        </span>
      </button>

      <p className="text-sm text-gray-400">
        This may take up to 10 minutes after the first delivery text arrives.
      </p>

      <button
        type="button"
        onClick={onTrack}
        className="flex w-full items-center justify-center rounded-full bg-[#e10000] py-3.5 text-[15px] font-semibold text-white transition-[filter] hover:brightness-90"
      >
        Track my order
      </button>

      <p className="text-center text-xs text-gray-400">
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
  );
}
