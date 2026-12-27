import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { COLLECTIONS } from '@roomdrop/shared';
import { db, auth } from '../config';

export async function rejectIfAnonymousUid(uid: string): Promise<void> {
  const user = await auth.getUser(uid);
  if (user.providerData.length === 0) {
    throw new HttpsError(
      'permission-denied',
      'Create a full account with your phone number to place a drop.'
    );
  }
}

function bearerIdTokenFromCallable(context: CallableRequest): string | undefined {
  const raw = context.rawRequest;
  const h = raw?.headers;
  if (!h) return undefined;
  const authHeader =
    (typeof h.authorization === 'string' && h.authorization) ||
    (typeof (h as { Authorization?: string }).Authorization === 'string' &&
      (h as { Authorization?: string }).Authorization) ||
    undefined;
  if (!authHeader || !authHeader.toLowerCase().startsWith('bearer ')) return undefined;
  const token = authHeader.slice(7).trim();
  return token.length > 0 ? token : undefined;
}

export async function requireUid(context: CallableRequest): Promise<string> {
  if (context.auth?.uid) {
    return context.auth.uid;
  }
  const token = bearerIdTokenFromCallable(context);
  if (token) {
    try {
      const decoded = await auth.verifyIdToken(token);
      return decoded.uid;
    } catch {}
  }
  throw new HttpsError('unauthenticated', 'Sign in required');
}

function isStaffTruthy(d: FirebaseFirestore.DocumentData | undefined): boolean {
  if (!d || !Object.prototype.hasOwnProperty.call(d, 'staff')) return false;
  const s = d.staff as unknown;
  if (s === true) return true;
  if (typeof s === 'string' && s.trim().toLowerCase() === 'true') return true;
  if (s === 1) return true;
  return false;
}

export async function isAdminOrStaffUser(uid: string): Promise<boolean> {
  const snap = await db.collection(COLLECTIONS.users).doc(uid).get();
  const d = snap.data();
  return d?.role === 'admin' || isStaffTruthy(d);
}

export async function requireAdmin(context: CallableRequest): Promise<string> {
  const uid = await requireUid(context);
  if (!(await isAdminOrStaffUser(uid))) {
    throw new HttpsError('permission-denied', 'Admin or staff only');
  }
  return uid;
}

export async function getUserRole(uid: string): Promise<string | undefined> {
  const snap = await db.collection(COLLECTIONS.users).doc(uid).get();
  return snap.data()?.role as string | undefined;
}

export async function requireStaffOrAdmin(context: CallableRequest): Promise<string> {
  return requireAdmin(context);
}

export async function userBypassesDropPayment(uid: string): Promise<boolean> {
  const snap = await db.collection(COLLECTIONS.users).doc(uid).get();
  const data = snap.data();
  if (!data) return false;
  if (data.role === 'admin') return true;
  return data.dev === true;
}
