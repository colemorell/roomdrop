import { COLLECTIONS } from '@roomdrop/shared';
import type { DocumentData, Firestore } from 'firebase-admin/firestore';
import type { EngagementAudience } from './types';

function chunk<T>(arr: T[], size: number): T[][] {
  const out: T[][] = [];
  for (let i = 0; i < arr.length; i += size) {
    out.push(arr.slice(i, i + size));
  }
  return out;
}

function userUidFromAddressDoc(path: string): string | null {
  const parts = path.split('/');
  if (parts.length >= 4 && parts[0] === 'users' && parts[2] === COLLECTIONS.userAddresses) {
    return parts[1];
  }
  return null;
}

function hasFcmTokens(data: DocumentData | undefined): boolean {
  const raw = data?.fcmTokens as unknown;
  if (!Array.isArray(raw)) return false;
  return raw.some((t) => typeof t === 'string' && t.length > 10);
}

function accountActive(data: DocumentData | undefined): boolean {
  return data?.accountState !== 'disabled';
}

export type ResolveResult = {
  uids: Set<string>;
  fcmPrefiltered: boolean;
};

export async function resolveEngagementRecipientUids(
  db: Firestore,
  audience: EngagementAudience
): Promise<ResolveResult> {
  const out = new Set<string>();

  if (audience.entireApp) {
    const snap = await db
      .collection(COLLECTIONS.users)
      .where('role', '==', 'user')
      .limit(50_000)
      .get();
    for (const doc of snap.docs) {
      const d = doc.data();
      if (!accountActive(d)) continue;
      if (!hasFcmTokens(d)) continue;
      out.add(doc.id);
    }
    return { uids: out, fcmPrefiltered: true };
  }

  const rules = audience.campuses ?? [];
  for (const rule of rules) {
    const campusId = rule.campusId?.trim();
    if (!campusId) continue;
    const bids = (rule.buildingIds ?? []).map((b) => b.trim()).filter(Boolean);

    if (bids.length === 0) {
      const q = db
        .collectionGroup(COLLECTIONS.userAddresses)
        .where('campusId', '==', campusId)
        .limit(10_000);
      const snap = await q.get();
      for (const doc of snap.docs) {
        const uid = userUidFromAddressDoc(doc.ref.path);
        if (uid) out.add(uid);
      }
    } else {
      for (const part of chunk(bids, 10)) {
        const q = db
          .collectionGroup(COLLECTIONS.userAddresses)
          .where('campusId', '==', campusId)
          .where('buildingKey', 'in', part);
        const snap = await q.get();
        for (const doc of snap.docs) {
          const uid = userUidFromAddressDoc(doc.ref.path);
          if (uid) out.add(uid);
        }
      }
    }
  }

  return { uids: out, fcmPrefiltered: false };
}

export async function countRecipientsWithFcm(db: Firestore, uids: Set<string>): Promise<number> {
  if (uids.size === 0) return 0;
  let n = 0;
  for (const part of chunk([...uids], 400)) {
    const refs = part.map((uid) => db.collection(COLLECTIONS.users).doc(uid));
    const snaps = await db.getAll(...refs);
    for (const snap of snaps) {
      if (!snap.exists) continue;
      const d = snap.data();
      if (!accountActive(d)) continue;
      if (hasFcmTokens(d)) n += 1;
    }
  }
  return n;
}

export async function collectFcmTokensForUids(db: Firestore, uids: Set<string>): Promise<string[]> {
  const tokens: string[] = [];
  const seen = new Set<string>();
  if (uids.size === 0) return tokens;

  for (const part of chunk([...uids], 400)) {
    const refs = part.map((uid) => db.collection(COLLECTIONS.users).doc(uid));
    const snaps = await db.getAll(...refs);
    for (const snap of snaps) {
      if (!snap.exists) continue;
      const d = snap.data();
      if (!accountActive(d)) continue;
      const raw = d?.fcmTokens as unknown;
      if (!Array.isArray(raw)) continue;
      for (const t of raw) {
        if (typeof t === 'string' && t.length > 10 && !seen.has(t)) {
          seen.add(t);
          tokens.push(t);
        }
      }
    }
  }
  return tokens;
}
