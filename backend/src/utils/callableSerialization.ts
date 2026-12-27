import { Timestamp } from 'firebase-admin/firestore';

export function toCallablePlain(v: unknown): unknown {
  if (v == null) return v;
  if (v instanceof Timestamp) {
    return v.toMillis();
  }
  if (
    typeof v === 'object' &&
    v !== null &&
    'toMillis' in v &&
    typeof (v as Timestamp).toMillis === 'function'
  ) {
    try {
      return (v as Timestamp).toMillis();
    } catch {
      return v;
    }
  }
  if (Array.isArray(v)) {
    return v.map(toCallablePlain);
  }
  if (typeof v === 'object') {
    const out: Record<string, unknown> = {};
    for (const [k, val] of Object.entries(v as Record<string, unknown>)) {
      out[k] = toCallablePlain(val);
    }
    return out;
  }
  return v;
}
