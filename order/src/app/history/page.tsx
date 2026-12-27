'use client';

import { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { collection, query, orderBy, limit, getDocs } from 'firebase/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import type { OrderDoc } from '@roomdrop/shared';
import { getDbClient } from '@/lib/firebaseClient';
import { useAuth } from '@/lib/authContext';
import { NavHeader } from '@/components/nav-header';
import { LoadingSpinner } from '@/components/loading-spinner';
import { orderStatusLabel } from '@/lib/utils';
import { cn } from '@/lib/utils';

type OrderWithId = OrderDoc & { _docId: string };

function formatDate(ts: OrderDoc['createdAt'] | undefined): string {
  if (!ts) return '';
  const ms = typeof ts.toMillis === 'function' ? ts.toMillis() : 0;
  if (!ms) return '';
  return new Date(ms).toLocaleDateString('en-US', {
    month: 'short',
    day: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
  });
}

export default function HistoryPage() {
  const router = useRouter();
  const { user, loading: authLoading } = useAuth();
  const [orders, setOrders] = useState<OrderWithId[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!authLoading && !user) router.replace('/login');
  }, [authLoading, user, router]);

  useEffect(() => {
    if (!user) return;
    void loadOrders(user.uid);
  }, [user]);

  async function loadOrders(uid: string) {
    setLoading(true);
    try {
      const snap = await getDocs(
        query(
          collection(getDbClient(), COLLECTIONS.users, uid, COLLECTIONS.orders),
          orderBy('createdAt', 'desc'),
          limit(30)
        )
      );
      setOrders(
        snap.docs.map((d) => ({
          ...(d.data() as OrderDoc),
          _docId: d.id,
        }))
      );
    } catch (e: unknown) {
      setError(e instanceof Error ? e.message : 'Failed to load orders');
    } finally {
      setLoading(false);
    }
  }

  if (authLoading || loading) {
    return (
      <>
        <NavHeader />
        <main className="flex min-h-[70vh] items-center justify-center">
          <LoadingSpinner size={24} />
        </main>
      </>
    );
  }

  return (
    <>
      <NavHeader />
      <main className="mx-auto w-full max-w-lg px-4 pb-16 pt-8 space-y-6">
        <h1 className="text-2xl font-bold text-foreground">Orders</h1>

        {error && (
          <p className="rounded-xl border border-[#e10000]/20 bg-[#e10000]/5 px-4 py-3 text-sm text-[#e10000]">
            {error}
          </p>
        )}

        {orders.length === 0 && !error && (
          <div className="rounded-2xl border border-border bg-white p-8 text-center space-y-4">
            <p className="text-[15px] text-muted-foreground">No orders yet.</p>
            <button
              type="button"
              onClick={() => router.push('/order')}
              className="rounded-full bg-[#e10000] px-6 py-3 text-[15px] font-semibold text-white transition-[filter] hover:brightness-90"
            >
              Place your first order
            </button>
          </div>
        )}

        {orders.length > 0 && (
          <ul className="space-y-2">
            {orders.map((o) => {
              const isDelivered = o.status === 'delivered';
              const isCanceled = o.status === 'canceled';
              const isActive = !isDelivered && !isCanceled;
              const canOpen = !isCanceled;
              const orderId = o.orderId ?? o._docId;

              const feeLabel =
                o.loyaltyComped || o.welcomeOfferComped
                  ? 'Free drop'
                  : o.paymentComped
                    ? 'Comped'
                    : o.paymentAmountCents != null
                      ? `$${(o.paymentAmountCents / 100).toFixed(2)}`
                      : null;

              return (
                <li key={o._docId}>
                  <button
                    type="button"
                    onClick={() => router.push(`/track?orderId=${orderId}`)}
                    disabled={!canOpen}
                    className={cn(
                      'w-full rounded-2xl border border-border bg-white p-4 text-left transition-colors',
                      canOpen && 'hover:bg-muted/30 cursor-pointer'
                    )}
                  >
                    <div className="flex items-start justify-between gap-3">
                      <div className="min-w-0 space-y-0.5">
                        <p className="text-[15px] font-medium text-foreground truncate">
                          {o.dropBuildingLabel ?? 'Order'}
                          {o.merchantName ? ` · ${o.merchantName}` : ''}
                        </p>
                        <p className="text-sm text-muted-foreground">{formatDate(o.createdAt)}</p>
                      </div>
                      <div className="shrink-0 text-right space-y-1">
                        <span
                          className={cn(
                            'inline-block rounded-full px-2.5 py-0.5 text-xs font-semibold',
                            isDelivered && 'bg-green-50 text-green-700',
                            isCanceled && 'bg-muted text-muted-foreground',
                            isActive && 'bg-[#e10000]/8 text-[#e10000]'
                          )}
                        >
                          {orderStatusLabel(o.status)}
                        </span>
                        {feeLabel && <p className="text-xs text-muted-foreground">{feeLabel}</p>}
                      </div>
                    </div>
                  </button>
                </li>
              );
            })}
          </ul>
        )}

        <button
          type="button"
          onClick={() => router.push('/order')}
          className="flex w-full items-center justify-center rounded-full border border-[#e10000] py-3.5 text-[15px] font-semibold text-[#e10000] transition-colors hover:bg-[#e10000]/5"
        >
          Place a new order
        </button>

        <div className="flex justify-center gap-5 text-xs text-muted-foreground">
          <a
            href="https://roomdrop.example.com/faq"
            target="_blank"
            rel="noopener noreferrer"
            className="underline underline-offset-2 hover:text-foreground"
          >
            FAQ
          </a>
          <a
            href="https://roomdrop.example.com/campuses"
            target="_blank"
            rel="noopener noreferrer"
            className="underline underline-offset-2 hover:text-foreground"
          >
            Campuses
          </a>
          <a
            href="https://roomdrop.example.com/legal/terms-of-service"
            target="_blank"
            rel="noopener noreferrer"
            className="underline underline-offset-2 hover:text-foreground"
          >
            Terms
          </a>
          <a
            href="https://roomdrop.example.com/legal/privacy-policy"
            target="_blank"
            rel="noopener noreferrer"
            className="underline underline-offset-2 hover:text-foreground"
          >
            Privacy
          </a>
        </div>
      </main>
    </>
  );
}
