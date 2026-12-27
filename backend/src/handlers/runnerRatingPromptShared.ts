import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import type { Timestamp } from 'firebase-admin/firestore';
import { db } from '../config';
import { requireRunnerPreviewContext } from './runnerPreviewShared';

export type PostDeliveryRatingPromptResult = {
  shouldPrompt: boolean;
  firstName: string;
  selfieUrl: string | null;
};

const SIX_H_MS = 6 * 60 * 60 * 1000;

function timestampToMillis(v: unknown): number | null {
  if (v == null) return null;
  if (typeof v === 'number' && Number.isFinite(v)) return v;
  if (
    typeof v === 'object' &&
    v !== null &&
    'toMillis' in v &&
    typeof (v as Timestamp).toMillis === 'function'
  ) {
    return (v as Timestamp).toMillis();
  }
  return null;
}

export function isWithinSixHoursOfDelivery(order: OrderDoc): boolean {
  const o = order as unknown as { deliveredAt?: unknown; updatedAt?: unknown };
  const deliveredMs = timestampToMillis(o.deliveredAt);
  const updatedMs = timestampToMillis(o.updatedAt);
  const refMs = deliveredMs ?? updatedMs;
  if (refMs == null) return false;
  return Date.now() - refMs <= SIX_H_MS;
}

export async function evaluatePostDeliveryRatingPrompt(
  orderId: string,
  uid: string
): Promise<PostDeliveryRatingPromptResult> {
  const ctx = await requireRunnerPreviewContext(orderId, uid);

  if (!ctx || ctx.order.status !== 'delivered') {
    return { shouldPrompt: false, firstName: '', selfieUrl: null };
  }

  const rated = await db
    .collection(COLLECTIONS.users)
    .doc(ctx.runnerUserId)
    .collection('ratings')
    .doc(orderId)
    .get();

  if (rated.exists) {
    return { shouldPrompt: false, firstName: ctx.firstName, selfieUrl: ctx.selfieUrl };
  }

  if (!isWithinSixHoursOfDelivery(ctx.order)) {
    return { shouldPrompt: false, firstName: ctx.firstName, selfieUrl: ctx.selfieUrl };
  }

  return {
    shouldPrompt: true,
    firstName: ctx.firstName,
    selfieUrl: ctx.selfieUrl,
  };
}
