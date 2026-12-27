'use client';

import Image from 'next/image';
import Link from 'next/link';
import { useState, useRef, useEffect } from 'react';
import { useAuth } from '@/lib/authContext';
import { getAuthClient } from '@/lib/firebaseClient';
import { clearSession } from '@/lib/sessionExpiry';
import { useRouter } from 'next/navigation';

export function NavHeader() {
  const { user } = useAuth();
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const menuRef = useRef<HTMLDivElement>(null);

  async function signOut() {
    setOpen(false);
    clearSession();
    await getAuthClient().signOut();
    router.replace('/login');
  }

  useEffect(() => {
    function handler(e: MouseEvent) {
      if (menuRef.current && !menuRef.current.contains(e.target as Node)) {
        setOpen(false);
      }
    }
    document.addEventListener('mousedown', handler);
    return () => document.removeEventListener('mousedown', handler);
  }, []);

  return (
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

      <div className="flex items-center gap-6">
        {user ? (
          <>
            <Link
              href="/history"
              className="text-sm font-medium text-gray-500 transition-opacity hover:opacity-70"
            >
              Orders
            </Link>

            <div ref={menuRef} className="relative">
              <button
                type="button"
                onClick={() => setOpen((v) => !v)}
                className="text-sm font-medium text-gray-500 transition-opacity hover:opacity-70"
              >
                Account
              </button>
              {open && (
                <div className="absolute right-0 top-full z-50 mt-2 w-44 overflow-hidden rounded-xl border border-gray-100 bg-white shadow-lg">
                  <Link
                    href="/account"
                    onClick={() => setOpen(false)}
                    className="block px-4 py-3 text-sm text-gray-700 transition-colors hover:bg-gray-50"
                  >
                    Manage account
                  </Link>
                  <button
                    type="button"
                    onClick={() => void signOut()}
                    className="block w-full px-4 py-3 text-left text-sm text-[#e10000] transition-colors hover:bg-gray-50"
                  >
                    Sign out
                  </button>
                </div>
              )}
            </div>
          </>
        ) : (
          <Link
            href="/login"
            className="text-sm font-medium text-[#e10000] transition-opacity hover:opacity-80"
          >
            Sign in
          </Link>
        )}
      </div>
    </nav>
  );
}
