'use client';

import Link from 'next/link';
import { useRouter, useSearchParams } from 'next/navigation';
import { Suspense, useCallback, useEffect, useMemo, useState } from 'react';
import LineChart, { dayBars } from '@/components/LineChart';
import BranchSheet from '@/components/BranchSheet';
import ProductImage from '@/components/ProductImage';
import TransferSheet from '@/components/TransferSheet';
import { useToast } from '@/components/Toast';
import { branchIncome, branchProductSales, branchProducts, branchSales, branchSummary, listBranches } from '@/lib/api';
import { setBranch } from '@/lib/branch';
import {
  PAYMENT_LABELS,
  UNIT_LABELS,
  addDays,
  baht,
  dayLabel,
  errorText,
  isLow,
  isOut,
  qty,
  timeLabel,
  todayTH,
} from '@/lib/format';
import type { Branch, BranchTotals, Product, ProductSalesRow, Sale, SummaryRow } from '@/types/database';

type Range = 7 | 30 | 'month';
const RANGES: { key: Range; label: string }[] = [
  { key: 7, label: '7 วัน' },
  { key: 30, label: '30 วัน' },
  { key: 'month', label: 'เดือนนี้' },
];
type Tab = 'stock' | 'bills' | 'best';
const TABS: { key: Tab; label: string }[] = [
  { key: 'stock', label: 'สต็อก' },
  { key: 'bills', label: 'บิลขาย' },
  { key: 'best', label: 'สินค้าขายดี' },
];

/**
 * v11: one branch's own page: its sales chart, stock, bills and best sellers.
 * The branch comes from ?id= so the site can be built as plain files.
 */
export default function BranchPageRoute() {
  return (
    <Suspense>
      <BranchPage />
    </Suspense>
  );
}

function BranchPage() {
  const id = Number(useSearchParams().get('id'));
  const router = useRouter();
  const today = todayTH();
  const [list, setList] = useState<Branch[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [range, setRange] = useState<Range>(7);
  const [tab, setTab] = useState<Tab>('stock');
  const [editing, setEditing] = useState(false);
  const [sending, setSending] = useState(false);
  const [stamp, setStamp] = useState(0); // bumps after a change, so everything loads again
  const toast = useToast();

  const from = range === 'month' ? `${today.slice(0, 7)}-01` : addDays(today, 1 - range);
  const days = Math.round((Date.parse(today) - Date.parse(from)) / 86_400_000) + 1;

  useEffect(() => {
    let live = true;
    listBranches(stamp > 0)
      .then((all) => live && setList(all))
      .catch((e) => live && setError(errorText(e)));
    return () => {
      live = false;
    };
  }, [stamp]);

  const branch = list?.find((b) => b.branch_id === id) ?? null;
  const reload = () => setStamp((s) => s + 1);

  if (list && !branch) {
    return (
      <main className="p-4">
        <p className="text-slate-500">ไม่พบสาขานี้</p>
        <Link href="/branches" className="mt-2 inline-block font-semibold text-brand">
          ‹ กลับไปหน้าสาขา
        </Link>
      </main>
    );
  }

  return (
    <>
      <header className="sticky top-0 z-20 border-b border-line bg-white/95 backdrop-blur">
        <div className="mx-auto flex max-w-6xl items-center gap-2 px-2 py-2">
          <Link href="/branches" className="icon-btn shrink-0 text-sm font-semibold" aria-label="กลับไปหน้าสาขา">
            ‹ สาขา
          </Link>
          <div className="min-w-0 flex-1">
            <h1 className="truncate text-lg font-bold leading-tight">{branch?.name ?? '…'}</h1>
            {branch?.is_main && <p className="text-xs font-semibold text-brand">สาขาหลัก · คลังสินค้า</p>}
          </div>
          <button className="seg shrink-0" onClick={() => setEditing(true)} disabled={!branch}>
            ตั้งค่า
          </button>
        </div>
      </header>

      <main className="mx-auto max-w-6xl space-y-4 px-4 pb-8 pt-4">
        {error && <p className="text-sm text-red-700">{error}</p>}

        <div className="flex gap-2" role="radiogroup" aria-label="ช่วงเวลา">
          {RANGES.map((r) => (
            <button
              key={String(r.key)}
              role="radio"
              aria-checked={range === r.key}
              className={`seg ${range === r.key ? 'seg-on' : ''}`}
              onClick={() => setRange(r.key)}
            >
              {r.label}
            </button>
          ))}
        </div>

        {branch && (
          <Overview key={`${id}|${from}|${stamp}`} branchId={id} name={branch.name} from={from} to={today} days={days} />
        )}

        <section className="card">
          <div className="flex border-b border-line">
            {TABS.map((t) => (
              <button
                key={t.key}
                onClick={() => setTab(t.key)}
                className={`-mb-px flex-1 border-b-2 py-3 text-sm font-semibold transition-colors ${
                  tab === t.key ? 'border-brand text-ink' : 'border-transparent text-slate-500 hover:text-brand'
                }`}
              >
                {t.label}
              </button>
            ))}
          </div>
          {branch && tab === 'stock' && (
            <StockTab
              key={stamp}
              branch={branch}
              hasOthers={(list ?? []).some((b) => !b.is_main && b.is_active)}
              onSend={() => setSending(true)}
              onManage={() => {
                setBranch('stock', branch.is_main ? null : branch.branch_id);
                router.push('/stock');
              }}
            />
          )}
          {branch && tab === 'bills' && <BillsTab key={stamp} branchId={id} />}
          {branch && tab === 'best' && <BestTab key={`${from}|${stamp}`} branchId={id} from={from} to={today} />}
        </section>
      </main>

      {editing && branch && (
        <BranchSheet
          branch={branch}
          main={list?.find((b) => b.is_main) ?? null}
          onClose={() => setEditing(false)}
          onSaved={(msg) => {
            setEditing(false);
            toast.show(msg);
            reload();
          }}
          onError={(msg) => toast.show(msg, 'error')}
        />
      )}
      {sending && list && branch && (
        <TransferSheet
          branches={list}
          to={branch.is_main ? null : branch.branch_id}
          onClose={() => setSending(false)}
          onDone={(msg) => {
            setSending(false);
            toast.show(msg);
            reload();
          }}
          onError={(msg) => toast.show(msg, 'error')}
        />
      )}
      {toast.node}
    </>
  );
}

/** Totals of the range and the sales chart. */
function Overview({ branchId, name, from, to, days }: { branchId: number; name: string; from: string; to: string; days: number }) {
  const [t, setT] = useState<BranchTotals | null>(null);
  const [rows, setRows] = useState<SummaryRow[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    branchSummary(from, to)
      .then((all) => live && setT(all.find((r) => r.branch_id === branchId) ?? null))
      .catch((e) => live && setError(errorText(e)));
    branchIncome(branchId, from, to)
      .then((r) => live && setRows(r))
      .catch((e) => live && setError(errorText(e)));
    return () => {
      live = false;
    };
  }, [branchId, from, to]);

  const bars = useMemo(() => (rows ? dayBars(rows, from, days) : null), [rows, from, days]);

  return (
    <>
      <section className="card grid grid-cols-2 divide-line sm:grid-cols-4 sm:divide-x">
        <Kpi label="ยอดขาย" value={t ? baht(t.revenue) : '—'} strong />
        <Kpi label="กำไร" value={t ? baht(t.profit) : '—'} tone={t && t.profit < 0 ? 'text-red-600' : ''} />
        <Kpi label="บิล" value={t ? String(t.bills) : '—'} sub={t && t.refunds ? `คืนเงิน ${baht(t.refunds)}` : undefined} />
        <Kpi
          label="มูลค่าสต็อกตอนนี้"
          value={t?.stock_value !== undefined ? baht(t.stock_value) : '—'}
          sub={t?.products !== undefined ? `${t.products} สินค้า` : undefined}
        />
      </section>
      <section className="card p-4">
        <h2 className="font-semibold">ยอดขายรายวัน</h2>
        {error && <p className="py-2 text-sm text-red-700">{error}</p>}
        {bars ? (
          <LineChart bars={bars} title={`ยอดขายรายวันของ${name}`} height={180} />
        ) : (
          !error && <div className="mt-2 h-[230px] animate-pulse bg-canvas" />
        )}
      </section>
    </>
  );
}

function Kpi({ label, value, sub, strong, tone = '' }: { label: string; value: string; sub?: string; strong?: boolean; tone?: string }) {
  return (
    <div className="min-w-0 border-b border-line px-4 py-3 sm:border-b-0 [&:nth-child(odd)]:border-r sm:[&:nth-child(odd)]:border-r-0">
      <p className="truncate text-xs text-slate-500">{label}</p>
      <p className={`truncate tabular-nums ${strong ? 'text-xl font-bold text-brand' : 'text-lg font-semibold'} ${tone}`}>
        {value}
      </p>
      {sub && <p className="truncate text-xs text-slate-500">{sub}</p>}
    </div>
  );
}

type StockFilter = 'all' | 'low' | 'out';

function StockTab({
  branch,
  hasOthers,
  onSend,
  onManage,
}: {
  branch: Branch;
  hasOthers: boolean;
  onSend: () => void;
  onManage: () => void;
}) {
  const [items, setItems] = useState<Product[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [find, setFind] = useState('');
  const [filter, setFilter] = useState<StockFilter>('all');

  useEffect(() => {
    let live = true;
    branchProducts(branch.branch_id)
      .then((p) => live && setItems(p))
      .catch((e) => live && setError(errorText(e)));
    return () => {
      live = false;
    };
  }, [branch.branch_id]);

  const low = (items ?? []).filter(isLow).length;
  const out = (items ?? []).filter(isOut).length;
  const shown = (items ?? []).filter((p) => {
    const q = find.trim().toLowerCase();
    if (q && !p.name.toLowerCase().includes(q) && !p.category.toLowerCase().includes(q)) return false;
    return filter === 'all' || (filter === 'low' ? isLow(p) : isOut(p));
  });

  return (
    <div>
      <div className="flex flex-wrap gap-2 p-3">
        {(branch.is_main ? hasOthers : branch.is_active) && (
          <button className="btn-primary py-2 text-sm" onClick={onSend}>
            {branch.is_main ? 'ส่งของไปสาขาอื่น' : 'เติมสต็อกจากสาขาหลัก'}
          </button>
        )}
        <button className="btn-ghost py-2 text-sm" onClick={onManage}>
          {branch.is_main ? 'รับของเข้า / นับสต็อก' : 'ประวัติและนับสต็อก'}
        </button>
      </div>
      <div className="flex flex-wrap items-center gap-2 px-3 pb-3">
        <input
          className="field min-w-[12rem] flex-1 py-2"
          placeholder="ค้นหาสินค้าหรือหมวด"
          value={find}
          onChange={(e) => setFind(e.target.value)}
        />
        <div className="flex gap-1">
          {(
            [
              ['all', 'ทั้งหมด'],
              ['low', `ใกล้หมด ${low}`],
              ['out', `หมด ${out}`],
            ] as [StockFilter, string][]
          ).map(([k, label]) => (
            <button key={k} className={`seg px-2.5 ${filter === k ? 'seg-on' : ''}`} onClick={() => setFilter(k)}>
              {label}
            </button>
          ))}
        </div>
      </div>
      {error && <p className="px-3 pb-3 text-sm text-red-700">{error}</p>}
      {!items ? (
        !error && <p className="px-3 pb-4 text-slate-500">กำลังโหลด…</p>
      ) : (
        <ul className="divide-y divide-line border-t border-line">
          {shown.map((p) => (
            <li key={p.product_id} className="flex items-center gap-3 px-3 py-2">
              <ProductImage url={p.image_url} size={36} />
              <div className="min-w-0 flex-1">
                <p className="truncate font-medium">{p.name}</p>
                <p className="truncate text-xs text-slate-500">
                  {p.category} · {baht(p.price)}
                </p>
              </div>
              <p
                className={`text-right font-semibold tabular-nums ${
                  isOut(p) ? 'text-red-600' : isLow(p) ? 'text-amber-600' : ''
                }`}
              >
                {p.track_stock === false ? <span className="font-normal text-slate-400">ไม่นับสต็อก</span> : qty(p.stock_quantity)}
                <span className="block text-xs font-normal text-slate-500">{UNIT_LABELS[p.unit]}</span>
              </p>
            </li>
          ))}
          {!shown.length && <li className="px-3 py-4 text-slate-500">ไม่มีสินค้าในรายการนี้</li>}
        </ul>
      )}
    </div>
  );
}

function BillsTab({ branchId }: { branchId: number }) {
  const today = todayTH();
  const [day, setDay] = useState(today);
  const [loaded, setLoaded] = useState<{ day: string; sales: Sale[] } | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [openId, setOpenId] = useState<number | null>(null);

  const load = useCallback(() => {
    let live = true;
    branchSales(branchId, day)
      .then((s) => {
        if (!live) return;
        setLoaded({ day, sales: s });
        setError(null);
      })
      .catch((e) => live && setError(errorText(e)));
    return () => {
      live = false;
    };
  }, [branchId, day]);
  useEffect(load, [load]);

  const sales = loaded?.day === day ? loaded.sales : null;
  const done = (sales ?? []).filter((s) => s.status === 'completed');
  const total = done.reduce((a, s) => a + s.total_amount - (s.refunded_amount ?? 0), 0);

  return (
    <div>
      <div className="flex items-center justify-between gap-2 p-3">
        <button className="seg" onClick={() => setDay(addDays(day, -1))} aria-label="วันก่อน">
          ‹
        </button>
        <p className="text-center">
          <span className="block font-semibold">{day === today ? 'วันนี้' : dayLabel(day)}</span>
          {sales && (
            <span className="text-sm text-slate-500 tabular-nums">
              {done.length} บิล · {baht(total)}
            </span>
          )}
        </p>
        <button className="seg" onClick={() => setDay(addDays(day, 1))} disabled={day >= today} aria-label="วันถัดไป">
          ›
        </button>
      </div>
      {error && <p className="px-3 pb-3 text-sm text-red-700">{error}</p>}
      {!sales ? (
        !error && <p className="px-3 pb-4 text-slate-500">กำลังโหลด…</p>
      ) : (
        <ul className="divide-y divide-line border-t border-line">
          {sales.map((s) => {
            const open = openId === s.sale_id;
            const voided = s.status !== 'completed';
            return (
              <li key={s.sale_id}>
                <button
                  className="flex w-full items-center gap-3 px-3 py-2.5 text-left transition-colors hover:bg-canvas"
                  onClick={() => setOpenId(open ? null : s.sale_id)}
                  aria-expanded={open}
                >
                  <span className="w-12 shrink-0 text-sm text-slate-500 tabular-nums">{timeLabel(s.sale_date)}</span>
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-medium">
                      {s.sale_items.map((i) => i.product_name).join(', ')}
                    </span>
                    <span className="block text-xs text-slate-500">
                      {s.receipt_no ?? `#${s.sale_id}`} · {PAYMENT_LABELS[s.payment_method]}
                      {s.created_by_name ? ` · ${s.created_by_name}` : ''}
                    </span>
                  </span>
                  <span className={`text-right font-semibold tabular-nums ${voided ? 'text-slate-400 line-through' : ''}`}>
                    {baht(s.total_amount)}
                    {!!s.refunded_amount && (
                      <span className="block text-xs font-normal text-red-600">คืน {baht(s.refunded_amount)}</span>
                    )}
                  </span>
                </button>
                {open && (
                  <ul className="bg-canvas px-3 py-2 text-sm">
                    {s.sale_items.map((i) => (
                      <li key={i.sale_item_id} className="flex justify-between gap-3 py-0.5 tabular-nums">
                        <span className="min-w-0 truncate">
                          {i.product_name} × {qty(i.quantity)}
                        </span>
                        <span>{baht(i.subtotal)}</span>
                      </li>
                    ))}
                    {s.discount_amount > 0 && (
                      <li className="flex justify-between py-0.5 text-slate-500">
                        <span>ส่วนลด</span>
                        <span>−{baht(s.discount_amount)}</span>
                      </li>
                    )}
                  </ul>
                )}
              </li>
            );
          })}
          {!sales.length && <li className="px-3 py-4 text-slate-500">ไม่มีบิลในวันนี้</li>}
        </ul>
      )}
    </div>
  );
}

function BestTab({ branchId, from, to }: { branchId: number; from: string; to: string }) {
  const [rows, setRows] = useState<ProductSalesRow[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    branchProductSales(branchId, from, to)
      .then((r) => live && setRows([...r].sort((a, b) => b.revenue - a.revenue)))
      .catch((e) => live && setError(errorText(e)));
    return () => {
      live = false;
    };
  }, [branchId, from, to]);

  const best = Math.max(1, ...(rows ?? []).map((r) => r.revenue));
  return (
    <div>
      <p className="px-3 pt-3 text-sm text-slate-500">
        {dayLabel(from)} – {dayLabel(to)} เรียงตามยอดขาย
      </p>
      {error && <p className="p-3 text-sm text-red-700">{error}</p>}
      {!rows ? (
        !error && <p className="p-3 text-slate-500">กำลังโหลด…</p>
      ) : (
        <ol className="mt-2 divide-y divide-line border-t border-line">
          {rows.slice(0, 30).map((r, i) => (
            <li key={r.product_id} className="px-3 py-2">
              <div className="flex items-baseline justify-between gap-3">
                <p className="min-w-0 truncate font-medium">
                  <span className="mr-2 text-sm text-slate-400 tabular-nums">{i + 1}</span>
                  {r.name}
                </p>
                <p className="shrink-0 font-semibold tabular-nums">{baht(r.revenue)}</p>
              </div>
              <div className="mt-1 h-1.5 bg-canvas">
                <div className="h-full bg-brand" style={{ width: `${(Math.max(0, r.revenue) / best) * 100}%` }} />
              </div>
              <p className="mt-0.5 text-xs text-slate-500 tabular-nums">
                ขาย {qty(r.quantity)} {UNIT_LABELS[r.unit]} · {r.bills} บิล · กำไร {baht(r.profit)}
              </p>
            </li>
          ))}
          {!rows.length && <li className="px-3 py-4 text-slate-500">ยังไม่มียอดขายในช่วงนี้</li>}
        </ol>
      )}
    </div>
  );
}
