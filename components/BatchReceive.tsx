'use client';

import { useMemo, useState } from 'react';
import { Search, Trash2 } from 'lucide-react';
import Sheet from '@/components/Sheet';
import { receiveStockBatch } from '@/lib/api';
import { UNIT_LABELS, baht, errorText, qty } from '@/lib/format';
import type { Product } from '@/types/database';

type Line = { product_id: number; quantity: string; cost: string };

/** Receive many products in one go: one shopping trip or one delivery. */
export default function BatchReceive({
  products,
  initial = [],
  onClose,
  onDone,
  onError,
}: {
  products: Product[];
  initial?: { product_id: number; quantity: number }[];
  onClose: () => void;
  onDone: (msg: string) => void;
  onError: (msg: string) => void;
}) {
  const [lines, setLines] = useState<Line[]>(
    initial.map((l) => ({ product_id: l.product_id, quantity: String(l.quantity), cost: '' }))
  );
  const [search, setSearch] = useState('');
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const byId = useMemo(() => new Map(products.map((p) => [p.product_id, p])), [products]);

  const matches = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!q) return [];
    const taken = new Set(lines.map((l) => l.product_id));
    return products
      .filter((p) => !taken.has(p.product_id))
      .filter((p) => p.name.toLowerCase().includes(q) || (p.sku ?? '').toLowerCase() === q)
      .slice(0, 6);
  }, [search, products, lines]);

  const update = (i: number, patch: Partial<Line>) =>
    setLines((ls) => ls.map((l, j) => (j === i ? { ...l, ...patch } : l)));

  const valid = lines.filter((l) => parseFloat(l.quantity) > 0);
  const total = valid.reduce((s, l) => {
    const p = byId.get(l.product_id);
    const c = l.cost === '' ? p?.cost_price ?? 0 : parseFloat(l.cost) || 0;
    return s + c * parseFloat(l.quantity);
  }, 0);

  const save = async () => {
    setBusy(true);
    try {
      const n = await receiveStockBatch(
        valid.map((l) => ({
          product_id: l.product_id,
          quantity: parseFloat(l.quantity),
          unit_cost: l.cost === '' ? null : parseFloat(l.cost),
        })),
        note || null
      );
      onDone(`รับเข้า ${n} รายการแล้ว`);
    } catch (e) {
      onError(errorText(e));
    } finally {
      setBusy(false);
    }
  };

  return (
    <Sheet
      title="รับของเข้าหลายรายการ"
      onClose={onClose}
      footer={
        <button disabled={busy || valid.length === 0} onClick={save} className="btn-primary w-full">
          {busy ? 'กำลังบันทึก…' : `รับเข้า ${valid.length} รายการ · ทุนรวม ${baht(total)}`}
        </button>
      }
    >
      <div className="relative mb-3">
        <Search className="pointer-events-none absolute left-3 top-1/2 h-5 w-5 -translate-y-1/2 text-slate-400" />
        <input
          type="search"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          placeholder="พิมพ์ชื่อหรือรหัสเพื่อเพิ่มสินค้า"
          className="field pl-10"
        />
        {matches.length > 0 && (
          <ul className="absolute inset-x-0 top-full z-10 divide-y divide-slate-100 border border-slate-300 bg-white shadow-lg">
            {matches.map((p) => (
              <li key={p.product_id}>
                <button
                  onClick={() => {
                    setLines((ls) => [...ls, { product_id: p.product_id, quantity: '', cost: '' }]);
                    setSearch('');
                  }}
                  className="flex w-full justify-between px-3 py-2.5 text-left active:bg-slate-50"
                >
                  <span className="truncate">{p.name}</span>
                  <span className="text-sm text-slate-500">
                    เหลือ {qty(p.stock_quantity)} {UNIT_LABELS[p.unit]}
                  </span>
                </button>
              </li>
            ))}
          </ul>
        )}
      </div>

      {lines.length === 0 ? (
        <p className="py-8 text-center text-sm text-slate-500">ค้นหาสินค้าด้านบนเพื่อเพิ่มลงรายการ</p>
      ) : (
        <ul className="space-y-2">
          {lines.map((l, i) => {
            const p = byId.get(l.product_id);
            if (!p) return null;
            const unit = UNIT_LABELS[p.unit];
            return (
              <li key={l.product_id} className="border border-slate-200 p-3">
                <div className="mb-2 flex items-start justify-between gap-2">
                  <div className="min-w-0">
                    <p className="truncate font-medium">{p.name}</p>
                    <p className="text-xs text-slate-500">
                      เหลือ {qty(p.stock_quantity)} {unit} · ทุนเดิม {baht(p.cost_price)}
                    </p>
                  </div>
                  <button
                    onClick={() => setLines((ls) => ls.filter((_, j) => j !== i))}
                    aria-label={`ลบ ${p.name}`}
                    className="-m-1 p-1 text-slate-400 active:text-red-600"
                  >
                    <Trash2 className="h-5 w-5" />
                  </button>
                </div>
                <div className="grid grid-cols-2 gap-2">
                  <label className="text-xs text-slate-600">
                    จำนวน ({unit})
                    <input
                      inputMode="decimal"
                      type="number"
                      min="0"
                      value={l.quantity}
                      onChange={(e) => update(i, { quantity: e.target.value })}
                      className="field mt-1"
                    />
                  </label>
                  <label className="text-xs text-slate-600">
                    ทุนใหม่/{unit} (ไม่บังคับ)
                    <input
                      inputMode="decimal"
                      type="number"
                      min="0"
                      step="0.01"
                      value={l.cost}
                      onChange={(e) => update(i, { cost: e.target.value })}
                      placeholder={String(p.cost_price)}
                      className="field mt-1"
                    />
                  </label>
                </div>
              </li>
            );
          })}
        </ul>
      )}
      <input
        value={note}
        onChange={(e) => setNote(e.target.value)}
        placeholder="หมายเหตุ เช่น ซื้อจากแม็คโคร"
        className="field mt-3"
      />
    </Sheet>
  );
}
