'use client';

import Link from 'next/link';
import { useParams } from 'next/navigation';
import { useCallback, useEffect, useMemo, useState } from 'react';
import {
  collection,
  deleteDoc,
  doc,
  onSnapshot,
  orderBy,
  query,
  serverTimestamp,
  getDoc,
  setDoc,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';
import { httpsCallable } from 'firebase/functions';
import { COLLECTIONS } from '@roomdrop/shared';
import type { AccessEdgeDoc, BuildingDoc, CampusDoc } from '@roomdrop/shared';
import { getDbClient, getFunctionsClient } from '@/lib/firebaseClient';
import { DEFAULT_MAP_CENTER } from '@/lib/mapbox';
import {
  CampusMapLocationPicker,
  type CampusMapExistingPin,
} from '@/components/campus-map-location-picker';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';

export default function AdminCampusDetailPage() {
  const params = useParams();
  const campusId = typeof params?.campusId === 'string' ? params.campusId : '';

  const [campus, setCampus] = useState<CampusDoc | null>(null);
  const [buildings, setBuildings] = useState<Array<{ id: string; data: BuildingDoc }>>([]);
  const [edges, setEdges] = useState<Array<{ id: string; data: AccessEdgeDoc }>>([]);
  const [err, setErr] = useState<string | null>(null);

  const [bTitle, setBTitle] = useState('');
  const [bLat, setBLat] = useState(String(DEFAULT_MAP_CENTER[1]));
  const [bLng, setBLng] = useState(String(DEFAULT_MAP_CENTER[0]));
  const [bStreet, setBStreet] = useState('');

  const [campusName, setCampusName] = useState('');
  const [campusAddress, setCampusAddress] = useState('');
  const [savingCampus, setSavingCampus] = useState(false);

  const [buildingSearch, setBuildingSearch] = useState('');

  const [aiRoutingText, setAiRoutingText] = useState('');
  const [aiBusy, setAiBusy] = useState(false);
  const [aiErr, setAiErr] = useState<string | null>(null);
  const [aiNotes, setAiNotes] = useState<string | null>(null);
  const [aiPreviewEdges, setAiPreviewEdges] = useState<Array<{
    fromBuildingId: string;
    toBuildingId: string;
  }> | null>(null);
  const [aiImportMsg, setAiImportMsg] = useState<string | null>(null);
  const [aiImportBusy, setAiImportBusy] = useState(false);

  const db = getDbClient();

  useEffect(() => {
    if (!campusId) return;
    return onSnapshot(doc(db, COLLECTIONS.campuses, campusId), (s) => {
      const next = s.exists() ? (s.data() as CampusDoc) : null;
      setCampus(next);
      setCampusName(next?.name ?? '');
      setCampusAddress(
        ((next as (CampusDoc & { addressLine?: string }) | null)?.addressLine ?? '') as string
      );
    });
  }, [campusId, db]);

  useEffect(() => {
    if (!campusId) return;
    const q = query(
      collection(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusBuildings),
      orderBy('sortIndex', 'asc')
    );
    return onSnapshot(q, (snap) => {
      const rows: Array<{ id: string; data: BuildingDoc }> = [];
      snap.forEach((d) => rows.push({ id: d.id, data: d.data() as BuildingDoc }));
      setBuildings(rows);
    });
  }, [campusId, db]);

  useEffect(() => {
    if (!campusId) return;
    const q = collection(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusAccessEdges);
    return onSnapshot(q, (snap) => {
      const rows: Array<{ id: string; data: AccessEdgeDoc }> = [];
      snap.forEach((d) => rows.push({ id: d.id, data: d.data() as AccessEdgeDoc }));
      setEdges(rows);
    });
  }, [campusId, db]);

  const buildingOptions = useMemo(
    () => buildings.map((b) => ({ id: b.id, title: b.data.title })),
    [buildings]
  );

  const filteredBuildings = useMemo(() => {
    const q = buildingSearch.trim().toLowerCase();
    if (!q) return buildings;
    return buildings.filter((b) => {
      const id = b.id.toLowerCase();
      const title = (b.data.title ?? '').toLowerCase();
      return id.includes(q) || title.includes(q);
    });
  }, [buildings, buildingSearch]);

  const existingBuildingPins = useMemo((): CampusMapExistingPin[] => {
    const out: CampusMapExistingPin[] = [];
    for (const b of buildings) {
      const la = b.data.map?.lat;
      const ln = b.data.map?.lng;
      if (
        typeof la !== 'number' ||
        typeof ln !== 'number' ||
        !Number.isFinite(la) ||
        !Number.isFinite(ln)
      ) {
        continue;
      }
      out.push({ id: b.id, title: b.data.title, lat: la, lng: ln });
    }
    return out;
  }, [buildings]);

  const addBuilding = useCallback(async () => {
    setErr(null);
    const title = bTitle.trim();
    if (!title || !campusId) {
      setErr('Title required');
      return;
    }
    const lat = parseFloat(bLat);
    const lng = parseFloat(bLng);
    if (Number.isNaN(lat) || Number.isNaN(lng)) {
      setErr('Invalid lat/lng');
      return;
    }
    const id = title
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '_')
      .replace(/^_|_$/g, '');
    if (!id) {
      setErr('Could not derive building id from title');
      return;
    }
    try {
      const sortIndex = buildings.length;
      const ref = doc(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusBuildings, id);
      if ((await getDoc(ref)).exists()) {
        setErr('A building with this name already exists.');
        return;
      }
      await setDoc(ref, {
        title,
        sortIndex,
        isActive: true,
        map: { lat, lng },
        streetLine: bStreet.trim() || null,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
      setBTitle('');
      setBStreet('');
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : 'Failed to add building');
    }
  }, [bTitle, bLat, bLng, bStreet, campusId, db, buildings.length]);

  const setBuildingActive = async (bid: string, active: boolean) => {
    if (!campusId) return;
    if (!active && !confirm('Deactivate this building?')) return;
    await updateDoc(doc(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusBuildings, bid), {
      isActive: active,
      updatedAt: serverTimestamp(),
    });
  };

  const parseRoutingWithAi = async () => {
    setAiErr(null);
    setAiNotes(null);
    setAiImportMsg(null);
    setAiPreviewEdges(null);
    const raw = aiRoutingText.trim();
    if (!raw) {
      setAiErr('Paste routing notes first.');
      return;
    }
    if (buildingOptions.length === 0) {
      setAiErr('Add at least one building before importing edges.');
      return;
    }
    setAiBusy(true);
    try {
      const fn = httpsCallable<
        { rawText: string; buildings: Array<{ id: string; title: string }> },
        { edges: Array<{ fromBuildingId: string; toBuildingId: string }>; notes?: string }
      >(getFunctionsClient(), 'parseAccessRouting');
      const res = await fn({
        rawText: raw,
        buildings: buildingOptions.map((b) => ({ id: b.id, title: b.title })),
      });
      const data = res.data;
      const list = Array.isArray(data.edges) ? data.edges : [];
      setAiPreviewEdges(list);
      setAiNotes(typeof data.notes === 'string' && data.notes.trim() ? data.notes.trim() : null);
    } catch (e: unknown) {
      const msg =
        e &&
        typeof e === 'object' &&
        'message' in e &&
        typeof (e as { message: unknown }).message === 'string'
          ? (e as { message: string }).message
          : e instanceof Error
            ? e.message
            : 'Access description could not be parsed.';
      setAiErr(msg);
    } finally {
      setAiBusy(false);
    }
  };

  const applyAiPreviewEdges = async () => {
    if (!campusId || !aiPreviewEdges || aiPreviewEdges.length === 0) return;
    setAiImportBusy(true);
    setAiErr(null);
    setAiImportMsg(null);
    try {
      const CHUNK = 450;
      for (let i = 0; i < aiPreviewEdges.length; i += CHUNK) {
        const batch = writeBatch(db);
        const slice = aiPreviewEdges.slice(i, i + CHUNK);
        for (const e of slice) {
          const edgeId = `${e.fromBuildingId}_${e.toBuildingId}`;
          batch.set(
            doc(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusAccessEdges, edgeId),
            {
              fromBuildingId: e.fromBuildingId,
              toBuildingId: e.toBuildingId,
              createdAt: serverTimestamp(),
            }
          );
        }
        await batch.commit();
      }
      setAiImportMsg(`Imported ${aiPreviewEdges.length} edges.`);
      setAiPreviewEdges(null);
      setAiRoutingText('');
    } catch (e: unknown) {
      setAiErr(e instanceof Error ? e.message : 'Failed to import edges');
    } finally {
      setAiImportBusy(false);
    }
  };

  const removeEdge = async (eid: string) => {
    if (!campusId) return;
    await deleteDoc(doc(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusAccessEdges, eid));
  };

  const toggleCampusLive = async () => {
    if (!campusId || !campus) return;
    await updateDoc(doc(db, COLLECTIONS.campuses, campusId), {
      isLive: !campus.isLive,
      updatedAt: serverTimestamp(),
    });
  };

  const saveCampusMeta = async () => {
    if (!campusId) return;
    const n = campusName.trim();
    const a = campusAddress.trim();
    if (!n || !a) {
      setErr('Campus name and address are required');
      return;
    }
    setSavingCampus(true);
    setErr(null);
    try {
      await updateDoc(doc(db, COLLECTIONS.campuses, campusId), {
        name: n,
        addressLine: a,
        updatedAt: serverTimestamp(),
      });
    } catch (e: unknown) {
      setErr(e instanceof Error ? e.message : 'Failed to save campus details');
    } finally {
      setSavingCampus(false);
    }
  };

  if (!campusId) {
    return <p className="text-muted-foreground">Invalid campus</p>;
  }

  return (
    <div className="mx-auto min-h-0 max-w-7xl space-y-6">
      <p>
        <Link
          href="/admin/campuses"
          className="text-sm text-muted-foreground hover:text-foreground"
        >
          ← Campuses
        </Link>
      </p>
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">
            {campus?.name ?? campusId}
          </h1>
          <p className="mt-1 text-sm text-muted-foreground">
            Keep campus metadata, buildings, and key-access graph organized in one place.
          </p>
        </div>
        <Button asChild variant="outline" size="sm" className="rounded-full shrink-0">
          <Link href={`/admin/campuses/${encodeURIComponent(campusId)}/around-campus`}>
            Around Campus
          </Link>
        </Button>
      </header>

      <section className="space-y-3 rounded-xl border border-border bg-card p-4">
        <h2 className="text-sm font-semibold text-foreground">Campus settings</h2>
        <div className="grid gap-3 sm:grid-cols-2">
          <div className="space-y-1.5">
            <Label>Campus name</Label>
            <Input value={campusName} onChange={(e) => setCampusName(e.target.value)} />
          </div>
          <div className="space-y-1.5">
            <Label>Campus address</Label>
            <Input
              value={campusAddress}
              onChange={(e) => setCampusAddress(e.target.value)}
              placeholder="123 College Ave, Springfield"
            />
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          {campus?.isLive ? (
            <span className="rounded-full bg-emerald-500/15 px-2 py-0.5 text-xs text-emerald-700">
              Live
            </span>
          ) : (
            <span className="rounded-full bg-muted px-2 py-0.5 text-xs text-muted-foreground">
              Draft
            </span>
          )}
          <Button
            type="button"
            size="sm"
            className="rounded-full btn-cta"
            onClick={() => void saveCampusMeta()}
            disabled={savingCampus}
          >
            {savingCampus ? 'Saving…' : 'Save campus'}
          </Button>
          <Button
            type="button"
            variant="outline"
            size="sm"
            className="rounded-full"
            onClick={() => void toggleCampusLive()}
          >
            {campus?.isLive ? 'Unpublish' : 'Go live'}
          </Button>
        </div>
      </section>

      {err && (
        <p className="rounded-lg border border-destructive/20 bg-destructive/10 px-3 py-2 text-sm text-destructive">
          {err}
        </p>
      )}

      <div className="grid gap-6 xl:grid-cols-[1.5fr_1fr]">
        <div className="space-y-6">
          <section className="space-y-3 rounded-xl border border-border bg-card p-4">
            <h2 className="text-sm font-semibold text-foreground">Add building</h2>
            <div className="grid gap-3 sm:grid-cols-2">
              <div className="space-y-1.5 sm:col-span-2">
                <Label>Map location</Label>
                <CampusMapLocationPicker
                  key={campusId}
                  lat={bLat}
                  lng={bLng}
                  onChange={(la, ln) => {
                    setBLat(la);
                    setBLng(ln);
                  }}
                  existingPins={existingBuildingPins}
                />
              </div>
              <div className="space-y-1.5 sm:col-span-2">
                <Label>Title</Label>
                <Input
                  value={bTitle}
                  onChange={(e) => setBTitle(e.target.value)}
                  placeholder="North Hall"
                />
              </div>
              <div className="space-y-1.5">
                <Label>Latitude</Label>
                <Input value={bLat} onChange={(e) => setBLat(e.target.value)} />
              </div>
              <div className="space-y-1.5">
                <Label>Longitude</Label>
                <Input value={bLng} onChange={(e) => setBLng(e.target.value)} />
              </div>
              <div className="space-y-1.5 sm:col-span-2">
                <Label>Street line (optional)</Label>
                <Input value={bStreet} onChange={(e) => setBStreet(e.target.value)} />
              </div>
            </div>
            <Button
              type="button"
              className="rounded-full btn-cta"
              onClick={() => void addBuilding()}
            >
              Add building
            </Button>
          </section>

          <section className="space-y-2">
            <h2 className="text-sm font-semibold text-foreground">Buildings</h2>
            <Input
              value={buildingSearch}
              onChange={(e) => setBuildingSearch(e.target.value)}
              placeholder="Search by id or title…"
              className="max-w-md"
            />
            <div className="overflow-x-auto rounded-xl border border-border">
              <table className="w-full min-w-[640px] text-left text-sm">
                <thead className="border-b border-border bg-muted/50">
                  <tr>
                    <th className="px-3 py-2 font-medium">Id</th>
                    <th className="px-3 py-2 font-medium">Title</th>
                    <th className="px-3 py-2 font-medium">Map</th>
                    <th className="px-3 py-2 font-medium">Active</th>
                    <th className="px-3 py-2" />
                  </tr>
                </thead>
                <tbody className="divide-y divide-border">
                  {filteredBuildings.map((b) => (
                    <tr key={b.id}>
                      <td className="px-3 py-2 font-mono text-xs">{b.id}</td>
                      <td className="px-3 py-2">{b.data.title}</td>
                      <td className="px-3 py-2 text-muted-foreground">
                        {b.data.map?.lat?.toFixed(4)}, {b.data.map?.lng?.toFixed(4)}
                      </td>
                      <td className="px-3 py-2">{b.data.isActive ? 'yes' : 'no'}</td>
                      <td className="px-3 py-2">
                        {b.data.isActive ? (
                          <Button
                            type="button"
                            variant="outline"
                            size="sm"
                            className="rounded-full text-destructive border-destructive/40 hover:bg-destructive/10"
                            onClick={() => void setBuildingActive(b.id, false)}
                          >
                            Deactivate
                          </Button>
                        ) : (
                          <Button
                            type="button"
                            size="sm"
                            className="rounded-full btn-cta"
                            onClick={() => void setBuildingActive(b.id, true)}
                          >
                            Activate
                          </Button>
                        )}
                      </td>
                    </tr>
                  ))}
                  {filteredBuildings.length === 0 && (
                    <tr>
                      <td colSpan={5} className="px-3 py-6 text-muted-foreground">
                        {buildings.length === 0
                          ? 'No buildings. Add one above.'
                          : 'No buildings match your search.'}
                      </td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>
          </section>
        </div>

        <section className="space-y-3 rounded-xl border border-border bg-card p-4">
          <div className="flex flex-wrap items-start justify-between gap-2">
            <div>
              <h2 className="text-sm font-semibold text-foreground">Key access edges</h2>
              <p className="mt-1 text-sm text-muted-foreground">
                Runner holding a key at <strong>From</strong> can also reach <strong>To</strong>.
                Edges compose transitively on the server.
              </p>
            </div>
            <Button
              type="button"
              variant="outline"
              size="sm"
              className="rounded-full shrink-0"
              asChild
            >
              <Link href={`/admin/campuses/${encodeURIComponent(campusId)}/access-graph`}>
                Access graph
              </Link>
            </Button>
          </div>

          <div className="space-y-2 rounded-lg border border-border bg-muted/30 p-3">
            <Label>Import routing with AI</Label>
            <textarea
              className="min-h-[120px] w-full rounded-md border border-border bg-background px-3 py-2 text-sm"
              placeholder="Paste building-to-building key routing notes…"
              value={aiRoutingText}
              onChange={(e) => setAiRoutingText(e.target.value)}
            />
            <div className="flex flex-wrap items-center gap-2">
              <Button
                type="button"
                size="sm"
                className="rounded-full btn-cta"
                disabled={aiBusy}
                onClick={() => void parseRoutingWithAi()}
              >
                {aiBusy ? 'Parsing…' : 'Parse with AI'}
              </Button>
              {aiPreviewEdges && aiPreviewEdges.length > 0 ? (
                <Button
                  type="button"
                  size="sm"
                  variant="secondary"
                  className="rounded-full"
                  disabled={aiImportBusy}
                  onClick={() => void applyAiPreviewEdges()}
                >
                  {aiImportBusy ? 'Importing…' : `Import ${aiPreviewEdges.length} edges`}
                </Button>
              ) : null}
              {aiImportMsg ? <span className="text-xs text-emerald-600">{aiImportMsg}</span> : null}
            </div>
            {aiErr ? <p className="text-xs text-destructive">{aiErr}</p> : null}
            {aiNotes ? <p className="text-xs text-muted-foreground">{aiNotes}</p> : null}
            {aiPreviewEdges && aiPreviewEdges.length > 0 ? (
              <div className="max-h-40 overflow-auto rounded-md border border-border bg-background text-xs">
                <table className="w-full text-left">
                  <thead className="sticky top-0 bg-muted/80">
                    <tr>
                      <th className="px-2 py-1 font-medium">From</th>
                      <th className="px-2 py-1 font-medium">To</th>
                    </tr>
                  </thead>
                  <tbody>
                    {aiPreviewEdges.slice(0, 80).map((e, i) => (
                      <tr
                        key={`${e.fromBuildingId}-${e.toBuildingId}-${i}`}
                        className="border-t border-border"
                      >
                        <td className="px-2 py-1 font-mono">{e.fromBuildingId}</td>
                        <td className="px-2 py-1 font-mono">{e.toBuildingId}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
                {aiPreviewEdges.length > 80 ? (
                  <p className="px-2 py-1 text-muted-foreground">
                    …and {aiPreviewEdges.length - 80} more
                  </p>
                ) : null}
              </div>
            ) : null}
          </div>

          <ul className="divide-y divide-border rounded-lg border border-border">
            {edges.map((e) => (
              <li key={e.id} className="flex items-center justify-between gap-2 px-3 py-2 text-sm">
                <span>
                  <code className="rounded bg-muted px-1">{e.data.fromBuildingId}</code>
                  <span className="mx-2 text-muted-foreground">→</span>
                  <code className="rounded bg-muted px-1">{e.data.toBuildingId}</code>
                </span>
                <Button
                  type="button"
                  variant="ghost"
                  size="sm"
                  onClick={() => void removeEdge(e.id)}
                >
                  Remove
                </Button>
              </li>
            ))}
            {edges.length === 0 && (
              <li className="px-3 py-4 text-muted-foreground">
                No edges yet — optional; add when you map key overlap.
              </li>
            )}
          </ul>
        </section>
      </div>
    </div>
  );
}
