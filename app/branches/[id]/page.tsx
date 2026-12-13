'use client';

import Link from 'next/link';
import { useParams, useRouter } from 'next/navigation';
import { useCallback, useEffect, useMemo, useState } from 'react';
import BatchReceive from '@/components/BatchReceive';
import BranchSheet from '@/components/BranchSheet';
import SalesChart, { type ChartPoint } from '@/components/SalesChart';
import { useToast } from '@/components/Toast';
import { setBranch } from '@/lib/branch';
import {
  branchOverview,
  branchProducts,
  incomeSummary,
  listBranches,
  productSales,
  salesOfDay,
} from '@/lib/api';
import {
  PAYMENT_LABELS,
  UNIT_LABELS,
  addDays,
  addMonths,
  baht,
  dayLabel,
  errorText,
  isLow,
  isOut,
  monthEnd,
  monthLabel,
  qty,
  timeLabel,
  todayTH,
} from '@/lib/format';
import type { Branch, BranchCard, Product, ProductSalesRow, Sale } from '@/types/database';

type Tab = 'overview' | 'stock' | 'sales' | 'top';
const TABS: { key: Tab; label: string }[] = [
  { key: 'overview', label: 'ภาพรวม' },
  { key: 'stock', label: 'สต็อก' },
  { key: 'sales', label: 'การขาย' },
  { key: 'top', label: 'สินค้าขายดี' },
];

/** v11: one branch: its numbers, a sales chart, its stock and its bills. */
export default function BranchPage() {
  const id = Number(useParams<{ id: string }>().id);
  const router = useRouter();
  const [card, setCard] = useState<BranchCard | null>(null);
  const [branch, setBranchInfo] = useState<Branch | null>(null);
  const [main, setMain] = useState<Branch | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [tab, setTab] = useState<Tab>('overview');
  const [editing, setEditing] = useState(false);
  const [stockKey, setStockKey] = useState(0);
  const toast = useToast();

  const refresh = useCallback(
    () =>
      Promise.all([branchOverview(30), listBranches(true)])
        .then(([cards, list]) => {
          const c = cards.find((x) => x.branch_id === id) ?? null;
          if (!c) {
            setError('ไม่พบสาขานี้');
            return;
          }
          setCard(c);
          setBranchInfo(list.find((b) => b.branch_id === id) ?? null);
          setMain(list.find((b) => b.is_main) ?? null);
          setError(null);
        })
        .catch((e) => setError(errorText(e))),
    [id]
  );

  useEffect(() => {
    refresh();
  }, [refresh]);

  return (
    <>
      <header className="sticky top-0 z-20 border-b border-line bg-white/95 backdrop-blur">
        <div className="flex items-center gap-2 px-2 pt-2">
          <Link href="/branches" className="icon-btn text-sm font-semibold text-slate-600">
            <span aria-hidden className="text-xl leading-none">‹</span> สาขาทั้งหมด
          </Link>
          {branch && (
            <button className="btn-ghost ml-auto px-3 py-1.5 text-sm" onClick={() => setEditing(true)}>
              แก้ไขสาขา
            </button>
          )}
        </div>
        <div className="px-4 pb-2 pt-1">
          <h1 className="truncate text-2xl font-bold text-navy">{card?.name ?? 'สาขา'}</h1>
          {card && (
            <div className="mt-1 flex flex-wrap gap-1.5">
              {card.is_main && <span className="chip bg-navy text-white">สาขาหลัก · คลังสินค้า</span>}
              {!card.is_active && <span className="chip bg-red-50 text-red-700">ปิดสาขา</span>}
              {card.staff !== null && <span className="chip bg-navy-soft text-navy">พนักงาน {card.staff} คน</span>}
            </div>
          )}
        </div>
        <nav className="flex gap-5 overflow-x-auto px-4 [scrollbar-width:none]">
          {TABS.map((t) => (
            <button key={t.key} onClick={() => setTab(t.key)} className={`tab py-2.5 text-[15px] ${tab === t.key ? 'tab-on' : ''}`}>
              {t.label}
            </button>
          ))}
        </nav>
      </header>

      <main className="space-y-4 px-4 pb-6 pt-4">
        {error && (
          <div className="card p-4 text-sm text-red-700">
            {error}
            <button className="ml-3 font-semibold underline" onClick={() => router.push('/branches')}>
              กลับไปหน้าสาขา
            </button>
          </div>
        )}
        {!card && !error && <div className="card h-64 animate-pulse bg-white/60" />}
        {card && tab === 'overview' && <Overview card={card} onStock={() => setTab('stock')} />}
        {card && tab === 'stock' && (
          <StockPanel key={stockKey} card={card} mainName={main?.name ?? 'สาขาหลัก'} mainId={main?.branch_id ?? null}
            onSent={(msg) => {
              toast.show(msg);
              setStockKey((k) => k + 1);
              refresh();
            }}
            onError={(m) => toast.show(m, 'error')}
          />
        )}
        {card && tab === 'sales' && <SalesPanel branchId={card.branch_id} />}
        {card && tab === 'top' && <TopPanel branchId={card.branch_id} />}
      </main>

      {editing && branch && (
        <BranchSheet
          branch={branch}
          main={main}
          onClose={() => setEditing(false)}
          onSaved={(msg) => {
            setEditing(false);
            toast.show(msg);
            refresh();
          }}
          onError={(msg) => toast.show(msg, 'error')}
        />
      )}
      {toast.node}
    </>
  );
}

// ---------------------------------------------------------------------
// Overview: numbers and the chart
// ---------------------------------------------------------------------

type Range = '7' | '30' | '12m';

function Overview({ card: c, onStock }: { card: BranchCard; onStock: () => void }) {
  const [range, setRange] = useState<Range>('30');
  const [months, setMonths] = useState<ChartPoint[] | null>(null);

  useEffect(() => {
    if (range !== '12m' || months) return;
    const to = todayTH().slice(0, 7);
    const from = addMonths(to, -11);
    let live = true;
    incomeSummary(`${from}-01`, monthEnd(to), 'month', c.branch_id)
      .then((rows) => {
        if (!live) return;
        const by = new Map(rows.map((r) => [r.period.slice(0, 7), Number(r.revenue)]));
        setMonths(
          Array.from({ length: 12 }, (_, i) => {
            const m = addMonths(from, i);
            return {
              key: m,
              label: monthLabel(m),
              short: new Date(`${m}-15T12:00:00+07:00`).toLocaleDateString('th-TH', { month: 'short' }),
              value: by.get(m) ?? 0,
            };
          })
        );
      })
      .catch(() => live && setMonths([]));
    return () => {
      live = false;
    };
  }, [range, months, c.branch_id]);

  const points: ChartPoint[] | null = useMemo(() => {
    if (range === '12m') return months;
    const days = range === '7' ? c.days.slice(-7) : c.days;
    return days.map((d) => ({
      key: d.day,
      label: dayLabel(d.day),
      short: String(Number(d.day.slice(8, 10))),
      value: d.revenue,
    }));
  }, [range, months, c.days]);

  const avg = c.month.bills > 0 ? c.month.revenue / c.month.bills : 0;
  const margin = c.month.revenue > 0 ? (c.month.profit / c.month.revenue) * 100 : 0;

  return (
    <>
      <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
        <Tile label="ยอดขายวันนี้" value={baht(c.today.revenue)} sub={`${c.today.bills} บิล`} strong />
        <Tile label="ยอดขายเดือนนี้" value={baht(c.month.revenue)} sub={`${c.month.bills} บิล`} />
        <Tile label="กำไรเดือนนี้" value={baht(c.month.profit)} sub={`${margin.toFixed(1)}% ของยอดขาย`} />
        <Tile label="เฉลี่ยต่อบิล" value={baht(avg)} sub="เดือนนี้" />
      </div>

      <section className="card p-4">
        <div className="mb-3 flex items-center justify-between gap-2">
          <h2 className="font-bold text-navy">กราฟยอดขาย</h2>
          <div className="flex rounded-lg bg-navy-soft p-0.5 text-sm">
            {(
              [
                ['7', '7 วัน'],
                ['30', '30 วัน'],
                ['12m', '12 เดือน'],
              ] as [Range, string][]
            ).map(([k, label]) => (
              <button
                key={k}
                onClick={() => setRange(k)}
                className={`rounded-md px-3 py-1.5 font-semibold ${
                  range === k ? 'bg-brand text-white shadow-sm' : 'text-navy hover:bg-white'
                }`}
              >
                {label}
              </button>
            ))}
          </div>
        </div>
        {points ? <SalesChart points={points} /> : <div className="h-52 animate-pulse rounded-lg bg-canvas" />}
      </section>

      <section className="card p-4">
        <div className="flex items-center justify-between">
          <h2 className="font-bold text-navy">สต็อกของสาขานี้</h2>
          <button className="text-sm font-semibold text-brand hover:underline" onClick={onStock}>
            ดูสต็อก ›
          </button>
        </div>
        <div className="mt-3 grid grid-cols-3 gap-2 text-center">
          <Mini label="สินค้าที่นับสต็อก" value={String(c.stock.products)} />
          <Mini label="ใกล้หมด" value={String(c.stock.low)} tone={c.stock.low ? 'text-amber-700' : ''} />
          <Mini label="หมดแล้ว" value={String(c.stock.out)} tone={c.stock.out ? 'text-red-700' : ''} />
        </div>
        <p className="mt-3 text-sm text-slate-600">
          มูลค่าสต็อก (ทุน) <span className="font-semibold text-ink">{baht(c.stock.value)}</span>
        </p>
      </section>
    </>
  );
}

function Tile({ label, value, sub, strong = false }: { label: string; value: string; sub?: string; strong?: boolean }) {
  return (
    <div className={`card px-4 py-3 ${strong ? 'border-brand/40 bg-brand-soft' : ''}`}>
      <p className="text-xs font-medium text-slate-600">{label}</p>
      <p className="mt-0.5 text-lg font-bold tabular-nums text-navy">{value}</p>
      {sub && <p className="text-xs text-slate-500 tabular-nums">{sub}</p>}
    </div>
  );
}

function Mini({ label, value, tone = '' }: { label: string; value: string; tone?: string }) {
  return (
    <div className="rounded-lg bg-canvas px-2 py-2">
      <p className={`text-xl font-bold tabular-nums ${tone}`}>{value}</p>
      <p className="text-[11px] text-slate-600">{label}</p>
    </div>
  );
}

// ---------------------------------------------------------------------
// Stock: this branch's products; other branches are stocked from the main one
// ---------------------------------------------------------------------

type StockFilter = 'all' | 'low' | 'out';

function StockPanel({
  card,
  mainName,
  mainId,
  onSent,
  onError,
}: {
  card: BranchCard;
  mainName: string;
  mainId: number | null;
  onSent: (msg: string) => void;
  onError: (msg: string) => void;
}) {
  const [products, setProducts] = useState<Product[] | null>(null);
  const [source, setSource] = useState<Product[] | null>(null);
  const [filter, setFilter] = useState<StockFilter>('all');
  const [search, setSearch] = useState('');
  const [sending, setSending] = useState<{ product_id: number; quantity: number }[] | null>(null);
  const [failed, setFailed] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    branchProducts(card.branch_id)
      .then((p) => live && setProducts(p))
      .catch((e) => live && setFailed(errorText(e)));
    if (!card.is_main && mainId !== null) {
      branchProducts(mainId)
        .then((p) => live && setSource(p))
        .catch(() => live && setSource([]));
    }
    return () => {
      live = false;
    };
  }, [card.branch_id, card.is_main, mainId]);

  const mainQty = useMemo(() => new Map((source ?? []).map((p) => [p.product_id, p.stock_quantity])), [source]);
  const list = useMemo(() => {
    const q = search.trim().toLowerCase();
    return (products ?? [])
      .filter((p) => (filter === 'all' ? true : filter === 'low' ? isLow(p) : isOut(p)))
      .filter((p) => !q || p.name.toLowerCase().includes(q) || (p.sku ?? '').toLowerCase().includes(q))
      .sort((a, b) => Number(isOut(b)) - Number(isOut(a)) || Number(isLow(b)) - Number(isLow(a)) || a.name.localeCompare(b.name, 'th'));
  }, [products, filter, search]);

  const counts = {
    low: (products ?? []).filter(isLow).length,
    out: (products ?? []).filter(isOut).length,
  };
  // low or out here, and the main branch has some: up to twice the warning
  // level, never more than the main branch holds
  const needing = (products ?? [])
    .filter((p) => (isLow(p) || isOut(p)) && (mainQty.get(p.product_id) ?? 0) > 0)
    .map((p) => ({
      product_id: p.product_id,
      quantity: Math.min(mainQty.get(p.product_id) ?? 0, Math.max(1, Math.ceil(p.low_stock_at * 2 - p.stock_quantity))),
    }));

  return (
    <>
      {card.is_main ? (
        <div className="card flex flex-wrap items-center justify-between gap-3 p-4">
          <p className="text-sm text-slate-600">สาขาหลักคือคลัง: รับของเข้า นับสต็อก และแก้สินค้าได้ที่หน้าสต็อก</p>
          <Link href="/stock" onClick={() => setBranch('stock', null)} className="btn-primary px-4 py-2.5">
            จัดการสต็อกสาขาหลัก
          </Link>
        </div>
      ) : (
        <div className="card flex flex-col gap-3 p-4 sm:flex-row sm:items-center sm:justify-between">
          <p className="min-w-0 text-sm text-slate-600 sm:flex-1">
            สาขานี้รับของจาก{mainName}เท่านั้น เมื่อเติมสต็อก ของจะถูกตัดออกจากสต็อก{mainName}
          </p>
          <div className="flex flex-wrap gap-2">
            {needing.length > 0 && (
              <button className="btn-ghost px-3 py-2.5" disabled={!source} onClick={() => setSending(needing)}>
                เติมที่ใกล้หมด ({needing.length})
              </button>
            )}
            <button className="btn-primary px-4 py-2.5" disabled={!source || !card.is_active} onClick={() => setSending([])}>
              เติมจาก{mainName}
            </button>
          </div>
        </div>
      )}

      <div className="flex flex-wrap items-center gap-3">
        <input type="search" value={search} onChange={(e) => setSearch(e.target.value)} placeholder="ค้นหาชื่อ / รหัส" className="field max-w-xs flex-1" />
        <div className="flex gap-4">
          {(
            [
              ['all', 'ทั้งหมด', products?.length ?? 0],
              ['low', 'ใกล้หมด', counts.low],
              ['out', 'หมด', counts.out],
            ] as [StockFilter, string, number][]
          ).map(([k, label, n]) => (
            <button key={k} onClick={() => setFilter(k)} className={`tab ${filter === k ? 'tab-on' : ''}`}>
              {label} <span className="tabular-nums">{n}</span>
            </button>
          ))}
        </div>
      </div>

      {failed && <p className="text-sm text-red-700">{failed}</p>}
      {!products ? (
        !failed && <div className="card h-48 animate-pulse bg-white/60" />
      ) : list.length === 0 ? (
        <p className="py-10 text-center text-slate-500">ไม่มีสินค้า</p>
      ) : (
        <ul className="rows -mx-4 divide-y divide-line">
          {list.map((p) => {
            const unit = UNIT_LABELS[p.unit];
            const out = isOut(p);
            const low = isLow(p);
            return (
              <li key={p.product_id} className="flex items-center gap-3 px-4 py-3">
                <div className="min-w-0 flex-1">
                  <p className="truncate font-medium">{p.name}</p>
                  <p className="truncate text-sm text-slate-500">
                    {p.category} · ขาย {baht(p.price)}/{unit}
                    {!card.is_main && mainQty.has(p.product_id) ? ` · ${mainName}มี ${qty(mainQty.get(p.product_id)!)}` : ''}
                  </p>
                </div>
                <div className="text-right">
                  <p className={`font-semibold tabular-nums ${out ? 'text-red-600' : low ? 'text-amber-600' : ''}`}>
                    {p.track_stock === false ? '—' : qty(p.stock_quantity)}
                    <span className="ml-1 text-sm font-normal text-slate-500">{unit}</span>
                  </p>
                  {(out || low) && <p className={`text-xs ${out ? 'text-red-600' : 'text-amber-600'}`}>{out ? 'หมดแล้ว' : 'ใกล้หมด'}</p>}
                </div>
                {!card.is_main && card.is_active && (
                  <button
                    className="min-h-11 min-w-14 rounded-lg border border-brand/40 px-3 text-sm font-semibold text-brand hover:bg-brand-soft disabled:opacity-40"
                    disabled={!source}
                    onClick={() => setSending([{ product_id: p.product_id, quantity: 0 }])}
                  >
                    เติม
                  </button>
                )}
              </li>
            );
          })}
        </ul>
      )}

      {sending && source && products && (
        <BatchReceive
          products={products}
          source={source}
          transferTo={{ branch_id: card.branch_id, name: card.name }}
          initial={sending.map((l) => ({ product_id: l.product_id, quantity: l.quantity }))}
          onClose={() => setSending(null)}
          onDone={(msg) => {
            setSending(null);
            onSent(msg);
          }}
          onError={onError}
        />
      )}
    </>
  );
}

// ---------------------------------------------------------------------
// Sales: one day's bills
// ---------------------------------------------------------------------

function SalesPanel({ branchId }: { branchId: number }) {
  const [day, setDay] = useState(todayTH);
  const [loaded, setLoaded] = useState<{ key: string; sales: Sale[] } | null>(null);
  const [failedAt, setFailed] = useState<{ key: string; msg: string } | null>(null);
  const today = todayTH();

  useEffect(() => {
    let live = true;
    salesOfDay(day, branchId)
      .then((s) => live && setLoaded({ key: day, sales: s }))
      .catch((e) => live && setFailed({ key: day, msg: errorText(e) }));
    return () => {
      live = false;
    };
  }, [day, branchId]);
  const sales = loaded?.key === day ? loaded.sales : null;
  const failed = failedAt?.key === day ? failedAt.msg : null;
  const done = (sales ?? []).filter((s) => s.status === 'completed');
  const total = done.reduce((s, x) => s + x.total_amount - (x.refunded_amount ?? 0), 0);

  return (
    <>
      <div className="card flex items-center justify-between gap-2 px-2 py-2">
        <button className="icon-btn" aria-label="วันก่อน" onClick={() => setDay(addDays(day, -1))}>
          <span aria-hidden className="text-2xl leading-none">‹</span>
        </button>
        <div className="text-center">
          <p className="font-semibold">{day === today ? `วันนี้ · ${dayLabel(day)}` : dayLabel(day)}</p>
          <p className="text-sm text-slate-500 tabular-nums">
            {done.length} บิล · สุทธิ {baht(total)}
          </p>
        </div>
        <button className="icon-btn" aria-label="วันถัดไป" disabled={day >= today} onClick={() => setDay(addDays(day, 1))}>
          <span aria-hidden className="text-2xl leading-none">›</span>
        </button>
      </div>
      {failed && <p className="text-sm text-red-700">{failed}</p>}
      {!sales ? (
        !failed && <div className="card h-48 animate-pulse bg-white/60" />
      ) : sales.length === 0 ? (
        <p className="py-10 text-center text-slate-500">ไม่มีการขายในวันนี้</p>
      ) : (
        <ul className="rows -mx-4 divide-y divide-line">
          {sales.map((s) => (
            <li key={s.sale_id}>
              <details className="group">
                <summary className="flex cursor-pointer list-none items-center gap-3 px-4 py-3 hover:bg-canvas">
                  <span className="w-12 shrink-0 text-sm tabular-nums text-slate-500">{timeLabel(s.sale_date)}</span>
                  <div className="min-w-0 flex-1">
                    <p className={`truncate font-medium ${s.status !== 'completed' ? 'text-slate-400 line-through' : ''}`}>
                      {s.receipt_no ?? `#${s.sale_id}`}
                      <span className="ml-2 text-sm font-normal text-slate-500">
                        {s.sale_items.length} รายการ · {PAYMENT_LABELS[s.payment_method]}
                      </span>
                    </p>
                    {s.created_by_name && <p className="truncate text-xs text-slate-500">{s.created_by_name}</p>}
                  </div>
                  <div className="text-right">
                    <p className="font-semibold tabular-nums">{baht(s.total_amount)}</p>
                    {(s.refunded_amount ?? 0) > 0 && (
                      <p className="text-xs text-red-600 tabular-nums">คืน {baht(s.refunded_amount!)}</p>
                    )}
                    {s.status !== 'completed' && <p className="text-xs text-red-600">ยกเลิก</p>}
                  </div>
                </summary>
                <ul className="bg-canvas px-4 py-2 text-sm">
                  {s.sale_items.map((i) => (
                    <li key={i.sale_item_id} className="flex justify-between gap-3 py-0.5">
                      <span className="truncate">
                        {i.product_name} × {qty(i.quantity)}
                      </span>
                      <span className="tabular-nums">{baht(i.subtotal)}</span>
                    </li>
                  ))}
                  {s.discount_amount > 0 && (
                    <li className="flex justify-between py-0.5 text-slate-500">
                      <span>ส่วนลด</span>
                      <span className="tabular-nums">-{baht(s.discount_amount)}</span>
                    </li>
                  )}
                </ul>
              </details>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}

// ---------------------------------------------------------------------
// Best sellers this month
// ---------------------------------------------------------------------

function TopPanel({ branchId }: { branchId: number }) {
  const thisMonth = todayTH().slice(0, 7);
  const [month, setMonth] = useState(thisMonth);
  const [loaded, setLoaded] = useState<{ key: string; rows: ProductSalesRow[] } | null>(null);
  const [failedAt, setFailed] = useState<{ key: string; msg: string } | null>(null);

  useEffect(() => {
    let live = true;
    productSales(`${month}-01`, monthEnd(month), branchId)
      .then((r) => live && setLoaded({ key: month, rows: r }))
      .catch((e) => live && setFailed({ key: month, msg: errorText(e) }));
    return () => {
      live = false;
    };
  }, [month, branchId]);
  const failed = failedAt?.key === month ? failedAt.msg : null;
  const rows = loaded?.key === month ? [...loaded.rows].sort((a, b) => b.revenue - a.revenue) : null;
  const max = Math.max(1, ...(rows ?? []).map((r) => r.revenue));

  return (
    <>
      <div className="card flex items-center justify-between gap-2 px-2 py-2">
        <button className="icon-btn" aria-label="เดือนก่อน" onClick={() => setMonth(addMonths(month, -1))}>
          <span aria-hidden className="text-2xl leading-none">‹</span>
        </button>
        <p className="font-semibold">{monthLabel(month)}</p>
        <button className="icon-btn" aria-label="เดือนถัดไป" disabled={month >= thisMonth} onClick={() => setMonth(addMonths(month, 1))}>
          <span aria-hidden className="text-2xl leading-none">›</span>
        </button>
      </div>
      {failed && <p className="text-sm text-red-700">{failed}</p>}
      {!rows ? (
        !failed && <div className="card h-48 animate-pulse bg-white/60" />
      ) : rows.length === 0 ? (
        <p className="py-10 text-center text-slate-500">ยังไม่มียอดขายในเดือนนี้</p>
      ) : (
        <ol className="rows -mx-4 divide-y divide-line">
          {rows.slice(0, 20).map((r, i) => (
            <li key={r.product_id} className="px-4 py-3">
              <div className="flex items-baseline justify-between gap-3">
                <p className="min-w-0 truncate font-medium">
                  <span className="mr-2 text-sm text-slate-400 tabular-nums">{i + 1}</span>
                  {r.name}
                </p>
                <p className="shrink-0 font-semibold tabular-nums">{baht(r.revenue)}</p>
              </div>
              <div className="mt-1.5 h-1.5 rounded-full bg-canvas">
                <div className="h-1.5 rounded-full bg-brand" style={{ width: `${(r.revenue / max) * 100}%` }} />
              </div>
              <p className="mt-1 text-xs text-slate-500 tabular-nums">
                ขาย {qty(r.quantity)} {UNIT_LABELS[r.unit]} · {r.bills} บิล · กำไร {baht(r.profit)}
              </p>
            </li>
          ))}
        </ol>
      )}
    </>
  );
}
