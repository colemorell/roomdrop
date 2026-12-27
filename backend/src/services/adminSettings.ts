import { FieldValue } from 'firebase-admin/firestore';
import { ADMIN_SETTINGS_DOC_ID, COLLECTIONS } from '@roomdrop/shared';
import type { AdminSettingsDoc } from '@roomdrop/shared';
import { db, getSessionDurationMs } from '../config';

export async function getAdminSettings(): Promise<AdminSettingsDoc> {
  const ref = db.collection(COLLECTIONS.adminSettings).doc(ADMIN_SETTINGS_DOC_ID);
  const snap = await ref.get();
  if (!snap.exists) {
    const defaults: AdminSettingsDoc = {
      sessionDurationMs: getSessionDurationMs(),
      dashboardShowRawSms: true,
      runnerShareBps: 7000,
      runnerPayoutStandardCents: 300,
      features: {
        connectPayoutsEnabled: false,
        requireRunnerPayoutSetupToAcceptOrders: false,
        newDropRequestsPaused: false,
        welcomeOfferEnabled: false,
      },
    };
    await ref.set({
      ...defaults,
      updatedAt: FieldValue.serverTimestamp(),
    });
    return defaults;
  }
  const raw = snap.data() as AdminSettingsDoc;
  return {
    ...raw,
    runnerShareBps: raw.runnerShareBps ?? 7000,
    runnerPayoutStandardCents: raw.runnerPayoutStandardCents ?? 300,
    features: {
      connectPayoutsEnabled: false,
      requireRunnerPayoutSetupToAcceptOrders: false,
      newDropRequestsPaused: false,
      welcomeOfferEnabled: false,
      ...raw.features,
    },
  };
}

export async function newDropRequestsArePaused(): Promise<boolean> {
  const s = await getAdminSettings();
  return s.features?.newDropRequestsPaused === true;
}

export async function getSessionDurationFromSettings(): Promise<number> {
  const s = await getAdminSettings();
  return s.sessionDurationMs ?? s.orderSessionReservationMs ?? getSessionDurationMs();
}
