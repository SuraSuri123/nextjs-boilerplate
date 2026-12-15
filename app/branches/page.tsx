'use client';

import Link from 'next/link';
import { useCallback, useEffect, useState } from 'react';
import LineChart, { type Bar, dayBars } from '@/components/LineChart';
import BranchSheet from '@/components/BranchSheet';
import BranchTabs from '@/components/BranchTabs';
import TransferSheet from '@/components/TransferSheet';
import { useToast } from '@/components/Toast';
import { branchIncome, branchSummary, listBranches } from '@/lib/api';
import { addDays, baht, errorText, todayTH } from '@/lib/format';
import type { Branch, BranchTotals } from '@/types/database';

/**
 * v11: every branch as a block. A block shows today's sales, the last 7
 * days as a small chart and what the branch holds; pressing it opens the
 * branch's own page. The main branch is also the store room.
 */
export default function BranchesPage() {
  const today = todayTH();
  const weekFrom = addDays(today, -6);
  const [list, setList] = useState<Branch[] | null>(null);
  const [totals, setTotals] = useState<Map<number, BranchTotals>>(new Map());
  const [weeks, setWeeks] = useState<Map<number, Bar[]>>(new Map());
  const [error, setError] = useState<string | null>(null);
  const [editing, setEditing] = useState<Branch | 'new' | null>(null);
  const [sending, setSending] = useState<number | 'any' | null>(null);
  const toast = useToast();

  const refresh = useCallback(() => {
    listBranches(true)
      .then((all) => {
        setList(all);
        setError(null);
        // numbers come after the blocks are on screen
        branchSummary(today, today)
          .then((rows) => setTotals(new Map(rows.map((r) => [r.branch_id, r]))))
          .catch(() => setTotals(new Map()));
        Promise.all(
          all
            .filter((b) => b.is_active)
            .map((b) =>
              branchIncome(b.branch_id, weekFrom, today)
                .then((rows) => [b.branch_id, dayBars(rows, weekFrom, 7)] as const)
                .catch(() => [b.branch_id, [] as Bar[]] as const)
            )
        ).then((pairs) => setWeeks(new Map(pairs)));
      })
      .catch((e) => setError(errorText(e)));
  }, [today, weekFrom]);

  useEffect(() => {
    refresh();
  }, [refresh]);

  const open = (list ?? []).filter((b) => b.is_active);
  const all = [...totals.values()].reduce(
    (a, t) => ({ revenue: a.revenue + t.revenue, bills: a.bills + t.bills, profit: a.profit + t.profit }),
    { revenue: 0, bills: 0, profit: 0 }
  );

  return (
    <>
      <header className="sticky top-0 z-20 bg-white/95 backdrop-blur">
        <BranchTabs />
      </header>
      <main className="mx-auto max-w-6xl px-4 pb-8">
        <div className="flex flex-wrap items-end justify-between gap-3 pb-4 pt-5">
          <div>
            <h1 className="text-xl font-bold">สาขา</h1>
            <p className="text-sm text-slate-600">สาขาหลักเป็นทั้งหน้าร้านและคลังสินค้าของทุกสาขา</p>
          </div>
          <div className="flex gap-2">
            {open.length > 1 && (
              <button className="btn-ghost py-2 text-sm" onClick={() => setSending('any')}>
                เติมสต็อกสาขา
              </button>
            )}
            <button className="btn-primary py-2 text-sm" onClick={() => setEditing('new')}>
              + เพิ่มสาขา
            </button>
          </div>
        </div>

        {totals.size > 1 && (
          <section className="card mb-4 grid grid-cols-3 divide-x divide-line">
            <Stat label="ทุกสาขาวันนี้" value={baht(all.revenue)} strong />
            <Stat label="บิล" value={String(all.bills)} />
            <Stat label="กำไร" value={baht(all.profit)} tone={all.profit < 0 ? 'text-red-600' : ''} />
          </section>
        )}

        {error && <p className="py-2 text-sm text-red-700">{error}</p>}
        {!list ? (
          !error && <p className="py-6 text-slate-500">กำลังโหลด…</p>
        ) : (
          <ul className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
            {list.map((b) => (
              <BranchBlock
                key={b.branch_id}
                branch={b}
                totals={totals.get(b.branch_id)}
                week={weeks.get(b.branch_id)}
                canSend={!b.is_main && b.is_active}
                onEdit={() => setEditing(b)}
                onSend={() => setSending(b.branch_id)}
              />
            ))}
          </ul>
        )}

        <p className="pt-4 text-sm text-slate-600">
          สาขาใหม่ได้สินค้าทุกตัวในราคาเดียวกับสาขาหลัก และเริ่มที่สต็อก 0 · เติมสต็อกให้สาขาอื่น
          สต็อกของสาขาหลักจะลดลงเท่ากัน · พนักงานแต่ละคนอยู่ได้สาขาเดียว ตั้งได้ที่แท็บผู้ใช้
        </p>
      </main>

      {editing && (
        <BranchSheet
          branch={editing === 'new' ? null : editing}
          main={list?.find((b) => b.is_main) ?? null}
          onClose={() => setEditing(null)}
          onSaved={(msg) => {
            setEditing(null);
            toast.show(msg);
            refresh();
          }}
          onError={(msg) => toast.show(msg, 'error')}
        />
      )}
      {sending && list && (
        <TransferSheet
          branches={list}
          to={sending === 'any' ? null : sending}
          onClose={() => setSending(null)}
          onDone={(msg) => {
            setSending(null);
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

function Stat({ label, value, strong, tone = '' }: { label: string; value: string; strong?: boolean; tone?: string }) {
  return (
    <div className="min-w-0 px-3 py-3">
      <p className="truncate text-xs text-slate-500">{label}</p>
      <p className={`truncate tabular-nums ${strong ? 'text-lg font-bold' : 'font-semibold'} ${tone}`}>{value}</p>
    </div>
  );
}

function BranchBlock({
  branch: b,
  totals: t,
  week,
  canSend,
  onEdit,
  onSend,
}: {
  branch: Branch;
  totals?: BranchTotals;
  week?: Bar[];
  canSend: boolean;
  onEdit: () => void;
  onSend: () => void;
}) {
  return (
    <li className={`card flex flex-col transition-colors hover:border-brand ${b.is_active ? '' : 'opacity-60'}`}>
      <Link href={`/branches/view?id=${b.branch_id}`} className="block flex-1 p-4 active:bg-brand-soft">
        <div className="flex items-start justify-between gap-2">
          <div className="min-w-0">
            <p className={`truncate text-lg font-bold ${b.is_active ? '' : 'line-through'}`}>{b.name}</p>
            <p className="text-xs text-slate-500">
              {b.is_main ? (
                <span className="bg-brand-soft px-1.5 py-0.5 font-semibold text-brand">สาขาหลัก · คลังสินค้า</span>
              ) : b.is_active ? (
                `พนักงาน ${b.staff ?? 0} คน`
              ) : (
                <span className="font-semibold text-red-700">ปิดสาขา</span>
              )}
            </p>
          </div>
          <span aria-hidden className="pt-1 text-slate-400">
            ›
          </span>
        </div>

        <div className="mt-3 flex items-end justify-between gap-3">
          <div>
            <p className="text-xs text-slate-500">ยอดขายวันนี้</p>
            <p className="text-2xl font-bold tabular-nums">{t ? baht(t.revenue) : '—'}</p>
          </div>
          {t && (
            <p className="text-right text-sm text-slate-500 tabular-nums">
              {t.bills} บิล
              <br />
              กำไร <span className={t.profit < 0 ? 'text-red-600' : 'text-ink'}>{baht(t.profit)}</span>
            </p>
          )}
        </div>

        {b.is_active && (
          <div className="mt-4">
            <p className="mb-4 text-xs text-slate-500">7 วันล่าสุด</p>
            {week ? (
              week.length ? (
                <LineChart bars={week} height={56} compact title={`ยอดขาย 7 วันของ${b.name}`} />
              ) : (
                <p className="h-[76px] text-sm text-slate-400">ดูกราฟไม่ได้</p>
              )
            ) : (
              <div className="h-[76px] animate-pulse bg-canvas" />
            )}
          </div>
        )}

        {t && t.products !== undefined && (
          <dl className="mt-3 grid grid-cols-3 gap-2 border-t border-line pt-3 text-sm">
            <div>
              <dt className="text-xs text-slate-500">มูลค่าสต็อก</dt>
              <dd className="font-semibold tabular-nums">{baht(t.stock_value ?? 0)}</dd>
            </div>
            <div>
              <dt className="text-xs text-slate-500">ใกล้หมด</dt>
              <dd className={`font-semibold tabular-nums ${t.low_items ? 'text-amber-600' : ''}`}>{t.low_items ?? 0}</dd>
            </div>
            <div>
              <dt className="text-xs text-slate-500">หมด</dt>
              <dd className={`font-semibold tabular-nums ${t.out_items ? 'text-red-600' : ''}`}>{t.out_items ?? 0}</dd>
            </div>
          </dl>
        )}
      </Link>
      <div className="flex border-t border-line text-sm font-semibold">
        <button className="flex-1 py-2.5 text-slate-600 transition-colors hover:bg-canvas hover:text-brand" onClick={onEdit}>
          ตั้งค่า
        </button>
        {canSend && (
          <button
            className="flex-1 border-l border-line py-2.5 text-brand transition-colors hover:bg-brand hover:text-white"
            onClick={onSend}
          >
            เติมสต็อก
          </button>
        )}
      </div>
    </li>
  );
}
