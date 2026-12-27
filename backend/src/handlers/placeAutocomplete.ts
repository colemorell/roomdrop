import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { requireUid } from '../auth/verifyAdmin';
import { googlePlacesApiKey } from '../params';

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

export async function placeAutocompleteHandler(
  request: CallableRequest<{ query?: unknown }>
): Promise<{ predictions: PlacePrediction[] }> {
  await requireUid(request);

  const query = typeof request.data?.query === 'string' ? request.data.query.trim() : '';
  if (query.length < 2) {
    return { predictions: [] };
  }

  const key = googlePlacesApiKey.value();
  if (!key) {
    throw new HttpsError('failed-precondition', 'Place search is unavailable. Try again later.');
  }

  const url = 'https://places.googleapis.com/v1/places:autocomplete';

  const res = await fetch(url, {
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
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    console.error('placeAutocomplete: JSON parse error', msg);
    throw new HttpsError('internal', 'Places API response was not valid JSON.');
  }

  if (!res.ok || body.error?.message) {
    console.error('placeAutocomplete: Places API error', res.status, body.error);
    throw new HttpsError('failed-precondition', 'Place search is unavailable. Try again later.');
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
      return {
        placeId: pp.placeId!,
        name,
        subtitle: sub,
      };
    })
    .filter((p): p is PlacePrediction => p != null);

  return { predictions };
}
