'use client';

import { useState } from 'react';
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
 * Sales per day as thin green bars on one baseline (v11). Pure SVG, no
 * chart library. Tap or hover a day to read its number; the tallest day is
 * labelled so the chart reads without touching it.
 */
export default function BarChart({
  bars,
  height = 160,
  compact = false,
  title,
}: {
  bars: Bar[];
  height?: number;
  /** Small version inside a branch block: no axis labels, no tooltip box. */
  compact?: boolean;
  title: string;
}) {
  const [hover, setHover] = useState<number | null>(null);
  const n = bars.length;
  if (!n) return null;
  const max = Math.max(...bars.map((b) => b.value), 0);
  const top = max > 0 ? niceCeil(max) : 1;
  const W = 100; // the SVG stretches to the width; x is in percent
  const slot = W / n;
  const gap = Math.min(slot * 0.35, 1.2);
  const bw = slot - gap;
  const peak = max > 0 ? bars.findIndex((b) => b.value === max) : -1;
  const shown = hover ?? null;
  const labelEvery = Math.ceil(n / 7);

  return (
    <figure className="select-none" aria-label={title}>
      {!compact && (
        <div className="mb-1 flex h-10 items-end justify-between gap-2 text-sm">
          {shown !== null ? (
            <p>
              <span className="text-slate-500">{bars[shown].label}</span>{' '}
              <span className="font-bold tabular-nums">{baht(bars[shown].value)}</span>
              {bars[shown].note && <span className="block text-xs text-slate-500">{bars[shown].note}</span>}
            </p>
          ) : (
            <p className="text-slate-500">แตะแท่งเพื่อดูยอดของวันนั้น</p>
          )}
          <p className="shrink-0 text-xs text-slate-400 tabular-nums">สูงสุด {baht(top)}</p>
        </div>
      )}
      <div className="relative" style={{ height }} onMouseLeave={() => setHover(null)}>
        {!compact && (
          <div className="pointer-events-none absolute inset-0">
            <div className="absolute inset-x-0 top-0 border-t border-dashed border-line" />
            <div className="absolute inset-x-0 top-1/2 border-t border-dashed border-line" />
          </div>
        )}
        <svg viewBox={`0 0 ${W} 100`} preserveAspectRatio="none" className="absolute inset-0 h-full w-full overflow-visible">
          {bars.map((b, i) => {
            const h = b.value > 0 ? Math.max((b.value / top) * 100, 1.5) : 0;
            const on = shown === i;
            return (
              <rect
                key={b.key}
                x={i * slot + gap / 2}
                y={100 - h}
                width={bw}
                height={h}
                className={on ? 'fill-brand-dark' : shown !== null ? 'fill-brand/45' : 'fill-brand'}
              />
            );
          })}
        </svg>
        {/* hit areas: the whole column, wider than the bar (not on the small chart, which sits inside a link) */}
        {!compact && (
        <div className="absolute inset-0 flex">
          {bars.map((b, i) => (
            <button
              key={b.key}
              type="button"
              aria-label={`${b.label} ${baht(b.value)}`}
              className="h-full flex-1 outline-none"
              onMouseEnter={() => setHover(i)}
              onFocus={() => setHover(i)}
              onClick={() => setHover(i === hover ? null : i)}
            />
          ))}
        </div>
        )}
        {compact && peak >= 0 && (
          <span
            className="pointer-events-none absolute -top-4 text-[10px] font-semibold text-slate-600 tabular-nums"
            style={{ left: `${Math.min(Math.max((peak + 0.5) * slot, 8), 92)}%`, transform: 'translateX(-50%)' }}
          >
            {short(max)}
          </span>
        )}
      </div>
      <div className="mt-1 flex border-t border-slate-300 text-[11px] text-slate-500">
        {bars.map((b, i) => (
          <span key={b.key} className="flex-1 truncate pt-1 text-center">
            {i % labelEvery === 0 || i === n - 1 ? b.short : ''}
          </span>
        ))}
      </div>
      <figcaption className="sr-only">
        {title}: {bars.map((b) => `${b.label} ${baht(b.value)}`).join(', ')}
      </figcaption>
    </figure>
  );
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
