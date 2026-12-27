import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { openaiApiKey } from '../params';
import { requireAdmin } from '../auth/verifyAdmin';

const DEFAULT_MODEL = 'gpt-4o-mini';

type GenerateBody = {
  brief?: string;
};

function isRecord(v: unknown): v is Record<string, unknown> {
  return typeof v === 'object' && v !== null && !Array.isArray(v);
}

export type GenerateAroundCampusDraftResult = {
  title: string;
  cardBody: string;
  articleSections: Array<{ heading: string; body: string }>;
  placeName: string;
  sortIndex: number;
  notes?: string;
};

export async function generateAroundCampusDraftHandler(
  request: CallableRequest<GenerateBody>
): Promise<GenerateAroundCampusDraftResult> {
  await requireAdmin(request);

  const key = openaiApiKey.value()?.trim();
  if (!key) {
    throw new HttpsError('failed-precondition', 'OPENAI_API_KEY is not configured.');
  }

  const data = request.data;
  if (!isRecord(data)) {
    throw new HttpsError('invalid-argument', 'Expected object body');
  }

  const brief = typeof data.brief === 'string' ? data.brief.trim() : '';
  if (!brief) {
    throw new HttpsError('invalid-argument', 'brief is required');
  }
  if (brief.length > 12000) {
    throw new HttpsError('invalid-argument', 'brief is too long (max 12000 characters)');
  }

  const system = `You write "Around Campus" place recommendations for the RoomDrop iOS app (campus food delivery).

The home feed shows a card (place name + one-line preview + hero image — image uploaded separately by staff).
Tapping opens a magazine-style article about the place. The CTA opens the customer's delivery app and searches for the place.

Output ONLY JSON matching this schema. No markdown fences.
{
  "title": "string, short place name (e.g. Campus Deli)",
  "cardBody": "string, ONE sentence teaser for the card (no line breaks)",
  "articleSections": [ { "heading": "string or empty", "body": "string markdown-free paragraph(s)" } ],
  "placeName": "string, exact search query for the delivery app (usually same as title, can be more specific)",
  "sortIndex": 0,
  "notes": "optional short string — e.g. what you assumed"
}

Rules:
- 2 to 4 article sections. Each body should be at least 2 sentences.
- Headings can be empty for a single flowing section.
- Tone: casual, for college students. Describe the vibe, what to order, and why it pairs well with RoomDrop.
- Mention that RoomDrop is not affiliated but loves the place.
- placeName must be the exact restaurant name as it would appear in a delivery app search.
- sortIndex: integer 0–999; lower shows first; default 0.
- Do not include image URLs (staff uploads the hero image separately).
- Do not include external URLs or CTA links — the CTA is always the delivery app search.`;

  const user = `Brief / notes from staff:\n${brief}`;

  const openaiRes = await fetch('https://api.openai.com/v1/chat/completions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${key}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      model: DEFAULT_MODEL,
      temperature: 0.4,
      response_format: { type: 'json_object' },
      messages: [
        { role: 'system', content: system },
        { role: 'user', content: user },
      ],
    }),
  });

  if (!openaiRes.ok) {
    const errText = await openaiRes.text().catch(() => '');
    throw new HttpsError(
      'internal',
      `OpenAI error (${openaiRes.status}): ${errText.slice(0, 800)}`
    );
  }

  const openaiJson: unknown = await openaiRes.json();
  const content =
    isRecord(openaiJson) && Array.isArray(openaiJson.choices)
      ? (openaiJson.choices[0] as { message?: { content?: string } } | undefined)?.message?.content
      : undefined;

  if (typeof content !== 'string' || !content.trim()) {
    throw new HttpsError('internal', 'Empty model response');
  }

  let parsed: unknown;
  try {
    parsed = JSON.parse(content) as unknown;
  } catch {
    throw new HttpsError('internal', 'Model returned non-JSON');
  }

  if (!isRecord(parsed)) {
    throw new HttpsError('internal', 'Invalid model JSON');
  }

  const title = typeof parsed.title === 'string' ? parsed.title.trim() : '';
  const cardBody = typeof parsed.cardBody === 'string' ? parsed.cardBody.trim() : '';
  if (!title || !cardBody) {
    throw new HttpsError('internal', 'Model JSON missing title or cardBody');
  }

  const articleSectionsRaw = Array.isArray(parsed.articleSections) ? parsed.articleSections : [];
  const articleSections: Array<{ heading: string; body: string }> = [];
  for (const row of articleSectionsRaw) {
    if (!isRecord(row)) continue;
    const h = typeof row.heading === 'string' ? row.heading.trim() : '';
    const b = typeof row.body === 'string' ? row.body.trim() : '';
    if (b) articleSections.push({ heading: h, body: b });
  }
  if (articleSections.length === 0) {
    throw new HttpsError('internal', 'Model returned no article sections with body text');
  }

  const placeName =
    typeof parsed.placeName === 'string' && parsed.placeName.trim()
      ? parsed.placeName.trim()
      : title;

  let sortIndex = 0;
  if (typeof parsed.sortIndex === 'number' && Number.isFinite(parsed.sortIndex)) {
    sortIndex = Math.max(0, Math.min(999, Math.floor(parsed.sortIndex)));
  }

  const notes = typeof parsed.notes === 'string' ? parsed.notes.trim() : undefined;

  return {
    title,
    cardBody,
    articleSections,
    placeName,
    sortIndex,
    notes: notes || undefined,
  };
}
