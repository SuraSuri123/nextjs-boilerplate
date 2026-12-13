'use client';

import { useId, useState } from 'react';
import { addDays, baht, dayLabel } from '@/lib/format';
import type { SummaryRow } from '@/types/database';

export type Bar = { key: string; label: string; short: string; value: number; note?: string };

/** `days` Thai days from `from`, oldest first, with the sales of each (0 when none). */
export function dayBars(rows: SummaryRow[], from: string, days: number): Bar[] {
  const by = new Map(rows.map((r) => [r.period.slice(0, 10), r]));
  return Array.from({ length: days }, (_, i) => {
    const d = addDays(from, i);
    const r = by.get(d);
    return {
      key: d,
      label: dayLabel(d),
      short: String(Number(d.slice(8))),
      value: Math.max(0, r?.revenue ?? 0),
      note: r ? `${r.bills} บิล · กำไร ${baht(r.profit)}` : 'ไม่มียอดขาย',
    };
  });
}


/**
 * Sales per day as a smooth green line over a soft fill (v11). Pure SVG, no
 * chart library. Hover or tap anywhere to read a day; the best day is
 * labelled so the chart reads without touching it.
 */
export default function LineChart({
  bars,
  height = 160,
  compact = false,
  title,
}: {
  bars: Bar[];
  height?: number;
  /** Small version inside a branch block: no axis, no hover (it sits inside a link). */
  compact?: boolean;
  title: string;
}) {
  const [hover, setHover] = useState<number | null>(null);
  const gid = useId().replace(/:/g, '');
  const n = bars.length;
  if (!n) return null;
  const max = Math.max(...bars.map((b) => b.value), 0);
  const top = max > 0 ? niceCeil(max) : 1;
  // points in a 100 x 100 box; the SVG stretches, strokes keep their width
  const pad = n > 1 ? 0 : 50;
  const xs = bars.map((_, i) => (n > 1 ? (i / (n - 1)) * 100 : pad));
  const ys = bars.map((b) => 100 - (Math.max(b.value, 0) / top) * 100);
  const line = smooth(xs, ys);
  const area = `${line} L ${xs[n - 1]} 100 L ${xs[0]} 100 Z`;
  const peak = max > 0 ? bars.findIndex((b) => b.value === max) : -1;
  const last = n - 1;
  const labelEvery = Math.ceil(n / 7);
  const pick = (clientX: number, el: HTMLElement) => {
    const r = el.getBoundingClientRect();
    const t = Math.min(Math.max((clientX - r.left) / r.width, 0), 1);
    setHover(Math.round(t * (n - 1)));
  };
  const dot = (i: number, big: boolean) => (
    <span
      key={`d${i}`}
      className={`pointer-events-none absolute -translate-x-1/2 -translate-y-1/2 rounded-full border-2 border-white bg-brand ${
        big ? 'h-3.5 w-3.5' : 'h-2.5 w-2.5'
      }`}
      style={{ left: `${xs[i]}%`, top: `${ys[i]}%` }}
    />
  );

  return (
    <figure className="select-none" aria-label={title}>
      {!compact && (
        <div className="mb-2 flex h-10 items-end justify-between gap-2 text-sm">
          {hover !== null ? (
            <p>
              <span className="text-slate-500">{bars[hover].label}</span>{' '}
              <span className="font-bold tabular-nums">{baht(bars[hover].value)}</span>
              {bars[hover].note && <span className="block text-xs text-slate-500">{bars[hover].note}</span>}
            </p>
          ) : (
            <p className="text-slate-500">แตะหรือเลื่อนบนกราฟเพื่อดูยอดแต่ละวัน</p>
          )}
          <p className="shrink-0 text-xs text-slate-400 tabular-nums">สูงสุด {baht(top)}</p>
        </div>
      )}
      <div
        className={`relative ${compact ? '' : 'touch-pan-y'}`}
        style={{ height }}
        onMouseMove={compact ? undefined : (e) => pick(e.clientX, e.currentTarget)}
        onMouseLeave={compact ? undefined : () => setHover(null)}
        onTouchStart={compact ? undefined : (e) => pick(e.touches[0].clientX, e.currentTarget)}
        onTouchMove={compact ? undefined : (e) => pick(e.touches[0].clientX, e.currentTarget)}
      >
        {!compact && (
          <div className="pointer-events-none absolute inset-0">
            <div className="absolute inset-x-0 top-0 border-t border-dashed border-line" />
            <div className="absolute inset-x-0 top-1/2 border-t border-dashed border-line" />
          </div>
        )}
        <svg viewBox="0 0 100 100" preserveAspectRatio="none" className="absolute inset-0 h-full w-full overflow-visible">
          <defs>
            <linearGradient id={gid} x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stopColor="var(--color-brand)" stopOpacity="0.28" />
              <stop offset="100%" stopColor="var(--color-brand)" stopOpacity="0" />
            </linearGradient>
          </defs>
          {n > 1 && <path d={area} fill={`url(#${gid})`} />}
          {n > 1 && (
            <path
              d={line}
              fill="none"
              stroke="var(--color-brand)"
              strokeWidth={compact ? 2 : 2.5}
              strokeLinejoin="round"
              strokeLinecap="round"
              vectorEffect="non-scaling-stroke"
            />
          )}
          {hover !== null && (
            <line
              x1={xs[hover]}
              x2={xs[hover]}
              y1={0}
              y2={100}
              stroke="var(--color-ink)"
              strokeOpacity="0.25"
              strokeWidth={1}
              vectorEffect="non-scaling-stroke"
            />
          )}
        </svg>
        {/* round dots on top of the stretched SVG, so they stay round */}
        {hover !== null ? dot(hover, true) : dot(last, false)}
        {compact && peak >= 0 && (
          <span
            className="pointer-events-none absolute -translate-y-full pb-1 text-[10px] font-semibold text-slate-600 tabular-nums"
            style={{
              left: `${Math.min(Math.max(xs[peak], 8), 92)}%`,
              top: `${ys[peak]}%`,
              transform: 'translate(-50%, -100%)',
            }}
          >
            {short(max)}
          </span>
        )}
        {/* keyboard: one stop per day */}
        {!compact && (
          <div className="absolute inset-0 flex opacity-0">
            {bars.map((b, i) => (
              <button
                key={b.key}
                type="button"
                aria-label={`${b.label} ${baht(b.value)}`}
                className="h-full flex-1"
                onFocus={() => setHover(i)}
                onClick={() => setHover(i)}
              />
            ))}
          </div>
        )}
      </div>
      <div className="mt-1 flex justify-between border-t border-slate-300 pt-1 text-[11px] text-slate-500">
        {bars.map((b, i) =>
          i % labelEvery === 0 || i === last ? (
            <span key={b.key} className="w-0 whitespace-nowrap text-center" style={{ flex: '0 0 0', display: 'flex', justifyContent: 'center' }}>
              {b.short}
            </span>
          ) : (
            <span key={b.key} style={{ flex: '0 0 0' }} />
          )
        )}
      </div>
      <figcaption className="sr-only">
        {title}: {bars.map((b) => `${b.label} ${baht(b.value)}`).join(', ')}
      </figcaption>
    </figure>
  );
}

/** A smooth path through the points (monotone, so it never overshoots below zero). */
function smooth(xs: number[], ys: number[]) {
  const n = xs.length;
  if (n < 2) return `M ${xs[0]} ${ys[0]}`;
  const d: number[] = [];
  const m: number[] = [];
  for (let i = 0; i < n - 1; i++) d.push((ys[i + 1] - ys[i]) / (xs[i + 1] - xs[i]));
  m.push(d[0]);
  for (let i = 1; i < n - 1; i++) m.push(d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2);
  m.push(d[n - 2]);
  for (let i = 0; i < n - 1; i++) {
    if (d[i] === 0) {
      m[i] = 0;
      m[i + 1] = 0;
      continue;
    }
    const a = m[i] / d[i];
    const b = m[i + 1] / d[i];
    const h = a * a + b * b;
    if (h > 9) {
      const t = 3 / Math.sqrt(h);
      m[i] = t * a * d[i];
      m[i + 1] = t * b * d[i];
    }
  }
  let p = `M ${xs[0]} ${ys[0]}`;
  for (let i = 0; i < n - 1; i++) {
    const dx = (xs[i + 1] - xs[i]) / 3;
    p += ` C ${xs[i] + dx} ${ys[i] + m[i] * dx} ${xs[i + 1] - dx} ${ys[i + 1] - m[i + 1] * dx} ${xs[i + 1]} ${ys[i + 1]}`;
  }
  return p;
}

/** A round number just above v, for the top of the chart. */
function niceCeil(v: number) {
  const p = 10 ** Math.floor(Math.log10(v));
  for (const m of [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]) if (m * p >= v) return m * p;
  return 10 * p;
}

/** ฿1.2k style, for the label on a small chart. */
function short(v: number) {
  if (v >= 1_000_000) return `฿${(v / 1_000_000).toFixed(1)}M`;
  if (v >= 1000) return `฿${(v / 1000).toFixed(v >= 10_000 ? 0 : 1)}k`;
  return `฿${Math.round(v)}`;
}
