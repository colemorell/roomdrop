import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { googlePlacesApiKey } from '../params';
import { enforceIpRateLimit } from '../services/ipRateLimit';
import { clientIp } from '../utils/clientIp';

const SEARCHES_PER_DAY = 300;
const DAY_MS = 24 * 60 * 60 * 1000;

interface PlacePrediction {
  placeId: string;
  name: string;
  subtitle: string;
}

const COLLEGE_AUTOCOMPLETE_PRIMARY_TYPES = [
  'university',
  'educational_institution',
  'research_institute',
  'school',
] as const;

const EXCLUDED_PRIMARY_TYPE_HINTS = new Set(['preschool', 'primary_school']);

interface PlacesAutocompleteNewResponse {
  suggestions?: Array<{
    placePrediction?: {
      placeId?: string;
      text?: { text?: string };
      types?: string[];
      primaryType?: string;
      structuredFormat?: {
        mainText?: { text?: string };
        secondaryText?: { text?: string };
      };
    };
  }>;
  error?: { code?: number; message?: string; status?: string; details?: unknown };
}

function isCollegeCandidate(pp: { types?: string[]; primaryType?: string }): boolean {
  const primary = pp.primaryType ?? '';
  if (primary && EXCLUDED_PRIMARY_TYPE_HINTS.has(primary)) return false;
  const types = pp.types ?? [];
  if (types.some((t) => EXCLUDED_PRIMARY_TYPE_HINTS.has(t))) return false;
  return true;
}

export async function placeAutocompletePublicHandler(
  request: CallableRequest<{ query?: unknown }>
): Promise<{ predictions: PlacePrediction[] }> {
  const query = typeof request.data?.query === 'string' ? request.data.query.trim() : '';
  if (query.length < 2 || query.length > 80) {
    return { predictions: [] };
  }

  const key = googlePlacesApiKey.value();
  if (!key) {
    throw new HttpsError('failed-precondition', 'College search is unavailable right now.');
  }

  await enforceIpRateLimit({
    scope: 'places',
    ip: clientIp(request),
    limit: SEARCHES_PER_DAY,
    windowMs: DAY_MS,
  });

  const res = await fetch('https://places.googleapis.com/v1/places:autocomplete', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Goog-Api-Key': key,
      'X-Goog-FieldMask':
        'suggestions.placePrediction(placeId,text,types,primaryType,structuredFormat)',
    },
    body: JSON.stringify({
      input: query,
      languageCode: 'en',
      includedRegionCodes: ['us'],
      includedPrimaryTypes: [...COLLEGE_AUTOCOMPLETE_PRIMARY_TYPES],
    }),
  });

  let body: PlacesAutocompleteNewResponse;
  try {
    body = (await res.json()) as PlacesAutocompleteNewResponse;
  } catch {
    throw new HttpsError('internal', 'Places API response was not valid JSON.');
  }

  if (!res.ok || body.error?.message) {
    console.error('placeAutocompletePublic: Places API error', res.status, body.error);
    throw new HttpsError('failed-precondition', 'College search is unavailable right now.');
  }

  const predictions: PlacePrediction[] = (body.suggestions ?? [])
    .map((s) => s.placePrediction)
    .filter(
      (pp): pp is NonNullable<typeof pp> => pp != null && !!pp.placeId && isCollegeCandidate(pp)
    )
    .map((pp) => {
      const main = pp.structuredFormat?.mainText?.text?.trim();
      const sub = pp.structuredFormat?.secondaryText?.text?.trim() ?? '';
      const fallbackName = pp.text?.text?.trim() ?? '';
      const name = main || fallbackName;
      if (!name) return null;
      return { placeId: pp.placeId!, name, subtitle: sub };
    })
    .filter((p): p is PlacePrediction => p != null);

  return { predictions };
}
