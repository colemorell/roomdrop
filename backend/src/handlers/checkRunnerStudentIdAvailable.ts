import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { db } from '../config';

export function canonicalStudentIdDigits(raw: string): string {
  return raw.replace(/\D/g, '');
}

export async function checkRunnerStudentIdAvailableHandler(
  request: CallableRequest<{ studentIdNumber?: string }>
): Promise<{ available: boolean }> {
  if (!request.auth?.uid) {
    throw new HttpsError('unauthenticated', 'Sign in required');
  }
  const uid = request.auth.uid;
  const raw = (request.data?.studentIdNumber ?? '').trim();
  const canonical = canonicalStudentIdDigits(raw);
  if (canonical.length === 0) {
    return { available: true };
  }

  const queries = [
    db.collectionGroup('runner').where('studentIdNumberCanonical', '==', canonical),
    db.collectionGroup('runner').where('studentIdNumber', '==', canonical),
  ];
  if (raw !== canonical && raw.length > 0) {
    queries.push(db.collectionGroup('runner').where('studentIdNumber', '==', raw));
  }

  for (const q of queries) {
    try {
      const snap = await q.limit(40).get();
      for (const doc of snap.docs) {
        const parts = doc.ref.path.split('/');
        if (parts.length >= 2 && parts[0] === 'users') {
          const owner = parts[1];
          if (owner !== uid) {
            return { available: false };
          }
        }
      }
    } catch (e: unknown) {
      console.error('checkRunnerStudentIdAvailable Firestore query failed', e);
      throw new HttpsError('unavailable', 'Student ID check is unavailable. Try again later.');
    }
  }

  return { available: true };
}
