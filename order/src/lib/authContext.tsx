'use client';

import { createContext, useContext, useEffect, useState, type ReactNode } from 'react';
import { onAuthStateChanged, signOut, type User } from 'firebase/auth';
import { getAuthClient } from './firebaseClient';
import { isSessionExpired, clearSession } from './sessionExpiry';

type AuthState = {
  user: User | null;
  loading: boolean;
};

const Ctx = createContext<AuthState>({ user: null, loading: true });

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<User | null>(null);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let unsub: (() => void) | undefined;
    try {
      unsub = onAuthStateChanged(getAuthClient(), (u) => {
        if (u && isSessionExpired()) {
          clearSession();
          void signOut(getAuthClient());
          setUser(null);
        } else {
          setUser(u);
        }
        setLoading(false);
      });
    } catch (e) {
      console.error(e);
      setLoading(false);
    }
    return () => unsub?.();
  }, []);

  return <Ctx.Provider value={{ user, loading }}>{children}</Ctx.Provider>;
}

export function useAuth() {
  return useContext(Ctx);
}
