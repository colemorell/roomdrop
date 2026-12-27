'use client';

import { useEffect, useRef, useState } from 'react';
import {
  DEFAULT_MAP_CENTER,
  DEFAULT_MAP_ZOOM,
  loadMapbox,
  mapboxgl,
  isMapboxLoaded,
  MAPBOX_LIGHT_STYLE,
} from '@/lib/mapbox';

const [DEFAULT_LNG, DEFAULT_LAT] = DEFAULT_MAP_CENTER;

function parseCoord(s: string): number | null {
  const n = parseFloat(s.trim());
  return Number.isFinite(n) ? n : null;
}

export type CampusMapExistingPin = {
  id: string;
  title: string;
  lat: number;
  lng: number;
};

type Props = {
  lat: string;
  lng: string;
  onChange: (lat: string, lng: string) => void;
  existingPins?: CampusMapExistingPin[];
};

export function CampusMapLocationPicker({ lat, lng, onChange, existingPins = [] }: Props) {
  const containerRef = useRef<HTMLDivElement>(null);
  const mapRef = useRef<mapboxgl.Map | null>(null);
  const markerRef = useRef<mapboxgl.Marker | null>(null);
  const existingMarkersRef = useRef<mapboxgl.Marker[]>([]);
  const onChangeRef = useRef(onChange);
  onChangeRef.current = onChange;

  const [ready, setReady] = useState(isMapboxLoaded);
  const [mapReady, setMapReady] = useState(false);
  const [initError, setInitError] = useState<string | null>(null);

  useEffect(() => {
    if (!containerRef.current) return;
    let cancelled = false;
    void loadMapbox()
      .then(() => {
        if (cancelled || !containerRef.current) return;
        setReady(true);
        setInitError(null);
        setMapReady(false);
        const startLat = parseCoord(lat) ?? DEFAULT_LAT;
        const startLng = parseCoord(lng) ?? DEFAULT_LNG;

        const map = new mapboxgl.Map({
          container: containerRef.current,
          style: MAPBOX_LIGHT_STYLE,
          center: [startLng, startLat],
          zoom: startLat === DEFAULT_LAT && startLng === DEFAULT_LNG ? DEFAULT_MAP_ZOOM : 16,
          pitch: 0,
          bearing: 0,
        });
        map.addControl(new mapboxgl.NavigationControl({ showCompass: false }), 'top-right');
        mapRef.current = map;

        const el = document.createElement('div');
        el.style.width = '28px';
        el.style.height = '28px';
        el.style.borderRadius = '9999px';
        el.style.background = '#dc2626';
        el.style.border = '3px solid white';
        el.style.boxShadow = '0 2px 10px rgba(0,0,0,0.25)';
        el.title = 'Drag or click map to move';

        const marker = new mapboxgl.Marker({ element: el, draggable: true })
          .setLngLat([startLng, startLat])
          .addTo(map);
        markerRef.current = marker;

        const emit = (lngLat: mapboxgl.LngLat) => {
          onChangeRef.current(lngLat.lat.toFixed(6), lngLat.lng.toFixed(6));
        };

        marker.on('dragend', () => {
          emit(marker.getLngLat());
        });

        map.on('click', (e) => {
          marker.setLngLat(e.lngLat);
          emit(e.lngLat);
        });

        map.once('load', () => {
          if (!cancelled) setMapReady(true);
        });
      })
      .catch((e: unknown) => {
        if (cancelled) return;
        setInitError(e instanceof Error ? e.message : 'Could not initialize Mapbox');
      });

    return () => {
      cancelled = true;
      setMapReady(false);
      markerRef.current?.remove();
      markerRef.current = null;
      mapRef.current?.remove();
      mapRef.current = null;
    };
  }, []);

  useEffect(() => {
    const marker = markerRef.current;
    if (!marker) return;
    const plat = parseCoord(lat);
    const plng = parseCoord(lng);
    if (plat === null || plng === null) return;
    const cur = marker.getLngLat();
    if (Math.abs(cur.lat - plat) < 1e-7 && Math.abs(cur.lng - plng) < 1e-7) return;
    marker.setLngLat([plng, plat]);
    mapRef.current?.easeTo({ center: [plng, plat], duration: 400 });
  }, [lat, lng]);

  useEffect(() => {
    if (!mapReady) return;
    const map = mapRef.current;
    if (!map) return;

    existingMarkersRef.current.forEach((m) => m.remove());
    existingMarkersRef.current = [];

    for (const p of existingPins) {
      const el = document.createElement('div');
      el.style.width = '10px';
      el.style.height = '10px';
      el.style.borderRadius = '9999px';
      el.style.background = '#64748b';
      el.style.border = '2px solid white';
      el.style.boxShadow = '0 1px 4px rgba(0,0,0,0.2)';
      el.title = p.title;
      const m = new mapboxgl.Marker({ element: el }).setLngLat([p.lng, p.lat]).addTo(map);
      existingMarkersRef.current.push(m);
    }

    return () => {
      existingMarkersRef.current.forEach((m) => m.remove());
      existingMarkersRef.current = [];
    };
  }, [mapReady, existingPins, ready]);

  return (
    <div className="space-y-2">
      {ready ? (
        <p className="text-xs text-muted-foreground">
          Click the map or drag the <span className="font-medium text-destructive">red pin</span> to
          set coordinates. Gray dots are other buildings on this campus.
        </p>
      ) : null}
      <div className="relative">
        <div
          ref={containerRef}
          className="h-[min(340px,50vh)] w-full overflow-hidden rounded-xl border border-border shadow-sm"
        />
        {!ready ? (
          <div className="absolute inset-0 flex items-center justify-center rounded-xl border border-border bg-muted/40 p-4 text-sm text-muted-foreground">
            {initError ?? 'Initializing Mapbox...'}
          </div>
        ) : null}
      </div>
    </div>
  );
}
