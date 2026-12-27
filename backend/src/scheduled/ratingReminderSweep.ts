import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { db } from '../config';
import { sendPushToUserTokens } from '../services/push';

export async function ratingReminderSweepHandler(): Promise<void> {
  const cutoff = Timestamp.fromMillis(Date.now() - 5 * 60 * 1000);
  const snap = await db
    .collectionGroup(COLLECTIONS.orders)
    .where('status', '==', 'delivered')
    .where('ratingReminderPushSent', '==', false)
    .where('deliveredAt', '<=', cutoff)
    .limit(40)
    .get();

  if (snap.empty) return;

  type OrderEntry = {
    ref: FirebaseFirestore.DocumentReference;
    customerUid: string;
    orderId: string;
    assignedCourierId: string | undefined;
  };

  const orders: OrderEntry[] = [];
  for (const doc of snap.docs) {
    const segments = doc.ref.path.split('/');
    if (segments.length < 4 || segments[0] !== 'users' || segments[2] !== 'orders') continue;
    orders.push({
      ref: doc.ref,
      customerUid: segments[1],
      orderId: segments[3],
      assignedCourierId: doc.data().assignedCourierId as string | undefined,
    });
  }

  if (orders.length === 0) return;

  const noCourierOrders = orders.filter((o) => !o.assignedCourierId);
  const hasCourierOrders = orders.filter((o) => !!o.assignedCourierId);

  const courierIds = [...new Set(hasCourierOrders.map((o) => o.assignedCourierId as string))];
  const courierRefs = courierIds.map((id) => db.collection(COLLECTIONS.couriers).doc(id));
  const courierSnaps = courierIds.length > 0 ? await db.getAll(...courierRefs) : [];
  const courierToUserId = new Map<string, string>();
  for (const s of courierSnaps) {
    const userId = s.data()?.userId as string | undefined;
    if (userId) courierToUserId.set(s.id, userId);
  }

  type RunnableOrder = OrderEntry & { runnerUserId: string };
  const runnableOrders: RunnableOrder[] = [];
  const noUserOrders: OrderEntry[] = [...noCourierOrders];

  for (const order of hasCourierOrders) {
    const runnerUserId = courierToUserId.get(order.assignedCourierId as string);
    if (!runnerUserId) {
      noUserOrders.push(order);
    } else {
      runnableOrders.push({ ...order, runnerUserId });
    }
  }

  const uniqueRunnerIds = [...new Set(runnableOrders.map((o) => o.runnerUserId))];

  const [ratingSnaps, userSnaps] = await Promise.all([
    runnableOrders.length > 0
      ? db.getAll(
          ...runnableOrders.map((o) =>
            db
              .collection(COLLECTIONS.users)
              .doc(o.runnerUserId)
              .collection('ratings')
              .doc(o.orderId)
          )
        )
      : Promise.resolve([]),
    uniqueRunnerIds.length > 0
      ? db.getAll(...uniqueRunnerIds.map((uid) => db.collection(COLLECTIONS.users).doc(uid)))
      : Promise.resolve([]),
  ]);

  const userByUid = new Map(
    userSnaps.map((s) => [s.id, s.data() as Record<string, unknown> | undefined])
  );

  const markSent = (ref: FirebaseFirestore.DocumentReference) =>
    ref.update({ ratingReminderPushSent: true, updatedAt: FieldValue.serverTimestamp() });

  await Promise.all([
    ...noUserOrders.map((o) => markSent(o.ref)),

    ...runnableOrders.map(async (order, i) => {
      const alreadyRated = ratingSnaps[i]?.exists;
      if (alreadyRated) {
        return markSent(order.ref);
      }

      const u = userByUid.get(order.runnerUserId);
      let firstName = typeof u?.firstName === 'string' ? u.firstName.trim() : '';
      if (!firstName && typeof u?.displayName === 'string') {
        const t = u.displayName.trim().split(/\s+/)[0];
        if (t) firstName = t;
      }
      if (!firstName) firstName = 'your runner';

      await sendPushToUserTokens(order.customerUid, {
        title: `How was your drop from ${firstName}`,
        body: 'Rate your runner in the app.',
        data: { type: 'rate_runner', orderId: order.orderId },
        apnsCategory: 'ROOMDROP_ORDER',
      });

      return markSent(order.ref);
    }),
  ]);
}
