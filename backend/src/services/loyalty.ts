import { randomBytes } from 'node:crypto';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import {
  COLLECTIONS,
  LOYALTY_POINTS_PER_ORDER,
  LOYALTY_VIP_THRESHOLD,
  LOYALTY_FREE_ORDER_THRESHOLD,
  LOYALTY_VIP_DURATION_MS,
} from '@roomdrop/shared';
import type { LoyaltyData, LoyaltyTransactionType, OrderDoc } from '@roomdrop/shared';
import { db } from '../config';
import { userOrderRef } from '../firestore/userOrders';

function loyaltyRef(uid: string) {
  return db.collection(COLLECTIONS.users).doc(uid);
}
function accrualRef(uid: string, orderId: string) {
  return db
    .collection(COLLECTIONS.users)
    .doc(uid)
    .collection(COLLECTIONS.loyaltyAccruals)
    .doc(orderId);
}
function txRef(uid: string, txId: string) {
  return db
    .collection(COLLECTIONS.users)
    .doc(uid)
    .collection(COLLECTIONS.loyaltyTransactions)
    .doc(txId);
}

export async function getLoyaltyData(uid: string): Promise<LoyaltyData> {
  const snap = await loyaltyRef(uid).get();
  const raw = snap.data()?.loyalty as Partial<LoyaltyData> | undefined;
  return normalizeLoyalty(raw);
}

function normalizeLoyalty(raw: Partial<LoyaltyData> | undefined): LoyaltyData {
  return {
    points: typeof raw?.points === 'number' ? raw.points : 0,
    lifetimePoints: typeof raw?.lifetimePoints === 'number' ? raw.lifetimePoints : 0,
    vipStatus: raw?.vipStatus === true,
    vipGrantedAt: raw?.vipGrantedAt ?? null,
    vipExpiresAt: raw?.vipExpiresAt ?? null,
    freeOrdersAvailable: typeof raw?.freeOrdersAvailable === 'number' ? raw.freeOrdersAvailable : 0,
    updatedAt:
      raw?.updatedAt ??
      (Timestamp.now() as unknown as import('@roomdrop/shared').FirestoreTimestamp),
  };
}

export async function awardLoyaltyPointsForOrder(uid: string, orderId: string): Promise<void> {
  const gate = accrualRef(uid, orderId);
  const userRef = loyaltyRef(uid);

  await db.runTransaction(async (tx) => {
    const [gateSnap, userSnap] = await Promise.all([tx.get(gate), tx.get(userRef)]);

    if (gateSnap.exists) return;

    const existing = normalizeLoyalty(userSnap.data()?.loyalty);
    const newPoints = existing.points + LOYALTY_POINTS_PER_ORDER;
    const newLifetime = existing.lifetimePoints + LOYALTY_POINTS_PER_ORDER;

    let vipStatus = existing.vipStatus;
    let vipGrantedAt = existing.vipGrantedAt;
    let vipExpiresAt = existing.vipExpiresAt;
    let vipJustGranted = false;

    if (!vipStatus && newLifetime >= LOYALTY_VIP_THRESHOLD) {
      vipStatus = true;
      vipGrantedAt = Timestamp.now() as unknown as import('@roomdrop/shared').FirestoreTimestamp;
      vipExpiresAt = Timestamp.fromMillis(
        Date.now() + LOYALTY_VIP_DURATION_MS
      ) as unknown as import('@roomdrop/shared').FirestoreTimestamp;
      vipJustGranted = true;
    }

    let finalPoints = newPoints;
    let freeOrdersAvailable = existing.freeOrdersAvailable;
    let freeOrderJustGranted = false;
    if (finalPoints >= LOYALTY_FREE_ORDER_THRESHOLD) {
      finalPoints -= LOYALTY_FREE_ORDER_THRESHOLD;
      freeOrdersAvailable += 1;
      freeOrderJustGranted = true;
    }

    const loyaltyUpdate: Record<string, unknown> = {
      points: finalPoints,
      lifetimePoints: newLifetime,
      vipStatus,
      vipGrantedAt: vipGrantedAt ?? null,
      vipExpiresAt: vipExpiresAt ?? null,
      freeOrdersAvailable,
      updatedAt: FieldValue.serverTimestamp(),
    };

    tx.set(gate, {
      pointsAwarded: LOYALTY_POINTS_PER_ORDER,
      createdAt: FieldValue.serverTimestamp(),
    });

    tx.set(userRef, { loyalty: loyaltyUpdate }, { merge: true });

    tx.set(txRef(uid, orderId), {
      type: 'earned' as LoyaltyTransactionType,
      pointsDelta: LOYALTY_POINTS_PER_ORDER,
      balanceAfter: finalPoints,
      reason: orderId,
      metadata: { orderId },
      createdAt: FieldValue.serverTimestamp(),
    });

    if (freeOrderJustGranted) {
      tx.set(txRef(uid, `${orderId}_free_order`), {
        type: 'redeemed' as LoyaltyTransactionType,
        pointsDelta: -LOYALTY_FREE_ORDER_THRESHOLD,
        balanceAfter: finalPoints,
        reason: 'free_order_granted',
        metadata: { orderId },
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    if (vipJustGranted) {
      tx.set(txRef(uid, `${orderId}_vip_granted`), {
        type: 'vip_granted' as LoyaltyTransactionType,
        pointsDelta: 0,
        balanceAfter: finalPoints,
        reason: 'vip_threshold_crossed',
        metadata: { orderId },
        createdAt: FieldValue.serverTimestamp(),
      });
    }
  });

  console.log('loyalty: awarded points', { uid, orderId, points: LOYALTY_POINTS_PER_ORDER });
}

export async function consumeFreeOrderToken(uid: string): Promise<void> {
  const userRef = loyaltyRef(uid);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(userRef);
    const existing = normalizeLoyalty(snap.data()?.loyalty);

    if (existing.freeOrdersAvailable <= 0) {
      throw new Error('loyalty/no-free-orders');
    }

    tx.set(
      userRef,
      {
        loyalty: {
          freeOrdersAvailable: FieldValue.increment(-1),
          updatedAt: FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );
  });
}

export async function restoreFreeOrderToken(uid: string): Promise<void> {
  await loyaltyRef(uid)
    .set(
      {
        loyalty: {
          freeOrdersAvailable: FieldValue.increment(1),
          updatedAt: FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    )
    .catch((e) => console.error('loyalty: free order token not restored', uid, e));
}

export async function refundLoyaltyFreeOrderTokenIfNeeded(
  orderBefore: OrderDoc & { loyaltyComped?: boolean; loyaltyFreeOrderRefunded?: boolean },
  orderUserId: string,
  orderId: string
): Promise<void> {
  if (orderBefore.loyaltyComped !== true) return;
  const orderRef = userOrderRef(orderUserId, orderId);
  const userRef = db.collection(COLLECTIONS.users).doc(orderUserId);
  try {
    await db.runTransaction(async (tx) => {
      const [orderSnap, userSnap] = await Promise.all([tx.get(orderRef), tx.get(userRef)]);
      const order = orderSnap.data() as { loyaltyFreeOrderRefunded?: boolean } | undefined;
      if (!order || order.loyaltyFreeOrderRefunded === true) return;
      const loyalty = userSnap.data()?.loyalty as Partial<LoyaltyData> | undefined;

      tx.update(orderRef, {
        loyaltyFreeOrderRefunded: true,
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.set(
        userRef,
        {
          loyalty: {
            freeOrdersAvailable: FieldValue.increment(1),
            updatedAt: FieldValue.serverTimestamp(),
          },
        },
        { merge: true }
      );
      tx.set(txRef(orderUserId, `${orderId}_refund`), {
        type: 'adjusted' as LoyaltyTransactionType,
        pointsDelta: 0,
        balanceAfter: loyalty?.points ?? 0,
        reason: 'free_order_refunded',
        metadata: { orderId },
        createdAt: FieldValue.serverTimestamp(),
      });
    });
  } catch (e) {
    console.error('loyalty: free order refund failed', orderUserId, orderId, e);
  }
}

export async function expireStaleVipUsers(): Promise<number> {
  const now = Timestamp.now();
  const snap = await db.collection(COLLECTIONS.users).where('loyalty.vipStatus', '==', true).get();

  let expired = 0;
  for (const docSnap of snap.docs) {
    const loyalty = docSnap.data()?.loyalty as Partial<LoyaltyData> | undefined;
    if (!loyalty?.vipExpiresAt) continue;

    const expiresMs =
      typeof loyalty.vipExpiresAt === 'object' && 'toMillis' in loyalty.vipExpiresAt
        ? (loyalty.vipExpiresAt as { toMillis(): number }).toMillis()
        : null;

    if (expiresMs === null || now.toMillis() < expiresMs) continue;

    try {
      await db.runTransaction(async (tx) => {
        const ref = docSnap.ref;
        const fresh = await tx.get(ref);
        const freshLoyalty = fresh.data()?.loyalty as Partial<LoyaltyData> | undefined;
        if (freshLoyalty?.vipStatus !== true) return;

        const freshExpires =
          freshLoyalty?.vipExpiresAt &&
          typeof freshLoyalty.vipExpiresAt === 'object' &&
          'toMillis' in freshLoyalty.vipExpiresAt
            ? (freshLoyalty.vipExpiresAt as { toMillis(): number }).toMillis()
            : null;
        if (freshExpires !== null && Timestamp.now().toMillis() < freshExpires) return;

        tx.set(
          ref,
          {
            loyalty: {
              vipStatus: false,
              updatedAt: FieldValue.serverTimestamp(),
            },
          },
          { merge: true }
        );

        const uid = ref.id;
        tx.set(txRef(uid, `vip_expired_${now.toMillis()}`), {
          type: 'vip_expired' as LoyaltyTransactionType,
          pointsDelta: 0,
          balanceAfter: freshLoyalty?.points ?? 0,
          reason: 'vip_period_ended',
          createdAt: FieldValue.serverTimestamp(),
        });
      });
      expired++;
    } catch (e) {
      console.error('loyalty: expireStaleVipUsers failed for', docSnap.id, e);
    }
  }

  return expired;
}

export type AdminLoyaltyAdjustment = {
  uid: string;
  adminUid: string;
  pointsDelta: number;
  note: string;
  freeOrdersDelta?: number;
  forceVip?: boolean;
};

export async function adminAdjustLoyalty(adj: AdminLoyaltyAdjustment): Promise<LoyaltyData> {
  const userRef = loyaltyRef(adj.uid);
  let resultLoyalty: LoyaltyData | undefined;

  await db.runTransaction(async (tx) => {
    const snap = await tx.get(userRef);
    const existing = normalizeLoyalty(snap.data()?.loyalty);

    const newPoints = Math.max(0, existing.points + adj.pointsDelta);
    const newLifetime =
      adj.pointsDelta > 0 ? existing.lifetimePoints + adj.pointsDelta : existing.lifetimePoints;
    const newFreeOrders = Math.max(0, existing.freeOrdersAvailable + (adj.freeOrdersDelta ?? 0));

    let vipStatus = existing.vipStatus;
    let vipGrantedAt = existing.vipGrantedAt;
    let vipExpiresAt = existing.vipExpiresAt;

    if (adj.forceVip === true && !existing.vipStatus) {
      vipStatus = true;
      vipGrantedAt = Timestamp.now() as unknown as import('@roomdrop/shared').FirestoreTimestamp;
      vipExpiresAt = Timestamp.fromMillis(
        Date.now() + LOYALTY_VIP_DURATION_MS
      ) as unknown as import('@roomdrop/shared').FirestoreTimestamp;
    } else if (adj.forceVip === false) {
      vipStatus = false;
    }

    const loyaltyUpdate: Record<string, unknown> = {
      points: newPoints,
      lifetimePoints: newLifetime,
      vipStatus,
      vipGrantedAt: vipGrantedAt ?? null,
      vipExpiresAt: vipExpiresAt ?? null,
      freeOrdersAvailable: newFreeOrders,
      updatedAt: FieldValue.serverTimestamp(),
    };

    tx.set(userRef, { loyalty: loyaltyUpdate }, { merge: true });

    const txDocId = `admin_${adj.adminUid}_${Date.now()}_${randomBytes(6).toString('hex')}`;
    tx.set(txRef(adj.uid, txDocId), {
      type: 'adjusted' as LoyaltyTransactionType,
      pointsDelta: adj.pointsDelta,
      balanceAfter: newPoints,
      reason: adj.note || 'admin_adjustment',
      metadata: { adminUid: adj.adminUid, note: adj.note },
      createdAt: FieldValue.serverTimestamp(),
    });

    resultLoyalty = {
      points: newPoints,
      lifetimePoints: newLifetime,
      vipStatus,
      vipGrantedAt: vipGrantedAt ?? null,
      vipExpiresAt: vipExpiresAt ?? null,
      freeOrdersAvailable: newFreeOrders,
      updatedAt: Timestamp.now() as unknown as import('@roomdrop/shared').FirestoreTimestamp,
    };
  });

  return resultLoyalty!;
}

export async function exchangeLoyaltyPointsForFreeOrders(uid: string): Promise<LoyaltyData> {
  const userRef = loyaltyRef(uid);
  let resultLoyalty: LoyaltyData | undefined;

  await db.runTransaction(async (tx) => {
    const snap = await tx.get(userRef);
    const existing = normalizeLoyalty(snap.data()?.loyalty);

    let fp = existing.points;
    let fo = existing.freeOrdersAvailable;
    if (fp < LOYALTY_FREE_ORDER_THRESHOLD) {
      throw new Error('loyalty/insufficient-points');
    }

    let grants = 0;
    while (fp >= LOYALTY_FREE_ORDER_THRESHOLD) {
      fp -= LOYALTY_FREE_ORDER_THRESHOLD;
      fo += 1;
      grants += 1;
    }

    const loyaltyUpdate: Record<string, unknown> = {
      points: fp,
      lifetimePoints: existing.lifetimePoints,
      vipStatus: existing.vipStatus,
      vipGrantedAt: existing.vipGrantedAt ?? null,
      vipExpiresAt: existing.vipExpiresAt ?? null,
      freeOrdersAvailable: fo,
      updatedAt: FieldValue.serverTimestamp(),
    };

    tx.set(userRef, { loyalty: loyaltyUpdate }, { merge: true });

    const txDocId = `exchange_${Date.now()}_${randomBytes(6).toString('hex')}`;
    tx.set(txRef(uid, txDocId), {
      type: 'redeemed' as LoyaltyTransactionType,
      pointsDelta: -(grants * LOYALTY_FREE_ORDER_THRESHOLD),
      balanceAfter: fp,
      reason: 'points_exchanged_for_free_orders',
      metadata: { grants },
      createdAt: FieldValue.serverTimestamp(),
    });

    resultLoyalty = {
      points: fp,
      lifetimePoints: existing.lifetimePoints,
      vipStatus: existing.vipStatus,
      vipGrantedAt: existing.vipGrantedAt ?? null,
      vipExpiresAt: existing.vipExpiresAt ?? null,
      freeOrdersAvailable: fo,
      updatedAt: Timestamp.now() as unknown as import('@roomdrop/shared').FirestoreTimestamp,
    };
  });

  return resultLoyalty!;
}
