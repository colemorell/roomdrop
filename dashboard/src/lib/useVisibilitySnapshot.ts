'use client';

import { useEffect, useRef, useState } from 'react';
import {
  type Query,
  type DocumentData,
  type QuerySnapshot,
  onSnapshot,
  getDocs,
} from 'firebase/firestore';

export function useVisibilitySnapshot<R>(
  buildQuery: () => Query<DocumentData, DocumentData> | null,
  mapSnap: (snap: QuerySnapshot<DocumentData, DocumentData>) => R[],
  deps: unknown[] = []
): { data: R[]; error: string | null } {
  const [data, setData] = useState<R[]>([]);
  const [error, setError] = useState<string | null>(null);
  const unsubRef = useRef<(() => void) | null>(null);

  useEffect(() => {
    const q = buildQuery();
    if (!q) return;
    let cancelled = false;

    function subscribe() {
      if (unsubRef.current) return;
      unsubRef.current = onSnapshot(
        q!,
        (snap) => {
          setError(null);
          setData(mapSnap(snap));
        },
        (e) => setError(e.message)
      );
    }

    async function refreshOnce() {
      try {
        const snap = await getDocs(q!);
        if (cancelled) return;
        setError(null);
        setData(mapSnap(snap));
      } catch (e) {
        setError(e instanceof Error ? e.message : String(e));
      }
    }

    function detach() {
      unsubRef.current?.();
      unsubRef.current = null;
    }

    // Detach while the tab is hidden to avoid paying for unseen reads.
    function onVisChange() {
      if (document.visibilityState === 'visible') {
        void refreshOnce().then(() => {
          if (!cancelled && document.visibilityState === 'visible') subscribe();
        });
      } else {
        detach();
      }
    }

    if (document.visibilityState === 'visible') {
      subscribe();
    } else {
      refreshOnce();
    }

    document.addEventListener('visibilitychange', onVisChange);

    return () => {
      cancelled = true;
      document.removeEventListener('visibilitychange', onVisChange);
      detach();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps);

  return { data, error };
}
