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

export type GenerateWhatsNewDraftResult = {
  title: string;
  cardBody: string;
  articleSections: Array<{ heading: string; body: string }>;
  ctaLabel: string;
  ctaUrl: string;
  sortIndex: number;
  notes?: string;
};

export async function generateWhatsNewDraftHandler(
  request: CallableRequest<GenerateBody>
): Promise<GenerateWhatsNewDraftResult> {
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

  const system = `You write content for "What's New" announcements in the RoomDrop iOS app (campus food delivery).

The home feed shows a card (title + one-line preview + hero image — image is added separately by staff).
Tapping opens an article with sections (heading + body paragraphs). Optional CTA: "Learn more" style button linking to https:// only.

Output ONLY JSON matching this schema. No markdown fences.
{
  "title": "string, short headline for card and article",
  "cardBody": "string, ONE sentence teaser for the card under the title (no line breaks)",
  "articleSections": [ { "heading": "string or empty", "body": "string markdown-free paragraph(s)" } ],
  "ctaLabel": "string or empty — e.g. Learn more",
  "ctaUrl": "string, full https:// URL or empty string",
  "sortIndex": 0,
  "notes": "optional short string — e.g. what you assumed"
}

Rules:
- 1 to 5 article sections; each body should be at least 2 sentences unless a single section carries the full story.
- Headings can be empty for a single flowing section if appropriate.
- Tone: clear, friendly, for students. No emoji unless the brief asks.
- ctaUrl must be https:// or empty. If unsure, leave ctaUrl and ctaLabel empty.
- sortIndex: integer 0–999; lower shows first; default 0.
- Do not include image URLs (staff uploads the hero image separately).`;

  const user = `Brief / notes from staff:\n${brief}`;

  const openaiRes = await fetch('https://api.openai.com/v1/chat/completions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${key}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      model: DEFAULT_MODEL,
      temperature: 0.35,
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

  let ctaLabel = typeof parsed.ctaLabel === 'string' ? parsed.ctaLabel.trim() : '';
  let ctaUrl = typeof parsed.ctaUrl === 'string' ? parsed.ctaUrl.trim() : '';
  if (ctaUrl && !ctaUrl.startsWith('https://')) {
    ctaUrl = '';
    ctaLabel = '';
  }

  let sortIndex = 0;
  if (typeof parsed.sortIndex === 'number' && Number.isFinite(parsed.sortIndex)) {
    sortIndex = Math.max(0, Math.min(999, Math.floor(parsed.sortIndex)));
  }

  const notes = typeof parsed.notes === 'string' ? parsed.notes.trim() : undefined;

  return {
    title,
    cardBody,
    articleSections,
    ctaLabel,
    ctaUrl,
    sortIndex,
    notes: notes || undefined,
  };
}
