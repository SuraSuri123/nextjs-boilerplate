'use client';

import { useEffect, useMemo, useState } from 'react';
import { productSales } from '@/lib/api';
import { UNIT_LABELS, baht, errorText, qty } from '@/lib/format';
import type { ProductSalesRow } from '@/types/database';

type Sort = 'revenue' | 'profit' | 'quantity';
const SORTS: { key: Sort; label: string }[] = [
  { key: 'revenue', label: 'ขายได้มาก' },
  { key: 'profit', label: 'กำไรมาก' },
  { key: 'quantity', label: 'จำนวนมาก' },
];

const margin = (r: { revenue: number; profit: number }) =>
  r.revenue > 0 ? Math.round((r.profit / r.revenue) * 100) : 0;

/** Which products sold, how much money each brought in and what it earned. */
export default function ProductSales({ from, to }: { from: string; to: string }) {
  const [loaded, setLoaded] = useState<{ key: string; rows: ProductSalesRow[]; error?: string } | null>(null);
  const [sort, setSort] = useState<Sort>('revenue');
  const key = `${from}|${to}`;

  useEffect(() => {
    let live = true;
    productSales(from, to)
      .then((rows) => live && setLoaded({ key: `${from}|${to}`, rows }))
      .catch((e) => live && setLoaded({ key: `${from}|${to}`, rows: [], error: errorText(e) }));
    return () => {
      live = false;
    };
  }, [from, to]);

  const data = loaded?.key === key ? loaded : null;
  const rows = useMemo(
    () => (data ? [...data.rows].sort((a, b) => b[sort] - a[sort]) : null),
    [data, sort]
  );
  const total = (rows ?? []).reduce(
    (t, r) => ({ revenue: t.revenue + r.revenue, profit: t.profit + r.profit }),
    { revenue: 0, profit: 0 }
  );
  const max = Math.max(1, ...(rows ?? []).map((r) => r[sort === 'quantity' ? 'revenue' : sort]));

  return (
    <>
      {data?.error && (
        <p className="my-3 border-l-2 border-red-600 pl-3 text-sm text-red-700">โหลดไม่สำเร็จ: {data.error}</p>
      )}
      <section className="pt-4">
        <p className="text-sm text-slate-500">ขายได้ · {rows?.length ?? 0} สินค้า</p>
        <p className="text-4xl font-bold tracking-tight tabular-nums">{baht(total.revenue)}</p>
        <p className="mt-1 text-sm text-slate-600">
          กำไร{' '}
          <span className={`font-semibold tabular-nums ${total.profit < 0 ? 'text-red-600' : 'text-brand'}`}>
            {baht(total.profit)}
          </span>{' '}
          ({margin(total)}%)
        </p>
      </section>

      <div className="mt-4 flex gap-4 border-b border-line">
        {SORTS.map((s) => (
          <button key={s.key} onClick={() => setSort(s.key)} className={`-mb-px tab ${sort === s.key ? 'tab-on' : ''}`}>
            {s.label}
          </button>
        ))}
      </div>

      {rows === null ? (
        <div className="h-64 animate-pulse bg-slate-50" />
      ) : rows.length === 0 ? (
        <p className="py-8 text-center text-slate-500">ไม่มีการขายในช่วงนี้</p>
      ) : (
        <ol className="-mx-4 divide-y divide-line border-b border-line">
          {rows.map((r, i) => (
            <li key={r.product_id} className="px-4 py-2.5">
              <div className="flex items-baseline gap-3">
                <span className="w-5 shrink-0 text-right text-sm tabular-nums text-slate-400">{i + 1}</span>
                <p className="min-w-0 flex-1 truncate font-medium">{r.name}</p>
                <p className="font-semibold tabular-nums">{baht(r.revenue)}</p>
              </div>
              <div className="flex items-baseline gap-3 text-sm">
                <span className="w-5 shrink-0" />
                <p className="min-w-0 flex-1 truncate text-slate-500">
                  {qty(r.quantity)} {UNIT_LABELS[r.unit] ?? ''} · {r.bills} บิล
                </p>
                <p className={`tabular-nums ${r.profit < 0 ? 'text-red-600' : 'text-brand'}`}>
                  กำไร {baht(r.profit)} · {margin(r)}%
                </p>
              </div>
              <div className="ml-8 mt-1.5 h-1">
                <div
                  className="h-full bg-brand/70"
                  style={{ width: `${(Math.max(0, r[sort === 'quantity' ? 'revenue' : sort]) / max) * 100}%` }}
                />
              </div>
            </li>
          ))}
        </ol>
      )}
    </>
  );
}
