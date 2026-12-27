import { FieldValue } from 'firebase-admin/firestore';
import { COLLECTIONS, type AssignmentState } from '@roomdrop/shared';
import { db } from '../config';

export async function closeAssignment(
  assignmentId: string,
  state: Exclude<AssignmentState, 'active'>
): Promise<void> {
  const ref = db.collection(COLLECTIONS.assignments).doc(assignmentId);
  if (!(await ref.get()).exists) return;
  await ref.update({ state, completedAt: FieldValue.serverTimestamp() });
}
