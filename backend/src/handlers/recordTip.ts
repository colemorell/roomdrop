import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { requireUid } from '../auth/verifyAdmin';
import {
  recordCustomerTip,
  VALID_TIP_AMOUNTS_CENTS,
  type TipAmountCents,
} from '../services/tipWindow';

export async function recordTipHandler(
  request: CallableRequest<{ orderId?: string; tipAmountCents?: number }>
): Promise<{ success: boolean; reason?: string }> {
  const uid = await requireUid(request);
  const { orderId, tipAmountCents } = request.data ?? {};

  if (!orderId || typeof orderId !== 'string') {
    throw new HttpsError('invalid-argument', 'orderId is required');
  }
  if (
    typeof tipAmountCents !== 'number' ||
    !VALID_TIP_AMOUNTS_CENTS.includes(tipAmountCents as TipAmountCents)
  ) {
    throw new HttpsError(
      'invalid-argument',
      `tipAmountCents must be one of: ${VALID_TIP_AMOUNTS_CENTS.join(', ')}`
    );
  }

  return recordCustomerTip(uid, orderId, tipAmountCents as TipAmountCents);
}
