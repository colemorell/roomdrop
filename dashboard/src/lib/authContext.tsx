'use client';

import { createContext, useContext, useEffect, useState, type ReactNode } from 'react';
import { onAuthStateChanged, type User } from 'firebase/auth';
import { doc, getDoc, onSnapshot } from 'firebase/firestore';
import { httpsCallable } from 'firebase/functions';
import { COLLECTIONS } from '@roomdrop/shared';
import type { UserRole } from '@roomdrop/shared';
import { getAuthClient, getDbClient, getFunctionsClient } from './firebaseClient';

type AuthState = {
  user: User | null;
  role: UserRole | null;
  staff: boolean;
  loading: boolean;
};

const Ctx = createContext<AuthState>({ user: null, role: null, staff: false, loading: true });

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<User | null>(null);
  const [role, setRole] = useState<UserRole | null>(null);
  const [staff, setStaff] = useState(false);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let unsub: (() => void) | undefined;
    try {
      unsub = onAuthStateChanged(getAuthClient(), async (u) => {
        setUser(u);
        if (!u) {
          setRole(null);
          setStaff(false);
          setLoading(false);
          return;
        }
        const ref = doc(getDbClient(), COLLECTIONS.users, u.uid);
        const snap = await getDoc(ref);
        const data = snap.data();
        const r = data?.role as UserRole | undefined;
        const isStaff = data?.staff === true;
        if (r === 'admin' || isStaff) {
          try {
            await httpsCallable(getFunctionsClient(), 'refreshMyClaims')();
          } catch {}
          await u.getIdToken(true);
        }
        setRole(r ?? 'user');
        setStaff(isStaff);
        setLoading(false);
      });
    } catch (e) {
      console.error(e);
      setLoading(false);
    }
    return () => unsub?.();
  }, []);

  useEffect(() => {
    if (!user) return;
    let unsub: (() => void) | undefined;
    try {
      const ref = doc(getDbClient(), COLLECTIONS.users, user.uid);
      unsub = onSnapshot(ref, (snap) => {
        const data = snap.data();
        const r = data?.role as UserRole | undefined;
        setRole(r ?? 'user');
        setStaff(data?.staff === true);
      });
    } catch {}
    return () => unsub?.();
  }, [user]);

  return <Ctx.Provider value={{ user, role, staff, loading }}>{children}</Ctx.Provider>;
}

export function useAuth() {
  return useContext(Ctx);
}
