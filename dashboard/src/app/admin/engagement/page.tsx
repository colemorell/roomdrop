'use client';

import Link from 'next/link';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  collection,
  doc,
  getDocs,
  onSnapshot,
  orderBy,
  query,
  Timestamp,
} from 'firebase/firestore';
import { getDownloadURL, ref as storageRef, uploadBytesResumable } from 'firebase/storage';
import { COLLECTIONS } from '@roomdrop/shared';
import type {
  BuildingDoc,
  CampusDoc,
  EngagementCampaignDoc,
  WhatsNewArticleSection,
} from '@roomdrop/shared';
import { getDbClient, getStorageClient } from '@/lib/firebaseClient';
import {
  cancelEngagementCampaign,
  previewEngagementAudience,
  scheduleEngagementCampaign,
} from '@/lib/callable';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Megaphone, Plus, Trash2, Upload } from 'lucide-react';

type CampusRow = {
  id: string;
  campusId: string;
  allBuildings: boolean;
  buildingIds: string[];
};

function msFromDatetimeLocal(v: string): number {
  const t = new Date(v).getTime();
  return Number.isFinite(t) ? t : NaN;
}

export default function AdminEngagementPage() {
  const db = getDbClient();
  const [campusList, setCampusList] = useState<Array<{ id: string; data: CampusDoc }>>([]);
  const [rows, setRows] = useState<CampusRow[]>([]);
  const [buildingOptions, setBuildingOptions] = useState<
    Record<string, Array<{ id: string; data: BuildingDoc }>>
  >({});

  const [entireApp, setEntireApp] = useState(false);
  const [pushTitle, setPushTitle] = useState('');
  const [pushBody, setPushBody] = useState('');
  const [scheduleLocal, setScheduleLocal] = useState('');

  const [includeArticle, setIncludeArticle] = useState(false);
  const [artTitle, setArtTitle] = useState('');
  const [artCard, setArtCard] = useState('');
  const [artImageUrl, setArtImageUrl] = useState('');
  const [artImagePreview, setArtImagePreview] = useState('');
  const [artUploadProgress, setArtUploadProgress] = useState<number | null>(null);
  const [artSort, setArtSort] = useState(0);
  const [artSections, setArtSections] = useState<WhatsNewArticleSection[]>([
    { heading: '', body: '' },
  ]);
  const [artCtaLabel, setArtCtaLabel] = useState('');
  const [artCtaUrl, setArtCtaUrl] = useState('');
  const artFileInputRef = useRef<HTMLInputElement>(null);
  const [artDocId] = useState(() => doc(collection(getDbClient(), COLLECTIONS.whatsNew)).id);

  const [preview, setPreview] = useState<{
    recipientUidCount: number;
    withFcmCount: number;
  } | null>(null);
  const [previewErr, setPreviewErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ text: string; error?: boolean } | null>(null);

  const [campaigns, setCampaigns] = useState<Array<{ id: string; data: EngagementCampaignDoc }>>(
    []
  );

  useEffect(() => {
    const q = query(collection(db, COLLECTIONS.campuses), orderBy('sortIndex', 'asc'));
    return onSnapshot(q, (snap) => {
      const list: Array<{ id: string; data: CampusDoc }> = [];
      snap.forEach((d) => list.push({ id: d.id, data: d.data() as CampusDoc }));
      setCampusList(list);
    });
  }, [db]);

  useEffect(() => {
    const q = query(
      collection(db, COLLECTIONS.engagementCampaigns),
      orderBy('scheduledAt', 'desc')
    );
    return onSnapshot(q, (snap) => {
      const list: Array<{ id: string; data: EngagementCampaignDoc }> = [];
      snap.forEach((d) => list.push({ id: d.id, data: d.data() as EngagementCampaignDoc }));
      setCampaigns(list);
    });
  }, [db]);

  const loadBuildings = useCallback(
    async (campusId: string) => {
      if (!campusId) return;
      const q = query(
        collection(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusBuildings),
        orderBy('sortIndex', 'asc')
      );
      const snap = await getDocs(q);
      const rows: Array<{ id: string; data: BuildingDoc }> = [];
      snap.forEach((d) => rows.push({ id: d.id, data: d.data() as BuildingDoc }));
      setBuildingOptions((o) => ({ ...o, [campusId]: rows }));
    },
    [db]
  );

  const audiencePayload = useMemo(() => {
    if (entireApp) {
      return {
        entireApp: true,
        campuses: [] as Array<{ campusId: string; buildingIds?: string[] }>,
      };
    }
    const campuses = rows
      .filter((r) => r.campusId.trim())
      .map((r) => ({
        campusId: r.campusId.trim(),
        ...(r.allBuildings
          ? {}
          : { buildingIds: r.buildingIds.length ? r.buildingIds : undefined }),
      }));
    return { entireApp: false, campuses };
  }, [entireApp, rows]);

  async function handleArtImageChange(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;
    setArtImagePreview(URL.createObjectURL(file));
    setArtUploadProgress(0);
    const safeName = file.name.replace(/[^\w.\-]+/g, '_');
    const path = `announcements/${artDocId}/${Date.now()}_${safeName}`;
    const sRef = storageRef(getStorageClient(), path);
    const task = uploadBytesResumable(sRef, file);
    task.on(
      'state_changed',
      (snap) => setArtUploadProgress(Math.round((snap.bytesTransferred / snap.totalBytes) * 100)),
      (err) => {
        setMsg({
          text: `Image upload failed: ${err instanceof Error ? err.message : String(err)}`,
          error: true,
        });
        setArtUploadProgress(null);
      },
      async () => {
        try {
          const url = await getDownloadURL(task.snapshot.ref);
          setArtImageUrl(url);
        } catch (e: unknown) {
          setMsg({
            text: `Upload done but URL failed: ${e instanceof Error ? e.message : String(e)}`,
            error: true,
          });
        } finally {
          setArtUploadProgress(null);
        }
      }
    );
  }

  function addArtSection() {
    setArtSections((prev) => [...prev, { heading: '', body: '' }]);
  }

  function removeArtSection(i: number) {
    setArtSections((prev) => prev.filter((_, idx) => idx !== i));
  }

  function updateArtSection(i: number, field: keyof WhatsNewArticleSection, value: string) {
    setArtSections((prev) => prev.map((s, idx) => (idx === i ? { ...s, [field]: value } : s)));
  }

  function addRow() {
    setRows((r) => [
      ...r,
      { id: crypto.randomUUID(), campusId: '', allBuildings: true, buildingIds: [] },
    ]);
  }

  function removeRow(id: string) {
    setRows((r) => r.filter((x) => x.id !== id));
  }

  function updateRow(id: string, patch: Partial<CampusRow>) {
    setRows((r) => r.map((row) => (row.id === id ? { ...row, ...patch } : row)));
  }

  async function runPreview() {
    setPreviewErr(null);
    setPreview(null);
    setBusy(true);
    try {
      if (!entireApp) {
        for (const row of rows) {
          if (!row.campusId.trim()) continue;
          if (!row.allBuildings && row.buildingIds.length === 0) {
            throw new Error(
              'For each campus, either choose “All buildings” or pick at least one building.'
            );
          }
        }
        if (audiencePayload.campuses.length === 0) {
          throw new Error('Add at least one campus or enable “Entire app”.');
        }
      }
      const res = await previewEngagementAudience({ audience: audiencePayload });
      setPreview(res);
    } catch (e: unknown) {
      setPreviewErr(e instanceof Error ? e.message : 'Preview failed');
    } finally {
      setBusy(false);
    }
  }

  async function runSchedule() {
    setMsg(null);
    const ms = msFromDatetimeLocal(scheduleLocal);
    if (!Number.isFinite(ms) || ms < Date.now() + 30_000) {
      setMsg({ text: 'Pick a schedule time at least 30 seconds in the future.', error: true });
      return;
    }
    if (!pushTitle.trim() || !pushBody.trim()) {
      setMsg({ text: 'Push title and body are required.', error: true });
      return;
    }
    if (!entireApp) {
      for (const row of rows) {
        if (!row.campusId.trim()) continue;
        if (!row.allBuildings && row.buildingIds.length === 0) {
          setMsg({
            text: 'Each campus row needs “All buildings” or at least one building selected.',
            error: true,
          });
          return;
        }
      }
      if (audiencePayload.campuses.length === 0) {
        setMsg({ text: 'Add at least one campus or enable “Entire app”.', error: true });
        return;
      }
    }
    if (includeArticle) {
      if (!artTitle.trim() || !artCard.trim()) {
        setMsg({ text: 'Article needs a title and card text.', error: true });
        return;
      }
      if (!artImageUrl) {
        setMsg({ text: 'Upload a hero image for the article.', error: true });
        return;
      }
      const validSections = artSections.filter((s) => s.body.trim());
      if (!validSections.length) {
        setMsg({ text: 'Add at least one article section with body text.', error: true });
        return;
      }
      if (artCtaUrl && !artCtaUrl.startsWith('https://')) {
        setMsg({ text: 'CTA URL must start with https://', error: true });
        return;
      }
    }

    setBusy(true);
    try {
      const filteredSections = artSections.filter((s) => s.body.trim());
      const res = await scheduleEngagementCampaign({
        pushTitle: pushTitle.trim(),
        pushBody: pushBody.trim(),
        scheduledAtMs: ms,
        audience: audiencePayload,
        includeArticle,
        article: includeArticle
          ? {
              title: artTitle.trim(),
              cardBody: artCard.trim(),
              imageUrl: artImageUrl,
              sortIndex: artSort,
              articleSections: filteredSections,
              ...(artCtaLabel.trim() ? { ctaLabel: artCtaLabel.trim() } : {}),
              ...(artCtaUrl.trim() ? { ctaUrl: artCtaUrl.trim() } : {}),
            }
          : null,
      });
      setMsg({
        text: `Scheduled. Campaign ${res.campaignId}. Estimated ${res.recipientCountEstimate} recipients with push tokens.${
          res.whatsNewId ? ` Draft article ${res.whatsNewId}.` : ''
        }`,
      });
    } catch (e: unknown) {
      setMsg({ text: e instanceof Error ? e.message : 'Schedule failed', error: true });
    } finally {
      setBusy(false);
    }
  }

  async function runCancel(id: string) {
    if (!confirm('Cancel this scheduled campaign?')) return;
    setBusy(true);
    try {
      await cancelEngagementCampaign(id);
      setMsg({ text: 'Cancelled.' });
    } catch (e: unknown) {
      setMsg({ text: e instanceof Error ? e.message : 'Cancel failed', error: true });
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="mx-auto min-h-0 max-w-4xl space-y-8">
      <header>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">Engagement</h1>
        <p className="mt-1 text-sm text-muted-foreground">
          Schedule targeted push notifications by saved campus and building. Optionally attach a
          What&apos;s New article — tapping the push opens that story when an article is included;
          otherwise the app opens normally.
        </p>
      </header>

      <section className="space-y-4 rounded-xl border border-border bg-card p-4">
        <h2 className="text-sm font-semibold text-foreground">Audience</h2>
        <label className="flex cursor-pointer items-center gap-2 text-sm">
          <input
            type="checkbox"
            checked={entireApp}
            onChange={(e) => setEntireApp(e.target.checked)}
            className="size-4 rounded border-border"
          />
          Entire app (all customer accounts with push tokens)
        </label>

        {!entireApp && (
          <div className="space-y-3">
            {rows.map((row) => (
              <div
                key={row.id}
                className="rounded-lg border border-border bg-muted/30 p-3 space-y-3"
              >
                <div className="flex flex-wrap items-end gap-2">
                  <div className="min-w-[200px] flex-1 space-y-1">
                    <Label>Campus</Label>
                    <select
                      className="flex h-10 w-full rounded-md border border-input bg-background px-3 text-sm"
                      value={row.campusId}
                      onChange={(e) => {
                        const cid = e.target.value;
                        updateRow(row.id, { campusId: cid, buildingIds: [] });
                        if (cid) void loadBuildings(cid);
                      }}
                    >
                      <option value="">Select campus…</option>
                      {campusList.map((c) => (
                        <option key={c.id} value={c.id}>
                          {c.data.name ?? c.id}
                        </option>
                      ))}
                    </select>
                  </div>
                  <Button
                    type="button"
                    variant="ghost"
                    size="icon"
                    className="shrink-0 rounded-full"
                    onClick={() => removeRow(row.id)}
                    aria-label="Remove row"
                  >
                    <Trash2 className="size-4" />
                  </Button>
                </div>
                {row.campusId ? (
                  <>
                    <label className="flex cursor-pointer items-center gap-2 text-sm">
                      <input
                        type="checkbox"
                        checked={row.allBuildings}
                        onChange={(e) =>
                          updateRow(row.id, { allBuildings: e.target.checked, buildingIds: [] })
                        }
                        className="size-4 rounded border-border"
                      />
                      All buildings on this campus
                    </label>
                    {!row.allBuildings && (
                      <div className="flex flex-wrap gap-2">
                        {(buildingOptions[row.campusId] ?? []).map((b) => (
                          <label
                            key={b.id}
                            className="flex cursor-pointer items-center gap-1.5 rounded-full border border-border bg-background px-3 py-1 text-xs"
                          >
                            <input
                              type="checkbox"
                              checked={row.buildingIds.includes(b.id)}
                              onChange={(e) => {
                                const on = e.target.checked;
                                updateRow(row.id, {
                                  buildingIds: on
                                    ? [...row.buildingIds, b.id]
                                    : row.buildingIds.filter((x) => x !== b.id),
                                });
                              }}
                              className="size-3.5 rounded border-border"
                            />
                            {b.data.title ?? b.id}
                          </label>
                        ))}
                      </div>
                    )}
                  </>
                ) : null}
              </div>
            ))}
            <Button
              type="button"
              variant="outline"
              size="sm"
              className="rounded-full"
              onClick={addRow}
            >
              <Plus className="mr-1 size-4" />
              Add campus
            </Button>
          </div>
        )}

        <div className="flex flex-wrap gap-2">
          <Button
            type="button"
            variant="secondary"
            className="rounded-full"
            disabled={busy}
            onClick={() => void runPreview()}
          >
            Estimate reach
          </Button>
          {preview && (
            <p className="text-sm text-muted-foreground self-center">
              ~{preview.recipientUidCount} accounts match · {preview.withFcmCount} with push tokens
            </p>
          )}
          {previewErr && <p className="text-sm text-destructive">{previewErr}</p>}
        </div>
      </section>

      <section className="space-y-4 rounded-xl border border-border bg-card p-4">
        <h2 className="text-sm font-semibold text-foreground">Push notification</h2>
        <div className="space-y-1.5">
          <Label htmlFor="push-title">Title</Label>
          <Input
            id="push-title"
            value={pushTitle}
            onChange={(e) => setPushTitle(e.target.value)}
            placeholder="Heads up from RoomDrop"
          />
        </div>
        <div className="space-y-1.5">
          <Label htmlFor="push-body">Body</Label>
          <textarea
            id="push-body"
            className="flex min-h-[88px] w-full rounded-md border border-input bg-background px-3 py-2 text-sm"
            value={pushBody}
            onChange={(e) => setPushBody(e.target.value)}
            placeholder="Short message shown on the lock screen."
          />
        </div>
        <div className="space-y-1.5 max-w-md">
          <Label htmlFor="sched">Send at (local time)</Label>
          <Input
            id="sched"
            type="datetime-local"
            value={scheduleLocal}
            onChange={(e) => setScheduleLocal(e.target.value)}
          />
        </div>
      </section>

      <section className="space-y-4 rounded-xl border border-border bg-card p-4">
        <h2 className="text-sm font-semibold text-foreground">
          What&apos;s New article (optional)
        </h2>
        <label className="flex cursor-pointer items-center gap-2 text-sm">
          <input
            type="checkbox"
            checked={includeArticle}
            onChange={(e) => setIncludeArticle(e.target.checked)}
            className="size-4 rounded border-border"
          />
          Create a What&apos;s New card + article (published when the push sends). Push tap opens
          this article.
        </label>

        {includeArticle && (
          <div className="space-y-4 border-t border-border pt-4">
            <div className="space-y-2">
              <Label>Hero image</Label>
              <div
                className="relative flex h-44 cursor-pointer items-center justify-center overflow-hidden rounded-lg border-2 border-dashed border-border bg-muted transition-colors hover:border-muted-foreground/50"
                onClick={() => artFileInputRef.current?.click()}
              >
                {artImagePreview ? (
                  <img
                    src={artImagePreview}
                    alt="Preview"
                    className="absolute inset-0 h-full w-full object-cover"
                  />
                ) : (
                  <div className="flex flex-col items-center gap-2 text-muted-foreground">
                    <Upload className="size-6" />
                    <span className="text-sm">Click to upload image</span>
                  </div>
                )}
                {artUploadProgress !== null && (
                  <div className="absolute inset-0 flex items-center justify-center bg-background/70">
                    <div className="w-48 space-y-1">
                      <div className="h-1.5 overflow-hidden rounded-full bg-muted">
                        <div
                          className="h-full rounded-full bg-primary transition-all"
                          style={{ width: `${artUploadProgress}%` }}
                        />
                      </div>
                      <p className="text-center text-xs text-muted-foreground">
                        {artUploadProgress}%
                      </p>
                    </div>
                  </div>
                )}
              </div>
              <input
                ref={artFileInputRef}
                type="file"
                accept="image/*"
                className="hidden"
                onChange={handleArtImageChange}
              />
              {artImageUrl && artUploadProgress === null && (
                <p className="truncate text-xs text-muted-foreground">{artImageUrl}</p>
              )}
            </div>

            <div className="grid gap-3 sm:grid-cols-2">
              <div className="space-y-1.5">
                <Label>Card title</Label>
                <Input
                  value={artTitle}
                  onChange={(e) => setArtTitle(e.target.value)}
                  placeholder="What's new at RoomDrop"
                />
              </div>
              <div className="space-y-1.5">
                <Label>Sort index</Label>
                <Input
                  type="number"
                  value={artSort}
                  onChange={(e) => setArtSort(Number(e.target.value) || 0)}
                  className="w-full"
                />
              </div>
            </div>
            <div className="space-y-1.5">
              <Label>Card preview (one sentence)</Label>
              <Input
                value={artCard}
                onChange={(e) => setArtCard(e.target.value)}
                placeholder="Short teaser shown on the card."
              />
            </div>

            <div className="space-y-3">
              <div className="flex items-center justify-between">
                <Label>Article sections</Label>
                <Button
                  type="button"
                  size="sm"
                  variant="ghost"
                  className="rounded-full"
                  onClick={addArtSection}
                >
                  <Plus className="mr-1 size-3.5" />
                  Add section
                </Button>
              </div>
              {artSections.map((section, i) => (
                <div key={i} className="space-y-2 rounded-lg border border-border p-3">
                  <div className="flex items-center justify-between">
                    <span className="text-xs font-medium text-muted-foreground">
                      Section {i + 1}
                    </span>
                    {artSections.length > 1 && (
                      <button
                        type="button"
                        onClick={() => removeArtSection(i)}
                        className="text-muted-foreground transition-colors hover:text-destructive"
                      >
                        <Trash2 className="size-3.5" />
                      </button>
                    )}
                  </div>
                  <div className="space-y-1.5">
                    <Label htmlFor={`art-heading-${i}`}>Heading</Label>
                    <Input
                      id={`art-heading-${i}`}
                      value={section.heading}
                      onChange={(e) => updateArtSection(i, 'heading', e.target.value)}
                      placeholder="Optional heading"
                    />
                  </div>
                  <div className="space-y-1.5">
                    <Label htmlFor={`art-body-${i}`}>Body</Label>
                    <textarea
                      id={`art-body-${i}`}
                      value={section.body}
                      onChange={(e) => updateArtSection(i, 'body', e.target.value)}
                      placeholder="Write the paragraph text here…"
                      rows={4}
                      className="w-full resize-none rounded-md border border-input bg-background px-3 py-2 text-sm ring-offset-background placeholder:text-muted-foreground focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2"
                    />
                  </div>
                </div>
              ))}
            </div>

            <div className="space-y-3 rounded-lg border border-border p-3">
              <div>
                <p className="text-xs font-medium text-foreground">
                  CTA button <span className="text-muted-foreground font-normal">(optional)</span>
                </p>
                <p className="text-xs text-muted-foreground">Shown at the bottom of the article.</p>
              </div>
              <div className="grid gap-3 sm:grid-cols-2">
                <div className="space-y-1.5">
                  <Label>Button label</Label>
                  <Input
                    value={artCtaLabel}
                    onChange={(e) => setArtCtaLabel(e.target.value)}
                    placeholder="Learn more"
                  />
                </div>
                <div className="space-y-1.5">
                  <Label>URL (https://)</Label>
                  <Input
                    type="url"
                    value={artCtaUrl}
                    onChange={(e) => setArtCtaUrl(e.target.value)}
                    placeholder="https://example.com/…"
                  />
                </div>
              </div>
            </div>

            <p className="text-xs text-muted-foreground">
              The article inherits the same campus/building audience as the push. Users outside that
              audience won&apos;t see the card.
            </p>
          </div>
        )}
      </section>

      <div className="flex flex-wrap gap-2">
        <Button
          type="button"
          className="rounded-full btn-cta"
          disabled={busy}
          onClick={() => void runSchedule()}
        >
          <Megaphone className="mr-1.5 size-4" />
          Schedule campaign
        </Button>
      </div>
      {msg && (
        <p className={`text-sm ${msg.error ? 'text-destructive' : 'text-muted-foreground'}`}>
          {msg.text}
        </p>
      )}

      <section className="space-y-3">
        <h2 className="text-sm font-semibold text-foreground">Scheduled &amp; recent</h2>
        <ul className="space-y-2">
          {campaigns.map(({ id, data }) => {
            const sched =
              data.scheduledAt instanceof Timestamp
                ? data.scheduledAt.toDate().toLocaleString()
                : '—';
            return (
              <li
                key={id}
                className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-border bg-card px-3 py-2 text-sm"
              >
                <div>
                  <span className="font-medium text-foreground">{data.pushTitle}</span>
                  <span className="text-muted-foreground"> · {data.status}</span>
                  <div className="text-xs text-muted-foreground">{sched}</div>
                </div>
                {data.status === 'scheduled' && (
                  <Button
                    type="button"
                    variant="outline"
                    size="sm"
                    className="rounded-full"
                    onClick={() => void runCancel(id)}
                  >
                    Cancel
                  </Button>
                )}
              </li>
            );
          })}
        </ul>
        {campaigns.length === 0 && (
          <p className="text-sm text-muted-foreground">No campaigns yet.</p>
        )}
      </section>

      <p className="text-xs text-muted-foreground">
        Article drafts appear in{' '}
        <Link href="/admin/whats-new" className="text-primary underline">
          What&apos;s New
        </Link>{' '}
        as unpublished until send time.
      </p>
    </div>
  );
}
