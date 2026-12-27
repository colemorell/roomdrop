'use client';

import { useRouter } from 'next/navigation';
import { useEffect, type ReactNode } from 'react';
import type { UserRole } from '@roomdrop/shared';
import { useAuth } from '@/lib/authContext';
import { LoadingSpinner } from '@/components/loading-spinner';

export function RequireRole({
  allow,
  children,
  redirectTo = '/login',
}: {
  allow: UserRole[];
  children: ReactNode;
  redirectTo?: string;
}) {
  const { user, role, staff, loading } = useAuth();
  const router = useRouter();

  const allowed =
    !!user && !!role && (allow.includes(role) || (staff === true && allow.includes('admin')));

  useEffect(() => {
    if (loading) return;
    if (!user) {
      router.replace(redirectTo);
      return;
    }
    if (!allowed) {
      router.replace('/home');
    }
  }, [user, role, staff, loading, router, allow, redirectTo, allowed]);

  if (loading || !user || !role || !allowed) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-muted/50">
        <LoadingSpinner />
      </div>
    );
  }

  return <>{children}</>;
}
