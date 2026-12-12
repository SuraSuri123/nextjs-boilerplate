'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import BranchTabs from '@/components/BranchTabs';
import { useToast } from '@/components/Toast';
import { listBranches, priceTable, saveBranchPrices } from '@/lib/api';
import { UNIT_LABELS, errorText, qty } from '@/lib/format';
import type { Branch, PriceRow } from '@/types/database';

type Change = { price?: string; is_sold?: boolean };
const keyOf = (pid: number, bid: number) => `${pid}:${bid}`;

/**
 * v10: every product's price and sold/not-sold switch at every branch, side
 * by side. Only what was changed is sent, all at once.
 */
export default function BranchPricesPage() {
  const [branches, setBranches] = useState<Branch[]>([]);
  const [rows, setRows] = useState<PriceRow[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [search, setSearch] = useState('');
  const [changes, setChanges] = useState<Record<string, Change>>({});
  const [busy, setBusy] = useState(false);
  const toast = useToast();

  const load = useCallback(async () => {
    try {
      const [b, r] = await Promise.all([listBranches(true), priceTable()]);
      setBranches(b.filter((x) => x.is_active));
      setRows(r.filter((x) => x.is_active));
      setChanges({});
      setError(null);
    } catch (e) {
      setError(errorText(e));
    }
  }, []);

  useEffect(() => {
    load();
  }, [load]);

  const shown = useMemo(() => {
    const q = search.trim().toLowerCase();
    const list = (rows ?? []).filter(
      (r) => !q || r.name.toLowerCase().includes(q) || r.category.toLowerCase().includes(q)
    );
    // the rows come sorted by category: a heading before each new one
    return list.map((r, i) => ({ ...r, head: i === 0 || list[i - 1].category !== r.category }));
  }, [rows, search]);

  const count = Object.keys(changes).length;

  const change = (pid: number, bid: number, c: Change, was: { price: number; is_sold: boolean }) => {
    setChanges((all) => {
      const k = keyOf(pid, bid);
      const next = { ...all[k], ...c };
      // back to what is saved: nothing to send for this cell
      if (next.price !== undefined && Number(next.price) === was.price && next.price.trim() !== '') delete next.price;
      if (next.is_sold !== undefined && next.is_sold === was.is_sold) delete next.is_sold;
      const out = { ...all };
      if (Object.keys(next).length) out[k] = next;
      else delete out[k];
      return out;
    });
  };

  const save = async () => {
    const send: { product_id: number; branch_id: number; price?: number; is_sold?: boolean }[] = [];
    for (const [k, c] of Object.entries(changes)) {
      const [pid, bid] = k.split(':').map(Number);
      const row: (typeof send)[number] = { product_id: pid, branch_id: bid };
      if (c.price !== undefined) {
        const n = Number(c.price);
        if (!c.price.trim() || !Number.isFinite(n) || n < 0) {
          const name = rows?.find((r) => r.product_id === pid)?.name ?? '';
          return toast.show(`ราคาของ ${name} ไม่ถูกต้อง`, 'error');
        }
        row.price = n;
      }
      if (c.is_sold !== undefined) row.is_sold = c.is_sold;
      send.push(row);
    }
    setBusy(true);
    try {
      const n = await saveBranchPrices(send);
      toast.show(`บันทึก ${n} รายการแล้ว`);
      await load();
    } catch (e) {
      toast.show(errorText(e), 'error');
    } finally {
      setBusy(false);
    }
  };

  return (
    <>
      <header className="sticky top-0 z-20 border-b border-line bg-white/95 backdrop-blur">
        <BranchTabs />
        <div className="px-4 py-2">
          <input
            type="search"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="ค้นหาชื่อสินค้า / หมวด"
            className="field"
          />
        </div>
      </header>
      <main className="pb-20">
        {error && <p className="px-4 py-2 text-sm text-red-700">{error}</p>}
        {!rows ? (
          !error && <p className="px-4 py-6 text-slate-500">กำลังโหลด…</p>
        ) : branches.length < 2 ? (
          <p className="px-4 py-6 text-slate-500">ร้านมีสาขาเดียว ราคาแก้ได้ที่หน้าสต็อกตามปกติ</p>
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full border-separate border-spacing-0 text-sm">
              <thead className="text-left text-xs text-slate-500">
                <tr>
                  <th className="sticky left-0 z-10 min-w-36 border-b border-line bg-white px-4 py-2 font-semibold">
                    สินค้า
                  </th>
                  {branches.map((b) => (
                    <th key={b.branch_id} className="min-w-32 border-b border-line px-2 py-2 font-semibold">
                      {b.name}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {shown.map((r) => {
                  return [
                    r.head && (
                      <tr key={`c-${r.category}`}>
                        <td colSpan={branches.length + 1} className="group-label sticky left-0 bg-white">
                          {r.category || 'ไม่มีหมวด'}
                        </td>
                      </tr>
                    ),
                    <tr key={r.product_id}>
                      <td className="sticky left-0 z-10 border-b border-line bg-white px-4 py-2 align-top">
                        <p className="font-medium">{r.name}</p>
                        <p className="text-xs text-slate-500">ต่อ{UNIT_LABELS[r.unit]}</p>
                      </td>
                      {branches.map((b) => {
                        const at = r.branches.find((x) => x.branch_id === b.branch_id);
                        if (!at) return <td key={b.branch_id} className="border-b border-line px-2 py-2" />;
                        const c = changes[keyOf(r.product_id, b.branch_id)] ?? {};
                        const sold = c.is_sold ?? at.is_sold;
                        return (
                          <td key={b.branch_id} className="border-b border-line px-2 py-2 align-top">
                            <input
                              aria-label={`ราคา ${r.name} ที่${b.name}`}
                              inputMode="decimal"
                              className={`field h-9 w-28 py-0 text-right tabular-nums ${
                                c.price !== undefined ? 'border-brand bg-brand-soft' : ''
                              } ${sold ? '' : 'text-slate-400'}`}
                              value={c.price ?? String(at.price)}
                              onChange={(e) =>
                                change(r.product_id, b.branch_id, { price: e.target.value.replace(/[^0-9.]/g, '') }, at)
                              }
                            />
                            <label className="mt-1 flex items-center gap-1.5 text-xs text-slate-500">
                              <input
                                type="checkbox"
                                className="h-4 w-4 accent-brand"
                                checked={sold}
                                onChange={(e) => change(r.product_id, b.branch_id, { is_sold: e.target.checked }, at)}
                              />
                              <span className={c.is_sold !== undefined ? 'font-semibold text-brand' : ''}>ขาย</span>
                              {r.track_stock && <span className="tabular-nums">· เหลือ {qty(at.stock_quantity)}</span>}
                            </label>
                          </td>
                        );
                      })}
                    </tr>,
                  ];
                })}
              </tbody>
            </table>
            {shown.length === 0 && <p className="px-4 py-6 text-slate-500">ไม่พบสินค้า</p>}
          </div>
        )}
      </main>
      {count > 0 && (
        <div className="fixed inset-x-0 bottom-[calc(3.5rem+env(safe-area-inset-bottom))] z-30 border-t border-line bg-white px-4 py-2 md:bottom-0 md:left-52">
          <div className="mx-auto flex max-w-xl items-center gap-3 md:max-w-3xl">
            <button className="btn-ghost px-3" disabled={busy} onClick={() => setChanges({})}>
              ยกเลิก
            </button>
            <button className="btn-primary flex-1" disabled={busy} onClick={save}>
              {busy ? 'กำลังบันทึก…' : `บันทึก ${count} ช่อง`}
            </button>
          </div>
        </div>
      )}
      {toast.node}
    </>
  );
}
