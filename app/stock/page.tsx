'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { Plus, Search } from 'lucide-react';
import Sheet from '@/components/Sheet';
import { useToast } from '@/components/Toast';
import { adjustStock, archiveProduct, cachedProducts, listProducts, receiveStock, saveProduct } from '@/lib/api';
import { UNIT_LABELS, baht, errorText, qty } from '@/lib/format';
import type { Product, ProductUnit } from '@/types/database';

type Filter = 'all' | 'low' | 'out';
const FILTERS: { key: Filter; label: string }[] = [
  { key: 'all', label: 'ทั้งหมด' },
  { key: 'low', label: 'ใกล้หมด' },
  { key: 'out', label: 'หมดแล้ว' },
];

const isOut = (p: Product) => p.stock_quantity <= 0;
const isLow = (p: Product) => !isOut(p) && p.stock_quantity <= p.low_stock_at;

export default function StockPage() {
  const [products, setProducts] = useState<Product[]>([]);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');
  const [filter, setFilter] = useState<Filter>('all');
  const [open, setOpen] = useState<Product | 'new' | null>(null);
  const toast = useToast();
  const showToast = toast.show;

  const refresh = useCallback(async () => {
    try {
      setProducts(await listProducts());
    } catch (e) {
      showToast(`โหลดสินค้าไม่สำเร็จ: ${errorText(e)}`, 'error');
    } finally {
      setLoading(false);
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
    return products.filter(
      (p) =>
        (filter === 'all' || (filter === 'low' ? isLow(p) : isOut(p))) &&
        (!q || p.name.toLowerCase().includes(q) || (p.sku ?? '').toLowerCase().includes(q))
    );
  }, [products, search, filter]);

  const done = (text: string) => {
    setOpen(null);
    toast.show(text);
    refresh();
  };

  return (
    <>
      <header className="sticky top-0 z-20 space-y-2 bg-slate-100/95 px-4 pb-2 pt-3 backdrop-blur">
        <div className="flex gap-2">
          <div className="relative flex-1">
            <Search className="pointer-events-none absolute left-3 top-1/2 h-5 w-5 -translate-y-1/2 text-slate-400" />
            <input
              type="search"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              placeholder="ค้นหาสินค้า"
              className="field pl-10"
            />
          </div>
          <button onClick={() => setOpen('new')} className="btn-primary px-3" aria-label="เพิ่มสินค้า">
            <Plus className="h-5 w-5" />
            <span className="hidden min-[380px]:inline">เพิ่ม</span>
          </button>
        </div>
        <div className="flex gap-2">
          {FILTERS.map(({ key, label }) => {
            const n = key === 'low' ? counts.low : key === 'out' ? counts.out : products.length;
            return (
              <button
                key={key}
                onClick={() => setFilter(key)}
                className={`rounded-none px-4 py-1.5 text-sm font-medium ${
                  filter === key ? 'bg-emerald-700 text-white' : 'bg-white text-slate-700 ring-1 ring-slate-200'
                }`}
              >
                {label} {n}
              </button>
            );
          })}
        </div>
      </header>

      <main className="px-4 pb-4 pt-1">
        <p className="mb-2 text-sm text-slate-500">
          มูลค่าสต็อกตามราคาทุน <span className="font-semibold text-slate-900">{baht(counts.value)}</span>
        </p>
        {loading ? (
          <div className="space-y-2">
            {Array.from({ length: 8 }).map((_, i) => (
              <div key={i} className="card h-16 animate-pulse" />
            ))}
          </div>
        ) : shown.length === 0 ? (
          <p className="py-12 text-center text-slate-500">
            {products.length === 0 ? 'ยังไม่มีสินค้า กด "เพิ่ม" เพื่อเริ่ม' : 'ไม่พบสินค้า'}
          </p>
        ) : (
          <ul className="card divide-y divide-slate-100 overflow-hidden">
            {shown.map((p) => (
              <li key={p.product_id}>
                <button onClick={() => setOpen(p)} className="flex w-full items-center gap-3 px-4 py-3 text-left active:bg-slate-50">
                  <div className="min-w-0 flex-1">
                    <p className="truncate font-medium">{p.name}</p>
                    <p className="truncate text-sm text-slate-500">
                      {p.category} · {baht(p.price)}/{UNIT_LABELS[p.unit]}
                    </p>
                  </div>
                  <div
                    className={`text-right font-semibold tabular-nums ${
                      isOut(p) ? 'text-red-600' : isLow(p) ? 'text-amber-600' : 'text-slate-900'
                    }`}
                  >
                    {qty(p.stock_quantity)}
                    <span className="ml-1 text-sm font-normal text-slate-500">{UNIT_LABELS[p.unit]}</span>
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
            categories={Array.from(new Set(products.map((p) => p.category)))}
            onSaved={() => done('เพิ่มสินค้าแล้ว')}
            onError={(m) => toast.show(m, 'error')}
          />
        </Sheet>
      )}
      {open && open !== 'new' && (
        <ProductSheet
          product={open}
          categories={Array.from(new Set(products.map((p) => p.category)))}
          onClose={() => setOpen(null)}
          onDone={done}
          onError={(m) => toast.show(m, 'error')}
        />
      )}
      {toast.node}
    </>
  );
}

type Tab = 'receive' | 'count' | 'edit';

function ProductSheet({
  product: p,
  categories,
  onClose,
  onDone,
  onError,
}: {
  product: Product;
  categories: string[];
  onClose: () => void;
  onDone: (msg: string) => void;
  onError: (msg: string) => void;
}) {
  const [tab, setTab] = useState<Tab>('receive');
  const [amount, setAmount] = useState('');
  const [cost, setCost] = useState('');
  const [note, setNote] = useState('');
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

  const tabs: { key: Tab; label: string }[] = [
    { key: 'receive', label: 'รับของเข้า' },
    { key: 'count', label: 'นับสต็อก' },
    { key: 'edit', label: 'แก้ไข' },
  ];

  return (
    <Sheet title={p.name} onClose={onClose}>
      <p className="mb-3 text-slate-600">
        คงเหลือ <span className="text-2xl font-bold text-slate-900 tabular-nums">{qty(p.stock_quantity)}</span> {unit}
        <span className="ml-2 text-sm">ทุน {baht(p.cost_price)} · ขาย {baht(p.price)}</span>
      </p>

      <div className="mb-4 grid grid-cols-3 gap-1 rounded-none bg-slate-100 p-1">
        {tabs.map(({ key, label }) => (
          <button
            key={key}
            onClick={() => {
              setTab(key);
              setAmount('');
              setNote('');
            }}
            className={`rounded-none py-2 text-sm font-semibold ${tab === key ? 'bg-white shadow-sm' : 'text-slate-600'}`}
          >
            {label}
          </button>
        ))}
      </div>

      {tab === 'receive' && (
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

      {tab === 'count' && (
        <div className="space-y-3">
          <label className="block text-sm text-slate-600">
            นับได้จริง ({unit})
            <input autoFocus inputMode="decimal" type="number" min="0" value={amount} onChange={(e) => setAmount(e.target.value)} className="field mt-1 text-xl" />
          </label>
          <input value={note} onChange={(e) => setNote(e.target.value)} placeholder="หมายเหตุ เช่น ของเสีย, นับประจำเดือน" className="field" />
          {amount !== '' && n >= 0 && (
            <p className={`text-sm ${n < p.stock_quantity ? 'text-red-600' : 'text-emerald-700'}`}>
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

      {tab === 'edit' && (
        <div className="space-y-4">
          <ProductForm product={p} categories={categories} onSaved={() => onDone('บันทึกแล้ว')} onError={onError} />
          <button
            disabled={busy}
            onClick={() => {
              if (confirm(`ซ่อน "${p.name}" จากรายการขาย? ประวัติการขายยังอยู่ครบ`)) {
                run(() => archiveProduct(p.product_id), 'ซ่อนสินค้าแล้ว');
              }
            }}
            className="btn w-full border border-red-200 text-red-600"
          >
            เลิกขายสินค้านี้
          </button>
        </div>
      )}
    </Sheet>
  );
}

function ProductForm({
  product,
  categories,
  onSaved,
  onError,
}: {
  product?: Product;
  categories: string[];
  onSaved: () => void;
  onError: (msg: string) => void;
}) {
  const [f, setF] = useState({
    name: product?.name ?? '',
    category: product?.category ?? '',
    unit: (product?.unit ?? 'item') as ProductUnit,
    price: product ? String(product.price) : '',
    cost_price: product ? String(product.cost_price) : '',
    low_stock_at: product ? String(product.low_stock_at) : '5',
    sku: product?.sku ?? '',
    initial_stock: '',
  });
  const [busy, setBusy] = useState(false);
  const set = (k: keyof typeof f) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) =>
    setF({ ...f, [k]: e.target.value });

  const price = parseFloat(f.price);
  const cost = parseFloat(f.cost_price) || 0;
  const margin = price > 0 ? Math.round(((price - cost) / price) * 100) : null;

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    setBusy(true);
    try {
      await saveProduct({
        product_id: product?.product_id ?? null,
        name: f.name,
        category: f.category,
        unit: f.unit,
        price,
        cost_price: cost,
        low_stock_at: parseFloat(f.low_stock_at) || 0,
        sku: f.sku || null,
        initial_stock: parseFloat(f.initial_stock) || 0,
      });
      onSaved();
    } catch (err) {
      onError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <form onSubmit={submit} className="space-y-3">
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
      <button type="submit" disabled={busy} className="btn-primary w-full">
        {busy ? 'กำลังบันทึก…' : 'บันทึก'}
      </button>
    </form>
  );
}
