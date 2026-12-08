'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { Minus, Plus, Search, Trash2 } from 'lucide-react';
import ProductImage from '@/components/ProductImage';
import Sheet from '@/components/Sheet';
import { useToast } from '@/components/Toast';
import { cachedProducts, checkout, listProducts } from '@/lib/api';
import { PAYMENT_LABELS, UNIT_LABELS, baht, errorText, lineTotal, qty } from '@/lib/format';
import type { CartLine, PaymentMethod, Product } from '@/types/database';

const CART_KEY = 'stock_cart_v1';
const ALL = 'ทั้งหมด';

const step = (p: Product) => (p.unit === 'kg' ? 0.1 : 1);
const roundQty = (p: Product, n: number) => (p.unit === 'kg' ? Math.round(n * 1000) / 1000 : Math.round(n));

export default function SellPage() {
  const [products, setProducts] = useState<Product[]>([]);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [search, setSearch] = useState('');
  const [category, setCategory] = useState(ALL);

  const [cart, setCart] = useState<CartLine[]>([]);
  const [cartReady, setCartReady] = useState(false);
  const [cartOpen, setCartOpen] = useState(false);
  const [weighing, setWeighing] = useState<Product | null>(null);

  const [payment, setPayment] = useState<PaymentMethod>('cash');
  const [discount, setDiscount] = useState('');
  const [received, setReceived] = useState('');
  const [saving, setSaving] = useState(false);
  const toast = useToast();

  const refresh = useCallback(async () => {
    try {
      setProducts(await listProducts());
      setLoadError(null);
    } catch (e) {
      setLoadError(errorText(e));
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    const cached = cachedProducts();
    if (cached) {
      setProducts(cached);
      setLoading(false);
    }
    try {
      const saved = localStorage.getItem(CART_KEY);
      if (saved) setCart(JSON.parse(saved));
    } catch {
      // ignore a broken saved cart
    }
    setCartReady(true);
    refresh();
  }, [refresh]);

  useEffect(() => {
    if (cartReady) localStorage.setItem(CART_KEY, JSON.stringify(cart));
  }, [cart, cartReady]);

  const byId = useMemo(() => new Map(products.map((p) => [p.product_id, p])), [products]);

  const categories = useMemo(
    () => [ALL, ...Array.from(new Set(products.map((p) => p.category))).sort((a, b) => a.localeCompare(b, 'th'))],
    [products]
  );

  const shown = useMemo(() => {
    const q = search.trim().toLowerCase();
    return products.filter(
      (p) =>
        (category === ALL || p.category === category) &&
        (!q || p.name.toLowerCase().includes(q) || (p.sku ?? '').toLowerCase().includes(q))
    );
  }, [products, search, category]);

  const withImages = useMemo(() => shown.some((p) => p.image_url), [shown]);

  const inCart = useMemo(() => new Map(cart.map((l) => [l.product_id, l.quantity])), [cart]);

  const lines = useMemo(
    () =>
      cart
        .map((l) => ({ ...l, product: byId.get(l.product_id) }))
        .filter((l): l is CartLine & { product: Product } => !!l.product),
    [cart, byId]
  );
  const subtotal = useMemo(() => lines.reduce((s, l) => s + lineTotal(l.product.price, l.quantity), 0), [lines]);
  const discountNum = Math.max(0, Math.round((parseFloat(discount) || 0) * 100) / 100);
  const total = Math.max(0, Math.round((subtotal - discountNum) * 100) / 100);
  const receivedNum = parseFloat(received) || 0;
  const change = Math.round((receivedNum - total) * 100) / 100;

  const setQty = (p: Product, n: number) => {
    const q = Math.min(p.stock_quantity, roundQty(p, n));
    setCart((prev) => {
      if (q <= 0) return prev.filter((l) => l.product_id !== p.product_id);
      const has = prev.some((l) => l.product_id === p.product_id);
      return has
        ? prev.map((l) => (l.product_id === p.product_id ? { ...l, quantity: q } : l))
        : [...prev, { product_id: p.product_id, quantity: q }];
    });
    if (n > p.stock_quantity) toast.show(`${p.name} เหลือ ${qty(p.stock_quantity)} ${UNIT_LABELS[p.unit]}`, 'error');
  };

  const tapProduct = (p: Product) => {
    if (p.stock_quantity <= 0) return;
    if (p.unit === 'kg') setWeighing(p);
    else setQty(p, (inCart.get(p.product_id) ?? 0) + 1);
  };

  const submit = async () => {
    if (lines.length === 0) return;
    setSaving(true);
    try {
      const res = await checkout(
        lines.map((l) => ({ product_id: l.product_id, quantity: l.quantity })),
        payment,
        discountNum
      );
      setCart([]);
      setDiscount('');
      setReceived('');
      setCartOpen(false);
      toast.show(`บันทึกการขายแล้ว ${baht(res.total_amount)}`);
      refresh();
    } catch (e) {
      toast.show(`บันทึกไม่สำเร็จ: ${errorText(e)}`, 'error');
      refresh();
    } finally {
      setSaving(false);
    }
  };

  return (
    <>
      <header className="sticky top-0 z-20 space-y-1 border-b border-line bg-white/95 px-4 pt-3 backdrop-blur">
        <div className="relative">
          <Search className="pointer-events-none absolute left-3 top-1/2 h-5 w-5 -translate-y-1/2 text-slate-400" />
          <input
            type="search"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="ค้นหาสินค้า"
            className="field pl-10"
          />
        </div>
        {categories.length > 2 && (
          <div className="-mx-4 flex gap-4 overflow-x-auto px-4 [scrollbar-width:none]">
            {categories.map((c) => (
              <button
                key={c}
                onClick={() => setCategory(c)}
                className={`tab ${category === c ? 'tab-on' : ''}`}
              >
                {c}
              </button>
            ))}
          </div>
        )}
      </header>

      <main className={`px-4 ${lines.length ? 'pb-20' : 'pb-4'}`}>
        {loadError && (
          <p className="my-3 border-l-2 border-red-600 pl-3 text-sm text-red-700">โหลดสินค้าไม่สำเร็จ: {loadError}</p>
        )}
        {loading ? (
          <div className="-mx-4">
            {Array.from({ length: 8 }).map((_, i) => (
              <div key={i} className="h-14 animate-pulse border-b border-line bg-slate-50" />
            ))}
          </div>
        ) : shown.length === 0 ? (
          <p className="py-12 text-center text-slate-500">
            {products.length === 0 ? 'ยังไม่มีสินค้า เพิ่มได้ที่แท็บ "สต็อก"' : 'ไม่พบสินค้า'}
          </p>
        ) : (
          <ul className="-mx-4 divide-y divide-line border-b border-line">
            {shown.map((p) => {
              const q = inCart.get(p.product_id);
              const out = p.stock_quantity <= 0;
              const low = !out && p.stock_quantity <= p.low_stock_at;
              return (
                <li key={p.product_id} className={`flex items-center gap-2 px-4 py-2 ${q ? 'bg-brand-soft' : ''}`}>
                  {withImages && (
                    <button onClick={() => tapProduct(p)} disabled={out} tabIndex={-1} aria-hidden className="disabled:opacity-50">
                      <ProductImage url={p.image_url} size={48} />
                    </button>
                  )}
                  <button
                    onClick={() => tapProduct(p)}
                    disabled={out}
                    className="min-w-0 flex-1 py-1 text-left disabled:opacity-50"
                  >
                    <p className="truncate font-medium">{p.name}</p>
                    <p className="text-sm text-slate-500">
                      <span className="font-semibold text-ink">{baht(p.price)}</span>/{UNIT_LABELS[p.unit]}
                      <span className={`ml-2 ${out ? 'text-red-600' : low ? 'text-amber-600' : ''}`}>
                        {out ? 'หมด' : `เหลือ ${qty(p.stock_quantity)}`}
                      </span>
                    </p>
                  </button>
                  {q ? (
                    <div className="flex items-center text-brand">
                      <button
                        aria-label="ลด"
                        onClick={() => setQty(p, q - step(p))}
                        className="icon-btn text-brand"
                      >
                        <Minus className="h-5 w-5" />
                      </button>
                      <button
                        onClick={() => p.unit === 'kg' && setWeighing(p)}
                        className="min-w-8 text-center text-lg font-bold tabular-nums text-ink"
                      >
                        {qty(q)}
                      </button>
                      <button
                        aria-label="เพิ่ม"
                        onClick={() => setQty(p, q + step(p))}
                        className="icon-btn text-brand"
                      >
                        <Plus className="h-5 w-5" />
                      </button>
                    </div>
                  ) : (
                    <button
                      aria-label={`เพิ่ม ${p.name}`}
                      onClick={() => tapProduct(p)}
                      disabled={out}
                      className="icon-btn text-brand disabled:text-slate-300"
                    >
                      <Plus className="h-7 w-7" strokeWidth={2.25} />
                    </button>
                  )}
                </li>
              );
            })}
          </ul>
        )}
      </main>

      {lines.length > 0 && !cartOpen && (
        <div className="fixed inset-x-0 bottom-[calc(4rem+env(safe-area-inset-bottom))] z-20 px-4 pb-2">
          <button
            onClick={() => setCartOpen(true)}
            className="mx-auto flex w-full max-w-xl items-center justify-between rounded-none bg-brand px-5 py-3.5 text-white active:bg-ink"
          >
            <span className="font-medium">{lines.length} รายการ</span>
            <span className="text-lg font-bold tabular-nums">{baht(subtotal)}</span>
          </button>
        </div>
      )}

      {cartOpen && (
        <Sheet
          title="รายการขาย"
          onClose={() => setCartOpen(false)}
          footer={
            <button onClick={submit} disabled={saving || lines.length === 0} className="btn-primary w-full text-lg">
              {saving ? 'กำลังบันทึก…' : `บันทึกการขาย ${baht(total)}`}
            </button>
          }
        >
          {lines.length === 0 ? (
            <p className="py-8 text-center text-slate-500">ยังไม่มีสินค้า</p>
          ) : (
            <div className="space-y-4">
              <ul className="divide-y divide-line">
                {lines.map(({ product: p, quantity }) => (
                  <li key={p.product_id} className="flex items-center gap-2 py-2.5">
                    <div className="min-w-0 flex-1">
                      <p className="truncate font-medium">{p.name}</p>
                      <p className="text-sm text-slate-500">
                        {qty(quantity)} {UNIT_LABELS[p.unit]} × {baht(p.price)}
                      </p>
                    </div>
                    <p className="font-semibold tabular-nums">{baht(lineTotal(p.price, quantity))}</p>
                    <button
                      aria-label={`ลบ ${p.name}`}
                      onClick={() => setQty(p, 0)}
                      className="icon-btn text-slate-400 active:text-red-600"
                    >
                      <Trash2 className="h-5 w-5" />
                    </button>
                  </li>
                ))}
              </ul>

              <div className="grid grid-cols-2 gap-2">
                {(['cash', 'transfer'] as const).map((m) => (
                  <button
                    key={m}
                    onClick={() => setPayment(m)}
                    className={`rounded-none py-3 ${
                      payment === m ? 'border-2 border-ink font-semibold' : 'border border-line text-slate-500'
                    }`}
                  >
                    {PAYMENT_LABELS[m]}
                  </button>
                ))}
              </div>

              <div className="grid grid-cols-2 gap-2">
                <label className="text-sm text-slate-600">
                  ส่วนลด (บาท)
                  <input
                    inputMode="decimal"
                    type="number"
                    min="0"
                    value={discount}
                    onChange={(e) => setDiscount(e.target.value)}
                    placeholder="0"
                    className="field mt-1"
                  />
                </label>
                {payment === 'cash' && (
                  <label className="text-sm text-slate-600">
                    รับเงินมา (บาท)
                    <input
                      inputMode="decimal"
                      type="number"
                      min="0"
                      value={received}
                      onChange={(e) => setReceived(e.target.value)}
                      placeholder="0"
                      className="field mt-1"
                    />
                  </label>
                )}
              </div>

              <dl className="space-y-1 border-t-2 border-ink pt-3 tabular-nums">
                <div className="flex justify-between text-slate-600">
                  <dt>รวม</dt>
                  <dd>{baht(subtotal)}</dd>
                </div>
                {discountNum > 0 && (
                  <div className="flex justify-between text-slate-600">
                    <dt>ส่วนลด</dt>
                    <dd>-{baht(discountNum)}</dd>
                  </div>
                )}
                <div className="flex justify-between text-xl font-bold">
                  <dt>ยอดสุทธิ</dt>
                  <dd>{baht(total)}</dd>
                </div>
                {payment === 'cash' && receivedNum > 0 && (
                  <div className={`flex justify-between text-lg font-semibold ${change < 0 ? 'text-red-600' : 'text-brand'}`}>
                    <dt>{change < 0 ? 'ยังขาด' : 'เงินทอน'}</dt>
                    <dd>{baht(Math.abs(change))}</dd>
                  </div>
                )}
              </dl>
            </div>
          )}
        </Sheet>
      )}

      {weighing && (
        <WeightSheet
          product={weighing}
          current={inCart.get(weighing.product_id) ?? 0}
          onClose={() => setWeighing(null)}
          onSet={(n) => {
            setQty(weighing, n);
            setWeighing(null);
          }}
        />
      )}

      {toast.node}
    </>
  );
}

function WeightSheet({
  product,
  current,
  onClose,
  onSet,
}: {
  product: Product;
  current: number;
  onClose: () => void;
  onSet: (n: number) => void;
}) {
  const [value, setValue] = useState(current ? String(current) : '');
  const n = parseFloat(value) || 0;
  return (
    <Sheet
      title={product.name}
      onClose={onClose}
      footer={
        <button onClick={() => onSet(n)} disabled={n < 0} className="btn-primary w-full text-lg">
          {n > 0 ? `ใส่ ${qty(n)} กก. · ${baht(lineTotal(product.price, n))}` : 'เอาออก'}
        </button>
      }
    >
      <p className="mb-3 text-sm text-slate-500">
        {baht(product.price)}/กก. · เหลือ {qty(product.stock_quantity)} กก.
      </p>
      <input
        autoFocus
        inputMode="decimal"
        type="number"
        min="0"
        step="0.001"
        value={value}
        onChange={(e) => setValue(e.target.value)}
        placeholder="น้ำหนัก (กก.)"
        className="field text-2xl"
      />
      <div className="mt-3 grid grid-cols-4 gap-2">
        {[0.25, 0.5, 1, 2].map((w) => (
          <button key={w} onClick={() => setValue(String(w))} className="border border-line py-2.5 font-semibold active:bg-brand-soft">
            {qty(w)}
          </button>
        ))}
      </div>
    </Sheet>
  );
}
