'use client';

import { useEffect, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import { doc, getDoc, setDoc, serverTimestamp } from 'firebase/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { getAuthClient, getDbClient } from '@/lib/firebaseClient';
import { useAuth } from '@/lib/authContext';
import { NavHeader } from '@/components/nav-header';
import { LoadingSpinner } from '@/components/loading-spinner';
import { formatE164Display } from '@/lib/utils';
import { clearSession } from '@/lib/sessionExpiry';

type ProfileData = {
  firstName: string;
  lastName: string;
  dropDeliveryPreference: 'leave_at_door' | 'hand_to_me';
};

export default function AccountPage() {
  const router = useRouter();
  const { user, loading: authLoading } = useAuth();

  const [profile, setProfile] = useState<ProfileData>({
    firstName: '',
    lastName: '',
    dropDeliveryPreference: 'leave_at_door',
  });
  const [loadingProfile, setLoadingProfile] = useState(true);
  const [saving, setSaving] = useState(false);
  const [saveError, setSaveError] = useState<string | null>(null);
  const [saveSuccess, setSaveSuccess] = useState(false);
  const [signingOut, setSigningOut] = useState(false);
  const saveTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    if (!authLoading && !user) router.replace('/login');
  }, [authLoading, user, router]);

  useEffect(() => {
    if (!user) return;
    const ref = doc(getDbClient(), COLLECTIONS.users, user.uid);
    getDoc(ref)
      .then((snap) => {
        const d = snap.data() ?? {};
        let firstName = (d.firstName as string | undefined) ?? '';
        let lastName = (d.lastName as string | undefined) ?? '';
        if (!firstName && !lastName) {
          const dn = (d.displayName as string | undefined) ?? user.displayName ?? '';
          const parts = dn.trim().split(/\s+/);
          firstName = parts[0] ?? '';
          lastName = parts.slice(1).join(' ');
        }
        const loaded: ProfileData = {
          firstName,
          lastName,
          dropDeliveryPreference:
            (d.dropDeliveryPreference as string) === 'hand_to_me' ? 'hand_to_me' : 'leave_at_door',
        };
        setProfile(loaded);
      })
      .catch(() => {})
      .finally(() => setLoadingProfile(false));
  }, [user]);

  function scheduleSave(updated: ProfileData) {
    if (saveTimerRef.current) clearTimeout(saveTimerRef.current);
    saveTimerRef.current = setTimeout(() => void persistProfile(updated), 800);
  }

  function update(patch: Partial<ProfileData>) {
    setProfile((prev) => {
      const next = { ...prev, ...patch };
      setSaveError(null);
      setSaveSuccess(false);
      scheduleSave(next);
      return next;
    });
  }

  async function persistProfile(p: ProfileData) {
    if (!user) return;
    setSaving(true);
    try {
      const displayName = [p.firstName.trim(), p.lastName.trim()].filter(Boolean).join(' ');
      const ref = doc(getDbClient(), COLLECTIONS.users, user.uid);
      await setDoc(
        ref,
        {
          firstName: p.firstName.trim(),
          lastName: p.lastName.trim(),
          displayName,
          dropDeliveryPreference: p.dropDeliveryPreference,
          updatedAt: serverTimestamp(),
        },
        { merge: true }
      );
      setSaveSuccess(true);
      setTimeout(() => setSaveSuccess(false), 2000);
    } catch (e: unknown) {
      setSaveError(e instanceof Error ? e.message : 'Failed to save. Try again.');
    } finally {
      setSaving(false);
    }
  }

  async function signOut() {
    setSigningOut(true);
    clearSession();
    await getAuthClient().signOut();
    router.replace('/login');
  }

  if (authLoading || loadingProfile) {
    return (
      <div className="flex h-screen flex-col bg-white">
        <NavHeader />
        <div className="flex flex-1 items-center justify-center">
          <LoadingSpinner size={24} />
        </div>
      </div>
    );
  }

  const phone = user?.phoneNumber ? formatE164Display(user.phoneNumber) : '—';
  const memberYear = user?.metadata.creationTime
    ? new Date(user.metadata.creationTime).getFullYear()
    : null;

  const inputClass =
    'h-11 w-full border-0 bg-transparent py-0 text-[15px] font-medium text-gray-900 outline-none placeholder:text-gray-300';

  return (
    <div className="flex min-h-screen flex-col bg-white">
      <NavHeader />

      <div className="flex flex-1 flex-col items-center px-6 py-10">
        <div className="w-full max-w-sm space-y-6">
          <div className="flex items-start justify-between">
            <div>
              <h1 className="text-2xl font-bold text-gray-900">
                {[profile.firstName, profile.lastName].filter(Boolean).join(' ') || 'Account'}
              </h1>
              {memberYear && (
                <p className="mt-0.5 text-sm text-gray-400">Customer since {memberYear}</p>
              )}
            </div>
            <div className="flex items-center gap-2 text-sm text-gray-400">
              {saving && <LoadingSpinner size={14} />}
              {saveSuccess && !saving && <span className="text-green-600 text-xs">Saved</span>}
            </div>
          </div>

          {saveError && (
            <p className="rounded-xl border border-[#e10000]/20 bg-[#e10000]/5 px-4 py-3 text-sm text-[#e10000]">
              {saveError}
            </p>
          )}

          <div className="rounded-2xl border border-gray-200 bg-white divide-y divide-gray-100">
            <div className="px-5 py-3">
              <p className="text-[10px] font-medium uppercase tracking-wide text-gray-400 mb-1">
                First name
              </p>
              <input
                type="text"
                autoComplete="given-name"
                placeholder="First name"
                value={profile.firstName}
                onChange={(e) => update({ firstName: e.target.value })}
                className={inputClass}
              />
            </div>

            <div className="px-5 py-3">
              <p className="text-[10px] font-medium uppercase tracking-wide text-gray-400 mb-1">
                Last name
              </p>
              <input
                type="text"
                autoComplete="family-name"
                placeholder="Last name"
                value={profile.lastName}
                onChange={(e) => update({ lastName: e.target.value })}
                className={inputClass}
              />
            </div>

            <div className="px-5 py-3">
              <p className="text-[10px] font-medium uppercase tracking-wide text-gray-400 mb-1">
                Phone
              </p>
              <p className="text-[15px] font-medium text-gray-400">{phone}</p>
            </div>
          </div>

          <div className="rounded-2xl border border-gray-200 bg-white divide-y divide-gray-100">
            <div className="px-5 py-4">
              <p className="text-xs font-medium uppercase tracking-wide text-gray-400 mb-3">
                Drop-off preference
              </p>
              <div className="flex flex-col gap-2">
                {(
                  [
                    { value: 'leave_at_door', label: 'Leave at door' },
                    { value: 'hand_to_me', label: 'Hand to me' },
                  ] as const
                ).map(({ value, label }) => (
                  <button
                    key={value}
                    type="button"
                    onClick={() => update({ dropDeliveryPreference: value })}
                    className={`flex items-center gap-3 rounded-xl border px-4 py-3 text-left text-sm font-medium transition-colors ${
                      profile.dropDeliveryPreference === value
                        ? 'border-[#e10000] bg-[#e10000]/5 text-[#e10000]'
                        : 'border-gray-200 bg-white text-gray-900 hover:bg-gray-50'
                    }`}
                  >
                    <span
                      className={`h-4 w-4 shrink-0 rounded-full border-2 ${
                        profile.dropDeliveryPreference === value
                          ? 'border-[#e10000] bg-[#e10000]'
                          : 'border-gray-300 bg-white'
                      }`}
                    />
                    {label}
                  </button>
                ))}
              </div>
            </div>
          </div>

          <button
            type="button"
            disabled={signingOut}
            onClick={() => void signOut()}
            className="flex w-full items-center justify-center gap-2 rounded-full border border-gray-200 py-3.5 text-[15px] font-medium text-gray-700 transition-colors hover:bg-gray-50 disabled:opacity-50"
          >
            {signingOut && <LoadingSpinner size={16} />}
            Sign out
          </button>
        </div>
      </div>
    </div>
  );
}
