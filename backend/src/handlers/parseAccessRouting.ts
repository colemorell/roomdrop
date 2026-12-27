import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { openaiApiKey } from '../params';
import { requireAdmin } from '../auth/verifyAdmin';

const DEFAULT_MODEL = 'gpt-4o-mini';

type BuildingRef = { id: string; title: string };

type ParseBody = {
  rawText?: string;
  buildings?: BuildingRef[];
};

function isRecord(v: unknown): v is Record<string, unknown> {
  return typeof v === 'object' && v !== null && !Array.isArray(v);
}

export async function parseAccessRoutingHandler(request: CallableRequest<ParseBody>): Promise<{
  edges: Array<{ fromBuildingId: string; toBuildingId: string }>;
  notes?: string;
}> {
  await requireAdmin(request);

  const key = openaiApiKey.value()?.trim();
  if (!key) {
    throw new HttpsError('failed-precondition', 'OPENAI_API_KEY is not configured.');
  }

  const data = request.data;
  if (!isRecord(data)) {
    throw new HttpsError('invalid-argument', 'Expected object body');
  }

  const rawText = typeof data.rawText === 'string' ? data.rawText.trim() : '';
  const buildingsRaw = data.buildings;
  if (!rawText) {
    throw new HttpsError('invalid-argument', 'rawText is required');
  }
  if (!Array.isArray(buildingsRaw) || buildingsRaw.length === 0) {
    throw new HttpsError('invalid-argument', 'buildings[] is required');
  }

  const buildings: BuildingRef[] = [];
  const seen = new Set<string>();
  for (const b of buildingsRaw) {
    if (!isRecord(b)) continue;
    const id = typeof b.id === 'string' ? b.id.trim() : '';
    const title = typeof b.title === 'string' ? b.title.trim() : '';
    if (!id || seen.has(id)) continue;
    seen.add(id);
    buildings.push({ id, title: title || id });
  }

  if (buildings.length === 0) {
    throw new HttpsError('invalid-argument', 'No valid buildings to map');
  }

  const system = `You convert messy campus "key routing" notes into a directed graph for a delivery app.

Each output edge means: a runner who can access building A (fromBuildingId) can also reach building B (toBuildingId) with the same key.

You MUST:
- Output ONLY JSON matching the schema. No markdown fences.
- Use ONLY building ids from the provided list. Never invent ids.
- If the text implies mutual access between two buildings, add BOTH directions as two edges.
- If a phrase lists multiple destinations from one origin, add one edge per destination.
- Skip edges where from and to are the same id.

Schema:
{"edges":[{"fromBuildingId":"string","toBuildingId":"string"}],"notes":"optional short string"}`;

  const user = `Known buildings (id + title):\n${JSON.stringify(buildings, null, 2)}\n\nRaw routing notes:\n${rawText}`;

  const openaiRes = await fetch('https://api.openai.com/v1/chat/completions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${key}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      model: DEFAULT_MODEL,
      temperature: 0.1,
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

  if (!isRecord(parsed) || !Array.isArray(parsed.edges)) {
    throw new HttpsError('internal', 'Model JSON missing edges[]');
  }

  const allowed = new Set(buildings.map((b) => b.id));
  const out: Array<{ fromBuildingId: string; toBuildingId: string }> = [];
  const dup = new Set<string>();

  for (const e of parsed.edges) {
    if (!isRecord(e)) continue;
    const from = typeof e.fromBuildingId === 'string' ? e.fromBuildingId.trim() : '';
    const to = typeof e.toBuildingId === 'string' ? e.toBuildingId.trim() : '';
    if (!from || !to || from === to) continue;
    if (!allowed.has(from) || !allowed.has(to)) continue;
    const id = `${from}_${to}`;
    if (dup.has(id)) continue;
    dup.add(id);
    out.push({ fromBuildingId: from, toBuildingId: to });
  }

  const notes = typeof parsed.notes === 'string' ? parsed.notes.trim() : undefined;

  return { edges: out, notes: notes || undefined };
}
