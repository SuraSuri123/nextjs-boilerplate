'use client';

import { useState } from 'react';
import { baht } from '@/lib/format';

export type ChartPoint = { key: string; label: string; short: string; value: number };

const compact = new Intl.NumberFormat('th-TH', { notation: 'compact', maximumFractionDigits: 1 });

/**
 * Sales per day or month as bars (v11). One series, so no legend: the title
 * says what it is. Bars grow from the baseline with 4px rounded tops and a
 * 2px gap; touching or hovering a bar shows its day and amount. A refund
 * larger than the day's sales draws nothing below the line (shown as 0).
 */
export default function SalesChart({ points, height = 168 }: { points: ChartPoint[]; height?: number }) {
  const [hover, setHover] = useState<number | null>(null);
  const max = Math.max(0, ...points.map((p) => p.value));
  const top = niceTop(max);
  const total = points.reduce((s, p) => s + p.value, 0);
  const best = points.reduce((b, p, i) => (p.value > (points[b]?.value ?? -Infinity) ? i : b), 0);
  const shown = hover ?? (max > 0 ? best : null);
  const ticks = labelEvery(points.length);

  return (
    <figure className="select-none">
      <div className="mb-2 flex min-h-10 items-end justify-between gap-3">
        {shown !== null && points[shown] ? (
          <div>
            <p className="text-xs text-slate-500">{hover === null ? `สูงสุด · ${points[shown].label}` : points[shown].label}</p>
            <p className="text-lg font-bold tabular-nums">{baht(points[shown].value)}</p>
          </div>
        ) : (
          <p className="text-sm text-slate-500">ยังไม่มียอดขายในช่วงนี้</p>
        )}
        <p className="text-right text-xs text-slate-500">
          รวม <span className="block text-sm font-semibold text-ink tabular-nums">{baht(total)}</span>
        </p>
      </div>

      <div className="relative" style={{ height }} onMouseLeave={() => setHover(null)}>
        {/* recessive grid: the top value and the middle */}
        {[1, 0.5].map((f) => (
          <div key={f} className="pointer-events-none absolute inset-x-0 border-t border-dashed border-line" style={{ bottom: `${f * 100}%` }}>
            <span className="absolute -top-2 right-0 bg-white pl-1 text-[10px] leading-none text-slate-400 tabular-nums">
              {compact.format(top * f)}
            </span>
          </div>
        ))}
        <div className="absolute inset-0 flex items-end gap-[2px] border-b border-slate-300 pr-8">
          {points.map((p, i) => {
            const h = top > 0 ? (Math.max(0, p.value) / top) * 100 : 0;
            const on = hover === i;
            return (
              <button
                key={p.key}
                type="button"
                aria-label={`${p.label} ${baht(p.value)}`}
                onMouseEnter={() => setHover(i)}
                onFocus={() => setHover(i)}
                onBlur={() => setHover(null)}
                onClick={() => setHover(on ? null : i)}
                className="group flex h-full min-w-0 flex-1 items-end focus-visible:outline-offset-0"
              >
                <span
                  className={`block w-full rounded-t-[4px] ${
                    on ? 'bg-brand-dark' : hover === null && i === best && max > 0 ? 'bg-brand' : 'bg-brand/70 group-hover:bg-brand'
                  }`}
                  style={{ height: `${h}%`, minHeight: p.value > 0 ? 2 : 0 }}
                />
              </button>
            );
          })}
        </div>
      </div>
      <div className="flex gap-[2px] pr-8 pt-1">
        {points.map((p, i) => (
          <span key={p.key} className="min-w-0 flex-1 overflow-visible whitespace-nowrap text-center text-[10px] text-slate-500">
            {ticks(i) ? p.short : ''}
          </span>
        ))}
      </div>
      <figcaption className="sr-only">
        {points.map((p) => `${p.label}: ${baht(p.value)}`).join(', ')}
      </figcaption>
    </figure>
  );
}

/** A small bar strip for a branch card: shape only, the card says the numbers. */
export function Sparkbars({ values, className = '' }: { values: number[]; className?: string }) {
  const max = Math.max(0, ...values);
  return (
    <div className={`flex h-10 items-end gap-[2px] ${className}`} aria-hidden>
      {values.map((v, i) => (
        <span
          key={i}
          className={`flex-1 rounded-t-[2px] ${i === values.length - 1 ? 'bg-brand' : 'bg-brand/35'}`}
          style={{ height: max > 0 ? `${Math.max(v > 0 ? 6 : 2, (Math.max(0, v) / max) * 100)}%` : '2px' }}
        />
      ))}
    </div>
  );
}

/** A round number just above the largest bar, so the grid lines read easily. */
function niceTop(max: number) {
  if (max <= 0) return 0;
  const step = 10 ** Math.floor(Math.log10(max));
  for (const m of [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]) if (m * step >= max) return m * step;
  return 10 * step;
}

/** Label every bar when few, otherwise about six evenly, always the last. */
function labelEvery(n: number) {
  const every = n <= 8 ? 1 : Math.ceil(n / 6);
  return (i: number) => i === n - 1 || (n - 1 - i) % every === 0;
}
