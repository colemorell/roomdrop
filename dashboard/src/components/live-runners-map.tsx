'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { getDashboardRunnerLocations, type DashboardRunnerPin } from '@/lib/callable';
import {
  DEFAULT_MAP_CENTER,
  DEFAULT_MAP_ZOOM,
  loadMapbox,
  mapboxgl,
  isMapboxLoaded,
  MAPBOX_LIGHT_STYLE,
} from '@/lib/mapbox';

const POLL_MS = 5000;

function makeMarkerEl(runner: DashboardRunnerPin): HTMLDivElement {
  const wrap = document.createElement('div');
  wrap.className = 'rd-runner-pin';
  wrap.title = runner.firstName;
  const size = 44;
  wrap.style.width = `${size}px`;
  wrap.style.height = `${size}px`;
  wrap.style.borderRadius = '9999px';
  wrap.style.overflow = 'hidden';
  wrap.style.boxShadow = '0 0 0 2px rgba(255,255,255,0.95), 0 2px 10px rgba(0,0,0,0.18)';
  wrap.style.background = 'linear-gradient(180deg, #f4f4f5 0%, #e4e4e7 100%)';

  if (runner.selfieUrl) {
    const img = document.createElement('img');
    img.src = runner.selfieUrl;
    img.alt = '';
    img.width = size;
    img.height = size;
    img.style.display = 'block';
    img.style.width = '100%';
    img.style.height = '100%';
    img.style.objectFit = 'cover';
    img.referrerPolicy = 'no-referrer';
    img.onerror = () => {
      img.remove();
      wrap.style.display = 'flex';
      wrap.style.alignItems = 'center';
      wrap.style.justifyContent = 'center';
      wrap.style.fontSize = '13px';
      wrap.style.fontWeight = '600';
      wrap.style.color = '#52525b';
      wrap.textContent = runner.firstName.slice(0, 1).toUpperCase();
    };
    wrap.appendChild(img);
  } else {
    wrap.style.display = 'flex';
    wrap.style.alignItems = 'center';
    wrap.style.justifyContent = 'center';
    wrap.style.fontSize = '15px';
    wrap.style.fontWeight = '600';
    wrap.style.color = '#52525b';
    wrap.textContent = runner.firstName.slice(0, 1).toUpperCase();
  }

  return wrap;
}

export function LiveRunnersMap() {
  const containerRef = useRef<HTMLDivElement>(null);
  const mapRef = useRef<mapboxgl.Map | null>(null);
  const markersRef = useRef<Map<string, mapboxgl.Marker>>(new Map());
  const initialFitDoneRef = useRef(false);
  const [ready, setReady] = useState(isMapboxLoaded);
  const [initError, setInitError] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [runnerCount, setRunnerCount] = useState(0);

  const applyRunners = useCallback((runners: DashboardRunnerPin[]) => {
    const map = mapRef.current;
    if (!map) return;

    const nextIds = new Set(runners.map((r) => r.orderId));
    for (const [id, m] of markersRef.current) {
      if (!nextIds.has(id)) {
        m.remove();
        markersRef.current.delete(id);
      }
    }

    for (const r of runners) {
      const existing = markersRef.current.get(r.orderId);
      if (existing) {
        existing.setLngLat([r.lng, r.lat]);
        continue;
      }
      const el = makeMarkerEl(r);
      const marker = new mapboxgl.Marker({ element: el, anchor: 'center' })
        .setLngLat([r.lng, r.lat])
        .addTo(map);
      markersRef.current.set(r.orderId, marker);
    }

    setRunnerCount(runners.length);

    if (runners.length === 0) {
      initialFitDoneRef.current = false;
    } else if (!initialFitDoneRef.current) {
      initialFitDoneRef.current = true;
      const b = new mapboxgl.LngLatBounds(
        [runners[0].lng, runners[0].lat],
        [runners[0].lng, runners[0].lat]
      );
      for (let i = 1; i < runners.length; i++) {
        b.extend([runners[i].lng, runners[i].lat]);
      }
      map.fitBounds(b, { padding: 72, maxZoom: 16, duration: 600 });
    }
  }, []);

  useEffect(() => {
    if (!containerRef.current) return;
    let cancelled = false;
    void loadMapbox()
      .then(() => {
        if (cancelled || !containerRef.current) return;
        setReady(true);
        setInitError(null);
        const map = new mapboxgl.Map({
          container: containerRef.current,
          style: MAPBOX_LIGHT_STYLE,
          center: DEFAULT_MAP_CENTER,
          zoom: DEFAULT_MAP_ZOOM,
          pitch: 0,
          bearing: 0,
          attributionControl: true,
        });
        map.addControl(new mapboxgl.NavigationControl({ showCompass: false }), 'top-right');
        mapRef.current = map;
      })
      .catch((e: unknown) => {
        if (cancelled) return;
        setInitError(e instanceof Error ? e.message : 'Could not initialize Mapbox');
      });

    return () => {
      cancelled = true;
      mapRef.current?.remove();
      mapRef.current = null;
      markersRef.current.clear();
    };
  }, []);

  useEffect(() => {
    if (!ready) return;

    let cancelled = false;
    const tick = async () => {
      try {
        const { runners } = await getDashboardRunnerLocations();
        if (cancelled) return;
        setError(null);
        applyRunners(runners);
      } catch (e: unknown) {
        if (cancelled) return;
        setError(e instanceof Error ? e.message : 'Could not load runner locations');
      }
    };

    void tick();
    const id = window.setInterval(tick, POLL_MS);
    return () => {
      cancelled = true;
      window.clearInterval(id);
    };
  }, [ready, applyRunners]);

  return (
    <div className="space-y-2">
      <div className="flex items-center justify-between gap-2 text-xs text-muted-foreground">
        <span>Live runners (active orders)</span>
        <span>
          {runnerCount} on map
          {error ? (
            <span className="ml-2 text-destructive" title={error}>
              · error
            </span>
          ) : null}
        </span>
      </div>
      <div className="relative">
        <div
          ref={containerRef}
          className="h-[min(420px,55vh)] w-full overflow-hidden rounded-2xl border border-border shadow-sm"
        />
        {!ready ? (
          <div className="absolute inset-0 flex items-center justify-center rounded-2xl border border-border bg-muted/40 p-6 text-sm text-muted-foreground">
            {initError ?? 'Initializing Mapbox...'}
          </div>
        ) : null}
      </div>
    </div>
  );
}
