'use client';

import Image from 'next/image';
import Link from 'next/link';
import Script from 'next/script';
import { useCallback, useEffect, useRef, useState } from 'react';
import {
  placeAutocompletePublic,
  submitPublicCampusInterest,
  type CollegePlaceSuggestion,
} from '@/lib/callable';
import { LoadingSpinner } from '@/components/loading-spinner';
import { cn } from '@/lib/utils';

const RECAPTCHA_SITE_KEY = process.env.NEXT_PUBLIC_RECAPTCHA_SITE_KEY ?? '';

const HERO_IMAGE = '/campus-runner.jpg';

const EDU_EMAIL_RE = /^[^\s@]+@[^\s@]+\.edu$/i;

declare global {
  interface Window {
    grecaptcha?: {
      ready: (cb: () => void) => void;
      execute: (siteKey: string, opts: { action: string }) => Promise<string>;
    };
  }
}

function getRecaptchaToken(): Promise<string> {
  if (!RECAPTCHA_SITE_KEY) {
    return Promise.reject(new Error('Set NEXT_PUBLIC_RECAPTCHA_SITE_KEY in .env.local.'));
  }
  return new Promise((resolve, reject) => {
    const timeout = setTimeout(() => {
      reject(new Error('reCAPTCHA timed out. Disable ad blockers, then try again.'));
    }, 8000);

    const g = window.grecaptcha;
    if (!g) {
      clearTimeout(timeout);
      reject(new Error('reCAPTCHA not loaded. Please refresh and try again.'));
      return;
    }
    g.ready(() => {
      g.execute(RECAPTCHA_SITE_KEY, { action: 'request_college' })
        .then((token) => {
          clearTimeout(timeout);
          resolve(token);
        })
        .catch((err) => {
          clearTimeout(timeout);
          reject(err);
        });
    });
  });
}

export default function RequestCollegePage() {
  const [query, setQuery] = useState('');
  const [selected, setSelected] = useState<CollegePlaceSuggestion | null>(null);
  const [suggestions, setSuggestions] = useState<CollegePlaceSuggestion[]>([]);
  const [searching, setSearching] = useState(false);
  const [showSuggestions, setShowSuggestions] = useState(false);
  const [email, setEmail] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [submitted, setSubmitted] = useState(false);

  const collegeInputRef = useRef<HTMLInputElement>(null);
  const emailRef = useRef<HTMLInputElement>(null);
  const searchTokenRef = useRef(0);
  const debounceTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const emailValid = EDU_EMAIL_RE.test(email.trim());
  const canSubmit = !busy && selected !== null && emailValid;

  useEffect(() => {
    if (debounceTimerRef.current) {
      clearTimeout(debounceTimerRef.current);
      debounceTimerRef.current = null;
    }

    const trimmed = query.trim();
    if (selected && trimmed === selected.name) {
      setSuggestions([]);
      setShowSuggestions(false);
      setSearching(false);
      return;
    }

    if (trimmed.length < 2) {
      setSuggestions([]);
      setSearching(false);
      return;
    }

    debounceTimerRef.current = setTimeout(async () => {
      const token = ++searchTokenRef.current;
      setSearching(true);
      try {
        const results = await placeAutocompletePublic(trimmed);
        if (token !== searchTokenRef.current) return;
        setSuggestions(results);
        setShowSuggestions(true);
      } catch {
        if (token !== searchTokenRef.current) return;
        setSuggestions([]);
      } finally {
        if (token === searchTokenRef.current) setSearching(false);
      }
    }, 350);

    return () => {
      if (debounceTimerRef.current) clearTimeout(debounceTimerRef.current);
    };
  }, [query, selected]);

  function onSelectSuggestion(s: CollegePlaceSuggestion) {
    setSelected(s);
    setQuery(s.name);
    setSuggestions([]);
    setShowSuggestions(false);
    setTimeout(() => emailRef.current?.focus(), 0);
  }

  function onCollegeChange(value: string) {
    setQuery(value);
    if (selected && value !== selected.name) setSelected(null);
  }

  const handleSubmit = useCallback(async () => {
    if (!canSubmit || !selected) return;
    setError(null);
    setBusy(true);

    try {
      const recaptchaToken = await getRecaptchaToken();
      await submitPublicCampusInterest({
        collegeName: selected.name,
        email: email.trim(),
        recaptchaToken,
        placeId: selected.placeId,
      });
      setSubmitted(true);
    } catch (e: unknown) {
      console.error('[request-college] submit failed', e);
      const msg =
        e && typeof e === 'object' && 'message' in e
          ? (e as { message: string }).message
          : 'Something went wrong. Please try again.';
      setError(msg);
    } finally {
      setBusy(false);
    }
  }, [canSubmit, email, selected]);

  if (submitted) {
    return (
      <div className="flex min-h-screen flex-col bg-white" data-roomdrop-app>
        <nav className="flex h-14 shrink-0 items-center justify-between border-b border-gray-100 bg-white px-6 lg:px-10">
          <Link href="https://roomdrop.example.com" target="_blank" rel="noopener noreferrer">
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

        <div className="flex flex-1 flex-col items-center justify-center px-8 py-14">
          <div className="w-full max-w-sm space-y-6 text-center">
            <div className="space-y-2">
              <h1 className="text-2xl font-bold tracking-tight text-gray-900">
                Thanks for your request
              </h1>
              <p className="text-sm text-gray-500">
                We&apos;ll reach out when we go live at your college.
              </p>
            </div>
          </div>
        </div>
      </div>
    );
  }

  return (
    <div className="flex min-h-screen flex-col bg-white" data-roomdrop-app>
      <Script
        src={`https://www.google.com/recaptcha/api.js?render=${RECAPTCHA_SITE_KEY}`}
        strategy="afterInteractive"
      />

      <nav className="flex h-14 shrink-0 items-center justify-between border-b border-gray-100 bg-white px-6 lg:px-10">
        <Link href="https://roomdrop.example.com" target="_blank" rel="noopener noreferrer">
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
              <h1 className="text-2xl font-bold tracking-tight text-gray-900">
                Request your college
              </h1>
              <p className="text-sm text-gray-500">
                Don&apos;t see your school? Let us know and we&apos;ll work on bringing RoomDrop to
                your campus.
              </p>
            </div>

            <div className="space-y-4">
              <div className="relative">
                <label htmlFor="college" className="mb-1.5 block text-sm font-medium text-gray-700">
                  College or university
                </label>
                <div
                  className={cn(
                    'flex h-12 w-full items-center rounded-xl border border-gray-200 bg-transparent px-4',
                    'focus-within:border-gray-900 focus-within:ring-2 focus-within:ring-gray-900/10'
                  )}
                >
                  <input
                    ref={collegeInputRef}
                    id="college"
                    type="text"
                    autoComplete="off"
                    placeholder="Search for your college..."
                    disabled={busy}
                    maxLength={120}
                    className="min-h-12 flex-1 border-0 bg-transparent text-base outline-none disabled:opacity-50"
                    value={query}
                    onChange={(e) => onCollegeChange(e.target.value)}
                    onFocus={() => {
                      if (suggestions.length > 0 && !selected) setShowSuggestions(true);
                    }}
                    onBlur={() => {
                      setTimeout(() => setShowSuggestions(false), 150);
                    }}
                  />
                  {searching && <LoadingSpinner iconClassName="h-4 w-4" />}
                </div>

                {showSuggestions && suggestions.length > 0 && !selected && (
                  <ul
                    role="listbox"
                    className="absolute z-20 mt-1 max-h-72 w-full overflow-y-auto rounded-xl border border-gray-200 bg-white shadow-lg"
                  >
                    {suggestions.map((s) => (
                      <li key={s.placeId}>
                        <button
                          type="button"
                          onMouseDown={(e) => e.preventDefault()}
                          onClick={() => onSelectSuggestion(s)}
                          className="flex w-full flex-col items-start gap-0.5 px-4 py-2.5 text-left hover:bg-gray-50"
                        >
                          <span className="text-sm font-medium text-gray-900">{s.name}</span>
                          {s.subtitle && (
                            <span className="text-xs text-gray-500">{s.subtitle}</span>
                          )}
                        </button>
                      </li>
                    ))}
                  </ul>
                )}

                {showSuggestions &&
                  !searching &&
                  suggestions.length === 0 &&
                  query.trim().length >= 2 &&
                  !selected && (
                    <div className="absolute z-20 mt-1 w-full rounded-xl border border-gray-200 bg-white px-4 py-3 text-sm text-gray-500 shadow-lg">
                      No colleges found. Try a different name.
                    </div>
                  )}
              </div>

              <div>
                <label
                  htmlFor="edu-email"
                  className="mb-1.5 block text-sm font-medium text-gray-700"
                >
                  Your .edu email
                </label>
                <input
                  ref={emailRef}
                  id="edu-email"
                  type="email"
                  autoComplete="email"
                  placeholder="you@school.edu"
                  disabled={busy}
                  maxLength={254}
                  className="flex h-12 w-full items-center rounded-xl border border-gray-200 bg-transparent px-4 text-base outline-none transition-colors focus:border-gray-900 focus:ring-2 focus:ring-gray-900/10 disabled:opacity-50"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter' && canSubmit) void handleSubmit();
                  }}
                />
                {email.length > 0 && !emailValid && (
                  <p className="mt-1.5 text-xs text-gray-400">
                    Please enter a valid .edu email address.
                  </p>
                )}
              </div>

              {error && (
                <p className="rounded-xl border border-[#e10000]/20 bg-[#e10000]/5 px-4 py-2.5 text-sm text-[#e10000]">
                  {error}
                </p>
              )}

              <button
                type="button"
                disabled={!canSubmit}
                onClick={() => void handleSubmit()}
                className="flex w-full items-center justify-center gap-2 rounded-full bg-[#e10000] py-3.5 text-[15px] font-semibold text-white transition-[filter] hover:brightness-90 disabled:opacity-50"
              >
                {busy && <LoadingSpinner iconClassName="h-4 w-4" />}
                {busy ? 'Submitting...' : 'Continue'}
              </button>
            </div>

            <p className="text-xs text-gray-400">
              This site is protected by reCAPTCHA and the Google{' '}
              <a
                href="https://policies.google.com/privacy"
                target="_blank"
                rel="noopener noreferrer"
                className="underline underline-offset-2 hover:text-gray-700"
              >
                Privacy Policy
              </a>{' '}
              and{' '}
              <a
                href="https://policies.google.com/terms"
                target="_blank"
                rel="noopener noreferrer"
                className="underline underline-offset-2 hover:text-gray-700"
              >
                Terms of Service
              </a>{' '}
              apply.
            </p>
          </div>
        </div>

        <div className="hidden flex-1 items-center justify-center bg-white lg:flex">
          <div className="relative h-[600px] w-[500px] max-w-[80%] overflow-hidden rounded-3xl shadow-xl">
            <Image
              src={HERO_IMAGE}
              alt="RoomDrop runner walking with a bag"
              fill
              className="object-cover"
              priority
              unoptimized
            />
          </div>
        </div>
      </div>
    </div>
  );
}
