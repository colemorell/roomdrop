'use client';

import Link from 'next/link';
import { useParams } from 'next/navigation';
import { useCallback, useEffect, useRef, useState } from 'react';
import {
  collection,
  deleteDoc,
  doc,
  onSnapshot,
  orderBy,
  query,
  serverTimestamp,
  writeBatch,
} from 'firebase/firestore';
import {
  DndContext,
  type DragEndEvent,
  KeyboardSensor,
  PointerSensor,
  closestCenter,
  useSensor,
  useSensors,
} from '@dnd-kit/core';
import {
  SortableContext,
  arrayMove,
  rectSortingStrategy,
  sortableKeyboardCoordinates,
  useSortable,
} from '@dnd-kit/sortable';
import { CSS } from '@dnd-kit/utilities';
import { COLLECTIONS } from '@roomdrop/shared';
import type { AroundCampusDoc } from '@roomdrop/shared';
import { getDbClient } from '@/lib/firebaseClient';
import { Button } from '@/components/ui/button';
import { GripVertical, Plus } from 'lucide-react';

interface PlaceRow {
  id: string;
  data: AroundCampusDoc;
}

function PlaceCardSkeleton() {
  return (
    <div className="animate-pulse overflow-hidden rounded-xl border border-border bg-card">
      <div className="h-40 bg-muted" />
      <div className="space-y-2 p-4">
        <div className="h-4 w-3/4 rounded bg-muted" />
        <div className="h-3 w-full rounded bg-muted" />
        <div className="mt-3 h-8 w-20 rounded-full bg-muted" />
      </div>
    </div>
  );
}

function SortablePlaceCard({
  id,
  data,
  campusId,
  reorderSaving,
}: {
  id: string;
  data: AroundCampusDoc;
  campusId: string;
  reorderSaving: boolean;
}) {
  const [imgLoaded, setImgLoaded] = useState(false);
  const [deleting, setDeleting] = useState(false);

  const { attributes, listeners, setNodeRef, transform, transition, isDragging } = useSortable({
    id,
    disabled: reorderSaving,
  });

  const style = {
    transform: CSS.Transform.toString(transform),
    transition,
    zIndex: isDragging ? 1 : 0,
  };

  async function handleDelete() {
    if (!confirm(`Delete "${data.title}"? This cannot be undone.`)) return;
    setDeleting(true);
    try {
      await deleteDoc(
        doc(getDbClient(), COLLECTIONS.campuses, campusId, COLLECTIONS.campusAroundCampus, id)
      );
    } catch {
      setDeleting(false);
    }
  }

  return (
    <div
      ref={setNodeRef}
      style={style}
      className={`overflow-hidden rounded-xl border border-border bg-card ${
        isDragging ? 'opacity-90 shadow-lg ring-2 ring-primary/30' : ''
      }`}
    >
      <div className="relative h-40 bg-muted">
        {data.imageUrl && (
          <img
            src={data.imageUrl}
            alt={data.title}
            className={`absolute inset-0 h-full w-full object-cover transition-opacity duration-500 ${imgLoaded ? 'opacity-100' : 'opacity-0'}`}
            onLoad={() => setImgLoaded(true)}
          />
        )}
        <span className="absolute right-2 top-2 rounded-full bg-white/50 px-2 py-0.5 text-xs font-semibold text-black">
          {data.published ? 'Published' : 'Draft'}
        </span>
        <button
          type="button"
          className="absolute left-2 top-2 flex size-9 cursor-grab touch-none items-center justify-center rounded-lg bg-black/40 text-white backdrop-blur-sm active:cursor-grabbing disabled:opacity-40"
          aria-label="Drag to reorder"
          disabled={reorderSaving}
          {...attributes}
          {...listeners}
        >
          <GripVertical className="size-5" />
        </button>
      </div>
      <div className="space-y-1.5 p-4">
        <p className="font-semibold leading-snug text-foreground">{data.title}</p>
        <p className="line-clamp-2 text-sm text-muted-foreground">{data.cardBody}</p>
        <p className="text-xs text-muted-foreground">
          sort {data.sortIndex ?? '—'} · {data.articleSections?.length ?? 0} section
          {data.articleSections?.length !== 1 ? 's' : ''}
          {data.placeName ? ` · search "${data.placeName}"` : ''}
        </p>
        <div className="flex gap-2 pt-1">
          <Button asChild size="sm" className="rounded-full btn-cta">
            <Link href={`/admin/campuses/${encodeURIComponent(campusId)}/around-campus/${id}`}>
              Edit
            </Link>
          </Button>
          <Button
            size="sm"
            variant="ghost"
            className="rounded-full text-destructive hover:text-destructive"
            onClick={handleDelete}
            disabled={deleting}
          >
            {deleting ? 'Deleting…' : 'Delete'}
          </Button>
        </div>
      </div>
    </div>
  );
}

export default function AroundCampusIndexPage() {
  const params = useParams();
  const campusId = typeof params?.campusId === 'string' ? params.campusId : '';

  const [rows, setRows] = useState<PlaceRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [reorderSaving, setReorderSaving] = useState(false);
  const [reorderErr, setReorderErr] = useState<string | null>(null);
  const rowsBeforeDragRef = useRef<PlaceRow[]>([]);

  useEffect(() => {
    if (!campusId) return;
    const q = query(
      collection(getDbClient(), COLLECTIONS.campuses, campusId, COLLECTIONS.campusAroundCampus),
      orderBy('sortIndex', 'asc')
    );
    return onSnapshot(q, (snap) => {
      const list: PlaceRow[] = [];
      snap.forEach((d) => list.push({ id: d.id, data: d.data() as AroundCampusDoc }));
      setRows(list);
      setLoading(false);
    });
  }, [campusId]);

  const sensors = useSensors(
    useSensor(PointerSensor, { activationConstraint: { distance: 8 } }),
    useSensor(KeyboardSensor, { coordinateGetter: sortableKeyboardCoordinates })
  );

  const persistOrder = useCallback(
    async (reordered: PlaceRow[]) => {
      const db = getDbClient();
      const batch = writeBatch(db);
      reordered.forEach((r, index) => {
        batch.update(
          doc(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusAroundCampus, r.id),
          { sortIndex: index, updatedAt: serverTimestamp() }
        );
      });
      await batch.commit();
    },
    [campusId]
  );

  const handleDragEnd = async (event: DragEndEvent) => {
    const { active, over } = event;
    setReorderErr(null);
    if (!over || active.id === over.id) return;

    const previous = rowsBeforeDragRef.current;
    const oldIndex = rows.findIndex((r) => r.id === active.id);
    const newIndex = rows.findIndex((r) => r.id === over.id);
    if (oldIndex < 0 || newIndex < 0) return;

    const reordered = arrayMove(rows, oldIndex, newIndex);
    setRows(reordered);
    setReorderSaving(true);
    try {
      await persistOrder(reordered);
    } catch (e: unknown) {
      setRows(previous.length ? previous : rows);
      setReorderErr(e instanceof Error ? e.message : 'Could not save order.');
    } finally {
      setReorderSaving(false);
    }
  };

  const handleDragStart = () => {
    rowsBeforeDragRef.current = rows;
  };

  if (!campusId) return <p className="text-muted-foreground">Invalid campus.</p>;

  return (
    <div className="mx-auto min-h-0 max-w-7xl space-y-6">
      <p>
        <Link
          href={`/admin/campuses/${encodeURIComponent(campusId)}`}
          className="text-sm text-muted-foreground hover:text-foreground"
        >
          ← Campus
        </Link>
      </p>

      <header className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">
            Around Campus
          </h1>
          <p className="mt-1 text-sm text-muted-foreground">
            Place recommendations shown in the iOS "Around Campus" feed for this campus.{' '}
            <span className="font-medium text-foreground">Drag the grip</span> to reorder — order
            saves automatically.
          </p>
        </div>
        <Button asChild className="rounded-full btn-cta">
          <Link href={`/admin/campuses/${encodeURIComponent(campusId)}/around-campus/new`}>
            <Plus className="mr-1.5 size-4" />
            Add place
          </Link>
        </Button>
      </header>

      {reorderErr && (
        <p className="rounded-lg border border-destructive/50 bg-destructive/10 px-3 py-2 text-sm text-destructive">
          {reorderErr}
        </p>
      )}
      {reorderSaving && <p className="text-xs text-muted-foreground">Saving order…</p>}

      {loading ? (
        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <PlaceCardSkeleton />
          <PlaceCardSkeleton />
          <PlaceCardSkeleton />
        </div>
      ) : rows.length === 0 ? (
        <div className="rounded-xl border border-border bg-card px-6 py-12 text-center">
          <p className="text-sm text-muted-foreground">
            No places yet.{' '}
            <Link
              href={`/admin/campuses/${encodeURIComponent(campusId)}/around-campus/new`}
              className="underline underline-offset-4"
            >
              Add the first one.
            </Link>
          </p>
        </div>
      ) : (
        <DndContext
          sensors={sensors}
          collisionDetection={closestCenter}
          onDragStart={handleDragStart}
          onDragEnd={(e) => void handleDragEnd(e)}
        >
          <SortableContext items={rows.map((r) => r.id)} strategy={rectSortingStrategy}>
            <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
              {rows.map(({ id, data }) => (
                <SortablePlaceCard
                  key={id}
                  id={id}
                  data={data}
                  campusId={campusId}
                  reorderSaving={reorderSaving}
                />
              ))}
            </div>
          </SortableContext>
        </DndContext>
      )}
    </div>
  );
}
