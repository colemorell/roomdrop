import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import { createHash } from 'crypto';
import { COLLECTIONS } from '@roomdrop/shared';
import { db } from '../config';
import { enforceIpRateLimit } from '../services/ipRateLimit';
import { clientIp } from '../utils/clientIp';

const MAX_COLLEGE_LEN = 120;
const MAX_EMAIL_LEN = 254;
const MIN_RECAPTCHA_SCORE = 0.5;

const IP_RATE_LIMIT_PER_DAY = 3;
const IP_RATE_WINDOW_MS = 24 * 60 * 60 * 1000;

const COLLEGE_NAME_RE = /^[a-zA-Z0-9 \-–''.,&()]+$/;

const EDU_EMAIL_RE = /^[^\s@]+@[^\s@]+\.edu$/i;

async function verifyRecaptcha(
  token: string,
  secretKey: string
): Promise<{ success: boolean; score: number | null }> {
  const body = new URLSearchParams({ secret: secretKey, response: token });
  const res = await fetch('https://www.google.com/recaptcha/api/siteverify', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: body.toString(),
  });
  if (!res.ok) return { success: false, score: null };
  const json = (await res.json()) as { success?: boolean; score?: number };
  return { success: json.success === true, score: json.score ?? null };
}

function sanitizeCollegeName(raw: string): string {
  const trimmed = raw.trim().replace(/\s+/g, ' ');
  if (trimmed.length === 0 || trimmed.length > MAX_COLLEGE_LEN) {
    throw new HttpsError('invalid-argument', 'College name must be 1–120 characters.');
  }
  if (!COLLEGE_NAME_RE.test(trimmed)) {
    throw new HttpsError(
      'invalid-argument',
      'College name contains invalid characters. Use only letters, numbers, spaces, and basic punctuation.'
    );
  }
  return trimmed;
}

function sanitizeEduEmail(raw: string): string {
  const trimmed = raw.trim().toLowerCase();
  if (trimmed.length === 0 || trimmed.length > MAX_EMAIL_LEN) {
    throw new HttpsError('invalid-argument', 'Please enter a valid .edu email address.');
  }
  if (!EDU_EMAIL_RE.test(trimmed)) {
    throw new HttpsError('invalid-argument', 'Please enter a valid .edu email address.');
  }
  return trimmed;
}

function submissionDocId(email: string, college: string): string {
  return createHash('sha256')
    .update(`${email}|${college.toLowerCase()}`)
    .digest('hex')
    .slice(0, 40);
}

export async function submitPublicCampusInterestHandler(
  request: CallableRequest<{
    collegeName: string;
    email: string;
    recaptchaToken: string;
    placeId?: string;
  }>
): Promise<{ ok: true }> {
  const { collegeName, email, recaptchaToken, placeId } = request.data ?? {};

  if (!recaptchaToken || typeof recaptchaToken !== 'string') {
    throw new HttpsError('invalid-argument', 'reCAPTCHA verification is required.');
  }

  await enforceIpRateLimit({
    scope: 'campus',
    ip: clientIp(request),
    limit: IP_RATE_LIMIT_PER_DAY,
    windowMs: IP_RATE_WINDOW_MS,
  });

  const secretKey = process.env.RECAPTCHA_SECRET_KEY;
  if (!secretKey) {
    console.error('RECAPTCHA_SECRET_KEY not configured');
    throw new HttpsError('internal', 'Server configuration error.');
  }

  const captcha = await verifyRecaptcha(recaptchaToken, secretKey);
  if (!captcha.success) {
    throw new HttpsError('permission-denied', 'reCAPTCHA verification failed. Please try again.');
  }
  if (captcha.score !== null && captcha.score < MIN_RECAPTCHA_SCORE) {
    throw new HttpsError('permission-denied', 'Request blocked by spam protection.');
  }

  if (typeof collegeName !== 'string' || typeof email !== 'string') {
    throw new HttpsError('invalid-argument', 'College name and .edu email are required.');
  }

  const cleanCollege = sanitizeCollegeName(collegeName);
  const cleanEmail = sanitizeEduEmail(email);
  const docId = submissionDocId(cleanEmail, cleanCollege);

  const docRef = db.collection(COLLECTIONS.publicCampusInterestSubmissions).doc(docId);
  const existing = await docRef.get();
  if (existing.exists) {
    return { ok: true };
  }

  const cleanPlaceId =
    typeof placeId === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(placeId.trim())
      ? placeId.trim()
      : null;

  await docRef.set({
    collegeTitle: cleanCollege,
    email: cleanEmail,
    source: 'web',
    recaptchaScore: captcha.score,
    placeId: cleanPlaceId,
    createdAt: FieldValue.serverTimestamp(),
  });

  return { ok: true };
}
