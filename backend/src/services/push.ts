import { getMessaging } from 'firebase-admin/messaging';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { resolveCourierDocId } from '../auth/verifyCourier';
import {
  courierCanAccessOrderBuilding,
  loadAccessEdgesForCampus,
  type CourierAccessFields,
} from './campusAccess';
import { db } from '../config';

async function courierFcmTokens(input: {
  excludeUserId?: string;
  orderCampusId?: string;
  orderDropBuildingId?: string;
}): Promise<string[]> {
  const q = await db.collection(COLLECTIONS.users).where('role', '==', 'courier').get();
  const seen = new Set<string>();
  const tokens: string[] = [];
  const gateCampus = input.orderCampusId?.trim();
  const gateBuilding = input.orderDropBuildingId?.trim();
  const needGate = Boolean(gateCampus && gateBuilding);
  const edgeCache = new Map<string, Awaited<ReturnType<typeof loadAccessEdgesForCampus>>>();

  const orderSlice: Pick<OrderDoc, 'campusId' | 'dropBuildingId'> = {
    campusId: gateCampus,
    dropBuildingId: gateBuilding,
  };

  for (const doc of q.docs) {
    if (input.excludeUserId && doc.id === input.excludeUserId) {
      continue;
    }
    const data = doc.data();
    if (data.notifyAvailableOrders === false) {
      continue;
    }

    if (needGate) {
      try {
        const courierDocId = await resolveCourierDocId(doc.id);
        const cs = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
        const courierFields = (cs.data() ?? {}) as CourierAccessFields;
        if (!edgeCache.has(gateCampus!)) {
          edgeCache.set(gateCampus!, await loadAccessEdgesForCampus(gateCampus!));
        }
        const eds = edgeCache.get(gateCampus!)!;
        if (!courierCanAccessOrderBuilding(courierFields, orderSlice, eds)) {
          continue;
        }
      } catch {
        continue;
      }
    }

    const raw = data.fcmTokens as unknown;
    if (Array.isArray(raw)) {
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

async function sendMulticastToCouriers(input: {
  title: string;
  body: string;
  dataType: string;
  orderId: string;
  excludeOrderOwnerUid?: string;
  orderCampusId?: string;
  orderDropBuildingId?: string;
}): Promise<{ attempted: number; failures: number }> {
  const tokens = await courierFcmTokens({
    excludeUserId: input.excludeOrderOwnerUid,
    orderCampusId: input.orderCampusId,
    orderDropBuildingId: input.orderDropBuildingId,
  });
  if (tokens.length === 0) {
    return { attempted: 0, failures: 0 };
  }

  const messaging = getMessaging();
  let failures = 0;
  let attempted = 0;

  const chunkSize = 400;
  for (let i = 0; i < tokens.length; i += chunkSize) {
    const chunk = tokens.slice(i, i + chunkSize);
    attempted += chunk.length;
    const res = await messaging.sendEachForMulticast({
      tokens: chunk,
      notification: { title: input.title, body: input.body },
      data: {
        type: input.dataType,
        orderId: input.orderId,
      },
      apns: {
        payload: {
          aps: {
            sound: 'default',
            category: 'ROOMDROP_ORDER',
          },
        },
      },
    });
    failures += res.failureCount;
  }

  return { attempted, failures };
}

async function firstNameForOrderCustomer(uid: string): Promise<string> {
  try {
    const snap = await db.collection(COLLECTIONS.users).doc(uid).get();
    const d = snap.data() as { firstName?: string; displayName?: string } | undefined;
    const fn = typeof d?.firstName === 'string' ? d.firstName.trim() : '';
    if (fn.length > 0) {
      return fn;
    }
    const dn = typeof d?.displayName === 'string' ? d.displayName.trim() : '';
    if (dn.length > 0) {
      const token = dn.split(/\s+/)[0];
      if (token.length > 0) return token;
    }
  } catch (e) {
    console.error('firstNameForOrderCustomer', uid, e);
  }
  return 'Customer';
}

export async function notifyCouriersOrderTextLinked(input: {
  orderId: string;
  buildingLabel: string;
  excludeOrderOwnerUid: string;
  deliveryRecipientFirstName?: string;
  campusId?: string;
  dropBuildingId?: string;
}): Promise<{ attempted: number; failures: number }> {
  let first = input.deliveryRecipientFirstName?.trim() ?? '';
  if (first.length > 0) {
    first = first.split(/\s+/)[0] ?? first;
  } else {
    first = await firstNameForOrderCustomer(input.excludeOrderOwnerUid);
  }
  const place = input.buildingLabel.trim() || 'Campus';
  const body = `Delivery to ${first} for ${place}. Tap to accept`;
  return sendMulticastToCouriers({
    title: 'New order available',
    body,
    dataType: 'order_text_linked',
    orderId: input.orderId,
    excludeOrderOwnerUid: input.excludeOrderOwnerUid,
    orderCampusId: input.campusId,
    orderDropBuildingId: input.dropBuildingId,
  });
}

export async function notifyCouriersOrderReset(params: {
  orderId: string;
  excludeUid?: string;
  campusId?: string;
  dropBuildingId?: string;
}): Promise<{ attempted: number; failures: number }> {
  return sendMulticastToCouriers({
    title: 'URGENT: Rush drop available',
    body: 'A drop was reset and needs a runner fast. Tap to claim.',
    dataType: 'order_text_linked',
    orderId: params.orderId,
    excludeOrderOwnerUid: params.excludeUid,
    orderCampusId: params.campusId,
    orderDropBuildingId: params.dropBuildingId,
  });
}

export async function notifyRunnerDropCompleted(input: {
  runnerAuthUid: string;
  orderId: string;
  runnerShareCents: number;
}): Promise<{ attempted: number; failures: number }> {
  const cents = Math.max(0, input.runnerShareCents);
  const title = `You just earned $${(cents / 100).toFixed(2)}`;
  const body = 'Thanks for helping complete this order.';
  return sendPushToUserTokens(input.runnerAuthUid, {
    title,
    body,
    data: {
      type: 'runner_drop_completed',
      orderId: input.orderId,
      runnerShareCents: String(cents),
    },
    apnsCategory: 'ROOMDROP_ORDER',
  });
}

export async function notifyRunnerPayoutInitiated(input: {
  runnerAuthUid: string;
  amountCents: number;
  instant: boolean;
}): Promise<void> {
  const dollars = (Math.max(0, input.amountCents) / 100).toFixed(2);
  const title = `Your $${dollars} is on the way!`;
  const body = input.instant
    ? 'Your instant payout should arrive within minutes.'
    : 'Your payout will arrive in 1–3 business days.';
  await sendPushToUserTokens(input.runnerAuthUid, {
    title,
    body,
    data: { type: 'runner_payout_initiated', amountCents: String(input.amountCents) },
    apnsCategory: 'ROOMDROP_ORDER',
  });
}

export async function notifyCustomerOrderTextLinked(input: {
  orderOwnerUid: string;
  orderId: string;
}): Promise<{ attempted: number; failures: number }> {
  return sendPushToUserTokens(input.orderOwnerUid, {
    title: 'Order linked',
    body: "We've received your order information.",
    data: { type: 'order_text_linked_customer', orderId: input.orderId },
    apnsCategory: 'ROOMDROP_ORDER',
  });
}

export async function notifyCustomerRunnerArrived(input: {
  orderOwnerUid: string;
  orderId: string;
  runnerFirstName: string;
}): Promise<{ attempted: number; failures: number }> {
  const first = input.runnerFirstName.trim() || 'Your runner';
  return sendPushToUserTokens(input.orderOwnerUid, {
    title: 'Runner arrived',
    body: `${first} has arrived with your order. Please head to grab it from them. They will wait 1 minute.`,
    data: { type: 'runner_arrived_customer', orderId: input.orderId },
    apnsCategory: 'ROOMDROP_ORDER',
  });
}

const RUNNER_APNS_CATEGORY = 'ROOMDROP_RUNNER_APPLICATION';

export async function sendPushToUserTokens(
  uid: string,
  input: {
    title: string;
    body: string;
    data?: Record<string, string>;
    apnsCategory?: string;
    apnsSound?: string;
  }
): Promise<{ attempted: number; failures: number }> {
  if (typeof uid !== 'string' || uid.length < 10) {
    console.error('sendPushToUserTokens: invalid uid', uid);
    return { attempted: 0, failures: 0 };
  }
  const snap = await db.collection(COLLECTIONS.users).doc(uid).get();
  const raw = snap.data()?.fcmTokens as unknown;
  const tokens: string[] = [];
  if (Array.isArray(raw)) {
    for (const t of raw) {
      if (typeof t === 'string' && t.length > 10) tokens.push(t);
    }
  }
  if (tokens.length === 0) {
    return { attempted: 0, failures: 0 };
  }

  const messaging = getMessaging();
  const data: Record<string, string> = {
    ...(input.data ?? {}),
  };
  let failures = 0;
  let attempted = 0;
  const chunkSize = 400;

  for (let i = 0; i < tokens.length; i += chunkSize) {
    const chunk = tokens.slice(i, i + chunkSize);
    attempted += chunk.length;
    const apnsCategory = input.apnsCategory ?? RUNNER_APNS_CATEGORY;
    const soundName = input.apnsSound && input.apnsSound.length > 0 ? input.apnsSound : 'default';
    const res = await messaging.sendEachForMulticast({
      tokens: chunk,
      notification: { title: input.title, body: input.body },
      data,
      apns: {
        payload: {
          aps: {
            sound: soundName,
            category: apnsCategory,
          },
        },
      },
    });
    failures += res.failureCount;
  }

  return { attempted, failures };
}

export async function notifyRunnerApplicationDecision(
  uid: string,
  decision: 'approved' | 'rejected'
): Promise<void> {
  if (decision === 'approved') {
    await sendPushToUserTokens(uid, {
      title: 'Congratulations',
      body: "You've been approved to be a runner on RoomDrop.",
      data: { type: 'runner_application_approved' },
    });
    return;
  }
  await sendPushToUserTokens(uid, {
    title: "We're sorry",
    body: "You've been declined to be a runner on RoomDrop. Please check the application page for more information.",
    data: { type: 'runner_application_rejected' },
  });
}

export async function notifyRunnerStripePayoutsEnabled(uid: string): Promise<void> {
  await sendPushToUserTokens(uid, {
    title: 'Payouts are active',
    body: 'Stripe verified your account. You’re ready to receive earnings in your bank.',
    data: { type: 'stripe_payouts_enabled' },
    apnsCategory: RUNNER_APNS_CATEGORY,
  });
}

export async function notifyCustomerTipReminder(input: {
  orderOwnerUid: string;
  orderId: string;
  runnerFirstName: string;
}): Promise<{ attempted: number; failures: number }> {
  const first = input.runnerFirstName.trim() || 'your runner';
  return sendPushToUserTokens(input.orderOwnerUid, {
    title: `Tip ${first}`,
    body: 'Leave a tip for your runner — they worked hard to get your order to you.',
    data: { type: 'tip_reminder', orderId: input.orderId },
    apnsCategory: 'ROOMDROP_ORDER',
  });
}

const ENGAGEMENT_APNS_CATEGORY = 'ROOMDROP_ENGAGEMENT';

export async function sendEngagementMulticast(input: {
  tokens: string[];
  title: string;
  body: string;
  whatsNewId?: string;
}): Promise<{ attempted: number; failures: number }> {
  const tokens = input.tokens.filter((t) => typeof t === 'string' && t.length > 10);
  if (tokens.length === 0) {
    return { attempted: 0, failures: 0 };
  }

  const messaging = getMessaging();
  let failures = 0;
  let attempted = 0;
  const chunkSize = 400;

  const data: Record<string, string> = {
    type: 'engagement_announcement',
  };
  if (input.whatsNewId && input.whatsNewId.trim().length > 0) {
    data.whatsNewId = input.whatsNewId.trim();
  }

  for (let i = 0; i < tokens.length; i += chunkSize) {
    const chunk = tokens.slice(i, i + chunkSize);
    attempted += chunk.length;
    const res = await messaging.sendEachForMulticast({
      tokens: chunk,
      notification: { title: input.title, body: input.body },
      data,
      apns: {
        payload: {
          aps: {
            sound: 'default',
            category: ENGAGEMENT_APNS_CATEGORY,
          },
        },
      },
    });
    failures += res.failureCount;
  }

  return { attempted, failures };
}
