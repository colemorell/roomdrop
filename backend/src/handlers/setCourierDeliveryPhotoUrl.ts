import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import type { OrderStatus } from '@roomdrop/shared';
import { getUserRole, requireUid } from '../auth/verifyAdmin';
import { resolveCourierDocId } from '../auth/verifyCourier';
import { getUserOrderByOrderId } from '../firestore/userOrders';
import { setOrderStatus } from '../services/order';

function isAllowedRunnerPhotoUrl(url: string, courierUid: string): boolean {
  try {
    const { protocol, hostname, pathname } = new URL(url);
    if (protocol !== 'https:' || hostname !== 'firebasestorage.googleapis.com') return false;
    const objectPath = decodeURIComponent(pathname.split('/o/')[1] ?? '');
    return objectPath.startsWith(`users/${courierUid}/runner/`);
  } catch {
    return false;
  }
}

export async function setCourierDeliveryPhotoUrlHandler(
  request: CallableRequest<{ orderId?: string; downloadUrl?: string }>
): Promise<{ ok: true }> {
  const orderId = request.data?.orderId;
  const downloadUrl =
    typeof request.data?.downloadUrl === 'string' ? request.data.downloadUrl.trim() : '';
  if (!orderId || !downloadUrl) {
    throw new HttpsError('invalid-argument', 'orderId and downloadUrl required');
  }
  const uid = await requireUid(request);
  const role = await getUserRole(uid);
  const { ref: orderRef, data: order } = await getUserOrderByOrderId(orderId, uid);

  if (role === 'admin') {
    await orderRef.update({
      deliveryPhotoUrl: downloadUrl,
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { ok: true };
  }
  if (role !== 'courier') {
    throw new HttpsError('permission-denied', 'Not allowed');
  }
  const courierDocId = await resolveCourierDocId(uid);
  if (order.assignedCourierId !== courierDocId) {
    throw new HttpsError('permission-denied', 'Not assigned to this order');
  }
  if (!isAllowedRunnerPhotoUrl(downloadUrl, uid)) {
    throw new HttpsError('invalid-argument', 'That photo could not be verified. Upload it again.');
  }
  const beforeStatus = order.status as OrderStatus;
  await orderRef.update({
    deliveryPhotoUrl: downloadUrl,
  });

  if (beforeStatus === 'delivering') {
    const ownerUid = order.userId;
    if (!ownerUid) {
      throw new HttpsError('failed-precondition', 'Order missing owner; cannot mark delivered.');
    }
    try {
      await setOrderStatus(orderId, ownerUid, 'delivering', 'delivered', uid, {
        forceManual: true,
      });
    } catch (e) {
      console.error('setCourierDeliveryPhotoUrl: setOrderStatus failed', e);
      throw new HttpsError(
        'failed-precondition',
        'Photo was saved but status could not be updated. Pull to refresh or try again.'
      );
    }
  }

  return { ok: true };
}
