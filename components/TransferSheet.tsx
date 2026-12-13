'use client';

import { useEffect, useMemo, useState } from 'react';
import Sheet from '@/components/Sheet';
import { priceTable, transferStock } from '@/lib/api';
import { UNIT_LABELS, errorText, qty } from '@/lib/format';
import type { Branch, PriceRow } from '@/types/database';

/**
 * v11: the main branch is the store room. Filling up another branch sends
 * goods from the main branch: its stock goes down by the same amount.
 */
export default function TransferSheet({
  branches,
  to: firstTo,
  onClose,
  onDone,
  onError,
}: {
  branches: Branch[];
  to: number | null;
  onClose: () => void;
  onDone: (msg: string) => void;
  onError: (msg: string) => void;
}) {
  const main = branches.find((b) => b.is_main) ?? null;
  const targets = branches.filter((b) => !b.is_main && b.is_active);
  const [to, setTo] = useState<number | null>(firstTo ?? targets[0]?.branch_id ?? null);
  // every product the shop counts, with its stock at each branch (the main
  // branch is the store room, so it may hold goods it does not sell itself)
  const [table, setTable] = useState<PriceRow[] | null>(null);
  // made once per sheet: pressing send again after a lost answer moves nothing twice
  const [clientId] = useState(() => crypto.randomUUID());
  const [amounts, setAmounts] = useState<Record<number, string>>({});
  const [find, setFind] = useState('');
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    priceTable()
      .then((rows) => live && setTable(rows.filter((r) => r.is_active && r.track_stock)))
      .catch((e) => live && setError(errorText(e)));
    return () => {
      live = false;
    };
  }, []);

  type Line = { product_id: number; name: string; category: string; unit: PriceRow['unit']; main: number; there: number };
  const from = useMemo<Line[] | null>(() => {
    if (!table || !main) return null;
    return table.flatMap((r) => {
      const m = r.branches.find((b) => b.branch_id === main.branch_id);
      const d = r.branches.find((b) => b.branch_id === to);
      // only what the branch sells, and what the store room has or had
      if (!m || !d || !d.is_sold) return [];
      return [{ product_id: r.product_id, name: r.name, category: r.category, unit: r.unit, main: m.stock_quantity, there: d.stock_quantity }];
    });
  }, [table, main, to]);

  const shown = useMemo(() => {
    const q = find.trim().toLowerCase();
    return (from ?? []).filter(
      (p) => !q || p.name.toLowerCase().includes(q) || p.category.toLowerCase().includes(q)
    );
  }, [from, find]);

  const lines = Object.entries(amounts)
    .map(([id, v]) => ({ product_id: Number(id), quantity: Number(v) }))
    .filter((l) => Number.isFinite(l.quantity) && l.quantity > 0);
  const over = lines.find((l) => l.quantity > (from?.find((p) => p.product_id === l.product_id)?.main ?? 0));
  const dest = targets.find((b) => b.branch_id === to);

  const send = async () => {
    if (!to || !dest) return onError('เลือกสาขาที่จะส่งไป');
    if (!lines.length) return onError('ใส่จำนวนที่จะส่งอย่างน้อย 1 รายการ');
    if (over) {
      const p = from?.find((x) => x.product_id === over.product_id);
      return onError(`${p?.name ?? 'สินค้า'} ที่สาขาหลักเหลือไม่พอ`);
    }
    setBusy(true);
    try {
      const n = await transferStock(to, lines, note.trim() || null, clientId);
      onDone(`ส่ง ${n} รายการไป ${dest.name} แล้ว`);
    } catch (e) {
      onError(errorText(e));
      setBusy(false);
    }
  };

  return (
    <Sheet
      title="เติมสต็อกจากสาขาหลัก"
      onClose={onClose}
      footer={
        <button className="btn-primary w-full" disabled={busy || !lines.length || !!over || !dest} onClick={send}>
          {busy ? 'กำลังส่ง…' : lines.length ? `ส่ง ${lines.length} รายการไป ${dest?.name ?? ''}` : 'ใส่จำนวนที่จะส่ง'}
        </button>
      }
    >
      <p className="mb-3 text-sm text-slate-500">
        ของที่ส่งจะหักออกจากสต็อกของ{main?.name ?? 'สาขาหลัก'} และเพิ่มให้สาขาปลายทางในราคาทุนเดียวกัน
      </p>
      {targets.length === 0 ? (
        <p className="py-4 text-slate-500">ยังไม่มีสาขาอื่นให้ส่งไป เพิ่มสาขาได้ที่หน้าสาขา</p>
      ) : (
        <>
          <div className="mb-3 flex flex-wrap gap-2" role="radiogroup" aria-label="ส่งไปสาขา">
            {targets.map((b) => (
              <button
                key={b.branch_id}
                role="radio"
                aria-checked={to === b.branch_id}
                className={`seg ${to === b.branch_id ? 'seg-on' : ''}`}
                onClick={() => {
                  setTo(b.branch_id);
                  setAmounts({});
                }}
              >
                {b.name}
              </button>
            ))}
          </div>
          <input
            className="field mb-2"
            placeholder="ค้นหาสินค้า ชื่อ หรือหมวด"
            value={find}
            onChange={(e) => setFind(e.target.value)}
          />
          {error && <p className="py-2 text-sm text-red-700">{error}</p>}
          {!from ? (
            !error && <p className="py-4 text-slate-500">กำลังโหลด…</p>
          ) : (
            <ul className="rows divide-y divide-line">
              <li className="flex gap-3 bg-canvas px-3 py-1.5 text-xs font-semibold text-slate-500">
                <span className="flex-1">สินค้า</span>
                <span className="w-24 text-right">หลัก → ปลายทาง</span>
                <span className="w-20 text-right">ส่ง</span>
              </li>
              {shown.map((p) => {
                const v = amounts[p.product_id] ?? '';
                const n = Number(v) || 0;
                const short = n > p.main;
                return (
                  <li key={p.product_id} className={`flex items-center gap-3 px-3 py-2 ${n > 0 ? 'bg-brand-soft' : ''}`}>
                    <div className="min-w-0 flex-1">
                      <p className="truncate font-medium">{p.name}</p>
                      <p className="text-xs text-slate-500">{UNIT_LABELS[p.unit]}</p>
                    </div>
                    <p className="w-24 text-right text-sm tabular-nums">
                      <span className={p.main - n < 0 ? 'font-semibold text-red-600' : ''}>
                        {qty(p.main - n)}
                      </span>
                      <span className="text-slate-400"> → </span>
                      <span className={n > 0 ? 'font-semibold text-brand' : ''}>{qty(p.there + n)}</span>
                    </p>
                    <input
                      className={`field w-20 px-2 py-1.5 text-right ${short ? 'border-red-500' : ''}`}
                      inputMode="decimal"
                      aria-label={`จำนวน ${p.name} ที่จะส่ง`}
                      placeholder="0"
                      value={v}
                      onChange={(e) => setAmounts({ ...amounts, [p.product_id]: e.target.value.replace(/[^0-9.]/g, '') })}
                    />
                  </li>
                );
              })}
              {!shown.length && <li className="px-3 py-4 text-slate-500">ไม่พบสินค้า</li>}
            </ul>
          )}
          <label className="mt-3 block text-sm text-slate-600">
            หมายเหตุ (ถ้ามี)
            <input className="field mt-1" maxLength={300} value={note} onChange={(e) => setNote(e.target.value)} />
          </label>
        </>
      )}
    </Sheet>
  );
}
