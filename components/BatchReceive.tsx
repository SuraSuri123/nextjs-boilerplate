'use client';

import { useMemo, useState } from 'react';
import Sheet from '@/components/Sheet';
import { receiveStockBatch, transferStock } from '@/lib/api';
import { UNIT_LABELS, baht, errorText, qty } from '@/lib/format';
import type { Product } from '@/types/database';

type Line = { product_id: number; quantity: string; cost: string };

/**
 * Receive many products in one go: one shopping trip or one delivery.
 * v11, with transferTo: stock another branch from the main branch (the
 * warehouse). Then `source` is the main branch's stock, `products` the
 * branch's own, and no cost is asked: the goods keep the main branch's cost.
 */
export default function BatchReceive({
  products,
  initial = [],
  transferTo,
  source,
  onClose,
  onDone,
  onError,
}: {
  products: Product[];
  initial?: { product_id: number; quantity: number }[];
  transferTo?: { branch_id: number; name: string };
  source?: Product[];
  onClose: () => void;
  onDone: (msg: string) => void;
  onError: (msg: string) => void;
}) {
  const [lines, setLines] = useState<Line[]>(
    initial.map((l) => ({ product_id: l.product_id, quantity: l.quantity ? String(l.quantity) : '', cost: '' }))
  );
  const [search, setSearch] = useState('');
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  // one id for this sheet: pressing send again after a slow answer moves nothing twice
  const [clientId] = useState(() =>
    typeof crypto !== 'undefined' && 'randomUUID' in crypto
      ? crypto.randomUUID()
      : '10000000-1000-4000-8000-100000000000'.replace(/[018]/g, (c) =>
          (Number(c) ^ (Math.random() * 16) >> (Number(c) / 4)).toString(16)
        )
  );
  const byId = useMemo(() => new Map(products.map((p) => [p.product_id, p])), [products]);
  const fromMain = useMemo(() => new Map((source ?? []).map((p) => [p.product_id, p])), [source]);
  const moving = !!transferTo;
  const pickFrom = useMemo(() => (moving ? source ?? [] : products), [moving, source, products]);
  const mainHas = (id: number) => fromMain.get(id)?.stock_quantity ?? 0;

  const matches = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!q) return [];
    const taken = new Set(lines.map((l) => l.product_id));
    return pickFrom
      .filter((p) => !taken.has(p.product_id))
      .filter((p) => p.name.toLowerCase().includes(q) || (p.sku ?? '').toLowerCase() === q)
      .slice(0, 6);
  }, [search, pickFrom, lines]);

  const update = (i: number, patch: Partial<Line>) =>
    setLines((ls) => ls.map((l, j) => (j === i ? { ...l, ...patch } : l)));

  const valid = lines.filter((l) => parseFloat(l.quantity) > 0);
  const short = moving ? valid.filter((l) => parseFloat(l.quantity) > mainHas(l.product_id)) : [];
  const total = valid.reduce((s, l) => {
    const p = moving ? fromMain.get(l.product_id) : byId.get(l.product_id);
    const c = l.cost === '' ? p?.cost_price ?? 0 : parseFloat(l.cost) || 0;
    return s + c * parseFloat(l.quantity);
  }, 0);

  const save = async () => {
    setBusy(true);
    try {
      if (transferTo) {
        const n = await transferStock(
          transferTo.branch_id,
          valid.map((l) => ({ product_id: l.product_id, quantity: parseFloat(l.quantity) })),
          note || null,
          clientId
        );
        onDone(`ส่ง ${n} รายการไป${transferTo.name}แล้ว สต็อกสาขาหลักลดลงตามจำนวน`);
        return;
      }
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
      title={transferTo ? `เติมสต็อก${transferTo.name}จากสาขาหลัก` : 'รับของเข้าหลายรายการ'}
      onClose={onClose}
      footer={
        <button disabled={busy || valid.length === 0 || short.length > 0} onClick={save} className="btn-primary w-full">
          {busy
            ? 'กำลังบันทึก…'
            : short.length > 0
              ? `สาขาหลักมีไม่พอ ${short.length} รายการ`
              : transferTo
                ? `ส่ง ${valid.length} รายการ · ทุนรวม ${baht(total)}`
                : `รับเข้า ${valid.length} รายการ · ทุนรวม ${baht(total)}`}
        </button>
      }
    >
      {transferTo && (
        <p className="mb-3 rounded-lg bg-navy-soft px-3 py-2 text-sm text-navy">
          ของที่ส่งจะถูกตัดออกจากสต็อกสาขาหลัก และเพิ่มให้{transferTo.name}ด้วยราคาทุนของสาขาหลัก
        </p>
      )}
      <div className="relative mb-3">
        <input
          type="search"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          placeholder="พิมพ์ชื่อหรือรหัสเพื่อเพิ่มสินค้า"
          className="field"
        />
        {matches.length > 0 && (
          <ul className="absolute inset-x-0 top-full z-10 divide-y divide-line border border-ink bg-white">
            {matches.map((p) => (
              <li key={p.product_id}>
                <button
                  onClick={() => {
                    setLines((ls) => [...ls, { product_id: p.product_id, quantity: '', cost: '' }]);
                    setSearch('');
                  }}
                  className="flex w-full justify-between px-3 py-2.5 text-left active:bg-brand-soft"
                >
                  <span className="truncate">{p.name}</span>
                  <span className="text-sm text-slate-500">
                    {moving ? 'สาขาหลักมี ' : 'เหลือ '}
                    {qty(p.stock_quantity)} {UNIT_LABELS[p.unit]}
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
        <ul className="rows -mx-5 divide-y divide-line">
          {lines.map((l, i) => {
            const p = byId.get(l.product_id) ?? fromMain.get(l.product_id);
            if (!p) return null;
            const over = moving && parseFloat(l.quantity) > mainHas(l.product_id);
            const unit = UNIT_LABELS[p.unit];
            return (
              <li key={l.product_id} className="px-5 py-3">
                <div className="mb-2 flex items-start justify-between gap-2">
                  <div className="min-w-0">
                    <p className="truncate font-medium">{p.name}</p>
                    <p className="text-xs text-slate-500">
                      {moving
                        ? `สาขาหลักมี ${qty(mainHas(l.product_id))} · ที่สาขานี้ ${qty(byId.get(l.product_id)?.stock_quantity ?? 0)} ${unit}`
                        : `เหลือ ${qty(p.stock_quantity)} ${unit} · ทุนเดิม ${baht(p.cost_price)}`}
                    </p>
                  </div>
                  <button
                    onClick={() => setLines((ls) => ls.filter((_, j) => j !== i))}
                    className="-m-2 px-2 py-2 text-sm text-slate-500 active:text-red-600"
                  >
                    ลบ
                  </button>
                </div>
                <div className={`grid gap-2 ${moving ? 'grid-cols-1' : 'grid-cols-2'}`}>
                  <label className={`text-xs ${over ? 'text-red-700' : 'text-slate-600'}`}>
                    จำนวน ({unit}){over ? ' · เกินที่สาขาหลักมี' : ''}
                    <input
                      inputMode="decimal"
                      type="number"
                      min="0"
                      value={l.quantity}
                      onChange={(e) => update(i, { quantity: e.target.value })}
                      className={`field mt-1 ${over ? 'border-red-500' : ''}`}
                    />
                  </label>
                  {!moving && (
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
                  )}
                </div>
              </li>
            );
          })}
        </ul>
      )}
      <input
        value={note}
        onChange={(e) => setNote(e.target.value)}
        placeholder={moving ? 'หมายเหตุ เช่น รอบส่งเช้า' : 'หมายเหตุ เช่น ซื้อจากแม็คโคร'}
        className="field mt-3"
      />
    </Sheet>
  );
}
