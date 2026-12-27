import * as admin from 'firebase-admin';

if (!admin.apps.length) {
  admin.initializeApp();
}

const firestore = admin.firestore();
firestore.settings({ ignoreUndefinedProperties: true });
export const db = firestore;
export const auth = admin.auth();
export { admin };

export function getSessionDurationMs(): number {
  const v = process.env.ORDER_SESSION_DURATION_MS;
  if (v) {
    const n = parseInt(v, 10);
    if (!Number.isNaN(n) && n > 0) return n;
  }
  return 2 * 60 * 60 * 1000;
}
