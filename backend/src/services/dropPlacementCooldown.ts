import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { HttpsError } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import { db } from '../config';

function startOfNextUtcDay(fromMs: number): Date {
  const d = new Date(fromMs);
  d.setUTCHours(0, 0, 0, 0);
  d.setUTCDate(d.getUTCDate() + 1);
  return d;
}

function blockedUntilAfterCancel(streak: number, from: Date): Date {
  switch (streak) {
    case 1:
      return new Date(from.getTime() + 5 * 60 * 1000);
    case 2:
      return new Date(from.getTime() + 30 * 60 * 1000);
    default:
      return startOfNextUtcDay(from.getTime());
  }
}

function msOrZero(ts: Timestamp | undefined | null): number {
  if (!ts || typeof ts.toMillis !== 'function') return 0;
  return ts.toMillis();
}

export async function assertDropPlacementAllowed(uid: string): Promise<void> {
  const snap = await db.collection(COLLECTIONS.users).doc(uid).get();
  const raw = snap.data()?.dropPlacementCooldown as Record<string, unknown> | undefined;
  const staffTs = raw?.staffBlockedUntil as Timestamp | undefined;
  const custTs = raw?.customerBlockedUntil as Timestamp | undefined;
  const now = Date.now();
  const staffMs = msOrZero(staffTs);
  const custMs = msOrZero(custTs);
  const blockMs = Math.max(staffMs, custMs);
  if (blockMs <= now) return;

  const mins = Math.max(1, Math.ceil((blockMs - now) / 60000));
  const staffActive = staffMs > now;
  if (staffActive) {
    throw new HttpsError(
      'failed-precondition',
      mins >= 120
        ? `Drop requests are paused on your account for about ${Math.ceil(mins / 60)} hours. Contact support if you need help.`
        : `Drop requests are paused on your account for ${mins} minute(s). Contact support if you need help.`
    );
  }
  throw new HttpsError(
    'failed-precondition',
    mins >= 120
      ? `You can’t place another drop for about ${Math.ceil(mins / 60)} hours.`
      : `You can’t place another drop for ${mins} minute(s).`
  );
}

export async function applyCustomerCancelCooldown(orderUserId: string): Promise<void> {
  const ref = db.collection(COLLECTIONS.users).doc(orderUserId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const data = snap.data() ?? {};
    const raw = data.dropPlacementCooldown as Record<string, unknown> | undefined;
    const prevStreak = typeof raw?.cancelStreak === 'number' ? raw.cancelStreak : 0;
    const streak = prevStreak + 1;
    const until = Timestamp.fromDate(blockedUntilAfterCancel(streak, new Date()));
    const next: Record<string, unknown> = {
      cancelStreak: streak,
      customerBlockedUntil: until,
      updatedAt: FieldValue.serverTimestamp(),
    };
    const staff = raw?.staffBlockedUntil;
    if (staff !== undefined && staff !== null) {
      next.staffBlockedUntil = staff;
    }
    tx.set(ref, { dropPlacementCooldown: next }, { merge: true });
  });
}

export async function resetCustomerCooldownAfterDelivery(orderUserId: string): Promise<void> {
  const ref = db.collection(COLLECTIONS.users).doc(orderUserId);
  try {
    await ref.update({
      'dropPlacementCooldown.cancelStreak': 0,
      'dropPlacementCooldown.customerBlockedUntil': FieldValue.delete(),
      'dropPlacementCooldown.updatedAt': FieldValue.serverTimestamp(),
    });
  } catch (e) {
    console.warn('dropPlacementCooldown: reset after delivery (noop if missing)', orderUserId, e);
  }
}

export async function adminSetStaffDropCooldown(params: {
  targetUid: string;
  staffBlockedUntilMs: number | null;
}): Promise<{ ok: true }> {
  const { targetUid, staffBlockedUntilMs } = params;
  const ref = db.collection(COLLECTIONS.users).doc(targetUid);
  if (staffBlockedUntilMs == null) {
    await ref.update({
      'dropPlacementCooldown.staffBlockedUntil': FieldValue.delete(),
      'dropPlacementCooldown.updatedAt': FieldValue.serverTimestamp(),
    });
  } else {
    await ref.set(
      {
        dropPlacementCooldown: {
          staffBlockedUntil: Timestamp.fromMillis(staffBlockedUntilMs),
          updatedAt: FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );
  }
  return { ok: true };
}
