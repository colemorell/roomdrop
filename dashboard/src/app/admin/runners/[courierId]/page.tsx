'use client';

import Link from 'next/link';
import { useParams } from 'next/navigation';
import { useCallback, useEffect, useMemo, useState } from 'react';
import { doc, getDoc, onSnapshot } from 'firebase/firestore';
import { httpsCallable } from 'firebase/functions';
import { ArrowLeft } from 'lucide-react';
import { COLLECTIONS } from '@roomdrop/shared';
import { getDbClient, getFunctionsClient } from '@/lib/firebaseClient';
import { Button } from '@/components/ui/button';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';

type CourierDoc = Record<string, unknown> & { id: string };

type AdminStripeDetail = {
  courierDocId: string;
  firestore: Record<string, unknown>;
  stripeBalance: { availableCents: number; pendingCents: number } | null;
  payoutQueuePendingCents: number;
  stripeAccountLive: {
    id: string;
    type: string | null;
    payouts_enabled: boolean;
    charges_enabled: boolean;
    details_submitted: boolean;
    currently_due: string[];
    past_due: string[];
    disabled_reason: string | null;
  } | null;
};

type RunnerApplicationLite = {
  status?: string;
  applicantEmail?: string;
  applicantName?: string;
  residenceDisplayName?: string;
  residenceKey?: string;
  studentIdNumber?: string;
  studentIdImageUrl?: string;
};

const RUNNER_SUBCOLLECTION = 'runner';
const RUNNER_APPLICATION_DOC_ID = 'application';

const money = new Intl.NumberFormat('en-US', { style: 'currency', currency: 'USD' });

function centsToUsd(cents: number): string {
  return money.format(cents / 100);
}

export default function AdminRunnerDetailPage() {
  const params = useParams();
  const courierId = typeof params?.courierId === 'string' ? params.courierId : '';

  const [courier, setCourier] = useState<CourierDoc | null | undefined>(undefined);
  const [userName, setUserName] = useState<string>('');
  const [application, setApplication] = useState<RunnerApplicationLite | null>(null);
  const [loadingApp, setLoadingApp] = useState(false);

  const [stripeDetail, setStripeDetail] = useState<AdminStripeDetail | null>(null);
  const [loadingStripe, setLoadingStripe] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [actionMsg, setActionMsg] = useState<string | null>(null);

  const [confirmId, setConfirmId] = useState('');
  const [banBusy, setBanBusy] = useState(false);
  const [syncBusy, setSyncBusy] = useState(false);
  const [removeBusy, setRemoveBusy] = useState(false);
  const [migrateBusy, setMigrateBusy] = useState(false);

  const db = getDbClient();

  useEffect(() => {
    if (!courierId) return;
    return onSnapshot(doc(db, COLLECTIONS.couriers, courierId), (s) => {
      if (!s.exists()) {
        setCourier(null);
        return;
      }
      setCourier({ id: s.id, ...(s.data() ?? {}) } as CourierDoc);
    });
  }, [courierId, db]);

  const uid = typeof courier?.userId === 'string' ? courier.userId : '';

  useEffect(() => {
    if (!uid) {
      setUserName('');
      return;
    }
    return onSnapshot(doc(db, COLLECTIONS.users, uid), (s) => {
      const d = s.data() ?? {};
      const first = typeof d.firstName === 'string' ? d.firstName.trim() : '';
      const last = typeof d.lastName === 'string' ? d.lastName.trim() : '';
      const full = [first, last].filter(Boolean).join(' ');
      if (full) setUserName(full);
      else if (typeof d.displayName === 'string' && d.displayName.trim())
        setUserName(d.displayName.trim());
      else setUserName('');
    });
  }, [uid, db]);

  useEffect(() => {
    async function loadApp() {
      if (!uid) {
        setApplication(null);
        return;
      }
      setLoadingApp(true);
      try {
        const appSnap = await getDoc(
          doc(db, COLLECTIONS.users, uid, RUNNER_SUBCOLLECTION, RUNNER_APPLICATION_DOC_ID)
        );
        setApplication(appSnap.exists() ? (appSnap.data() as RunnerApplicationLite) : null);
      } catch {
        setApplication(null);
      } finally {
        setLoadingApp(false);
      }
    }
    void loadApp();
  }, [uid, db]);

  const refreshStripeDetail = useCallback(async () => {
    if (!courierId) return;
    setLoadingStripe(true);
    setErr(null);
    try {
      const fn = httpsCallable<Record<string, unknown>, AdminStripeDetail>(
        getFunctionsClient(),
        'adminGetRunnerStripeDetail'
      );
      const res = await fn({ courierDocId: courierId });
      const data = res.data;
      if (data && typeof data === 'object' && 'firestore' in data) {
        setStripeDetail(data);
      }
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : 'Could not load Stripe detail');
      setStripeDetail(null);
    } finally {
      setLoadingStripe(false);
    }
  }, [courierId]);

  useEffect(() => {
    void refreshStripeDetail();
  }, [refreshStripeDetail]);

  const title =
    userName || (typeof courier?.displayName === 'string' ? courier.displayName : '') || courierId;

  const firestoreStripeType = courier?.stripeAccountType as string | undefined;
  const accrued = courier?.runnerAccruedFromDeliveriesCents;
  const accruedCents = typeof accrued === 'number' && Number.isFinite(accrued) ? accrued : 0;

  const runnerBanned =
    courier?.runnerBanned === true ||
    (typeof courier?.runnerBanned === 'string' && courier.runnerBanned === 'true');

  const confirmOk = confirmId.trim() === courierId;

  const setBanned = async (banned: boolean) => {
    if (!uid) return;
    setBanBusy(true);
    setErr(null);
    try {
      const fn = httpsCallable<{ userId: string; banned: boolean }, { ok: boolean }>(
        getFunctionsClient(),
        'setRunnerBanned'
      );
      await fn({ userId: uid, banned });
      setActionMsg(banned ? 'Runner access suspended.' : 'Runner access restored.');
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : 'Ban update failed');
    } finally {
      setBanBusy(false);
    }
  };

  const syncStripe = async () => {
    setSyncBusy(true);
    setErr(null);
    setActionMsg(null);
    try {
      const fn = httpsCallable<{ courierDocId: string }, { ok: boolean }>(
        getFunctionsClient(),
        'adminSyncRunnerStripe'
      );
      await fn({ courierDocId: courierId });
      setActionMsg('Synced from Stripe.');
      await refreshStripeDetail();
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : 'Sync failed');
    } finally {
      setSyncBusy(false);
    }
  };

  const removeStripe = async () => {
    if (!confirmOk) return;
    setRemoveBusy(true);
    setErr(null);
    setActionMsg(null);
    try {
      const fn = httpsCallable<
        { courierDocId: string; confirmCourierDocId: string; deleteInStripe?: boolean },
        { ok: boolean }
      >(getFunctionsClient(), 'adminRemoveRunnerStripeConnection');
      await fn({
        courierDocId: courierId,
        confirmCourierDocId: courierId.trim(),
        deleteInStripe: true,
      });
      setActionMsg('Stripe connection removed.');
      setConfirmId('');
      await refreshStripeDetail();
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : 'Remove failed');
    } finally {
      setRemoveBusy(false);
    }
  };

  const migrateToCustom = async () => {
    if (!confirmOk) return;
    setMigrateBusy(true);
    setErr(null);
    setActionMsg(null);
    try {
      const fn = httpsCallable<
        { courierDocId: string; confirmCourierDocId: string },
        { ok: boolean; accountId: string }
      >(getFunctionsClient(), 'adminMigrateRunnerToCustom');
      const res = await fn({ courierDocId: courierId, confirmCourierDocId: courierId.trim() });
      setActionMsg(
        `Created Custom account ${res.data?.accountId ?? ''}. Runner should complete onboarding in the app.`
      );
      setConfirmId('');
      await refreshStripeDetail();
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : 'Migrate failed');
    } finally {
      setMigrateBusy(false);
    }
  };

  const liveType = stripeDetail?.stripeAccountLive?.type ?? null;
  const displayType = firestoreStripeType ?? liveType ?? '—';

  const requirementsBlock = useMemo(() => {
    const live = stripeDetail?.stripeAccountLive;
    if (!live) return null;
    const all = [...(live.currently_due ?? []), ...(live.past_due ?? [])];
    if (all.length === 0)
      return (
        <p className="text-sm text-muted-foreground">
          No outstanding requirement keys from Stripe.
        </p>
      );
    return (
      <ul className="list-inside list-disc text-xs text-muted-foreground">
        {all.slice(0, 24).map((r) => (
          <li key={r} className="font-mono">
            {r}
          </li>
        ))}
        {all.length > 24 ? <li>…and {all.length - 24} more</li> : null}
      </ul>
    );
  }, [stripeDetail]);

  if (!courierId) {
    return <p className="text-muted-foreground">Invalid runner.</p>;
  }

  if (courier === undefined) {
    return (
      <div className="space-y-4">
        <Link
          href="/admin/runners"
          className="inline-flex items-center gap-2 text-sm text-muted-foreground hover:text-foreground"
        >
          <ArrowLeft className="size-4" />
          Runners
        </Link>
        <p className="text-muted-foreground">Loading…</p>
      </div>
    );
  }

  if (courier === null) {
    return (
      <div className="space-y-4">
        <Link
          href="/admin/runners"
          className="inline-flex items-center gap-2 text-sm text-muted-foreground hover:text-foreground"
        >
          <ArrowLeft className="size-4" />
          Runners
        </Link>
        <p className="text-muted-foreground">Courier not found.</p>
      </div>
    );
  }

  return (
    <div className="mx-auto max-w-4xl space-y-6 pb-24">
      <div>
        <Link
          href="/admin/runners"
          className="mb-3 inline-flex items-center gap-2 text-sm text-muted-foreground hover:text-foreground"
        >
          <ArrowLeft className="size-4" />
          All runners
        </Link>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">{title}</h1>
        <p className="mt-1 font-mono text-xs text-muted-foreground">{courierId}</p>
      </div>

      {err ? (
        <p className="rounded-lg border border-destructive/30 bg-destructive/10 px-3 py-2 text-sm text-destructive">
          {err}
        </p>
      ) : null}
      {actionMsg ? (
        <p className="rounded-lg border border-border bg-muted/40 px-3 py-2 text-sm text-foreground">
          {actionMsg}
        </p>
      ) : null}

      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base">Profile & access</CardTitle>
          <CardDescription>Account details and runner access.</CardDescription>
        </CardHeader>
        <CardContent className="space-y-2 text-sm">
          <div className="grid gap-2 sm:grid-cols-2">
            <div>
              <span className="text-muted-foreground">User ID</span>
              <p className="font-mono text-xs break-all">{uid || '—'}</p>
            </div>
            <div>
              <span className="text-muted-foreground">Phone</span>
              <p className="font-mono text-xs">
                {typeof courier.phoneE164 === 'string' ? courier.phoneE164 : '—'}
              </p>
            </div>
            <div>
              <span className="text-muted-foreground">Banned</span>
              <p>{runnerBanned ? 'Yes' : 'No'}</p>
            </div>
          </div>
          {uid ? (
            <div className="flex flex-wrap gap-2 pt-2">
              {runnerBanned ? (
                <Button
                  type="button"
                  variant="secondary"
                  disabled={banBusy}
                  onClick={() => void setBanned(false)}
                >
                  Restore runner access
                </Button>
              ) : (
                <Button
                  type="button"
                  variant="destructive"
                  disabled={banBusy}
                  onClick={() => void setBanned(true)}
                >
                  Suspend runner
                </Button>
              )}
            </div>
          ) : null}
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base">Earnings</CardTitle>
          <CardDescription>Total earned from deliveries.</CardDescription>
        </CardHeader>
        <CardContent>
          <p className="text-3xl font-semibold tabular-nums tracking-tight">
            {centsToUsd(accruedCents)}
          </p>
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="flex flex-row flex-wrap items-start justify-between gap-3 pb-3">
          <div>
            <CardTitle className="text-base">Stripe Connect</CardTitle>
            <CardDescription>
              Payout account status. Sync from Stripe if this looks out of date.
            </CardDescription>
          </div>
          <div className="flex flex-wrap gap-2">
            <Button
              type="button"
              variant="secondary"
              size="sm"
              disabled={loadingStripe}
              onClick={() => void refreshStripeDetail()}
            >
              {loadingStripe ? 'Loading…' : 'Refresh live data'}
            </Button>
            <Button
              type="button"
              size="sm"
              disabled={syncBusy || !courier.stripeConnectAccountId}
              onClick={() => void syncStripe()}
            >
              {syncBusy ? 'Syncing…' : 'Sync from Stripe'}
            </Button>
          </div>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="grid gap-3 sm:grid-cols-2">
            <div className="rounded-lg border border-border bg-muted/20 p-3">
              <p className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
                Account ID
              </p>
              <p className="font-mono text-xs break-all">
                {typeof courier.stripeConnectAccountId === 'string'
                  ? courier.stripeConnectAccountId
                  : '—'}
              </p>
            </div>
            <div className="rounded-lg border border-border bg-muted/20 p-3">
              <p className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
                Account type
              </p>
              <p className="text-sm font-medium">{displayType}</p>
              {liveType && liveType !== firestoreStripeType ? (
                <p className="text-xs text-amber-700 dark:text-amber-400">
                  Live Stripe: {liveType} (sync to update)
                </p>
              ) : null}
            </div>
            <div className="rounded-lg border border-border bg-muted/20 p-3">
              <p className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
                Payouts enabled
              </p>
              <p className="text-sm">{courier.stripePayoutsEnabled === true ? 'Yes' : 'No'}</p>
            </div>
            <div className="rounded-lg border border-border bg-muted/20 p-3">
              <p className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
                Onboarding status
              </p>
              <p className="text-sm">
                {typeof courier.connectOnboardingStatus === 'string'
                  ? courier.connectOnboardingStatus
                  : '—'}
              </p>
            </div>
          </div>

          {stripeDetail?.stripeBalance ? (
            <div className="grid gap-3 sm:grid-cols-3">
              <div>
                <p className="text-xs text-muted-foreground">Available (Stripe)</p>
                <p className="text-lg font-semibold tabular-nums">
                  {centsToUsd(stripeDetail.stripeBalance.availableCents)}
                </p>
              </div>
              <div>
                <p className="text-xs text-muted-foreground">Pending (Stripe)</p>
                <p className="text-lg font-semibold tabular-nums">
                  {centsToUsd(stripeDetail.stripeBalance.pendingCents)}
                </p>
              </div>
              <div>
                <p className="text-xs text-muted-foreground">Payout queue</p>
                <p className="text-lg font-semibold tabular-nums">
                  {centsToUsd(stripeDetail.payoutQueuePendingCents)}
                </p>
              </div>
            </div>
          ) : (
            <p className="text-sm text-muted-foreground">
              No connected account — balance unavailable.
            </p>
          )}

          {stripeDetail?.stripeAccountLive?.disabled_reason ? (
            <p className="rounded-md border border-destructive/30 bg-destructive/10 px-3 py-2 text-sm text-destructive">
              Disabled: {stripeDetail.stripeAccountLive.disabled_reason}
            </p>
          ) : null}

          <div>
            <p className="mb-2 text-xs font-semibold uppercase tracking-wide text-muted-foreground">
              Stripe requirements
            </p>
            {requirementsBlock}
          </div>
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base">Danger zone</CardTitle>
          <CardDescription>
            Type the courier document ID <span className="font-mono">{courierId}</span> to confirm
            destructive actions. Removing Stripe deletes the connected account only when USD balance
            is zero. Migrate deletes Express (zero balance) then creates Custom for in-app
            onboarding.
          </CardDescription>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="space-y-2 max-w-md">
            <Label htmlFor="confirm-courier">Confirm courier doc ID</Label>
            <Input
              id="confirm-courier"
              value={confirmId}
              onChange={(e) => setConfirmId(e.target.value)}
              placeholder={courierId}
              className="font-mono text-sm"
              autoComplete="off"
            />
          </div>
          <div className="flex flex-wrap gap-2">
            <Button
              type="button"
              variant="destructive"
              disabled={!confirmOk || removeBusy || !courier.stripeConnectAccountId}
              onClick={() => void removeStripe()}
            >
              {removeBusy ? 'Removing…' : 'Delete Stripe connection'}
            </Button>
            <Button
              type="button"
              variant="secondary"
              disabled={!confirmOk || migrateBusy || firestoreStripeType === 'custom'}
              onClick={() => void migrateToCustom()}
            >
              {migrateBusy ? 'Migrating…' : 'Migrate to Custom account'}
            </Button>
          </div>
        </CardContent>
      </Card>

      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base">Runner application</CardTitle>
        </CardHeader>
        <CardContent>
          {loadingApp ? (
            <p className="text-sm text-muted-foreground">Loading…</p>
          ) : application ? (
            <div className="space-y-2 text-sm">
              <p>
                <span className="text-muted-foreground">Name:</span>{' '}
                {application.applicantName ?? '—'}
              </p>
              <p>
                <span className="text-muted-foreground">Email:</span>{' '}
                {application.applicantEmail ?? '—'}
              </p>
              <p>
                <span className="text-muted-foreground">Residence:</span>{' '}
                {application.residenceDisplayName ?? application.residenceKey ?? '—'}
              </p>
              <p>
                <span className="text-muted-foreground">Student ID:</span>{' '}
                {application.studentIdNumber ?? '—'}
              </p>
              <p>
                <span className="text-muted-foreground">Status:</span> {application.status ?? '—'}
              </p>
              {application.studentIdImageUrl ? (
                <img
                  src={application.studentIdImageUrl}
                  alt="Student ID"
                  className="mt-2 max-h-56 w-full rounded-lg border border-border object-contain"
                />
              ) : null}
            </div>
          ) : (
            <p className="text-sm text-muted-foreground">No application document.</p>
          )}
        </CardContent>
      </Card>
    </div>
  );
}
