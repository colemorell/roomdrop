import { httpsCallable } from 'firebase/functions';
import { getFunctionsClient } from './firebaseClient';

export type PrepareDropPaymentIntentResult = {
  clientSecret: string;
  paymentIntentId: string;
  publishableKey: string;
  amountCents: number;
  baseFeeAmountCents: number;
  currency: string;
};

export type CreateOrderSessionResult = {
  sessionId: string;
  orderId: string;
  twilioNumberE164: string;
  reservedUntil: string;
};

export type LoyaltyStatusResult = {
  points: number;
  lifetimePoints: number;
  vipStatus: boolean;
  vipExpiresAtMs: number | null;
  freeOrdersAvailable: number;
};

export async function prepareDropPaymentIntent(): Promise<PrepareDropPaymentIntentResult> {
  const fn = httpsCallable<Record<string, never>, PrepareDropPaymentIntentResult>(
    getFunctionsClient(),
    'prepareDropPaymentIntent'
  );
  const res = await fn({});
  return res.data;
}

export async function cancelDropPaymentIntent(input: { paymentIntentId: string }): Promise<void> {
  const fn = httpsCallable<typeof input, { ok: true }>(
    getFunctionsClient(),
    'cancelDropPaymentIntent'
  );
  await fn(input);
}

export async function createOrderSession(input: {
  deliveryBuildingLabel: string;
  paymentIntentId: string;
  campusId: string;
  dropBuildingId: string;
}): Promise<CreateOrderSessionResult> {
  const fn = httpsCallable<typeof input, CreateOrderSessionResult>(
    getFunctionsClient(),
    'createOrderSession'
  );
  const res = await fn(input);
  return res.data;
}

export async function createLoyaltyOrder(input: {
  deliveryBuildingLabel: string;
  campusId: string;
  dropBuildingId: string;
}): Promise<CreateOrderSessionResult> {
  const fn = httpsCallable<typeof input, CreateOrderSessionResult>(
    getFunctionsClient(),
    'createLoyaltyOrder'
  );
  const res = await fn(input);
  return res.data;
}

export async function getLoyaltyStatus(): Promise<LoyaltyStatusResult> {
  const fn = httpsCallable<Record<string, never>, LoyaltyStatusResult>(
    getFunctionsClient(),
    'getLoyaltyStatus'
  );
  const res = await fn({});
  return res.data;
}

export async function getNewDropRequestsPaused(): Promise<boolean> {
  const fn = httpsCallable<Record<string, never>, { newDropRequestsPaused: boolean }>(
    getFunctionsClient(),
    'getNewDropRequestsPaused'
  );
  const res = await fn({});
  return res.data.newDropRequestsPaused;
}

export async function checkBuildingAvailability(input: {
  campusId: string;
  buildingId: string;
}): Promise<boolean> {
  const fn = httpsCallable<typeof input, { available: boolean }>(
    getFunctionsClient(),
    'checkBuildingAvailability'
  );
  const res = await fn(input);
  return res.data.available;
}

export async function ensureOrderChatMeta(input: { orderId: string }): Promise<void> {
  const fn = httpsCallable<typeof input, { ok: true }>(getFunctionsClient(), 'ensureOrderChatMeta');
  await fn(input);
}

export async function recordTip(input: {
  orderId: string;
  tipAmountCents: 0 | 100 | 200 | 300;
}): Promise<{ success: boolean; reason?: string }> {
  const fn = httpsCallable<typeof input, { success: boolean; reason?: string }>(
    getFunctionsClient(),
    'recordTip'
  );
  const res = await fn(input);
  return res.data;
}
