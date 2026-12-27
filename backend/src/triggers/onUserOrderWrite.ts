import { FieldValue } from 'firebase-admin/firestore';
import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { getDatabase } from 'firebase-admin/database';
import { COLLECTIONS } from '@roomdrop/shared';
import { isTerminalStatus, type OrderStatus } from '@roomdrop/shared';
import { db } from '../config';

const region = process.env.FUNCTIONS_REGION ?? 'us-central1';

export const onUserOrderWrite = onDocumentWritten(
  {
    document: 'users/{userId}/orders/{orderId}',
    region,
    cpu: 0.5,
  },
  async (event) => {
    const orderId = event.params.orderId as string;
    const customerUid = event.params.userId as string;
    const after = event.data?.after;
    const before = event.data?.before;

    const rtdb = getDatabase();
    const locRef = rtdb.ref(`courierOrderLocations/${orderId}`);

    if (!after?.exists) {
      await locRef.remove();
      return;
    }

    const dataAfter = after.data() as Record<string, unknown> | undefined;
    const dataBefore = before?.exists ? (before.data() as Record<string, unknown>) : undefined;

    const statusAfter = (dataAfter?.status as string) ?? '';
    const statusBefore = (dataBefore?.status as string) ?? '';
    const assignedAfter = dataAfter?.assignedCourierId as string | undefined;
    const assignedBefore = dataBefore?.assignedCourierId as string | undefined;

    if (statusAfter === 'delivered' && statusBefore !== 'delivered') {
      await after.ref.update({
        deliveredAt: FieldValue.serverTimestamp(),
        ratingReminderPushSent: false,
      });
    }

    if (isTerminalStatus(statusAfter as OrderStatus)) {
      await locRef.remove();
      return;
    }

    if (!assignedAfter && assignedBefore) {
      await locRef.remove();
      return;
    }

    if (assignedAfter && assignedAfter !== assignedBefore) {
      const courierSnap = await db.collection(COLLECTIONS.couriers).doc(assignedAfter).get();
      const courierUid = (courierSnap.data()?.userId as string) || '';
      if (!courierUid) {
        console.error('onUserOrderWrite: courier doc missing userId', assignedAfter);
        return;
      }
      await locRef.child('meta').set({
        customerUid,
        courierUid,
        updatedAt: Date.now(),
      });
    }
  }
);
