'use client';

import { useEffect, useMemo, useState } from 'react';
import {
  collection,
  deleteField,
  doc,
  getDoc,
  getDocs,
  serverTimestamp,
  updateDoc,
} from 'firebase/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import { getDbClient } from '@/lib/firebaseClient';
import { Button } from '@/components/ui/button';

type UserLite = {
  displayName?: string;
  phoneE164?: string;
  role?: string;
};

type RunnerApplicationLite = {
  status?: string;
  applicantEmail?: string;
  applicantName?: string;
  residenceDisplayName?: string;
  residenceKey?: string;
  studentIdNumber?: string;
  studentIdImageUrl?: string;
  rejectionNote?: string;
  reapplyAllowed?: boolean;
};

type Row = {
  uid: string;
  user: UserLite;
  app: RunnerApplicationLite;
};

const RUNNER_SUBCOLLECTION = 'runner';
const RUNNER_APPLICATION_DOC_ID = 'application';

function isPending(status: string | undefined): boolean {
  return status === 'pending_review';
}

export default function AdminApplicationsPage() {
  const [rows, setRows] = useState<Row[]>([]);
  const [selectedUid, setSelectedUid] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [rejectNote, setRejectNote] = useState('');
  const [reapplyAllowed, setReapplyAllowed] = useState(true);

  async function refresh() {
    setLoading(true);
    setErr(null);
    try {
      const db = getDbClient();
      const usersSnap = await getDocs(collection(db, COLLECTIONS.users));
      const out: Row[] = [];
      for (const u of usersSnap.docs) {
        const appRef = doc(
          db,
          COLLECTIONS.users,
          u.id,
          RUNNER_SUBCOLLECTION,
          RUNNER_APPLICATION_DOC_ID
        );
        const appSnap = await getDoc(appRef);
        if (!appSnap.exists()) continue;
        out.push({
          uid: u.id,
          user: (u.data() ?? {}) as UserLite,
          app: (appSnap.data() ?? {}) as RunnerApplicationLite,
        });
      }
      out.sort((a, b) => {
        if (isPending(a.app.status) && !isPending(b.app.status)) return -1;
        if (!isPending(a.app.status) && isPending(b.app.status)) return 1;
        return (a.user.displayName ?? a.app.applicantName ?? a.uid).localeCompare(
          b.user.displayName ?? b.app.applicantName ?? b.uid
        );
      });
      setRows(out);
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : 'Failed to load applications');
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    void refresh();
  }, []);

  const selected = useMemo(
    () => rows.find((r) => r.uid === selectedUid) ?? null,
    [rows, selectedUid]
  );

  useEffect(() => {
    if (!selected) {
      setRejectNote('');
      setReapplyAllowed(true);
      return;
    }
    setRejectNote(typeof selected.app.rejectionNote === 'string' ? selected.app.rejectionNote : '');
    setReapplyAllowed(selected.app.reapplyAllowed !== false);
  }, [selected]);
  const pendingCount = useMemo(() => rows.filter((r) => isPending(r.app.status)).length, [rows]);

  async function setStatus(uid: string, next: 'pending_review' | 'approved' | 'rejected') {
    setBusy(true);
    setErr(null);
    try {
      const db = getDbClient();
      const appRef = doc(
        db,
        COLLECTIONS.users,
        uid,
        RUNNER_SUBCOLLECTION,
        RUNNER_APPLICATION_DOC_ID
      );
      if (next === 'approved') {
        await updateDoc(appRef, {
          status: 'approved',
          rejectionNote: deleteField(),
          reapplyAllowed: deleteField(),
          updatedAt: serverTimestamp(),
        });
      } else if (next === 'pending_review') {
        await updateDoc(appRef, {
          status: 'pending_review',
          rejectionNote: deleteField(),
          reapplyAllowed: deleteField(),
          updatedAt: serverTimestamp(),
        });
      } else {
        const trimmed = rejectNote.trim();
        await updateDoc(appRef, {
          status: 'rejected',
          rejectionNote: trimmed.length > 0 ? trimmed : deleteField(),
          reapplyAllowed,
          updatedAt: serverTimestamp(),
        });
      }
      await refresh();
      setSelectedUid(uid);
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : 'Update failed');
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="mx-auto max-w-7xl space-y-4">
      <header className="flex items-center justify-between gap-3">
        <div>
          <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">
            Runner applications
          </h1>
          <p className="mt-1 text-sm text-muted-foreground">{pendingCount} pending review.</p>
        </div>
        <Button
          type="button"
          size="sm"
          className="rounded-full"
          onClick={() => void refresh()}
          disabled={loading}
        >
          {loading ? 'Loading…' : 'Refresh'}
        </Button>
      </header>

      {err ? (
        <p className="rounded-lg border border-destructive/30 bg-destructive/10 px-3 py-2 text-sm text-destructive">
          {err}
        </p>
      ) : null}

      <div className={`grid gap-4 ${selected ? 'lg:grid-cols-[1.4fr_1fr]' : ''}`}>
        <div className="overflow-x-auto rounded-xl border border-border bg-card">
          <table className="w-full text-left text-sm">
            <thead className="border-b border-border bg-muted/50 text-muted-foreground">
              <tr>
                <th className="px-3 py-2">Applicant</th>
                <th className="px-3 py-2">Residence</th>
                <th className="px-3 py-2">Student ID</th>
                <th className="px-3 py-2">Status</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => {
                const active = selectedUid === r.uid;
                return (
                  <tr
                    key={r.uid}
                    className={`cursor-pointer border-b border-border last:border-0 ${active ? 'bg-muted/30' : ''}`}
                    onClick={() => setSelectedUid(active ? null : r.uid)}
                  >
                    <td className="px-3 py-2">
                      <div className="font-medium">
                        {r.user.displayName ?? r.app.applicantName ?? 'Unknown'}
                      </div>
                      <div className="text-xs text-muted-foreground">
                        {r.app.applicantEmail ?? r.uid}
                      </div>
                    </td>
                    <td className="px-3 py-2">
                      {r.app.residenceDisplayName ?? r.app.residenceKey ?? '—'}
                    </td>
                    <td className="px-3 py-2 font-mono text-xs">{r.app.studentIdNumber ?? '—'}</td>
                    <td className="px-3 py-2">
                      <span className="rounded-full border border-border px-2 py-0.5 text-xs">
                        {r.app.status ?? 'draft'}
                      </span>
                    </td>
                  </tr>
                );
              })}
              {rows.length === 0 && (
                <tr>
                  <td className="px-3 py-6 text-muted-foreground" colSpan={4}>
                    No applications found.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        </div>

        {selected ? (
          <section className="space-y-3 rounded-xl border border-border bg-card p-4">
            <h2 className="text-sm font-semibold">Application detail</h2>
            <p className="font-mono text-xs text-muted-foreground">{selected.uid}</p>
            <div className="text-sm">
              <p>
                <span className="text-muted-foreground">Name:</span>{' '}
                {selected.user.displayName ?? selected.app.applicantName ?? '—'}
              </p>
              <p>
                <span className="text-muted-foreground">Email:</span>{' '}
                {selected.app.applicantEmail ?? '—'}
              </p>
              <p>
                <span className="text-muted-foreground">Phone:</span>{' '}
                {selected.user.phoneE164 ?? '—'}
              </p>
              <p>
                <span className="text-muted-foreground">Residence:</span>{' '}
                {selected.app.residenceDisplayName ?? selected.app.residenceKey ?? '—'}
              </p>
              <p>
                <span className="text-muted-foreground">Status:</span>{' '}
                {selected.app.status ?? 'draft'}
              </p>
            </div>
            {selected.app.studentIdImageUrl ? (
              <img
                src={selected.app.studentIdImageUrl}
                alt="Student ID"
                className="max-h-64 w-full rounded-lg border border-border object-contain"
              />
            ) : null}
            {selected.app.status === 'rejected' && selected.app.rejectionNote ? (
              <div className="rounded-lg border border-border bg-muted/30 p-3 text-sm">
                <p className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
                  Current rejection note
                </p>
                <p className="mt-1 whitespace-pre-wrap text-foreground">
                  {selected.app.rejectionNote}
                </p>
                <p className="mt-2 text-xs text-muted-foreground">
                  Re-apply allowed: {selected.app.reapplyAllowed !== false ? 'Yes' : 'No'}
                </p>
              </div>
            ) : null}
            <div className="space-y-2 rounded-lg border border-border bg-muted/20 p-3">
              <label
                className="block text-xs font-semibold uppercase tracking-wide text-muted-foreground"
                htmlFor="reject-note"
              >
                Rejection note (optional)
              </label>
              <textarea
                id="reject-note"
                rows={4}
                value={rejectNote}
                onChange={(e) => setRejectNote(e.target.value)}
                placeholder="Shown to the applicant on the Runner application screen in the app."
                className="w-full resize-y rounded-md border border-border bg-background px-3 py-2 text-sm text-foreground placeholder:text-muted-foreground focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
              />
              <label className="flex cursor-pointer items-center gap-2 text-sm">
                <input
                  type="checkbox"
                  checked={reapplyAllowed}
                  onChange={(e) => setReapplyAllowed(e.target.checked)}
                  className="rounded border-border"
                />
                Allow them to submit a new application
              </label>
            </div>
            <div className="flex flex-wrap gap-2">
              <Button
                size="sm"
                className="rounded-full"
                disabled={busy}
                onClick={() => void setStatus(selected.uid, 'approved')}
              >
                {busy ? 'Saving…' : 'Approve'}
              </Button>
              <Button
                size="sm"
                variant="outline"
                className="rounded-full"
                disabled={busy}
                onClick={() => void setStatus(selected.uid, 'rejected')}
              >
                {busy ? 'Saving…' : 'Reject'}
              </Button>
              <Button
                size="sm"
                variant="secondary"
                className="rounded-full"
                disabled={busy}
                onClick={() => void setStatus(selected.uid, 'pending_review')}
              >
                {busy ? 'Saving…' : 'Reset to pending'}
              </Button>
            </div>
          </section>
        ) : null}
      </div>
    </div>
  );
}
