'use client';

import Link from 'next/link';
import { useEffect, useState } from 'react';
import {
  collection,
  doc,
  onSnapshot,
  orderBy,
  query,
  serverTimestamp,
  getDoc,
  setDoc,
} from 'firebase/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import type { CampusDoc } from '@roomdrop/shared';
import { getDbClient } from '@/lib/firebaseClient';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
export default function AdminCampusesPage() {
  const [rows, setRows] = useState<Array<{ id: string; data: CampusDoc }>>([]);
  const [name, setName] = useState('');
  const [addressLine, setAddressLine] = useState('');
  const [msg, setMsg] = useState<string | null>(null);

  useEffect(() => {
    const q = query(collection(getDbClient(), COLLECTIONS.campuses), orderBy('sortIndex', 'asc'));
    return onSnapshot(q, (snap) => {
      const list: Array<{ id: string; data: CampusDoc }> = [];
      snap.forEach((d) => list.push({ id: d.id, data: d.data() as CampusDoc }));
      setRows(list);
    });
  }, []);

  async function addCampus() {
    setMsg(null);
    const n = name.trim();
    if (!n) {
      setMsg('Name is required');
      return;
    }
    const addr = addressLine.trim();
    if (!addr) {
      setMsg('Campus address is required');
      return;
    }
    const id = n
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/^-|-$/g, '');
    if (!id) {
      setMsg('Could not derive campus id from name');
      return;
    }
    try {
      const ref = doc(getDbClient(), COLLECTIONS.campuses, id);
      if ((await getDoc(ref)).exists()) {
        setMsg('A campus with this name already exists.');
        return;
      }
      await setDoc(ref, {
        name: n,
        slug: id,
        addressLine: addr,
        isLive: false,
        sortIndex: rows.length,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
      setName('');
      setAddressLine('');
      setMsg(`Created “${n}”.`);
    } catch (e: unknown) {
      setMsg(e instanceof Error ? e.message : 'Failed');
    }
  }

  return (
    <div className="mx-auto min-h-0 max-w-7xl space-y-6">
      <header>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">Campuses</h1>
        <p className="mt-1 text-sm text-muted-foreground">
          Live campuses and buildings power the iOS app catalog. Manage buildings and key-card
          access per campus.
        </p>
      </header>

      <section className="space-y-3 rounded-xl border border-border bg-card p-4">
        <h2 className="text-sm font-medium text-foreground">Add campus</h2>
        <div className="grid gap-3 sm:grid-cols-2">
          <div className="space-y-1.5 sm:col-span-2">
            <Label htmlFor="campus-name">Name</Label>
            <Input
              id="campus-name"
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="State University"
            />
          </div>
          <div className="space-y-1.5 sm:col-span-2">
            <Label htmlFor="campus-address">Campus address</Label>
            <Input
              id="campus-address"
              value={addressLine}
              onChange={(e) => setAddressLine(e.target.value)}
              placeholder="123 College Ave, Springfield"
            />
          </div>
        </div>
        <Button type="button" className="btn-cta rounded-full" onClick={() => void addCampus()}>
          Add campus
        </Button>
      </section>

      {msg && <p className="text-sm text-muted-foreground">{msg}</p>}

      <section className="space-y-2">
        <h2 className="text-sm font-medium uppercase tracking-wide text-muted-foreground">
          All campuses
        </h2>
        <ul className="divide-y divide-border rounded-xl border border-border bg-card">
          {rows.length === 0 && (
            <li className="px-4 py-6 text-sm text-muted-foreground">
              No campuses yet. Add one above.
            </li>
          )}
          {rows.map(({ id, data }) => (
            <li key={id} className="flex flex-wrap items-center justify-between gap-3 px-4 py-3">
              <div>
                <Link
                  href={`/admin/campuses/${id}`}
                  className="font-medium text-foreground underline-offset-4 hover:underline"
                >
                  {data.name}
                </Link>
                <p className="text-xs text-muted-foreground">
                  <code className="rounded bg-muted px-1">{id}</code>
                  {data.isLive ? (
                    <span className="ml-2 rounded-full bg-emerald-500/15 px-2 py-0.5 text-emerald-700">
                      Live
                    </span>
                  ) : (
                    <span className="ml-2 rounded-full bg-muted px-2 py-0.5">Draft</span>
                  )}
                </p>
                <p className="mt-1 text-xs text-muted-foreground">
                  {(data as CampusDoc & { addressLine?: string }).addressLine ?? 'Address not set'}
                </p>
              </div>
              <div className="flex items-center gap-2">
                <Button asChild size="sm" className="rounded-full btn-cta">
                  <Link href={`/admin/campuses/${id}`}>Manage</Link>
                </Button>
              </div>
            </li>
          ))}
        </ul>
      </section>
    </div>
  );
}
