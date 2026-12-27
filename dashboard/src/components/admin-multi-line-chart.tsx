'use client';

type Series = {
  label: string;
  values: number[];
  color?: string;
};

type Props = {
  xLabels: string[];
  series: Series[];
  title: string;
  maxXTicks?: number;
  height?: number;
};

function niceCeil(n: number): number {
  if (!Number.isFinite(n) || n <= 0) return 1;
  const exp = Math.floor(Math.log10(n));
  const f = n / Math.pow(10, exp);
  const nf = f <= 1 ? 1 : f <= 2 ? 2 : f <= 5 ? 5 : 10;
  return nf * Math.pow(10, exp);
}

function pickLabelIndices(n: number, maxLabels: number): number[] {
  if (n <= 0) return [];
  if (n <= maxLabels) return Array.from({ length: n }, (_, i) => i);
  const out = new Set<number>([0, n - 1]);
  const inner = Math.max(0, maxLabels - 2);
  for (let k = 1; k <= inner; k++) {
    out.add(Math.round((k * (n - 1)) / (inner + 1)));
  }
  return [...out].sort((a, b) => a - b);
}

const DEFAULT_STROKES = ['hsl(var(--primary))', 'hsl(var(--muted-foreground))'] as const;

export function AdminMultiLineChart({
  xLabels,
  series,
  title,
  maxXTicks = 10,
  height = 260,
}: Props) {
  const w = 900;
  const h = height;
  const padL = 48;
  const padR = 16;
  const padT = 16;
  const padB = 40;
  const n = xLabels.length;
  if (n === 0 || series.length === 0) {
    return (
      <div className="flex h-52 items-center justify-center rounded-xl border border-border bg-muted/20 text-sm text-muted-foreground">
        No data in this range — adjust the time window or leave this page open to collect samples.
      </div>
    );
  }

  const len = Math.min(n, ...series.map((s) => s.values.length));
  const sliceLabels = xLabels.slice(-len);
  const sliceSeries = series.map((s) => ({ ...s, values: s.values.slice(-len) }));

  const rawMax = Math.max(0, ...sliceSeries.flatMap((s) => s.values));
  const yMax = niceCeil(rawMax);
  const plotH = h - padT - padB;
  const xStep = len > 1 ? (w - padL - padR) / (len - 1) : 0;
  const labelIdx = new Set(pickLabelIndices(len, maxXTicks));

  const linePath = (values: number[]) => {
    const pts = values.map((v, i) => {
      const x = padL + i * xStep;
      const clamped = Math.min(Math.max(0, v), yMax);
      const y = padT + (1 - clamped / yMax) * plotH;
      return { x, y };
    });
    return pts.map((p, i) => `${i === 0 ? 'M' : 'L'}${p.x},${p.y}`).join(' ');
  };

  const gridLines = 5;
  const gridYs = Array.from({ length: gridLines }, (_, i) => padT + (i / (gridLines - 1)) * plotH);

  return (
    <div className="w-full overflow-x-auto rounded-xl border border-border/80 bg-muted/10">
      <svg
        viewBox={`0 0 ${w} ${h}`}
        className="min-h-[200px] w-full min-w-[320px]"
        role="img"
        aria-label={title}
      >
        <title>{title}</title>
        {gridYs.map((gy, i) => (
          <line
            key={i}
            x1={padL}
            y1={gy}
            x2={w - padR}
            y2={gy}
            stroke="currentColor"
            className="text-border"
            strokeWidth={1}
            opacity={i === gridLines - 1 ? 0.5 : 0.1}
          />
        ))}
        <line
          x1={padL}
          y1={padT}
          x2={padL}
          y2={h - padB}
          stroke="currentColor"
          className="text-border"
          opacity={0.35}
          strokeWidth={1}
        />
        {Array.from({ length: gridLines }, (_, i) => {
          const t = i / (gridLines - 1);
          const val = Math.round(yMax * (1 - t));
          const gy = padT + t * plotH;
          return (
            <text
              key={i}
              x={padL - 8}
              y={gy + 4}
              textAnchor="end"
              className="fill-muted-foreground text-[10px] tabular-nums"
            >
              {val}
            </text>
          );
        })}
        {sliceSeries.map((s, si) => (
          <path
            key={s.label}
            d={linePath(s.values)}
            fill="none"
            strokeWidth={si === 0 ? 2.5 : 2}
            stroke={s.color ?? DEFAULT_STROKES[si % DEFAULT_STROKES.length]}
            strokeLinejoin="round"
            strokeLinecap="round"
            opacity={si === 0 ? 1 : 0.92}
          />
        ))}
        {sliceLabels.map((label, i) => {
          if (!labelIdx.has(i)) return null;
          const x = padL + i * xStep;
          return (
            <text
              key={`${label}-${i}`}
              x={x}
              y={h - 12}
              textAnchor="middle"
              className="fill-muted-foreground text-[9px]"
            >
              {label}
            </text>
          );
        })}
      </svg>
      <div className="flex flex-wrap gap-x-5 gap-y-2 border-t border-border/60 px-3 py-2.5 text-xs">
        {sliceSeries.map((s, si) => (
          <span key={s.label} className="inline-flex items-center gap-1.5">
            <span
              className="inline-block size-2.5 shrink-0 rounded-full border border-border/60"
              style={{ backgroundColor: s.color ?? DEFAULT_STROKES[si % DEFAULT_STROKES.length] }}
            />
            <span className="text-muted-foreground">{s.label}</span>
          </span>
        ))}
      </div>
    </div>
  );
}
