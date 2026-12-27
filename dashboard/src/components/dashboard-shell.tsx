'use client';

import Image from 'next/image';
import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { signOut } from 'firebase/auth';
import {
  CircleDollarSign,
  History,
  LayoutDashboard,
  LogOut,
  MapPin,
  Megaphone,
  Menu,
  Newspaper,
  Package,
  Phone,
  Settings,
  User,
  Users,
} from 'lucide-react';
import { useState } from 'react';
import type { UserRole } from '@roomdrop/shared';
import { Button } from '@/components/ui/button';
import { Sheet, SheetContent, SheetHeader, SheetTitle } from '@/components/ui/sheet';
import { useAuth } from '@/lib/authContext';
import { getAuthClient } from '@/lib/firebaseClient';
import { cn } from '@/lib/utils';
import { LoadingSpinner } from '@/components/loading-spinner';

function navItems(
  role: UserRole | null,
  staff: boolean
): Array<{ href: string; label: string; icon: typeof LayoutDashboard }> {
  const items: Array<{ href: string; label: string; icon: typeof LayoutDashboard }> = [
    { href: '/home', label: 'Overview', icon: LayoutDashboard },
  ];

  if (role === 'courier') {
    items.push(
      { href: '/runner', label: 'My Runs', icon: Package },
      { href: '/runner/earnings', label: 'Earnings', icon: CircleDollarSign },
      { href: '/runner/runs', label: 'Run History', icon: History }
    );
  }

  if (role === 'user' && !staff) {
    items.push(
      { href: '/account', label: 'My Account', icon: User },
      { href: '/account/drops', label: 'My Drops', icon: Package }
    );
  }

  if (role === 'admin' || staff) {
    items.push(
      { href: '/admin', label: 'Orders', icon: Package },
      { href: '/admin/phone', label: 'Phone', icon: Phone },
      { href: '/admin/users', label: 'Users', icon: Users },
      { href: '/admin/runners', label: 'Runners', icon: Users },
      { href: '/admin/applications', label: 'Applications', icon: Users },
      { href: '/admin/campuses', label: 'Campuses', icon: MapPin },
      { href: '/admin/whats-new', label: "What's New", icon: Newspaper },
      { href: '/admin/engagement', label: 'Engagement', icon: Megaphone },
      { href: '/admin/settings', label: 'Settings', icon: Settings }
    );
  }

  return items;
}

const navLinkClass = (isActive: boolean) =>
  cn(
    'flex items-center gap-3 rounded-full px-4 py-3 text-sm transition-colors min-h-[44px]',
    isActive
      ? 'bg-muted text-foreground'
      : 'text-muted-foreground hover:bg-muted/50 hover:text-foreground active:bg-muted/70'
  );

function isNavActive(href: string, pathname: string): boolean {
  if (href === '/home') return pathname === '/home';
  if (href === '/runner') return pathname === '/runner';
  if (href === '/runner/earnings') return pathname === '/runner/earnings';
  if (href === '/runner/runs') return pathname === '/runner/runs';
  if (href === '/account') return pathname === '/account';
  if (href === '/account/drops') return pathname === '/account/drops';
  if (href === '/admin') {
    return pathname === '/admin' || pathname.startsWith('/admin/orders');
  }
  if (href === '/admin/phone')
    return pathname === '/admin/phone' || pathname.startsWith('/admin/phone/');
  if (href === '/admin/users')
    return pathname === '/admin/users' || pathname.startsWith('/admin/users/');
  if (href === '/admin/runners')
    return pathname === '/admin/runners' || pathname.startsWith('/admin/runners/');
  if (href === '/admin/applications') return pathname === '/admin/applications';
  if (href === '/admin/campuses')
    return pathname === '/admin/campuses' || pathname.startsWith('/admin/campuses/');
  if (href === '/admin/whats-new')
    return pathname === '/admin/whats-new' || pathname.startsWith('/admin/whats-new/');
  if (href === '/admin/engagement')
    return pathname === '/admin/engagement' || pathname.startsWith('/admin/engagement/');
  if (href === '/admin/settings') return pathname === '/admin/settings';
  return pathname === href || pathname.startsWith(`${href}/`);
}

export function DashboardShell({ children }: { children: React.ReactNode }) {
  const pathname = usePathname();
  const { user, role, staff, loading } = useAuth();
  const [mobileOpen, setMobileOpen] = useState(false);

  if (pathname === '/login' || pathname === '/signup' || pathname === '/request-college') {
    return <>{children}</>;
  }

  if (loading) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-muted/50">
        <LoadingSpinner />
      </div>
    );
  }

  if (!user) {
    return <>{children}</>;
  }

  const items = navItems(role, staff);

  async function handleSignOut() {
    setMobileOpen(false);
    await signOut(getAuthClient());
  }

  return (
    <div
      className="flex min-h-screen min-h-[100dvh] flex-col bg-muted/50 md:flex-row"
      data-roomdrop-app
    >
      <header className="sticky top-0 z-40 flex h-14 shrink-0 items-center justify-between gap-3 border-b border-border bg-card px-4 md:hidden">
        <Link
          href="/home"
          className="-ml-1 flex min-h-[44px] min-w-[44px] items-center justify-start"
          onClick={() => setMobileOpen(false)}
        >
          <Image
            src="/roomdrop-logo.png"
            alt="RoomDrop"
            width={120}
            height={32}
            className="h-5 w-auto"
          />
        </Link>
        <Button
          variant="ghost"
          size="icon"
          className="size-11 shrink-0 rounded-full"
          type="button"
          onClick={() => setMobileOpen(true)}
          aria-label="Open menu"
        >
          <Menu className="size-5" />
        </Button>
      </header>

      <Sheet open={mobileOpen} onOpenChange={setMobileOpen}>
        <SheetContent side="left" className="flex w-[min(280px,85vw)] flex-col p-0">
          <SheetHeader className="border-b border-border p-4">
            <SheetTitle className="sr-only">Menu</SheetTitle>
            <Link href="/home" className="block w-fit" onClick={() => setMobileOpen(false)}>
              <Image
                src="/roomdrop-logo.png"
                alt="RoomDrop"
                width={140}
                height={36}
                className="h-5 w-auto"
              />
            </Link>
          </SheetHeader>
          <nav className="flex-1 space-y-0.5 overflow-auto p-3">
            {items.map(({ href, label, icon: Icon }) => {
              const active = isNavActive(href, pathname);
              return (
                <Link
                  key={href}
                  href={href}
                  className={navLinkClass(active)}
                  onClick={() => setMobileOpen(false)}
                >
                  <Icon className="size-5 shrink-0" />
                  {label}
                </Link>
              );
            })}
          </nav>
          <div className="border-t border-border p-3">
            <Button
              variant="ghost"
              size="sm"
              type="button"
              className="min-h-[44px] w-full justify-start rounded-full px-4 text-muted-foreground hover:text-foreground"
              onClick={handleSignOut}
            >
              <LogOut className="size-5" />
              Sign out
            </Button>
          </div>
        </SheetContent>
      </Sheet>

      <aside className="hidden w-56 shrink-0 flex-col border-r border-border bg-card md:flex">
        <div className="border-b border-border p-4 lg:p-6">
          <Link href="/home" className="block w-fit">
            <Image
              src="/roomdrop-logo.png"
              alt="RoomDrop"
              width={160}
              height={40}
              className="h-6 w-auto"
            />
          </Link>
        </div>
        <nav className="flex-1 space-y-0.5 p-2">
          {items.map(({ href, label, icon: Icon }) => {
            const active = isNavActive(href, pathname);
            return (
              <Link key={href} href={href} className={navLinkClass(active)}>
                <Icon className="size-4 shrink-0" />
                {label}
              </Link>
            );
          })}
        </nav>
        <div className="border-t border-border p-2">
          <Button
            variant="ghost"
            size="sm"
            type="button"
            className="min-h-[44px] w-full justify-start rounded-full px-3 text-muted-foreground hover:text-foreground"
            onClick={handleSignOut}
          >
            <LogOut className="size-4" />
            Sign out
          </Button>
        </div>
      </aside>

      <main className="min-w-0 flex-1 overflow-auto p-4 sm:p-5 md:p-6">{children}</main>
    </div>
  );
}
