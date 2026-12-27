'use client';

import { RequireRole } from '@/components/RequireRole';
import type { ReactNode } from 'react';

export default function RunnerLayout({ children }: { children: ReactNode }) {
  return (
    <RequireRole allow={['courier', 'admin']} redirectTo="/home">
      {children}
    </RequireRole>
  );
}
