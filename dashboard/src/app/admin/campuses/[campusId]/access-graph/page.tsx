'use client';

import Link from 'next/link';
import { useParams } from 'next/navigation';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  Background,
  BaseEdge,
  Controls,
  EdgeLabelRenderer,
  MarkerType,
  MiniMap,
  Panel,
  Position,
  ReactFlow,
  ReactFlowProvider,
  addEdge,
  getBezierPath,
  useEdgesState,
  useNodesState,
  useReactFlow,
  type Connection,
  type EdgeProps,
  type Node,
  type NodeProps,
} from '@xyflow/react';
import '@xyflow/react/dist/style.css';
import {
  collection,
  deleteDoc,
  doc,
  onSnapshot,
  serverTimestamp,
  setDoc,
  updateDoc,
} from 'firebase/firestore';
import { COLLECTIONS } from '@roomdrop/shared';
import type { AccessEdgeDoc, BuildingDoc, GraphLabelDoc, GraphLayoutDoc } from '@roomdrop/shared';
import { getDbClient } from '@/lib/firebaseClient';

function FitView({ trigger }: { trigger: number }) {
  const { fitView } = useReactFlow();
  const isFirst = useRef(true);
  useEffect(() => {
    if (!isFirst.current) return;
    isFirst.current = false;
    const t = window.setTimeout(() => void fitView({ padding: 0.2, duration: 200 }), 80);
    return () => window.clearTimeout(t);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [trigger]);
  return null;
}

type DeletableEdgeData = Record<string, unknown> & { onDelete: (id: string) => void };

function DeletableEdge({
  id,
  sourceX,
  sourceY,
  targetX,
  targetY,
  sourcePosition,
  targetPosition,
  markerEnd,
  style,
  selected,
  data,
}: EdgeProps) {
  const [hovered, setHovered] = useState(false);
  const [edgePath, labelX, labelY] = getBezierPath({
    sourceX,
    sourceY,
    sourcePosition,
    targetX,
    targetY,
    targetPosition,
  });
  const onDelete = (data as DeletableEdgeData | undefined)?.onDelete;

  return (
    <>
      <path
        d={edgePath}
        fill="none"
        strokeWidth={16}
        stroke="transparent"
        onMouseEnter={() => setHovered(true)}
        onMouseLeave={() => setHovered(false)}
      />
      <BaseEdge id={id} path={edgePath} markerEnd={markerEnd} style={style} />
      <EdgeLabelRenderer>
        <div
          style={{ transform: `translate(-50%,-50%) translate(${labelX}px,${labelY}px)` }}
          className="nodrag nopan pointer-events-auto absolute"
          onMouseEnter={() => setHovered(true)}
          onMouseLeave={() => setHovered(false)}
        >
          {(hovered || selected) && onDelete && (
            <button
              onClick={() => onDelete(id)}
              className="flex h-5 w-5 items-center justify-center rounded-full border border-border bg-background text-xs text-destructive shadow hover:bg-destructive hover:text-white"
              title="Remove edge"
            >
              ×
            </button>
          )}
        </div>
      </EdgeLabelRenderer>
    </>
  );
}

type LabelNodeData = Record<string, unknown> & {
  text: string;
  onTextChange: (id: string, text: string) => void;
  onDelete: (id: string) => void;
};

function LabelNode({ id, data, selected }: NodeProps) {
  const d = data as LabelNodeData;
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState(d.text);
  const inputRef = useRef<HTMLTextAreaElement>(null);

  useEffect(() => {
    if (!editing) setDraft(d.text);
  }, [d.text, editing]);

  const commit = () => {
    setEditing(false);
    const trimmed = draft.trim();
    if (trimmed !== d.text) d.onTextChange(id, trimmed || 'Label');
  };

  return (
    <div
      className={`group relative min-w-[80px] rounded-lg border px-3 py-1.5 text-sm font-medium shadow-sm
        ${selected ? 'border-primary bg-primary/10' : 'border-border bg-background/90'}`}
      onDoubleClick={() => {
        setEditing(true);
        setTimeout(() => inputRef.current?.focus(), 0);
      }}
    >
      {editing ? (
        <textarea
          ref={inputRef}
          className="nodrag w-full resize-none bg-transparent text-sm outline-none"
          rows={2}
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          onBlur={commit}
          onKeyDown={(e) => {
            if (e.key === 'Enter' && !e.shiftKey) {
              e.preventDefault();
              commit();
            }
          }}
        />
      ) : (
        <span className="whitespace-pre-wrap">{d.text}</span>
      )}
      <button
        onClick={() => d.onDelete(id)}
        className="absolute -right-2 -top-2 hidden h-4 w-4 items-center justify-center rounded-full border border-border bg-background text-[10px] text-destructive shadow group-hover:flex"
        title="Remove label"
      >
        ×
      </button>
    </div>
  );
}

const edgeTypes = { deletable: DeletableEdge };
const nodeTypes = { label: LabelNode };

function AccessGraphCanvas({
  campusId,
  buildings,
  edges,
  savedPositions,
  labels,
}: {
  campusId: string;
  buildings: Array<{ id: string; data: BuildingDoc }>;
  edges: Array<{ id: string; data: AccessEdgeDoc }>;
  savedPositions: Record<string, { x: number; y: number }>;
  labels: Array<{ id: string; data: GraphLabelDoc }>;
}) {
  const db = getDbClient();

  const deleteEdge = useCallback(
    async (edgeId: string) => {
      await deleteDoc(
        doc(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusAccessEdges, edgeId)
      );
    },
    [db, campusId]
  );

  const deleteLabel = useCallback(
    async (labelId: string) => {
      await deleteDoc(
        doc(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusGraphLabels, labelId)
      );
    },
    [db, campusId]
  );

  const updateLabelText = useCallback(
    async (labelId: string, text: string) => {
      await updateDoc(
        doc(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusGraphLabels, labelId),
        {
          text,
          updatedAt: serverTimestamp(),
        }
      );
    },
    [db, campusId]
  );

  const buildingNodes = useMemo(() => {
    const cols = Math.max(2, Math.ceil(Math.sqrt(Math.max(1, buildings.length))));
    return buildings.map((b, i) => {
      const saved = savedPositions[b.id];
      return {
        id: b.id,
        position: saved ?? { x: (i % cols) * 240, y: Math.floor(i / cols) * 140 },
        data: { label: b.data.title?.trim() || b.id },
        sourcePosition: Position.Right,
        targetPosition: Position.Left,
      };
    });
  }, [buildings, savedPositions]);

  const labelNodes = useMemo(
    () =>
      labels.map((l) => ({
        id: l.id,
        type: 'label',
        position: savedPositions[l.id] ?? { x: l.data.x, y: l.data.y },
        data: {
          text: l.data.text,
          onTextChange: (id: string, text: string) => void updateLabelText(id, text),
          onDelete: (id: string) => void deleteLabel(id),
        },
      })),
    [labels, savedPositions, updateLabelText, deleteLabel]
  );

  const allNodes = useMemo(() => [...buildingNodes, ...labelNodes], [buildingNodes, labelNodes]);

  const graphEdges = useMemo(
    () =>
      edges.map((e) => ({
        id: e.id,
        source: e.data.fromBuildingId,
        target: e.data.toBuildingId,
        type: 'deletable',
        markerEnd: { type: MarkerType.ArrowClosed, width: 18, height: 18 },
        style: { strokeWidth: 1.5 },
        data: { onDelete: deleteEdge },
      })),
    [edges, deleteEdge]
  );

  const [nodes, setNodes, onNodesChange] = useNodesState(allNodes);
  const [rfEdges, setEdges, onEdgesChange] = useEdgesState(graphEdges);

  useEffect(() => {
    setNodes((prev) => {
      if (prev.length === 0) return allNodes;
      const prevById = new Map(prev.map((n) => [n.id, n]));
      return allNodes.map((n) => {
        const existing = prevById.get(n.id);
        return existing ? { ...n, position: existing.position } : n;
      });
    });
  }, [allNodes, setNodes]);
  useEffect(() => {
    setEdges(graphEdges);
  }, [graphEdges, setEdges]);

  const savePositions = useCallback(
    async (changed: Node[]) => {
      if (changed.length === 0) return;
      const layoutRef = doc(
        db,
        COLLECTIONS.campuses,
        campusId,
        COLLECTIONS.campusGraphLayout,
        'layout'
      );
      const fieldUpdates: Record<string, unknown> = { updatedAt: serverTimestamp() };
      for (const n of changed) {
        fieldUpdates[`positions.${n.id}`] = {
          x: Math.round(n.position.x),
          y: Math.round(n.position.y),
        };
      }
      try {
        await updateDoc(layoutRef, fieldUpdates);
      } catch (e: unknown) {
        if ((e as { code?: string })?.code === 'not-found') {
          const positions: Record<string, { x: number; y: number }> = {};
          for (const n of changed) {
            positions[n.id] = { x: Math.round(n.position.x), y: Math.round(n.position.y) };
          }
          await setDoc(layoutRef, { positions, updatedAt: serverTimestamp() });
        } else {
          throw e;
        }
      }
    },
    [db, campusId]
  );

  const onConnect = useCallback(
    async (connection: Connection) => {
      if (!connection.source || !connection.target) return;
      const edgeId = `${connection.source}_${connection.target}`;
      setEdges((eds) =>
        addEdge(
          {
            ...connection,
            id: edgeId,
            type: 'deletable',
            markerEnd: { type: MarkerType.ArrowClosed, width: 18, height: 18 },
            style: { strokeWidth: 1.5 },
            data: { onDelete: deleteEdge },
          },
          eds
        )
      );
      await setDoc(doc(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusAccessEdges, edgeId), {
        fromBuildingId: connection.source,
        toBuildingId: connection.target,
        createdAt: serverTimestamp(),
      });
    },
    [db, campusId, setEdges, deleteEdge]
  );

  const { screenToFlowPosition } = useReactFlow();

  const addLabel = useCallback(async () => {
    const center = screenToFlowPosition({ x: window.innerWidth / 2, y: window.innerHeight / 2 });
    const newDoc = doc(
      collection(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusGraphLabels)
    );
    await setDoc(newDoc, {
      text: 'Label',
      x: Math.round(center.x),
      y: Math.round(center.y),
      createdAt: serverTimestamp(),
    });
  }, [db, campusId, screenToFlowPosition]);

  return (
    <div className="h-[min(720px,calc(100vh-220px))] w-full rounded-xl border border-border bg-card">
      <ReactFlow
        nodes={nodes}
        edges={rfEdges}
        nodeTypes={nodeTypes}
        edgeTypes={edgeTypes}
        onNodesChange={onNodesChange}
        onEdgesChange={onEdgesChange}
        onConnect={(c) => void onConnect(c)}
        onNodeDragStop={(_e, _n, changed) => void savePositions(changed)}
        fitView
        proOptions={{ hideAttribution: true }}
        minZoom={0.2}
        maxZoom={1.8}
      >
        <Background gap={16} size={1} />
        <Controls />
        <MiniMap pannable zoomable className="!bg-muted" />
        <Panel position="top-left">
          <button
            onClick={() => void addLabel()}
            className="rounded-full border border-border bg-background px-3 py-1.5 text-xs font-medium shadow hover:bg-muted"
            title="Add a text label to the canvas"
          >
            + Label
          </button>
        </Panel>
        <FitView trigger={buildings.length} />
      </ReactFlow>
    </div>
  );
}

function AccessGraphPageInner({ campusId }: { campusId: string }) {
  const [buildings, setBuildings] = useState<Array<{ id: string; data: BuildingDoc }>>([]);
  const [edges, setEdges] = useState<Array<{ id: string; data: AccessEdgeDoc }>>([]);
  const [savedPositions, setSavedPositions] = useState<Record<string, { x: number; y: number }>>(
    {}
  );
  const [positionsReady, setPositionsReady] = useState(false);
  const [labels, setLabels] = useState<Array<{ id: string; data: GraphLabelDoc }>>([]);

  useEffect(() => {
    if (!campusId) return;
    const db = getDbClient();

    const unsubB = onSnapshot(
      collection(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusBuildings),
      (snap) => {
        const rows: Array<{ id: string; data: BuildingDoc }> = [];
        snap.forEach((d) => rows.push({ id: d.id, data: d.data() as BuildingDoc }));
        setBuildings(rows);
      }
    );
    const unsubE = onSnapshot(
      collection(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusAccessEdges),
      (snap) => {
        const rows: Array<{ id: string; data: AccessEdgeDoc }> = [];
        snap.forEach((d) => rows.push({ id: d.id, data: d.data() as AccessEdgeDoc }));
        setEdges(rows);
      }
    );
    const unsubL = onSnapshot(
      doc(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusGraphLayout, 'layout'),
      (snap) => {
        const raw = snap.exists() ? (snap.data() as GraphLayoutDoc) : null;
        setSavedPositions(raw?.positions ?? {});
        setPositionsReady(true);
      },
      () => {
        setSavedPositions({});
        setPositionsReady(true);
      }
    );
    const unsubLbl = onSnapshot(
      collection(db, COLLECTIONS.campuses, campusId, COLLECTIONS.campusGraphLabels),
      (snap) => {
        const rows: Array<{ id: string; data: GraphLabelDoc }> = [];
        snap.forEach((d) => rows.push({ id: d.id, data: d.data() as GraphLabelDoc }));
        setLabels(rows);
      }
    );

    return () => {
      unsubB();
      unsubE();
      unsubL();
      unsubLbl();
    };
  }, [campusId]);

  return (
    <div className="mx-auto min-h-0 max-w-7xl space-y-4">
      <p>
        <Link
          href={`/admin/campuses/${encodeURIComponent(campusId)}`}
          className="text-sm text-muted-foreground hover:text-foreground"
        >
          ← Campus
        </Link>
      </p>
      <header>
        <h1 className="text-xl font-bold tracking-tight text-foreground sm:text-2xl">
          Access graph
        </h1>
        <p className="mt-1 text-sm text-muted-foreground">
          Drag nodes to arrange — positions are saved. Drag from a node's right handle to connect.
          Hover an arrow to remove it. Use <strong>+ Label</strong> to place free text anywhere.
        </p>
      </header>
      {buildings.length === 0 ? (
        <p className="rounded-xl border border-border bg-card p-4 text-sm text-muted-foreground">
          No buildings yet. Add buildings on the campus page first.
        </p>
      ) : !positionsReady ? (
        <p className="rounded-xl border border-border bg-card p-4 text-sm text-muted-foreground">
          Loading…
        </p>
      ) : (
        <ReactFlowProvider>
          <AccessGraphCanvas
            campusId={campusId}
            buildings={buildings}
            edges={edges}
            savedPositions={savedPositions}
            labels={labels}
          />
        </ReactFlowProvider>
      )}
    </div>
  );
}

export default function AccessGraphPage() {
  const params = useParams();
  const campusId = typeof params?.campusId === 'string' ? params.campusId : '';
  if (!campusId) return <p className="text-muted-foreground">Invalid campus</p>;
  return <AccessGraphPageInner campusId={campusId} />;
}
