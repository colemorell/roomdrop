import { getDatabase } from 'firebase-admin/database';
import type { CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import { requireAdmin } from '../auth/verifyAdmin';
import { db } from '../config';

const RUNNER_APP_DOC = 'application';

export type DashboardRunnerPin = {
  orderId: string;
  courierId: string;
  lat: number;
  lng: number;
  updatedAtMs: number;
  runnerUserId: string | null;
  firstName: string;
  selfieUrl: string | null;
};

export async function getDashboardRunnerLocationsHandler(
  request: CallableRequest<Record<string, never>>
): Promise<{ runners: DashboardRunnerPin[] }> {
  await requireAdmin(request);

  const assignSnap = await db
    .collection(COLLECTIONS.assignments)
    .where('state', '==', 'active')
    .get();

  const rtdb = getDatabase();

  type AssignEntry = { orderId: string; courierId: string };
  const entries: AssignEntry[] = assignSnap.docs
    .map((d) => {
      const data = d.data() as { orderId?: string; courierId?: string };
      return {
        orderId: typeof data.orderId === 'string' ? data.orderId : '',
        courierId: typeof data.courierId === 'string' ? data.courierId : '',
      };
    })
    .filter((e) => e.orderId && e.courierId);

  if (entries.length === 0) return { runners: [] };

  const locResults = await Promise.all(
    entries.map((e) => rtdb.ref(`courierOrderLocations/${e.orderId}/location`).once('value'))
  );

  type ActiveEntry = AssignEntry & { lat: number; lng: number; updatedAtMs: number };
  const active: ActiveEntry[] = [];
  for (let i = 0; i < entries.length; i++) {
    const locSnap = locResults[i];
    if (!locSnap.exists()) continue;
    const loc = locSnap.val() as { lat?: unknown; lng?: unknown; updatedAt?: unknown };
    const lat = typeof loc.lat === 'number' ? loc.lat : Number(loc.lat);
    const lng = typeof loc.lng === 'number' ? loc.lng : Number(loc.lng);
    if (!Number.isFinite(lat) || !Number.isFinite(lng)) continue;
    const updatedAtMs =
      typeof loc.updatedAt === 'number' ? loc.updatedAt : Number(loc.updatedAt) || Date.now();
    active.push({ ...entries[i], lat, lng, updatedAtMs });
  }

  if (active.length === 0) return { runners: [] };

  const courierRefs = active.map((e) => db.collection(COLLECTIONS.couriers).doc(e.courierId));
  const courierSnaps = await db.getAll(...courierRefs);

  const userIds: (string | null)[] = courierSnaps.map((s) => {
    const userId = s.data()?.userId;
    return typeof userId === 'string' ? userId : null;
  });

  const uniqueUserIds = [...new Set(userIds.filter((id): id is string => id !== null))];

  const [userSnaps, appSnaps] = await Promise.all([
    uniqueUserIds.length > 0
      ? db.getAll(...uniqueUserIds.map((uid) => db.collection(COLLECTIONS.users).doc(uid)))
      : Promise.resolve([]),
    uniqueUserIds.length > 0
      ? db.getAll(
          ...uniqueUserIds.map((uid) =>
            db.collection(COLLECTIONS.users).doc(uid).collection('runner').doc(RUNNER_APP_DOC)
          )
        )
      : Promise.resolve([]),
  ]);

  const userByUid = new Map(
    userSnaps.map((s) => [s.id, s.data() as Record<string, unknown> | undefined])
  );
  const appByUid = new Map(appSnaps.map((s) => [s.ref.parent.parent!.id, s.data()]));

  const runners: DashboardRunnerPin[] = [];
  for (let i = 0; i < active.length; i++) {
    const entry = active[i];
    const runnerUserId = userIds[i];

    let firstName = 'Runner';
    let selfieUrl: string | null = null;

    if (runnerUserId) {
      const u = userByUid.get(runnerUserId);
      const fn = typeof u?.firstName === 'string' ? u.firstName.trim() : '';
      if (fn.length > 0) firstName = fn;
      else if (typeof u?.displayName === 'string') {
        const t = u.displayName.trim().split(/\s+/)[0];
        if (t) firstName = t;
      }
      const appData = appByUid.get(runnerUserId);
      const raw = (appData?.selfieImageUrl as string | undefined)?.trim() ?? '';
      selfieUrl = raw.startsWith('https://') ? raw : null;
    }

    runners.push({
      orderId: entry.orderId,
      courierId: entry.courierId,
      lat: entry.lat,
      lng: entry.lng,
      updatedAtMs: entry.updatedAtMs,
      runnerUserId,
      firstName,
      selfieUrl,
    });
  }

  return { runners };
}
