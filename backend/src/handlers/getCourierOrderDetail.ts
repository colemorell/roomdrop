import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import type { RawMessageDoc } from '@roomdrop/shared';
import { getUserRole, requireUid } from '../auth/verifyAdmin';
import { resolveCourierDocId } from '../auth/verifyCourier';
import { db } from '../config';
import { getUserOrderByOrderId } from '../firestore/userOrders';
import { toCallablePlain } from '../utils/callableSerialization';
import { buildingOnlyLabel } from '../utils/dropLabel';

export async function getCourierOrderDetailHandler(
  request: CallableRequest<{ orderId?: string }>
): Promise<{
  mode: 'preview' | 'assigned' | 'admin' | 'taken';
  order: Record<string, unknown>;
  sessionTwilioNumberE164: string | null;
  rawMessages: Array<{
    id: string;
    data: Pick<RawMessageDoc, 'body' | 'from' | 'to' | 'receivedAt'>;
  }>;
}> {
  const orderId = request.data?.orderId;
  if (!orderId) {
    throw new HttpsError('invalid-argument', 'orderId required');
  }
  const uid = await requireUid(request);
  const role = await getUserRole(uid);
  if (role !== 'courier' && role !== 'admin') {
    throw new HttpsError('permission-denied', 'Courier or admin only');
  }

  const { data: order } = await getUserOrderByOrderId(orderId);

  let courierDocId: string | null = null;
  let mode: 'preview' | 'assigned' | 'admin' | 'taken';
  if (role === 'admin') {
    mode = 'admin';
  } else {
    courierDocId = await resolveCourierDocId(uid);
    if (order.assignedCourierId) {
      mode = order.assignedCourierId === courierDocId ? 'assigned' : 'taken';
    } else {
      mode = 'preview';
    }
  }

  if (mode === 'taken') {
    throw new HttpsError('permission-denied', 'Another runner has this order.');
  }

  const canSeeMessages = mode === 'assigned' || mode === 'admin';

  let sessionTwilioNumberE164: string | null = null;
  if (canSeeMessages && order.sessionId) {
    const sessionSnap = await db.collection(COLLECTIONS.orderSessions).doc(order.sessionId).get();
    if (sessionSnap.exists) {
      sessionTwilioNumberE164 =
        (sessionSnap.data()?.twilioNumberE164 as string | undefined) ?? null;
    }
  }

  const rawDocs = canSeeMessages
    ? (
        await db
          .collection(COLLECTIONS.rawMessages)
          .where('orderId', '==', orderId)
          .orderBy('receivedAt', 'desc')
          .limit(80)
          .get()
      ).docs
    : [];

  const rawMessages = rawDocs.map((d) => {
    const data = d.data() as RawMessageDoc;
    return {
      id: d.id,
      data: toCallablePlain({
        body: data.body,
        from: data.from,
        to: data.to,
        receivedAt: data.receivedAt,
      }) as Pick<RawMessageDoc, 'body' | 'from' | 'to' | 'receivedAt'>,
    };
  });

  const orderOut = toCallablePlain({
    id: orderId,
    ...(order as unknown as Record<string, unknown>),
  }) as Record<string, unknown>;
  if (role !== 'admin') {
    delete orderOut.userId;
  }
  if (mode === 'preview') {
    orderOut.dropBuildingLabel = buildingOnlyLabel(order.dropBuildingLabel);
  }

  return {
    mode,
    order: orderOut,
    sessionTwilioNumberE164,
    rawMessages,
  };
}
