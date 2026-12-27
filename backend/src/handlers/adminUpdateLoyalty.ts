import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { requireAdmin } from '../auth/verifyAdmin';
import { adminAdjustLoyalty, getLoyaltyData } from '../services/loyalty';
import { sendPushToUserTokens } from '../services/push';
import type { LoyaltyStatusResult } from './getLoyaltyStatus';

async function sendLoyaltyAdjustPush(input: {
  uid: string;
  pointsDelta: number;
  freeOrdersDelta: number;
  forceVip?: boolean;
}): Promise<void> {
  const { uid, pointsDelta, freeOrdersDelta, forceVip } = input;

  let title = 'RoomDrop Rewards updated';
  let body = 'Your rewards balance has been updated by staff.';

  if (forceVip === true) {
    title = 'VIP status granted';
    body = 'RoomDrop staff has granted you VIP status. Enjoy priority delivery!';
  } else if (forceVip === false) {
    title = 'VIP status changed';
    body = 'Your VIP status has been updated by staff.';
  } else if (freeOrdersDelta > 0) {
    const n = freeOrdersDelta;
    title = n === 1 ? 'Free order added' : `${n} free orders added`;
    body =
      n === 1
        ? 'RoomDrop staff added a free order to your account. Use it on your next drop!'
        : `RoomDrop staff added ${n} free orders to your account. Use them on your next drops!`;
  } else if (pointsDelta > 0) {
    title = `+${pointsDelta} points added`;
    body = `RoomDrop staff added ${pointsDelta} points to your Rewards balance.`;
  } else if (pointsDelta < 0) {
    title = 'Rewards balance adjusted';
    body = `Your Rewards points were adjusted by staff.`;
  } else {
    return;
  }

  try {
    await sendPushToUserTokens(uid, {
      title,
      body,
      data: { type: 'loyalty_adjusted' },
      apnsCategory: 'ROOMDROP_ORDER',
    });
  } catch (e) {
    console.error('adminUpdateLoyalty: push failed', uid, e);
  }
}

export async function adminGetLoyaltyHandler(
  request: CallableRequest<{ targetUid: string }>
): Promise<LoyaltyStatusResult> {
  await requireAdmin(request);

  const targetUid = request.data?.targetUid?.trim();
  if (!targetUid) throw new HttpsError('invalid-argument', 'targetUid is required.');

  const loyalty = await getLoyaltyData(targetUid);
  const vipExpiresAtMs =
    loyalty.vipExpiresAt &&
    typeof loyalty.vipExpiresAt === 'object' &&
    'toMillis' in loyalty.vipExpiresAt
      ? (loyalty.vipExpiresAt as { toMillis(): number }).toMillis()
      : null;

  return {
    points: loyalty.points,
    lifetimePoints: loyalty.lifetimePoints,
    vipStatus: loyalty.vipStatus,
    vipExpiresAtMs,
    freeOrdersAvailable: loyalty.freeOrdersAvailable,
  };
}

type AdminUpdateLoyaltyInput = {
  targetUid: string;
  pointsDelta: number;
  freeOrdersDelta?: number;
  forceVip?: boolean;
  note: string;
};

export async function adminUpdateLoyaltyHandler(
  request: CallableRequest<AdminUpdateLoyaltyInput>
): Promise<LoyaltyStatusResult> {
  try {
    const adminUid = await requireAdmin(request);

    const { targetUid, pointsDelta, freeOrdersDelta, forceVip, note } = request.data ?? {};

    if (!targetUid?.trim()) throw new HttpsError('invalid-argument', 'targetUid is required.');
    if (typeof pointsDelta !== 'number' || !Number.isInteger(pointsDelta)) {
      throw new HttpsError('invalid-argument', 'pointsDelta must be an integer.');
    }
    if (typeof freeOrdersDelta !== 'undefined') {
      if (typeof freeOrdersDelta !== 'number' || !Number.isInteger(freeOrdersDelta)) {
        throw new HttpsError('invalid-argument', 'freeOrdersDelta must be an integer if provided.');
      }
    }
    if (!note?.trim()) throw new HttpsError('invalid-argument', 'note is required.');

    const result = await adminAdjustLoyalty({
      uid: targetUid.trim(),
      adminUid,
      pointsDelta,
      freeOrdersDelta: typeof freeOrdersDelta === 'number' ? freeOrdersDelta : 0,
      forceVip,
      note: note.trim(),
    });

    void sendLoyaltyAdjustPush({
      uid: targetUid.trim(),
      pointsDelta,
      freeOrdersDelta: typeof freeOrdersDelta === 'number' ? freeOrdersDelta : 0,
      forceVip,
    }).catch((e) => console.error('adminUpdateLoyalty: sendLoyaltyAdjustPush', e));

    const vipExpiresAtMs =
      result.vipExpiresAt &&
      typeof result.vipExpiresAt === 'object' &&
      'toMillis' in result.vipExpiresAt
        ? (result.vipExpiresAt as { toMillis(): number }).toMillis()
        : null;

    return {
      points: result.points,
      lifetimePoints: result.lifetimePoints,
      vipStatus: result.vipStatus,
      vipExpiresAtMs,
      freeOrdersAvailable: result.freeOrdersAvailable,
    };
  } catch (e) {
    if (e instanceof HttpsError) throw e;
    console.error('adminUpdateLoyalty: unexpected', e);
    throw new HttpsError('failed-precondition', 'Loyalty update failed.');
  }
}
