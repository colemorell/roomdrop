'use client';

import { Fragment, useEffect, useState } from 'react';
import {
  collection,
  collectionGroup,
  doc,
  getCountFromServer,
  getDoc,
  getDocs,
  limit,
  onSnapshot,
  orderBy,
  query,
  serverTimestamp,
  Timestamp,
  updateDoc,
  where,
} from 'firebase/firestore';
import { ADMIN_SETTINGS_DOC_ID, COLLECTIONS } from '@roomdrop/shared';
import type {
  AdminSettingsDoc,
  PublicCampusInterestSubmissionDoc,
  RequestedCampusDoc,
} from '@roomdrop/shared';
import { getDbClient } from '@/lib/firebaseClient';
import { adminResetWelcomeOffer } from '@/lib/callable';
import { Button } from '@/components/ui/button';
import { LoadingSpinner } from '@/components/loading-spinner';
import Link from 'next/link';
import { Loader2, RotateCcw } from 'lucide-react';

interface RequestedCampusRow {
  id: string;
  title: string;
  interestedCount: number;
}

function toInputDate(d: Date): string {
  return d.toISOString().slice(0, 10);
}

function parseRangeDay(ymd: string, which: 'start' | 'end'): Date {
  const parts = ymd.split('-').map((p) => Number(p));
  if (parts.length !== 3 || parts.some((n) => Number.isNaN(n))) {
    throw new Error('bad date');
  }
  const [y, m, d] = parts;
  const dt = new Date(y, m - 1, d);
  if (which === 'start') {
    dt.setHours(0, 0, 0, 0);
  } else {
    dt.setHours(23, 59, 59, 999);
  }
  return dt;
}

type WelcomeClaimRow = {
  orderId: string;
  uid: string;
  firstName: string;
  lastName: string;
  claimedAt: Date | null;
};

export default function AdminSettingsPage() {
  const [settings, setSettings] = useState<AdminSettingsDoc | null>(null);
  const [welcomeBusy, setWelcomeBusy] = useState(false);
  const [welcomeErr, setWelcomeErr] = useState<string | null>(null);

  const defaultEnd = new Date();
  const defaultStart = new Date();
  defaultStart.setDate(defaultStart.getDate() - 30);
  const [welcomeRangeFrom, setWelcomeRangeFrom] = useState(() => toInputDate(defaultStart));
  const [welcomeRangeTo, setWelcomeRangeTo] = useState(() => toInputDate(defaultEnd));
  const [welcomeRows, setWelcomeRows] = useState<WelcomeClaimRow[]>([]);
  const [welcomeInRangeCount, setWelcomeInRangeCount] = useState<number | null>(null);
  const [welcomeAllTimeCount, setWelcomeAllTimeCount] = useState<number | null>(null);
  const [welcomeUsageLoading, setWelcomeUsageLoading] = useState(false);
  const [welcomeUsageErr, setWelcomeUsageErr] = useState<string | null>(null);
  const [welcomeResettingUid, setWelcomeResettingUid] = useState<string | null>(null);
  const [welcomeActionMsg, setWelcomeActionMsg] = useState<string | null>(null);
  const [welcomeActionErr, setWelcomeActionErr] = useState<string | null>(null);

  const [requestedCampuses, setRequestedCampuses] = useState<RequestedCampusRow[]>([]);
  const [expandedCampusId, setExpandedCampusId] = useState<string | null>(null);
  const [campusUsers, setCampusUsers] = useState<Record<string, string[]>>({});
  const [loadingUsers, setLoadingUsers] = useState<string | null>(null);
  const [webSubmissions, setWebSubmissions] = useState<
    Array<{ id: string; collegeTitle: string; email: string; createdAt: Date | null }>
  >([]);
  const [connectBusy, setConnectBusy] = useState(false);
  const [connectErr, setConnectErr] = useState<string | null>(null);

  useEffect(() => {
    const ref = doc(getDbClient(), COLLECTIONS.adminSettings, ADMIN_SETTINGS_DOC_ID);
    return onSnapshot(ref, (s) => {
      if (s.exists()) setSettings(s.data() as AdminSettingsDoc);
      else setSettings(null);
    });
  }, []);

  useEffect(() => {
    let cancelled = false;
    const unsub = onSnapshot(
      collection(getDbClient(), COLLECTIONS.requestedCampuses),
      async (snap) => {
        try {
          const rows: RequestedCampusRow[] = await Promise.all(
            snap.docs.map(async (d) => {
              const count = await getCountFromServer(
                collection(d.ref, COLLECTIONS.requestedCampusInterestedUsers)
              );
              return {
                id: d.id,
                title: (d.data() as RequestedCampusDoc).title,
                interestedCount: count.data().count,
              };
            })
          );
          if (cancelled) return;
          rows.sort((a, b) => b.interestedCount - a.interestedCount);
          setRequestedCampuses(rows);
        } catch (e) {
          console.error(e);
        }
      }
    );
    return () => {
      cancelled = true;
      unsub();
    };
  }, []);

  useEffect(() => {
    const unsub = onSnapshot(
      query(
        collection(getDbClient(), COLLECTIONS.publicCampusInterestSubmissions),
        orderBy('createdAt', 'desc'),
        limit(200)
      ),
      (snap) => {
        const rows: typeof webSubmissions = [];
        snap.forEach((d) => {
          const data = d.data() as PublicCampusInterestSubmissionDoc;
          const ts = data.createdAt;
          let date: Date | null = null;
          if (ts && typeof ts === 'object' && 'toDate' in ts && typeof ts.toDate === 'function') {
            date = ts.toDate() as Date;
          }
          rows.push({
            id: d.id,
            collegeTitle: data.collegeTitle,
            email: data.email,
            createdAt: date,
          });
        });
        setWebSubmissions(rows);
      }
    );
    return () => unsub();
  }, []);

  async function loadWelcomeOfferUsage() {
    setWelcomeUsageLoading(true);
    setWelcomeUsageErr(null);
    const db = getDbClient();
    let fromD: Date;
    let toD: Date;
    try {
      fromD = parseRangeDay(welcomeRangeFrom, 'start');
      toD = parseRangeDay(welcomeRangeTo, 'end');
    } catch {
      setWelcomeUsageErr('Invalid date range.');
      setWelcomeUsageLoading(false);
      return;
    }
    if (fromD.getTime() > toD.getTime()) {
      setWelcomeUsageErr('Start date must be on or before end date.');
      setWelcomeUsageLoading(false);
      return;
    }

    try {
      const q = query(
        collectionGroup(db, COLLECTIONS.orders),
        where('welcomeOfferComped', '==', true),
        where('createdAt', '>=', Timestamp.fromDate(fromD)),
        where('createdAt', '<=', Timestamp.fromDate(toD)),
        orderBy('createdAt', 'desc'),
        limit(500)
      );
      const snap = await getDocs(q);
      setWelcomeInRangeCount(snap.size);

      const uids = [
        ...new Set(
          snap.docs
            .map((d) => d.data().userId as string | undefined)
            .filter((x): x is string => typeof x === 'string' && x.length > 0)
        ),
      ];
      const nameByUid: Record<string, { first: string; last: string }> = {};
      await Promise.all(
        uids.map(async (uid) => {
          const us = await getDoc(doc(db, COLLECTIONS.users, uid));
          const data = us.data();
          nameByUid[uid] = {
            first: typeof data?.firstName === 'string' ? data.firstName : '',
            last: typeof data?.lastName === 'string' ? data.lastName : '',
          };
        })
      );

      const rows: WelcomeClaimRow[] = snap.docs.map((docSnap) => {
        const data = docSnap.data();
        const uid = data.userId as string;
        const createdAt = data.createdAt as Timestamp | undefined;
        const names = nameByUid[uid] ?? { first: '', last: '' };
        return {
          orderId: docSnap.id,
          uid,
          firstName: names.first.trim() ? names.first : '—',
          lastName: names.last.trim() ? names.last : '—',
          claimedAt: createdAt?.toDate() ?? null,
        };
      });
      setWelcomeRows(rows);

      try {
        const countSnap = await getCountFromServer(
          query(collectionGroup(db, COLLECTIONS.orders), where('welcomeOfferComped', '==', true))
        );
        setWelcomeAllTimeCount(countSnap.data().count);
      } catch {
        setWelcomeAllTimeCount(null);
      }
    } catch (e: unknown) {
      console.error(e);
      setWelcomeUsageErr('Welcome offer usage could not be loaded.');
      setWelcomeRows([]);
      setWelcomeInRangeCount(null);
    } finally {
      setWelcomeUsageLoading(false);
    }
  }

  async function resetWelcomeEligibilityForUser(uid: string) {
    const ok = window.confirm(
      'Reset welcome offer for this account? They can claim a new free first drop (if the welcome offer is on). Past orders are not deleted; this only clears eligibility on our side.'
    );
    if (!ok) return;
    setWelcomeActionErr(null);
    setWelcomeActionMsg(null);
    setWelcomeResettingUid(uid);
    try {
      await adminResetWelcomeOffer(uid);
      setWelcomeActionMsg('Welcome offer eligibility was reset for that user.');
    } catch (e: unknown) {
      setWelcomeActionErr(e instanceof Error ? e.message : 'Reset failed');
    } finally {
      setWelcomeResettingUid(null);
    }
  }

  useEffect(() => {
    void loadWelcomeOfferUsage();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  async function setConnectPayoutsEnabled(enabled: boolean) {
    setConnectErr(null);
    setConnectBusy(true);
    try {
      const ref = doc(getDbClient(), COLLECTIONS.adminSettings, ADMIN_SETTINGS_DOC_ID);
      await updateDoc(ref, {
        'features.connectPayoutsEnabled': enabled,
        updatedAt: serverTimestamp(),
      } as Record<string, unknown>);
    } catch (e: unknown) {
      setConnectErr(e instanceof Error ? e.message : 'Could not update Stripe Connect payouts');
    } finally {
      setConnectBusy(false);
    }
  }

  async function setWelcomeOfferEnabled(enabled: boolean) {
    setWelcomeErr(null);
    setWelcomeBusy(true);
    try {
      const ref = doc(getDbClient(), COLLECTIONS.adminSettings, ADMIN_SETTINGS_DOC_ID);
      await updateDoc(ref, {
        'features.welcomeOfferEnabled': enabled,
        updatedAt: serverTimestamp(),
      } as Record<string, unknown>);
    } catch (e: unknown) {
      setWelcomeErr(e instanceof Error ? e.message : 'Could not update welcome offer');
    } finally {
      setWelcomeBusy(false);
    }
  }

  async function toggleCampus(campusId: string) {
    if (expandedCampusId === campusId) {
      setExpandedCampusId(null);
      return;
    }
    setExpandedCampusId(campusId);
    if (campusUsers[campusId]) return;
    setLoadingUsers(campusId);
    try {
      const snap = await getDocs(
        collection(
          getDbClient(),
          COLLECTIONS.requestedCampuses,
          campusId,
          COLLECTIONS.requestedCampusInterestedUsers
        )
      );
      const uids = snap.docs.map((d) => d.id);
      setCampusUsers((prev) => ({ ...prev, [campusId]: uids }));
    } finally {
      setLoadingUsers(null);
    }
  }

  return (
    <div className="mx-auto min-h-0 max-w-7xl space-y-6">
      <header>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">
          Admin settings
        </h1>
        <p className="mt-1 text-sm text-muted-foreground">
          Welcome offer, Stripe runner transfers, session duration, and campus interest.
        </p>
      </header>

      <section className="max-w-4xl space-y-4">
        <div className="space-y-1">
          <h2 className="text-base font-semibold text-foreground">Welcome offer</h2>
          <p className="text-sm text-muted-foreground">
            First-time customers with no prior orders can get one comped drop (no card). They still
            place the food order in their delivery app; RoomDrop covers the fee once per account.
            When disabled, everyone goes through the normal paid flow.
          </p>
        </div>

        <div className="rounded-xl border border-border bg-card p-4 shadow-sm">
          <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
            <div className="space-y-1">
              <p className="text-sm font-medium text-foreground">Enable for new signups</p>
              <p className="text-xs text-muted-foreground">
                Controls whether the app offers a free first drop.
              </p>
            </div>
            <label className="flex cursor-pointer items-center gap-3 rounded-lg border border-border bg-background px-4 py-3 sm:shrink-0">
              <input
                type="checkbox"
                className="h-4 w-4 rounded border-border"
                checked={settings?.features?.welcomeOfferEnabled === true}
                disabled={!settings || welcomeBusy}
                onChange={(e) => void setWelcomeOfferEnabled(e.target.checked)}
              />
              <span className="text-sm font-medium">
                {settings?.features?.welcomeOfferEnabled === true ? 'On' : 'Off'}
              </span>
            </label>
          </div>
          {welcomeBusy && <p className="mt-2 text-xs text-muted-foreground">Saving…</p>}
          {welcomeErr && <p className="mt-2 text-sm text-destructive">{welcomeErr}</p>}
        </div>

        <div className="rounded-xl border border-border bg-card p-4 shadow-sm">
          <div className="mb-3 space-y-0.5">
            <h3 className="text-sm font-semibold text-foreground">Who used it</h3>
            <p className="text-xs text-muted-foreground">Drops placed with the welcome offer.</p>
          </div>

          <div className="mb-4 flex flex-col gap-3 sm:flex-row sm:flex-wrap sm:items-end">
            <div className="flex flex-wrap items-center gap-2">
              <label className="flex items-center gap-2 text-sm text-foreground">
                <span className="text-muted-foreground">From</span>
                <input
                  type="date"
                  value={welcomeRangeFrom}
                  onChange={(e) => setWelcomeRangeFrom(e.target.value)}
                  className="rounded-md border border-input bg-background px-2 py-1.5 text-sm"
                />
              </label>
              <label className="flex items-center gap-2 text-sm text-foreground">
                <span className="text-muted-foreground">To</span>
                <input
                  type="date"
                  value={welcomeRangeTo}
                  onChange={(e) => setWelcomeRangeTo(e.target.value)}
                  className="rounded-md border border-input bg-background px-2 py-1.5 text-sm"
                />
              </label>
              <Button
                type="button"
                size="sm"
                variant="secondary"
                className="rounded-full"
                disabled={welcomeUsageLoading}
                aria-label={welcomeUsageLoading ? 'Loading' : 'Apply date range'}
                onClick={() => void loadWelcomeOfferUsage()}
              >
                {welcomeUsageLoading ? (
                  <Loader2 className="h-4 w-4 animate-spin" aria-hidden />
                ) : (
                  'Apply range'
                )}
              </Button>
            </div>
            <div className="flex flex-wrap gap-4 text-sm">
              <p className="text-muted-foreground">
                <span className="font-medium text-foreground">{welcomeInRangeCount ?? '—'}</span> in
                range
              </p>
              <p className="text-muted-foreground">
                <span className="font-medium text-foreground">{welcomeAllTimeCount ?? '—'}</span>{' '}
                all-time
              </p>
            </div>
          </div>

          {welcomeUsageErr && <p className="mb-3 text-sm text-destructive">{welcomeUsageErr}</p>}
          {welcomeActionMsg && (
            <p className="mb-3 text-sm text-muted-foreground">{welcomeActionMsg}</p>
          )}
          {welcomeActionErr && <p className="mb-3 text-sm text-destructive">{welcomeActionErr}</p>}

          <div className="overflow-x-auto rounded-lg border border-border">
            <table className="w-full min-w-[720px] text-left text-sm">
              <thead>
                <tr className="border-b border-border bg-muted/40 text-muted-foreground">
                  <th className="px-3 py-2 font-medium">First name</th>
                  <th className="px-3 py-2 font-medium">Last name</th>
                  <th className="px-3 py-2 font-medium">UID</th>
                  <th className="px-3 py-2 font-medium">Claimed (local time)</th>
                  <th className="px-3 py-2 font-medium text-right">Actions</th>
                </tr>
              </thead>
              <tbody>
                {welcomeUsageLoading && welcomeRows.length === 0 ? (
                  <tr>
                    <td colSpan={5} className="px-3 py-10">
                      <LoadingSpinner className="min-h-[4rem]" iconClassName="h-6 w-6" />
                    </td>
                  </tr>
                ) : welcomeRows.length === 0 ? (
                  <tr>
                    <td colSpan={5} className="px-3 py-6 text-center text-muted-foreground">
                      No welcome comp orders in this date range.
                    </td>
                  </tr>
                ) : (
                  welcomeRows.map((row) => (
                    <tr
                      key={`${row.uid}-${row.orderId}`}
                      className="border-b border-border last:border-0"
                    >
                      <td className="px-3 py-2">{row.firstName}</td>
                      <td className="px-3 py-2">{row.lastName}</td>
                      <td className="px-3 py-2">
                        <Link
                          href={`/admin/users/${encodeURIComponent(row.uid)}`}
                          className="font-mono text-xs text-primary underline-offset-2 hover:underline"
                        >
                          {row.uid}
                        </Link>
                      </td>
                      <td className="px-3 py-2 tabular-nums text-muted-foreground">
                        {row.claimedAt
                          ? row.claimedAt.toLocaleString(undefined, {
                              dateStyle: 'medium',
                              timeStyle: 'short',
                            })
                          : '—'}
                      </td>
                      <td className="px-3 py-2 text-right">
                        <Button
                          type="button"
                          size="sm"
                          variant="outline"
                          className="rounded-full"
                          disabled={welcomeResettingUid === row.uid}
                          title="Clear welcome eligibility so they can use the free first drop again"
                          onClick={() => void resetWelcomeEligibilityForUser(row.uid)}
                        >
                          {welcomeResettingUid === row.uid ? (
                            <Loader2 className="h-4 w-4 animate-spin" aria-hidden />
                          ) : (
                            <>
                              <RotateCcw className="mr-1.5 h-3.5 w-3.5" aria-hidden />
                              Reset welcome
                            </>
                          )}
                        </Button>
                      </td>
                    </tr>
                  ))
                )}
              </tbody>
            </table>
          </div>
          {welcomeRows.length >= 500 && (
            <p className="mt-2 text-xs text-muted-foreground">
              Showing up to 500 rows for this range (newest first).
            </p>
          )}
        </div>
      </section>

      <section className="max-w-4xl space-y-4">
        <div className="space-y-1">
          <h2 className="text-base font-semibold text-foreground">Stripe runner transfers</h2>
        </div>
        <div className="rounded-xl border border-border bg-card p-4 shadow-sm">
          <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
            <div className="space-y-1">
              <p className="text-sm font-medium text-foreground">Connect payouts enabled</p>
              <p className="text-xs text-muted-foreground">
                Pays runners through Stripe Connect after each delivery.
              </p>
            </div>
            <label className="flex cursor-pointer items-center gap-3 rounded-lg border border-border bg-background px-4 py-3 sm:shrink-0">
              <input
                type="checkbox"
                className="h-4 w-4 rounded border-border"
                checked={settings?.features?.connectPayoutsEnabled === true}
                disabled={!settings || connectBusy}
                onChange={(e) => void setConnectPayoutsEnabled(e.target.checked)}
              />
              <span className="text-sm font-medium">
                {settings?.features?.connectPayoutsEnabled === true ? 'On' : 'Off'}
              </span>
            </label>
          </div>
          {connectBusy && <p className="mt-2 text-xs text-muted-foreground">Saving…</p>}
          {connectErr && <p className="mt-2 text-sm text-destructive">{connectErr}</p>}
        </div>
      </section>

      <section className="max-w-xl space-y-2">
        <h2 className="text-sm font-medium uppercase tracking-wide text-muted-foreground">
          Session duration
        </h2>
        <p className="text-sm text-muted-foreground">
          How long a phone number stays reserved for a drop.
        </p>
        <p className="text-sm">
          {settings
            ? `${(settings.sessionDurationMs ?? 0) / 3600000} hours (${settings.sessionDurationMs} ms)`
            : 'Default / not loaded'}
        </p>
      </section>

      <section>
        <div className="mb-4">
          <h2 className="text-sm font-medium uppercase tracking-wide text-muted-foreground">
            Campus interest
          </h2>
          <p className="mt-1 text-sm text-muted-foreground">
            Campuses students have requested RoomDrop support for, ranked by interest.
          </p>
        </div>
        {requestedCampuses.length === 0 ? (
          <p className="text-sm text-muted-foreground">No campus requests yet.</p>
        ) : (
          <div className="overflow-x-auto rounded-xl border border-border bg-card">
            <table className="w-full text-left text-sm">
              <thead>
                <tr className="border-b border-border text-muted-foreground">
                  <th className="px-4 py-3">Campus</th>
                  <th className="px-4 py-3 text-right">Interested</th>
                  <th className="px-4 py-3" />
                </tr>
              </thead>
              <tbody>
                {requestedCampuses.map((campus) => (
                  <Fragment key={campus.id}>
                    <tr
                      className="cursor-pointer border-b border-border last:border-0 hover:bg-muted/40"
                      onClick={() => toggleCampus(campus.id)}
                    >
                      <td className="px-4 py-3 font-medium">{campus.title}</td>
                      <td className="px-4 py-3 text-right tabular-nums">
                        {campus.interestedCount}
                      </td>
                      <td className="px-4 py-3 text-right text-muted-foreground">
                        {expandedCampusId === campus.id ? '▲' : '▼'}
                      </td>
                    </tr>
                    {expandedCampusId === campus.id && (
                      <tr className="border-b border-border last:border-0 bg-muted/20">
                        <td colSpan={3} className="px-4 py-3">
                          {loadingUsers === campus.id ? (
                            <div className="flex justify-center py-2">
                              <Loader2
                                className="h-5 w-5 animate-spin text-muted-foreground"
                                aria-hidden
                              />
                              <span className="sr-only">Loading</span>
                            </div>
                          ) : campusUsers[campus.id]?.length ? (
                            <div className="flex flex-wrap gap-2">
                              {campusUsers[campus.id].map((uid) => (
                                <span
                                  key={uid}
                                  className="rounded-md bg-muted px-2 py-0.5 font-mono text-xs text-muted-foreground"
                                >
                                  {uid}
                                </span>
                              ))}
                            </div>
                          ) : (
                            <p className="text-sm text-muted-foreground">No users recorded.</p>
                          )}
                        </td>
                      </tr>
                    )}
                  </Fragment>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <section>
        <div className="mb-4">
          <h2 className="text-sm font-medium uppercase tracking-wide text-muted-foreground">
            Web campus requests
          </h2>
          <p className="mt-1 text-sm text-muted-foreground">
            Anonymous submissions from the public &ldquo;Request your college&rdquo; page.
          </p>
        </div>
        {webSubmissions.length === 0 ? (
          <p className="text-sm text-muted-foreground">No web submissions yet.</p>
        ) : (
          <div className="overflow-x-auto rounded-xl border border-border bg-card">
            <table className="w-full text-left text-sm">
              <thead>
                <tr className="border-b border-border text-muted-foreground">
                  <th className="px-4 py-3">College</th>
                  <th className="px-4 py-3">Email</th>
                  <th className="px-4 py-3 text-right">Submitted</th>
                </tr>
              </thead>
              <tbody>
                {webSubmissions.map((row) => (
                  <tr key={row.id} className="border-b border-border last:border-0">
                    <td className="px-4 py-3 font-medium">{row.collegeTitle}</td>
                    <td className="px-4 py-3 text-muted-foreground">{row.email}</td>
                    <td className="px-4 py-3 text-right tabular-nums text-muted-foreground">
                      {row.createdAt?.toLocaleDateString(undefined, {
                        month: 'short',
                        day: 'numeric',
                        year: 'numeric',
                      }) ?? '—'}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </div>
  );
}
