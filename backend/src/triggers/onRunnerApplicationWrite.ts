import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { db } from '../config';
import { notifyRunnerApplicationDecision } from '../services/push';

const region = process.env.FUNCTIONS_REGION ?? 'us-central1';

export const onRunnerApplicationWrite = onDocumentWritten(
  {
    document: 'users/{userId}/runner/application',
    region,
    cpu: 0.5,
  },
  async (event) => {
    const userId = event.params.userId as string;
    const after = event.data?.after?.data();
    const before = event.data?.before?.data();
    const statusAfter = after?.status as string | undefined;
    const statusBefore = before?.status as string | undefined;

    const becameApproved = statusAfter === 'approved' && statusBefore !== 'approved';
    const becameRejected = statusAfter === 'rejected' && statusBefore !== 'rejected';

    if (statusBefore === 'approved' && statusAfter !== 'approved') {
      const userRef = db.collection(COLLECTIONS.users).doc(userId);
      if ((await userRef.get()).data()?.role === 'courier') {
        await userRef.update({ role: 'user', updatedAt: FieldValue.serverTimestamp() });
      }
      const courierRef = db.collection(COLLECTIONS.couriers).doc(userId);
      if ((await courierRef.get()).exists) {
        await courierRef.update({ active: false, updatedAt: FieldValue.serverTimestamp() });
      }
    }

    if (!becameApproved && !becameRejected) {
      return;
    }

    if (becameApproved) {
      const userRef = db.collection(COLLECTIONS.users).doc(userId);
      const userSnap = await userRef.get();
      if (userSnap.data()?.runnerBanned === true) {
        console.warn('onRunnerApplicationWrite: skip courier promotion — runnerBanned', userId);
        return;
      }
      const u = userSnap.data() ?? {};
      await userRef.set(
        {
          ...(u.role === 'admin' ? {} : { role: 'courier' }),
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      const displayName = (u.displayName as string) || '';
      const phoneE164 = (u.phoneE164 as string) || '';

      const courierRef = db.collection(COLLECTIONS.couriers).doc(userId);
      const courierExists = (await courierRef.get()).exists;
      await courierRef.set(
        {
          displayName,
          phoneE164,
          userId,
          active: true,
          updatedAt: FieldValue.serverTimestamp(),
          ...(!courierExists ? { createdAt: FieldValue.serverTimestamp() } : {}),
        },
        { merge: true }
      );
    }

    try {
      await notifyRunnerApplicationDecision(userId, becameApproved ? 'approved' : 'rejected');
    } catch (e) {
      console.error('onRunnerApplicationWrite: notifyRunnerApplicationDecision failed', userId, e);
    }
  }
);
