'use client';

import { RequireRole } from '@/components/RequireRole';
import type { ReactNode } from 'react';

export default function AccountLayout({ children }: { children: ReactNode }) {
  return <RequireRole allow={['user', 'courier', 'admin']}>{children}</RequireRole>;
}
