'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { useProfile } from '@/components/AuthGate';
import BatchReceive from '@/components/BatchReceive';
import ImagePicker from '@/components/ImagePicker';
import ProductImage from '@/components/ProductImage';
import MoveRow from '@/components/MoveRow';
import Sheet from '@/components/Sheet';
import StockTabs from '@/components/StockTabs';
import { useToast } from '@/components/Toast';
import { useWarehouse } from '@/components/useWarehouse';
import {
  adjustStock,
  archiveProduct,
  cachedProducts,
  listHiddenProducts,
  listProducts,
  productMoves,
  receiveStock,
  removeProductImage,
  removeStock,
  renameCategory,
  restoreProduct,
  saveProduct,
  setProductImage,
} from '@/lib/api';
import { shrinkImage } from '@/lib/image';
import {
  MOVE_LABELS,
  REMOVE_REASONS,
  UNIT_LABELS,
  baht,
  errorText,
  isLow,
  isOut,
  qty,
} from '@/lib/format';
import type { Product, ProductUnit, RemoveReason, StockMove } from '@/types/database';

type Filter = 'all' | 'low' | 'out' | 'hidden';
type Sort = 'name' | 'least' | 'value';
const FILTERS: { key: Filter; label: string }[] = [
  { key: 'all', label: 'ทั้งหมด' },
  { key: 'low', label: 'ใกล้หมด' },
  { key: 'out', label: 'หมด' },
  { key: 'hidden', label: 'เลิกขาย' },
];
const SORTS: { key: Sort; label: string }[] = [
  { key: 'name', label: 'เรียงตามหมวด' },
  { key: 'least', label: 'เหลือน้อยก่อน' },
  { key: 'value', label: 'มูลค่าสูงก่อน' },
];

export default function StockPage() {
  const [products, setProducts] = useState<Product[]>([]);
  const [hidden, setHidden] = useState<Product[] | null>(null);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');
  const [filter, setFilter] = useState<Filter>('all');
  const [category, setCategory] = useState<string | null>(null);
  const [sort, setSort] = useState<Sort>('name');
  const [open, setOpen] = useState<Product | 'new' | 'batch' | 'rename' | null>(null);
  const toast = useToast();
  const showToast = toast.show;
  const wh = useWarehouse();
  const [sendOne, setSendOne] = useState<number | null>(null);

  const refresh = useCallback(async () => {
    try {
      setProducts(await listProducts());
    } catch (e) {
      showToast(`โหลดสินค้าไม่สำเร็จ: ${errorText(e)}`, 'error');
    } finally {
      setLoading(false);
    }
  }, [showToast]);

  const loadHidden = useCallback(async () => {
    try {
      setHidden(await listHiddenProducts());
    } catch (e) {
      showToast(`โหลดสินค้าที่เลิกขายไม่สำเร็จ: ${errorText(e)}`, 'error');
    }
  }, [showToast]);

  useEffect(() => {
    const cached = cachedProducts();
    if (cached) {
      setProducts(cached);
      setLoading(false);
    }
    refresh();
  }, [refresh]);

  useEffect(() => {
    if (filter === 'hidden' && hidden === null) loadHidden();
  }, [filter, hidden, loadHidden]);

  const categories = useMemo(
    () => Array.from(new Set(products.map((p) => p.category))).sort((a, b) => a.localeCompare(b, 'th')),
    [products]
  );

  const counts = useMemo(
    () => ({
      low: products.filter(isLow).length,
      out: products.filter(isOut).length,
      value: products.reduce((s, p) => s + Math.max(0, p.stock_quantity) * p.cost_price, 0),
    }),
    [products]
  );

  const shown = useMemo(() => {
    const q = search.trim().toLowerCase();
    const base = filter === 'hidden' ? hidden ?? [] : products;
    const list = base.filter(
      (p) =>
        (filter === 'all' || filter === 'hidden' || (filter === 'low' ? isLow(p) : isOut(p))) &&
        (!category || p.category === category) &&
        (!q || p.name.toLowerCase().includes(q) || (p.sku ?? '').toLowerCase().includes(q))
    );
    const value = (p: Product) => Math.max(0, p.stock_quantity) * p.cost_price;
    return list.sort((a, b) =>
      sort === 'least'
        ? a.stock_quantity / Math.max(a.low_stock_at, 1) - b.stock_quantity / Math.max(b.low_stock_at, 1)
        : sort === 'value'
          ? value(b) - value(a)
          : a.category.localeCompare(b.category, 'th') || a.name.localeCompare(b.name, 'th')
    );
  }, [products, hidden, search, filter, category, sort]);

  const done = (text: string) => {
    setOpen(null);
    setSendOne(null);
    toast.show(text);
    refresh();
    if (hidden !== null) loadHidden();
  };

  const grouped = sort === 'name' && !category;
  const withImages = shown.some((p) => p.image_url);

  return (
    <>
      <header className="sticky top-0 z-20 border-b border-line bg-white/95 backdrop-blur">
        <StockTabs badge={counts.low + counts.out} />
        <div className="space-y-1 px-4 pt-3">
          <div className="flex gap-2">
            <div className="relative flex-1">
              <input
                type="search"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder="ค้นหาชื่อ / รหัส"
                className="field"
              />
            </div>
            <button
              onClick={() => setOpen('batch')}
              disabled={!wh.ready || (!!wh.to && !wh.source)}
              className="btn-ghost px-3"
              title={wh.to ? `ของจะถูกตัดจากสต็อก${wh.mainName}` : undefined}
            >
              {wh.to ? `เติมจาก${wh.mainName}` : 'รับเข้า'}
            </button>
            <button onClick={() => setOpen('new')} className="btn-primary px-3">
              เพิ่ม
            </button>
          </div>
          <div className="flex gap-4">
            {FILTERS.map(({ key, label }) => {
              const n =
                key === 'low' ? counts.low : key === 'out' ? counts.out : key === 'all' ? products.length : hidden?.length;
              return (
                <button
                  key={key}
                  onClick={() => setFilter(key)}
                  className={`tab ${filter === key ? 'tab-on' : ''} ${
                    key === 'out' && n ? 'text-red-600' : key === 'low' && n ? 'text-amber-600' : ''
                  }`}
                >
                  {label}
                  {n !== undefined && <span className="ml-1 tabular-nums">{n}</span>}
                </button>
              );
            })}
          </div>
          {categories.length > 1 && (
            <div className="-mx-4 flex gap-4 overflow-x-auto px-4 [scrollbar-width:none]">
              {[null, ...categories].map((c) => (
                <button
                  key={c ?? '*'}
                  onClick={() => setCategory(c)}
                  className={`tab ${category === c ? 'tab-on' : ''}`}
                >
                  {c ?? 'ทุกหมวด'}
                </button>
              ))}
            </div>
          )}
        </div>
      </header>

      <main className="px-4 pb-4">
        <div className="flex py-2 items-center justify-between gap-2 text-sm text-slate-500">
          <p>
            มูลค่าสต็อก (ทุน) <span className="font-semibold text-ink">{baht(counts.value)}</span>
          </p>
          <div className="flex items-center gap-1">
            {category && (
              <button onClick={() => setOpen('rename')} className="px-2 py-2 text-sm text-slate-500">
                แก้ชื่อ
              </button>
            )}
            <select
              value={sort}
              onChange={(e) => setSort(e.target.value as Sort)}
              className="rounded-none border-0 bg-transparent py-1 text-sm font-medium text-ink"
              aria-label="เรียงลำดับ"
            >
              {SORTS.map((s) => (
                <option key={s.key} value={s.key}>
                  {s.label}
                </option>
              ))}
            </select>
          </div>
        </div>
        {loading || (filter === 'hidden' && hidden === null) ? (
          <div className="-mx-4">
            {Array.from({ length: 8 }).map((_, i) => (
              <div key={i} className="h-14 animate-pulse border-b border-line bg-slate-50" />
            ))}
          </div>
        ) : shown.length === 0 ? (
          <p className="py-12 text-center text-slate-500">
            {filter === 'hidden'
              ? 'ไม่มีสินค้าที่เลิกขาย'
              : products.length === 0
                ? 'ยังไม่มีสินค้า กด "เพิ่ม" เพื่อเริ่ม'
                : 'ไม่พบสินค้า'}
          </p>
        ) : (
          <ul className="rows -mx-4 divide-y divide-line">
            {shown.map((p, i) => (
              <li key={p.product_id}>
                {grouped && (i === 0 || shown[i - 1].category !== p.category) && (
                  <p className="group-label">{p.category}</p>
                )}
                <button onClick={() => setOpen(p)} className="flex w-full items-center gap-3 px-4 py-3 text-left active:bg-brand-soft">
                  {withImages && <ProductImage url={p.image_url} />}
                  <div className="min-w-0 flex-1">
                    <p className="truncate font-medium">{p.name}</p>
                    <p className="truncate text-sm text-slate-500">
                      {grouped ? '' : `${p.category} · `}
                      {baht(p.price)}/{UNIT_LABELS[p.unit]}
                      {p.sku ? ` · ${p.sku}` : ''}
                    </p>
                  </div>
                  <div className="text-right">
                    <p
                      className={`font-semibold tabular-nums ${
                        isOut(p) ? 'text-red-600' : isLow(p) ? 'text-amber-600' : 'text-ink'
                      }`}
                    >
                      {qty(p.stock_quantity)}
                      <span className="ml-1 text-sm font-normal text-slate-500">{UNIT_LABELS[p.unit]}</span>
                    </p>
                    {(isOut(p) || isLow(p)) && p.is_active && (
                      <p className={`text-xs ${isOut(p) ? 'text-red-600' : 'text-amber-600'}`}>
                        {isOut(p) ? 'หมดแล้ว' : 'ใกล้หมด'}
                      </p>
                    )}
                  </div>
                </button>
              </li>
            ))}
          </ul>
        )}
      </main>

      {open === 'new' && (
        <Sheet title="เพิ่มสินค้า" onClose={() => setOpen(null)}>
          <ProductForm
            categories={categories}
            defaultCategory={category ?? ''}
            onSaved={() => done('เพิ่มสินค้าแล้ว')}
            onError={(m) => toast.show(m, 'error')}
          />
        </Sheet>
      )}
      {(open === 'batch' || sendOne !== null) && (
        <BatchReceive
          products={products}
          transferTo={wh.to ?? undefined}
          source={wh.source ?? undefined}
          initial={sendOne !== null ? [{ product_id: sendOne, quantity: 0 }] : []}
          onClose={() => {
            setOpen(null);
            setSendOne(null);
          }}
          onDone={done}
          onError={(m) => toast.show(m, 'error')}
        />
      )}
      {open === 'rename' && category && (
        <RenameCategory
          name={category}
          onClose={() => setOpen(null)}
          onDone={(n, newName) => {
            setCategory(newName);
            done(`ย้าย ${n} สินค้าไปหมวด "${newName}" แล้ว`);
          }}
          onError={(m) => toast.show(m, 'error')}
        />
      )}
      {open && typeof open === 'object' && (
        <ProductSheet
          product={open}
          categories={categories}
          warehouse={wh.to ? wh.mainName : null}
          onSend={
            wh.to && wh.source
              ? () => {
                  setSendOne(open.product_id);
                  setOpen(null);
                }
              : undefined
          }
          onClose={() => setOpen(null)}
          onDone={done}
          onError={(m) => toast.show(m, 'error')}
        />
      )}
      {toast.node}
    </>
  );
}

function RenameCategory({
  name,
  onClose,
  onDone,
  onError,
}: {
  name: string;
  onClose: () => void;
  onDone: (count: number, newName: string) => void;
  onError: (msg: string) => void;
}) {
  const [value, setValue] = useState(name);
  const [busy, setBusy] = useState(false);
  return (
    <Sheet title={`แก้ชื่อหมวด "${name}"`} onClose={onClose}>
      <form
        className="space-y-3"
        onSubmit={async (e) => {
          e.preventDefault();
          setBusy(true);
          try {
            onDone(await renameCategory(name, value.trim()), value.trim());
          } catch (err) {
            onError(errorText(err));
          } finally {
            setBusy(false);
          }
        }}
      >
        <input autoFocus required value={value} onChange={(e) => setValue(e.target.value)} className="field" />
        <p className="text-sm text-slate-500">ใส่ชื่อหมวดที่มีอยู่แล้วเพื่อรวมสองหมวดเข้าด้วยกัน</p>
        <button type="submit" disabled={busy || !value.trim() || value.trim() === name} className="btn-primary w-full">
          บันทึก
        </button>
      </form>
    </Sheet>
  );
}

type Tab = 'receive' | 'remove' | 'count' | 'history' | 'edit';

function ProductSheet({
  product: p,
  categories,
  warehouse,
  onSend,
  onClose,
  onDone,
  onError,
}: {
  product: Product;
  categories: string[];
  /** v11: at another branch, the name of the main branch goods come from */
  warehouse: string | null;
  onSend?: () => void;
  onClose: () => void;
  onDone: (msg: string) => void;
  onError: (msg: string) => void;
}) {
  const [tab, setTab] = useState<Tab>(p.is_active ? 'receive' : 'history');
  const [amount, setAmount] = useState('');
  const [cost, setCost] = useState('');
  const [note, setNote] = useState('');
  const [reason, setReason] = useState<RemoveReason>('waste');
  const [busy, setBusy] = useState(false);
  const unit = UNIT_LABELS[p.unit];
  const n = parseFloat(amount);

  const run = async (fn: () => Promise<unknown>, msg: string) => {
    setBusy(true);
    try {
      await fn();
      onDone(msg);
    } catch (e) {
      onError(errorText(e));
    } finally {
      setBusy(false);
    }
  };

  const tabs: { key: Tab; label: string }[] = p.is_active
    ? [
        { key: 'receive', label: warehouse ? 'เติมสต็อก' : 'รับเข้า' },
        { key: 'remove', label: 'เอาออก' },
        { key: 'count', label: 'นับ' },
        { key: 'history', label: 'ประวัติ' },
        { key: 'edit', label: 'แก้ไข' },
      ]
    : [{ key: 'history', label: 'ประวัติ' }];

  return (
    <Sheet title={p.name} onClose={onClose}>
      <div className="mb-3 flex items-center gap-3">
        {p.image_url && <ProductImage url={p.image_url} size={56} />}
        <p className="text-slate-600">
          คงเหลือ <span className="text-2xl font-bold text-ink tabular-nums">{qty(p.stock_quantity)}</span> {unit}
          <span className="ml-2 text-sm">
            ทุน {baht(p.cost_price)} · ขาย {baht(p.price)} · เตือนที่ {qty(p.low_stock_at)}
          </span>
        </p>
      </div>

      {!p.is_active && (
        <button
          disabled={busy}
          onClick={() => run(() => restoreProduct(p.product_id), 'นำกลับมาขายแล้ว')}
          className="btn-primary mb-4 w-full"
        >
          นำกลับมาขาย
        </button>
      )}

      {tabs.length > 1 && (
        <div className="mb-4 flex justify-between border-b border-line">
          {tabs.map(({ key, label }) => (
            <button
              key={key}
              onClick={() => {
                setTab(key);
                setAmount('');
                setNote('');
              }}
              className={`-mb-px tab py-2 text-[15px] ${tab === key ? 'tab-on' : ''}`}
            >
              {label}
            </button>
          ))}
        </div>
      )}

      {tab === 'receive' && warehouse && (
        <div className="space-y-3">
          <p className="rounded-lg bg-navy-soft px-3 py-2 text-sm text-navy">
            สาขานี้รับของจาก{warehouse}เท่านั้น ของที่เติมจะถูกตัดออกจากสต็อก{warehouse}
          </p>
          <button disabled={!onSend} onClick={onSend} className="btn-primary w-full">
            เติมจาก{warehouse}
          </button>
        </div>
      )}

      {tab === 'receive' && !warehouse && (
        <div className="space-y-3">
          <label className="block text-sm text-slate-600">
            จำนวนที่รับเข้า ({unit})
            <input autoFocus inputMode="decimal" type="number" min="0" value={amount} onChange={(e) => setAmount(e.target.value)} className="field mt-1 text-xl" />
          </label>
          <label className="block text-sm text-slate-600">
            ราคาทุนใหม่ต่อ{unit} (ไม่ใส่ = ใช้ {baht(p.cost_price)})
            <input inputMode="decimal" type="number" min="0" value={cost} onChange={(e) => setCost(e.target.value)} className="field mt-1" />
          </label>
          <input value={note} onChange={(e) => setNote(e.target.value)} placeholder="หมายเหตุ เช่น ซื้อจากแม็คโคร" className="field" />
          <button
            disabled={busy || !(n > 0)}
            onClick={() => run(() => receiveStock(p.product_id, n, cost === '' ? null : parseFloat(cost), note || null), `รับเข้า ${qty(n)} ${unit} แล้ว`)}
            className="btn-primary w-full"
          >
            {n > 0 ? `รับเข้า · คงเหลือจะเป็น ${qty(p.stock_quantity + n)} ${unit}` : 'รับเข้า'}
          </button>
        </div>
      )}

      {tab === 'remove' && (
        <div className="space-y-3">
          <div className="grid grid-cols-2 gap-1">
            {REMOVE_REASONS.map((r) => (
              <button
                key={r}
                onClick={() => setReason(r)}
                className={`rounded-lg py-2 text-sm ${
                  reason === r ? 'border-2 border-red-600 font-semibold text-red-700' : 'border border-line text-slate-600'
                }`}
              >
                {MOVE_LABELS[r]}
              </button>
            ))}
          </div>
          <label className="block text-sm text-slate-600">
            จำนวนที่เอาออก ({unit})
            <input inputMode="decimal" type="number" min="0" value={amount} onChange={(e) => setAmount(e.target.value)} className="field mt-1 text-xl" />
          </label>
          <input value={note} onChange={(e) => setNote(e.target.value)} placeholder="หมายเหตุ เช่น หมดอายุ 5 ธ.ค." className="field" />
          {n > 0 && (
            <p className={`text-sm ${n > p.stock_quantity ? 'text-red-600' : 'text-slate-500'}`}>
              {n > p.stock_quantity
                ? `มีไม่พอ เหลือแค่ ${qty(p.stock_quantity)} ${unit}`
                : `มูลค่าทุน ${baht(n * p.cost_price)} · คงเหลือจะเป็น ${qty(p.stock_quantity - n)} ${unit}`}
            </p>
          )}
          <button
            disabled={busy || !(n > 0) || n > p.stock_quantity}
            onClick={() => run(() => removeStock(p.product_id, n, reason, note || null), `เอาออก ${qty(n)} ${unit} (${MOVE_LABELS[reason]}) แล้ว`)}
            className="btn w-full bg-red-600 text-white"
          >
            เอาออก · {MOVE_LABELS[reason]}
          </button>
        </div>
      )}

      {tab === 'count' && (
        <div className="space-y-3">
          <label className="block text-sm text-slate-600">
            นับได้จริง ({unit})
            <input autoFocus inputMode="decimal" type="number" min="0" value={amount} onChange={(e) => setAmount(e.target.value)} className="field mt-1 text-xl" />
          </label>
          <input value={note} onChange={(e) => setNote(e.target.value)} placeholder="หมายเหตุ เช่น นับประจำเดือน" className="field" />
          {amount !== '' && n >= 0 && (
            <p className={`text-sm ${n < p.stock_quantity ? 'text-red-600' : 'text-brand'}`}>
              {n === p.stock_quantity ? 'ตรงกับในระบบ' : `${n < p.stock_quantity ? 'ขาด' : 'เกิน'} ${qty(Math.abs(n - p.stock_quantity))} ${unit}`}
            </p>
          )}
          <button
            disabled={busy || amount === '' || !(n >= 0)}
            onClick={() => run(() => adjustStock(p.product_id, n, note || null), 'บันทึกยอดนับแล้ว')}
            className="btn-primary w-full"
          >
            บันทึกยอดนับ
          </button>
        </div>
      )}

      {tab === 'history' && <ProductHistory product={p} onError={onError} />}

      {tab === 'edit' && (
        <div className="space-y-4">
          <ImagePicker
            url={p.image_url}
            busy={busy}
            onPick={(file) => run(async () => setProductImage(p.product_id, await shrinkImage(file), p.image_url), 'บันทึกรูปแล้ว')}
            onRemove={() => run(() => removeProductImage(p.product_id, p.image_url), 'ลบรูปแล้ว')}
          />
          <ProductForm product={p} categories={categories} onSaved={() => onDone('บันทึกแล้ว')} onError={onError} />
          <button
            disabled={busy}
            onClick={() => {
              if (confirm(`เลิกขาย "${p.name}"? ประวัติยังอยู่ครบ และนำกลับมาขายได้จากแถบ "เลิกขาย"`)) {
                run(() => archiveProduct(p.product_id), 'ย้ายไปเลิกขายแล้ว');
              }
            }}
            className="w-full py-3 text-center font-semibold text-red-600 disabled:opacity-40"
          >
            เลิกขายสินค้านี้
          </button>
        </div>
      )}
    </Sheet>
  );
}

function ProductHistory({ product: p, onError }: { product: Product; onError: (msg: string) => void }) {
  const [moves, setMoves] = useState<StockMove[] | null>(null);
  useEffect(() => {
    productMoves(p.product_id)
      .then(setMoves)
      .catch((e) => {
        setMoves([]);
        onError(errorText(e));
      });
  }, [p.product_id, onError]);

  if (!moves) return <div className="h-40 animate-pulse bg-slate-50" />;
  if (moves.length === 0) return <p className="py-8 text-center text-sm text-slate-500">ยังไม่มีความเคลื่อนไหว</p>;
  return (
    <ul className="rows divide-y divide-line">
      {moves.map((m) => (
        <MoveRow key={m.movement_id} move={m} unit={UNIT_LABELS[p.unit]} />
      ))}
    </ul>
  );
}

function ProductForm({
  product,
  categories,
  defaultCategory = '',
  onSaved,
  onError,
}: {
  product?: Product;
  categories: string[];
  defaultCategory?: string;
  onSaved: () => void;
  onError: (msg: string) => void;
}) {
  const [f, setF] = useState({
    name: product?.name ?? '',
    category: product?.category ?? defaultCategory,
    unit: (product?.unit ?? 'item') as ProductUnit,
    price: product ? String(product.price) : '',
    cost_price: product ? String(product.cost_price) : '',
    low_stock_at: product ? String(product.low_stock_at) : '5',
    sku: product?.sku ?? '',
    initial_stock: '',
  });
  const vatShop = useProfile().receipt?.vat_registered === true;
  const [vatExempt, setVatExempt] = useState(product?.vat_exempt ?? false);
  const [busy, setBusy] = useState(false);
  const [photo, setPhoto] = useState<{ blob: Blob; preview: string } | null>(null);
  const set = (k: keyof typeof f) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) =>
    setF({ ...f, [k]: e.target.value });

  const price = parseFloat(f.price);
  const cost = parseFloat(f.cost_price) || 0;
  const margin = price > 0 ? Math.round(((price - cost) / price) * 100) : null;

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    try {
      const id = await saveProduct({
        product_id: product?.product_id ?? null,
        name: f.name,
        category: f.category,
        unit: f.unit,
        price,
        cost_price: cost,
        low_stock_at: parseFloat(f.low_stock_at) || 0,
        sku: f.sku || null,
        initial_stock: parseFloat(f.initial_stock) || 0,
        // only shops with VAT see the box; others leave the flag as it is
        vat_exempt: vatShop ? vatExempt : undefined,
      });
      if (photo) {
        try {
          await setProductImage(id, photo.blob, null);
        } catch (err) {
          onError(`บันทึกสินค้าแล้ว แต่อัปโหลดรูปไม่สำเร็จ: ${errorText(err)}`);
        }
      }
      onSaved();
    } catch (err) {
      onError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <form onSubmit={submit} className="space-y-3">
      {!product && (
        <ImagePicker
          url={photo?.preview ?? null}
          onPick={async (file) => {
            try {
              const blob = await shrinkImage(file);
              setPhoto({ blob, preview: URL.createObjectURL(blob) });
            } catch (err) {
              onError(errorText(err));
            }
          }}
          onRemove={() => setPhoto(null)}
        />
      )}
      <input required value={f.name} onChange={set('name')} placeholder="ชื่อสินค้า" className="field" />
      <div className="grid grid-cols-2 gap-2">
        <input list="categories" value={f.category} onChange={set('category')} placeholder="หมวด เช่น เครื่องดื่ม" className="field" />
        <datalist id="categories">
          {categories.map((c) => (
            <option key={c} value={c} />
          ))}
        </datalist>
        <select value={f.unit} onChange={set('unit')} className="field">
          {(Object.keys(UNIT_LABELS) as ProductUnit[]).map((u) => (
            <option key={u} value={u}>
              ขายเป็น{UNIT_LABELS[u]}
            </option>
          ))}
        </select>
      </div>
      <div className="grid grid-cols-2 gap-2">
        <label className="text-sm text-slate-600">
          ราคาขาย
          <input required inputMode="decimal" type="number" min="0" step="0.01" value={f.price} onChange={set('price')} className="field mt-1" />
        </label>
        <label className="text-sm text-slate-600">
          ราคาทุน
          <input inputMode="decimal" type="number" min="0" step="0.01" value={f.cost_price} onChange={set('cost_price')} className="field mt-1" />
        </label>
      </div>
      {margin !== null && <p className="text-sm text-slate-500">กำไรต่อหน่วย {baht(price - cost)} ({margin}%)</p>}
      <div className="grid grid-cols-2 gap-2">
        {!product && (
          <label className="text-sm text-slate-600">
            สต็อกตอนนี้
            <input inputMode="decimal" type="number" min="0" value={f.initial_stock} onChange={set('initial_stock')} placeholder="0" className="field mt-1" />
          </label>
        )}
        <label className="text-sm text-slate-600">
          เตือนเมื่อเหลือ
          <input inputMode="decimal" type="number" min="0" value={f.low_stock_at} onChange={set('low_stock_at')} className="field mt-1" />
        </label>
        <label className="text-sm text-slate-600">
          รหัส/บาร์โค้ด
          <input value={f.sku} onChange={set('sku')} placeholder="ไม่บังคับ" className="field mt-1" />
        </label>
      </div>
      {vatShop && (
        <label className="flex items-center gap-3 py-1 text-sm">
          <input
            type="checkbox"
            className="h-5 w-5 accent-brand"
            checked={vatExempt}
            onChange={(e) => setVatExempt(e.target.checked)}
          />
          สินค้ายกเว้น VAT (เช่น ผักสด ไข่ ข้าวสาร)
        </label>
      )}
      <button type="submit" disabled={busy} className="btn-primary w-full">
        {busy ? 'กำลังบันทึก…' : 'บันทึก'}
      </button>
    </form>
  );
}
