import { httpsCallable } from 'firebase/functions';
import { getFunctionsClient } from './firebaseClient';

export async function assignCourierToOrder(orderId: string, courierId: string) {
  const fn = httpsCallable(getFunctionsClient(), 'assignCourierToOrder');
  const res = await fn({ orderId, courierId });
  return res.data as { assignmentId: string };
}

export async function updateOrderStatusManual(orderId: string, nextStatus: string) {
  const fn = httpsCallable(getFunctionsClient(), 'updateOrderStatusManual');
  await fn({ orderId, nextStatus });
}

export async function seedTwilioNumbers(numbers?: string[]) {
  const fn = httpsCallable(getFunctionsClient(), 'seedTwilioNumbers');
  const res = await fn(numbers ? { numbers } : {});
  return res.data as { created: number; skipped: number };
}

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

export async function getDashboardRunnerLocations() {
  const fn = httpsCallable(getFunctionsClient(), 'getDashboardRunnerLocations');
  const res = await fn({});
  return res.data as { runners: DashboardRunnerPin[] };
}

export async function sendStaffOrderPush(input: {
  orderId: string;
  title: string;
  body: string;
  audience: 'customer' | 'runner' | 'both';
}) {
  const fn = httpsCallable(getFunctionsClient(), 'sendStaffOrderPush');
  const res = await fn(input);
  return res.data as { ok: true; attempted: number; failures: number };
}

export async function adminResetWelcomeOffer(targetUid: string) {
  const fn = httpsCallable(getFunctionsClient(), 'adminResetWelcomeOffer');
  const res = await fn({ targetUid });
  return res.data as { ok: true };
}

export async function previewEngagementAudience(input: {
  audience: { entireApp: boolean; campuses: Array<{ campusId: string; buildingIds?: string[] }> };
}) {
  const fn = httpsCallable(getFunctionsClient(), 'previewEngagementAudience');
  const res = await fn(input);
  return res.data as { recipientUidCount: number; withFcmCount: number };
}

export async function scheduleEngagementCampaign(input: {
  pushTitle: string;
  pushBody: string;
  scheduledAtMs: number;
  audience: { entireApp: boolean; campuses: Array<{ campusId: string; buildingIds?: string[] }> };
  includeArticle: boolean;
  article?: {
    title: string;
    cardBody: string;
    imageUrl: string;
    articleSections: Array<{ heading?: string; body: string }>;
    sortIndex?: number;
    ctaLabel?: string;
    ctaUrl?: string;
  } | null;
}) {
  const fn = httpsCallable(getFunctionsClient(), 'scheduleEngagementCampaign');
  const res = await fn(input);
  return res.data as {
    campaignId: string;
    whatsNewId: string | null;
    recipientCountEstimate: number;
  };
}

export async function cancelEngagementCampaign(campaignId: string) {
  const fn = httpsCallable(getFunctionsClient(), 'cancelEngagementCampaign');
  const res = await fn({ campaignId });
  return res.data as { ok: true };
}

export async function submitPublicCampusInterest(input: {
  collegeName: string;
  email: string;
  recaptchaToken: string;
  placeId?: string;
}) {
  const fn = httpsCallable(getFunctionsClient(), 'submitPublicCampusInterest');
  const res = await fn(input);
  return res.data as { ok: true };
}

export type CollegePlaceSuggestion = {
  placeId: string;
  name: string;
  subtitle: string;
};

export async function placeAutocompletePublic(query: string) {
  const fn = httpsCallable(getFunctionsClient(), 'placeAutocompletePublic');
  const res = await fn({ query });
  return (res.data as { predictions: CollegePlaceSuggestion[] }).predictions;
}
