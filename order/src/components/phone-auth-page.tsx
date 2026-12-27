'use client';

import Image from 'next/image';
import Link from 'next/link';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import { RecaptchaVerifier, signInWithPhoneNumber, type ConfirmationResult } from 'firebase/auth';
import { doc, getDoc, setDoc, serverTimestamp } from 'firebase/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { getAuthClient, getDbClient } from '@/lib/firebaseClient';
import { useAuth } from '@/lib/authContext';
import { LoadingSpinner } from '@/components/loading-spinner';
import { cn } from '@/lib/utils';
import { markSessionStart } from '@/lib/sessionExpiry';

const CODE_LEN = 6;

const HERO_IMAGE = '/food-delivered.jpg';

function emptyCodeDigits(): string[] {
  return Array(CODE_LEN).fill('');
}

function nationalDigitsToE164(digits10: string): string {
  const d = digits10.replace(/\D/g, '');
  if (d.length !== 10) throw new Error('Enter a valid US phone number (10 digits).');
  return `+1${d}`;
}

function formatUSNationalDisplay(digits: string): string {
  const d = digits.replace(/\D/g, '').slice(0, 10);
  if (d.length === 0) return '';
  if (d.length <= 3) return `(${d}`;
  if (d.length <= 6) return `(${d.slice(0, 3)}) ${d.slice(3)}`;
  return `(${d.slice(0, 3)}) ${d.slice(3, 6)}-${d.slice(6)}`;
}

function parseNationalDigitsFromInput(raw: string): string {
  let d = raw.replace(/\D/g, '');
  if (d.length >= 11 && d.startsWith('1')) d = d.slice(1);
  return d.slice(0, 10);
}

function authSendCodeErrorMessage(e: unknown): string {
  const code =
    e && typeof e === 'object' && 'code' in e && typeof (e as { code: unknown }).code === 'string'
      ? (e as { code: string }).code
      : null;
  if (code === 'auth/invalid-app-credential') {
    return 'Phone verification failed. Try again in a moment.';
  }
  return e instanceof Error ? e.message : 'Failed to send code';
}

function createPhoneRecaptchaVerifier(
  auth: ReturnType<typeof getAuthClient>,
  container: HTMLElement
): RecaptchaVerifier {
  const forceNormal = process.env.NEXT_PUBLIC_FIREBASE_PHONE_RECAPTCHA_NORMAL === 'true';
  if (forceNormal) {
    container.innerHTML = '';
    return new RecaptchaVerifier(auth, container, { size: 'normal', callback: () => {} });
  }
  try {
    container.innerHTML = '';
    return new RecaptchaVerifier(auth, container, { size: 'invisible', callback: () => {} });
  } catch {
    container.innerHTML = '';
    return new RecaptchaVerifier(auth, container, { size: 'compact', callback: () => {} });
  }
}

type AuthStep = 'phone' | 'code' | 'name';

export function PhoneAuthPage({ mode }: { mode: 'signin' | 'signup' }) {
  const router = useRouter();
  const { user, loading: authLoading } = useAuth();

  const [nationalDigits, setNationalDigits] = useState('');
  const [codeDigits, setCodeDigits] = useState<string[]>(emptyCodeDigits);
  const [firstName, setFirstName] = useState('');
  const [lastName, setLastName] = useState('');
  const [step, setStep] = useState<AuthStep>('phone');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [checkingProfile, setCheckingProfile] = useState(false);
  const [recaptchaKey, setRecaptchaKey] = useState(0);
  const [showCompactHint, setShowCompactHint] = useState(false);

  const pendingUidRef = useRef<string | null>(null);
  const pendingPhoneRef = useRef<string>('');

  const confirmationRef = useRef<ConfirmationResult | null>(null);
  const recaptchaVerifierRef = useRef<RecaptchaVerifier | null>(null);
  const recaptchaContainerRef = useRef<HTMLDivElement | null>(null);
  const phoneInputRef = useRef<HTMLInputElement>(null);
  const firstNameInputRef = useRef<HTMLInputElement>(null);
  const codeDigitRefs = useRef<(HTMLInputElement | null)[]>([]);

  const setCodeDigitRef = useCallback(
    (index: number) => (el: HTMLInputElement | null) => {
      codeDigitRefs.current[index] = el;
    },
    []
  );

  useEffect(() => {
    if (!authLoading && user && !checkingProfile && step !== 'name') router.replace('/order');
  }, [authLoading, user, checkingProfile, step, router]);

  useEffect(() => {
    const t = window.setTimeout(() => {
      if (step === 'phone') phoneInputRef.current?.focus();
      else if (step === 'name') firstNameInputRef.current?.focus();
      else codeDigitRefs.current[0]?.focus();
    }, 0);
    return () => window.clearTimeout(t);
  }, [step]);

  function clearRecaptchaVerifier() {
    try {
      recaptchaVerifierRef.current?.clear();
    } catch {}
    recaptchaVerifierRef.current = null;
  }

  async function createUserDoc(uid: string, phoneE164: string, first: string, last: string) {
    const displayName = [first.trim(), last.trim()].filter(Boolean).join(' ');
    const ref = doc(getDbClient(), COLLECTIONS.users, uid);
    await setDoc(ref, {
      uid,
      phoneE164: phoneE164 || '',
      firstName: first.trim(),
      lastName: last.trim(),
      displayName,
      role: 'user',
      accountState: 'active',
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
  }

  async function updateUserDocPhone(uid: string, phoneE164: string) {
    const ref = doc(getDbClient(), COLLECTIONS.users, uid);
    await setDoc(ref, { phoneE164, updatedAt: serverTimestamp() }, { merge: true });
  }

  function updateCodeFromIndex(start: number, digitString: string) {
    const only = digitString.replace(/\D/g, '').slice(0, CODE_LEN);
    if (!only) return;
    setCodeDigits((prev) => {
      const next = [...prev];
      for (let k = 0; k < only.length && start + k < CODE_LEN; k++) {
        next[start + k] = only[k]!;
      }
      return next;
    });
    codeDigitRefs.current[Math.min(start + only.length, CODE_LEN - 1)]?.focus();
  }

  function onCodeDigitChange(index: number, raw: string) {
    const all = raw.replace(/\D/g, '');
    if (all.length > 1) {
      updateCodeFromIndex(index, all);
      return;
    }
    const d = all.slice(-1);
    setCodeDigits((prev) => {
      const next = [...prev];
      next[index] = d;
      return next;
    });
    if (d && index < CODE_LEN - 1) codeDigitRefs.current[index + 1]?.focus();
  }

  function onCodeDigitKeyDown(index: number, e: React.KeyboardEvent<HTMLInputElement>) {
    if (e.key === 'Backspace' && !codeDigits[index] && index > 0) {
      e.preventDefault();
      codeDigitRefs.current[index - 1]?.focus();
      setCodeDigits((prev) => {
        const next = [...prev];
        next[index - 1] = '';
        return next;
      });
    }
  }

  function onCodePaste(index: number, e: React.ClipboardEvent) {
    const text = e.clipboardData.getData('text');
    const only = text.replace(/\D/g, '');
    if (only.length >= 2) {
      e.preventDefault();
      updateCodeFromIndex(index, only);
    }
  }

  async function sendCode() {
    setError(null);
    setBusy(true);
    setShowCompactHint(false);
    clearRecaptchaVerifier();
    try {
      const e164 = nationalDigitsToE164(nationalDigits);
      const auth = getAuthClient();
      await new Promise((r) => requestAnimationFrame(() => r(undefined)));
      const el = recaptchaContainerRef.current;
      if (!el) throw new Error('reCAPTCHA container not ready. Refresh the page.');
      let verifier: RecaptchaVerifier;
      try {
        verifier = createPhoneRecaptchaVerifier(auth, el);
      } catch (err) {
        console.error(err);
        throw new Error('reCAPTCHA could not start. Refresh and try again.');
      }
      recaptchaVerifierRef.current = verifier;
      const confirmation = await signInWithPhoneNumber(auth, e164, verifier);
      confirmationRef.current = confirmation;
      await new Promise<void>((resolve) => {
        window.setTimeout(() => {
          clearRecaptchaVerifier();
          if (recaptchaContainerRef.current) recaptchaContainerRef.current.innerHTML = '';
          setStep('code');
          setCodeDigits(emptyCodeDigits());
          resolve();
        }, 350);
      });
    } catch (e: unknown) {
      const msg = authSendCodeErrorMessage(e);
      setError(msg);
      confirmationRef.current = null;
      clearRecaptchaVerifier();
      setRecaptchaKey((k) => k + 1);
      const errCode =
        e &&
        typeof e === 'object' &&
        'code' in e &&
        typeof (e as { code: unknown }).code === 'string'
          ? (e as { code: string }).code
          : '';
      if (errCode === 'auth/invalid-app-credential' || msg.toLowerCase().includes('recaptcha')) {
        setShowCompactHint(true);
      }
    } finally {
      setBusy(false);
    }
  }

  async function verifyCode() {
    setError(null);
    setBusy(true);
    try {
      const confirmation = confirmationRef.current;
      if (!confirmation) {
        setError('Request a new code first.');
        return;
      }
      const codeStr = codeDigits.join('');
      if (!/^\d{6}$/.test(codeStr)) {
        setError('Enter the 6-digit code from your SMS.');
        return;
      }
      setCheckingProfile(true);
      const cred = await confirmation.confirm(codeStr);
      const uid = cred.user.uid;
      const phone = cred.user.phoneNumber ?? nationalDigitsToE164(nationalDigits);

      const ref = doc(getDbClient(), COLLECTIONS.users, uid);
      const snap = await getDoc(ref);

      if (snap.exists()) {
        if (phone && !snap.data()?.phoneE164) {
          await updateUserDocPhone(uid, phone);
        }
        markSessionStart();
        router.replace('/order');
      } else {
        pendingUidRef.current = uid;
        pendingPhoneRef.current = phone;
        setStep('name');
      }
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : 'Invalid code');
    } finally {
      setCheckingProfile(false);
      setBusy(false);
    }
  }

  async function submitName() {
    const first = firstName.trim();
    if (!first) {
      setError('Please enter your first name.');
      return;
    }
    if (!pendingUidRef.current) {
      setError('Session expired. Please start over.');
      return;
    }
    setError(null);
    setBusy(true);
    try {
      await createUserDoc(pendingUidRef.current, pendingPhoneRef.current, first, lastName);
      markSessionStart();
      router.replace('/order');
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : 'Failed to save your info. Try again.');
    } finally {
      setBusy(false);
    }
  }

  function backToPhone() {
    setStep('phone');
    setCodeDigits(emptyCodeDigits());
    confirmationRef.current = null;
    setError(null);
    setShowCompactHint(false);
    clearRecaptchaVerifier();
    setRecaptchaKey((k) => k + 1);
  }

  const phoneDisplay = useMemo(() => formatUSNationalDisplay(nationalDigits), [nationalDigits]);
  const phoneValid = nationalDigits.length === 10;
  const codeComplete = codeDigits.every((c) => c !== '');
  const continueDisabled =
    busy || (step === 'phone' ? !phoneValid : step === 'code' ? !codeComplete : !firstName.trim());
  const continueLabel = busy
    ? step === 'phone'
      ? 'Sending...'
      : step === 'code'
        ? 'Verifying...'
        : 'Saving...'
    : 'Continue';

  if (authLoading || (user && step !== 'name')) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-white">
        <LoadingSpinner />
      </div>
    );
  }

  const codeBoxClass =
    'flex h-12 w-10 items-center justify-center rounded-xl border border-gray-200 bg-white text-center text-xl font-semibold tabular-nums outline-none transition-colors focus:border-gray-900 focus:ring-2 focus:ring-gray-900/10 disabled:opacity-50 sm:w-11';

  const heading =
    step === 'code'
      ? 'Enter your code'
      : step === 'name'
        ? "What's your name?"
        : mode === 'signin'
          ? 'Sign in'
          : 'Sign up';

  const switchLine =
    step === 'phone' ? (
      mode === 'signin' ? (
        <p className="text-sm text-gray-500">
          New to RoomDrop?{' '}
          <Link
            href="/signup"
            className="font-medium text-gray-900 underline underline-offset-2 hover:text-[#e10000]"
          >
            Sign up.
          </Link>
        </p>
      ) : (
        <p className="text-sm text-gray-500">
          Already have an account?{' '}
          <Link
            href="/login"
            className="font-medium text-gray-900 underline underline-offset-2 hover:text-[#e10000]"
          >
            Sign in.
          </Link>
        </p>
      )
    ) : null;

  return (
    <div className="flex min-h-screen flex-col bg-white">
      <div
        key={recaptchaKey}
        id="recaptcha-mount"
        ref={recaptchaContainerRef}
        className={cn(
          'fixed bottom-3 left-1/2 z-[100] w-full max-w-xs -translate-x-1/2 px-4',
          step !== 'phone' && 'hidden'
        )}
        aria-hidden={step !== 'phone'}
      />

      <nav className="flex h-14 shrink-0 items-center justify-between border-b border-gray-100 bg-white px-6 lg:px-10">
        <Link href="/">
          <Image
            src="/roomdrop-logo.png"
            alt="RoomDrop"
            width={110}
            height={30}
            className="h-5 w-auto object-contain"
            priority
          />
        </Link>
        <a
          href="https://roomdrop.example.com"
          target="_blank"
          rel="noopener noreferrer"
          className="text-sm font-medium text-[#e10000] transition-opacity hover:opacity-80"
        >
          Learn more
        </a>
      </nav>

      <div className="flex flex-1">
        <div className="flex flex-1 flex-col justify-center bg-white px-8 py-14 lg:px-16">
          <div className="w-full max-w-xs space-y-6">
            <div className="space-y-1.5">
              <h1 className="text-2xl font-bold tracking-tight text-gray-900">{heading}</h1>
              {switchLine}
            </div>

            {step === 'phone' && (
              <div className="space-y-4">
                <div
                  className={cn(
                    'flex h-12 w-full items-center rounded-xl border border-gray-200 bg-transparent px-1',
                    'focus-within:border-gray-900 focus-within:ring-2 focus-within:ring-gray-900/10'
                  )}
                >
                  <span className="shrink-0 pl-3 text-sm font-medium text-gray-400 select-none tabular-nums">
                    +1
                  </span>
                  <input
                    ref={phoneInputRef}
                    type="tel"
                    inputMode="numeric"
                    autoComplete="tel-national"
                    placeholder="(555) 123-4567"
                    disabled={busy}
                    className="min-h-12 flex-1 border-0 bg-transparent px-2 text-base outline-none tabular-nums disabled:opacity-50"
                    value={phoneDisplay}
                    onChange={(e) =>
                      setNationalDigits(parseNationalDigitsFromInput(e.target.value))
                    }
                    onKeyDown={(e) => {
                      if (e.key === 'Enter' && phoneValid && !busy) void sendCode();
                    }}
                  />
                </div>

                {showCompactHint && (
                  <p className="text-xs text-gray-400">Disable ad blockers, then try again.</p>
                )}

                {error && (
                  <p className="rounded-xl border border-[#e10000]/20 bg-[#e10000]/5 px-4 py-2.5 text-sm text-[#e10000]">
                    {error}
                  </p>
                )}

                <button
                  type="button"
                  disabled={continueDisabled}
                  onClick={() => void sendCode()}
                  className="flex w-full items-center justify-center gap-2 rounded-full bg-[#e10000] py-3.5 text-[15px] font-semibold text-white transition-[filter] hover:brightness-90 disabled:opacity-50"
                >
                  {busy && <LoadingSpinner iconClassName="h-4 w-4" />}
                  {continueLabel}
                </button>
              </div>
            )}

            {step === 'code' && (
              <div className="space-y-5">
                <div
                  className="flex flex-wrap items-center gap-2"
                  role="group"
                  aria-label="6-digit code"
                >
                  {codeDigits.map((digit, i) => (
                    <input
                      key={i}
                      ref={setCodeDigitRef(i)}
                      type="text"
                      inputMode="numeric"
                      autoComplete={i === 0 ? 'one-time-code' : 'off'}
                      maxLength={1}
                      disabled={busy}
                      className={codeBoxClass}
                      value={digit}
                      onChange={(e) => onCodeDigitChange(i, e.target.value)}
                      onKeyDown={(e) => onCodeDigitKeyDown(i, e)}
                      onPaste={(e) => onCodePaste(i, e)}
                      aria-label={`Digit ${i + 1}`}
                    />
                  ))}
                </div>

                <button
                  type="button"
                  onClick={backToPhone}
                  disabled={busy}
                  className="text-sm text-gray-500 underline-offset-4 hover:underline disabled:opacity-50"
                >
                  Use a different number
                </button>

                {error && (
                  <p className="rounded-xl border border-[#e10000]/20 bg-[#e10000]/5 px-4 py-2.5 text-sm text-[#e10000]">
                    {error}
                  </p>
                )}

                <button
                  type="button"
                  disabled={continueDisabled}
                  onClick={() => void verifyCode()}
                  className="flex w-full items-center justify-center gap-2 rounded-full bg-[#e10000] py-3.5 text-[15px] font-semibold text-white transition-[filter] hover:brightness-90 disabled:opacity-50"
                >
                  {busy && <LoadingSpinner iconClassName="h-4 w-4" />}
                  {continueLabel}
                </button>
              </div>
            )}

            {step === 'name' && (
              <div className="space-y-4">
                <p className="text-sm text-gray-500">
                  Just a few more seconds — tell us your name.
                </p>

                <div className="rounded-xl border border-gray-200 bg-white divide-y divide-gray-100">
                  <input
                    ref={firstNameInputRef}
                    type="text"
                    autoComplete="given-name"
                    placeholder="First name"
                    disabled={busy}
                    value={firstName}
                    onChange={(e) => setFirstName(e.target.value)}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter') {
                        const next = document.getElementById(
                          'auth-last-name'
                        ) as HTMLInputElement | null;
                        next?.focus();
                      }
                    }}
                    className="block h-12 w-full bg-transparent px-4 text-base outline-none disabled:opacity-50"
                  />
                  <input
                    id="auth-last-name"
                    type="text"
                    autoComplete="family-name"
                    placeholder="Last name"
                    disabled={busy}
                    value={lastName}
                    onChange={(e) => setLastName(e.target.value)}
                    onKeyDown={(e) => {
                      if (e.key === 'Enter' && !continueDisabled) void submitName();
                    }}
                    className="block h-12 w-full bg-transparent px-4 text-base outline-none disabled:opacity-50"
                  />
                </div>

                {error && (
                  <p className="rounded-xl border border-[#e10000]/20 bg-[#e10000]/5 px-4 py-2.5 text-sm text-[#e10000]">
                    {error}
                  </p>
                )}

                <button
                  type="button"
                  disabled={continueDisabled}
                  onClick={() => void submitName()}
                  className="flex w-full items-center justify-center gap-2 rounded-full bg-[#e10000] py-3.5 text-[15px] font-semibold text-white transition-[filter] hover:brightness-90 disabled:opacity-50"
                >
                  {busy && <LoadingSpinner iconClassName="h-4 w-4" />}
                  {continueLabel}
                </button>
              </div>
            )}

            {step !== 'name' && (
              <p className="text-xs text-gray-400">
                By continuing, you agree to our{' '}
                <a
                  href="https://roomdrop.example.com/legal/terms-of-service"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="underline underline-offset-2 hover:text-gray-700"
                >
                  Terms
                </a>{' '}
                and{' '}
                <a
                  href="https://roomdrop.example.com/legal/privacy-policy"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="underline underline-offset-2 hover:text-gray-700"
                >
                  Privacy Policy
                </a>
                .
              </p>
            )}
          </div>
        </div>

        <div className="hidden flex-1 items-center justify-center bg-white lg:flex">
          <div className="relative h-[600px] w-[500px] max-w-[80%] overflow-hidden rounded-3xl shadow-xl">
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={HERO_IMAGE} alt="Food delivered" className="h-full w-full object-cover" />
          </div>
        </div>
      </div>
    </div>
  );
}
