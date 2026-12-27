import { getDatabase } from 'firebase-admin/database';
import { onValueCreated } from 'firebase-functions/v2/database';
import { sendPushToUserTokens } from '../services/push';

const region = process.env.FUNCTIONS_REGION ?? 'us-central1';

export const onOrderChatMessageCreated = onValueCreated(
  {
    ref: 'orderChats/{orderId}/messages/{messageId}',
    region,
    cpu: 0.5,
  },
  async (event) => {
    const orderId = event.params.orderId as string;
    const snap = event.data;
    if (!snap) return;
    const val = snap.val() as {
      senderUid?: string;
      text?: string;
    } | null;
    if (!val?.senderUid || typeof val.text !== 'string') return;

    const rtdb = getDatabase();
    const metaSnap = await rtdb.ref(`orderChats/${orderId}/meta`).get();
    const meta = metaSnap.val() as { customerUid?: string; courierUid?: string } | null;
    if (!meta?.customerUid || !meta.courierUid) return;

    const sender = val.senderUid;
    const recipient = sender === meta.customerUid ? meta.courierUid : meta.customerUid;
    if (!recipient || recipient === sender) return;

    const preview = val.text.length > 120 ? `${val.text.slice(0, 117)}…` : val.text;

    try {
      await sendPushToUserTokens(recipient, {
        title: 'RoomDrop',
        body: preview,
        data: {
          type: 'order_chat',
          orderId,
        },
        apnsCategory: 'ROOMDROP_ORDER',
      });
    } catch (e) {
      console.error('onOrderChatMessageCreated: push failed', orderId, e);
    }
  }
);
