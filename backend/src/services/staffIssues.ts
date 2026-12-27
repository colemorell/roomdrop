import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { db } from '../config';

export type StaffIssueSeverity = 'low' | 'medium' | 'high';
export type StaffIssueType =
  | 'runner_cancel_cant_find'
  | 'runner_cancel_unwilling'
  | 'runner_strike_3'
  | 'intercepted_check_response';

export interface StaffIssuePayload {
  type: StaffIssueType;
  severity: StaffIssueSeverity;
  orderId: string;
  runnerAuthUid: string;
  runnerFirstName: string;
  runnerLastName: string;
  runnerPhone: string;
  description: string;
  courierDocId?: string;
}

export async function writeStaffIssue(payload: StaffIssuePayload): Promise<string> {
  const ref = db.collection(COLLECTIONS.staffIssues).doc();
  await ref.set({
    ...payload,
    resolvedAt: null,
    createdAt: FieldValue.serverTimestamp(),
  });
  return ref.id;
}

export async function resolveRunnerInfo(
  uid: string
): Promise<{ firstName: string; lastName: string; phone: string }> {
  try {
    const snap = await db.collection(COLLECTIONS.users).doc(uid).get();
    const d = snap.data() as Record<string, unknown> | undefined;
    const firstName = typeof d?.firstName === 'string' ? d.firstName.trim() : '';
    const lastName = typeof d?.lastName === 'string' ? d.lastName.trim() : '';
    const phone = typeof d?.phoneE164 === 'string' ? d.phoneE164 : '';
    return { firstName: firstName || 'Runner', lastName, phone };
  } catch {
    return { firstName: 'Runner', lastName: '', phone: '' };
  }
}
