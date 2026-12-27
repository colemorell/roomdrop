export function computeAccessibleBuildingIds(
  heldKeyBuildingIds: readonly string[],
  edges: ReadonlyArray<{ fromBuildingId: string; toBuildingId: string }>
): Set<string> {
  const accessible = new Set<string>(heldKeyBuildingIds.filter(Boolean));
  if (accessible.size === 0) return accessible;

  const adj = new Map<string, string[]>();
  for (const e of edges) {
    const from = e.fromBuildingId;
    const to = e.toBuildingId;
    if (!from || !to) continue;
    const list = adj.get(from);
    if (list) list.push(to);
    else adj.set(from, [to]);
  }

  const queue = [...accessible];
  let qi = 0;
  while (qi < queue.length) {
    const cur = queue[qi++]!;
    const next = adj.get(cur);
    if (!next) continue;
    for (const t of next) {
      if (!accessible.has(t)) {
        accessible.add(t);
        queue.push(t);
      }
    }
  }
  return accessible;
}
