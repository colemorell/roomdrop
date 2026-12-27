import { httpsCallable } from 'firebase/functions';
import { getFunctionsClient } from './firebaseClient';
import mapboxgl from 'mapbox-gl';
import 'mapbox-gl/dist/mapbox-gl.css';

let loadPromise: Promise<string> | null = null;
let cachedToken: string | null = null;
const TOKEN_TIMEOUT_MS = 10000;

export const DEFAULT_MAP_CENTER: [number, number] = [-98.5795, 39.8283];
export const DEFAULT_MAP_ZOOM = 3;

export const MAPBOX_LIGHT_STYLE = 'mapbox://styles/mapbox/light-v11';

function envToken(): string | null {
  const t = process.env.NEXT_PUBLIC_MAPBOX_ACCESS_TOKEN;
  return typeof t === 'string' && t.trim().length > 0 ? t.trim() : null;
}

export function isMapboxLoaded(): boolean {
  return !!cachedToken;
}

async function fetchToken(): Promise<string> {
  if (cachedToken) return cachedToken;
  const fromEnv = envToken();
  if (fromEnv) {
    cachedToken = fromEnv;
    mapboxgl.accessToken = cachedToken;
    return cachedToken;
  }
  const fn = httpsCallable<Record<string, never>, { token: string }>(
    getFunctionsClient(),
    'getMapboxToken'
  );
  const res = await Promise.race([
    fn({}),
    new Promise<never>((_, reject) =>
      window.setTimeout(() => reject(new Error('Mapbox token request timed out')), TOKEN_TIMEOUT_MS)
    ),
  ]);
  const token = typeof res.data?.token === 'string' ? res.data.token.trim() : '';
  if (!token) {
    throw new Error('Mapbox token missing from getMapboxToken callable response');
  }
  cachedToken = token;
  mapboxgl.accessToken = token;
  return token;
}

export async function loadMapbox(): Promise<string> {
  if (!loadPromise) {
    loadPromise = fetchToken().catch((e) => {
      loadPromise = null;
      throw e;
    });
  }
  return loadPromise;
}

export { mapboxgl };
