'use client';

import Link from 'next/link';
import { useCallback, useEffect, useState } from 'react';
import BranchSheet from '@/components/BranchSheet';
import BranchTabs from '@/components/BranchTabs';
import { Sparkbars } from '@/components/SalesChart';
import { useToast } from '@/components/Toast';
import { branchOverview, listBranches } from '@/lib/api';
import { baht, errorText } from '@/lib/format';
import type { Branch, BranchCard } from '@/types/database';

/**
 * v11: the shop's branches as cards. Each card shows today, this month, the
 * last 14 days and the stock at a glance; tapping it opens the branch.
 * The main branch is also the warehouse that stocks every other branch.
 */
export default function BranchesPage() {
  const [cards, setCards] = useState<BranchCard[] | null>(null);
  const [branches, setBranches] = useState<Branch[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [editing, setEditing] = useState<'new' | null>(null);
  const toast = useToast();

  const refresh = useCallback(
    () =>
      Promise.all([branchOverview(14), listBranches(true)])
        .then(([c, b]) => {
          setCards(c);
          setBranches(b);
          setError(null);
        })
        .catch((e) => setError(errorText(e))),
    []
  );

  useEffect(() => {
    refresh();
  }, [refresh]);

  const main = branches.find((b) => b.is_main) ?? null;
  const all = cards ?? [];
  // every branch, closed ones too, so the totals match the summary pages
  const sum = (f: (c: BranchCard) => number) => all.reduce((s, c) => s + f(c), 0);

  return (
    <>
      <header className="sticky top-0 z-20 bg-white/95 backdrop-blur">
        <BranchTabs />
      </header>
      <main className="px-4 pb-6">
        <div className="flex items-end justify-between gap-3 pb-4 pt-5">
          <div>
            <h1 className="text-2xl font-bold text-navy">สาขา</h1>
            <p className="text-sm text-slate-600">สาขาหลักขายและเป็นคลังสินค้า เติมสต็อกให้สาขาอื่นจากที่นี่</p>
          </div>
          <button className="btn-primary shrink-0 px-4 py-2.5" onClick={() => setEditing('new')}>
            + เพิ่มสาขา
          </button>
        </div>

        {error && (
          <div className="card mb-3 border-red-200 p-4 text-sm text-red-700">
            {error}
            <button className="ml-3 font-semibold underline" onClick={refresh}>
              ลองอีกครั้ง
            </button>
          </div>
        )}

        {cards && all.length > 1 && (
          <div className="mb-4 grid grid-cols-2 gap-3">
            <Stat label="วันนี้ทุกสาขา" value={baht(sum((c) => c.today.revenue))} sub={`${sum((c) => c.today.bills)} บิล`} />
            <Stat label="เดือนนี้ทุกสาขา" value={baht(sum((c) => c.month.revenue))} sub={`กำไร ${baht(sum((c) => c.month.profit))}`} />
          </div>
        )}

        {!cards ? (
          !error && (
            <div className="grid gap-3 sm:grid-cols-2">
              {[0, 1].map((i) => (
                <div key={i} className="card h-52 animate-pulse bg-white/60" />
              ))}
            </div>
          )
        ) : (
          <ul className="grid gap-3 sm:grid-cols-2">
            {all.map((c) => (
              <li key={c.branch_id}>
                <BranchCardView card={c} />
              </li>
            ))}
            <li>
              <button
                onClick={() => setEditing('new')}
                className="flex h-full min-h-32 w-full flex-col items-center justify-center gap-1 rounded-xl border-2 border-dashed border-slate-300 text-slate-500 hover:border-brand hover:bg-brand-soft hover:text-brand"
              >
                <span className="text-2xl leading-none">+</span>
                <span className="text-sm font-semibold">เพิ่มสาขา</span>
              </button>
            </li>
          </ul>
        )}

        <p className="pt-4 text-sm text-slate-600">
          สาขาใหม่ได้สินค้าทุกตัวในราคาเดียวกับสาขาหลัก และเริ่มที่สต็อก 0 · กดการ์ดเพื่อดูสต็อก ยอดขาย และกราฟของสาขานั้น
        </p>
      </main>

      {editing && (
        <BranchSheet
          branch={null}
          main={main}
          onClose={() => setEditing(null)}
          onSaved={(msg) => {
            setEditing(null);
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

function Stat({ label, value, sub }: { label: string; value: string; sub?: string }) {
  return (
    <div className="card px-4 py-3">
      <p className="text-xs font-medium text-slate-500">{label}</p>
      <p className="mt-0.5 text-lg font-bold tabular-nums text-navy">{value}</p>
      {sub && <p className="text-xs text-slate-500 tabular-nums">{sub}</p>}
    </div>
  );
}

function BranchCardView({ card: c }: { card: BranchCard }) {
  const s = c.stock;
  return (
    <Link
      href={`/branches/${c.branch_id}`}
      className={`card group block p-4 hover:border-brand/50 hover:shadow-md active:scale-[0.99] ${c.is_active ? '' : 'opacity-60'}`}
    >
      <div className="flex items-start justify-between gap-2">
        <div className="min-w-0">
          <p className="truncate text-lg font-bold text-navy">{c.name}</p>
          <div className="mt-1 flex flex-wrap gap-1.5">
            {c.is_main && <span className="chip bg-navy text-white">สาขาหลัก · คลัง</span>}
            {!c.is_active && <span className="chip bg-red-50 text-red-700">ปิดสาขา</span>}
            {c.staff !== null && <span className="chip bg-navy-soft text-navy">พนักงาน {c.staff}</span>}
          </div>
        </div>
        <span aria-hidden className="text-2xl leading-none text-slate-300 group-hover:text-brand">
          ›
        </span>
      </div>

      <div className="mt-3 grid grid-cols-2 gap-3">
        <div>
          <p className="text-xs text-slate-500">วันนี้</p>
          <p className="text-xl font-bold tabular-nums">{baht(c.today.revenue)}</p>
          <p className="text-xs text-slate-500 tabular-nums">{c.today.bills} บิล</p>
        </div>
        <div>
          <p className="text-xs text-slate-500">เดือนนี้</p>
          <p className="text-xl font-bold tabular-nums">{baht(c.month.revenue)}</p>
          <p className="text-xs text-slate-500 tabular-nums">กำไร {baht(c.month.profit)}</p>
        </div>
      </div>

      <Sparkbars values={c.days.map((d) => d.revenue)} className="mt-3" />
      <p className="mt-1 text-[11px] text-slate-400">ยอดขาย 14 วันล่าสุด</p>

      <div className="mt-3 flex flex-wrap gap-1.5 border-t border-line pt-3 text-xs">
        <span className="chip bg-navy-soft text-navy">มูลค่าสต็อก {baht(s.value)}</span>
        {s.out > 0 && <span className="chip bg-red-50 text-red-700">หมด {s.out}</span>}
        {s.low > 0 && <span className="chip bg-amber-50 text-amber-800">ใกล้หมด {s.low}</span>}
        {s.out === 0 && s.low === 0 && <span className="chip bg-brand-soft text-brand">สต็อกพอ</span>}
      </div>
    </Link>
  );
}
