import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import {
  ensureCourierDocForStripeOnboarding,
  requireCourierOrPendingRunnerApplicant,
} from '../auth/verifyCourier';
import { db } from '../config';
import { createRunnerAccountOnboardingLink } from '../services/stripeConnect';

function mapConnectOnboardingError(err: unknown): never {
  if (err instanceof HttpsError) throw err;

  console.error('getRunnerConnectOnboardingLink: Stripe / server error', err);

  throw new HttpsError('failed-precondition', 'Payout setup is unavailable. Try again later.');
}

export async function getRunnerConnectOnboardingLinkHandler(
  request: CallableRequest<Record<string, unknown>>
): Promise<{ url: string }> {
  const uid = await requireCourierOrPendingRunnerApplicant(request);
  const courierDocId = await ensureCourierDocForStripeOnboarding(uid);

  const courierSnap = await db.collection(COLLECTIONS.couriers).doc(courierDocId).get();
  if (!courierSnap.exists) {
    throw new HttpsError('failed-precondition', 'Courier profile not found.');
  }

  try {
    return await createRunnerAccountOnboardingLink(courierDocId, uid);
  } catch (e: unknown) {
    mapConnectOnboardingError(e);
  }
}
