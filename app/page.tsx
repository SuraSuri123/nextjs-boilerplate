'use client';

import React, { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import {
  Search,
  ShoppingCart,
  Leaf,
  Plus,
  Minus,
  Trash2,
  X,
  CreditCard,
  Banknote,
  Smartphone,
  Printer,
  Download,
  CheckCircle2,
  Store,
  LayoutDashboard,
  Tag,
} from 'lucide-react';
import { createClient } from '@/lib/supabase/client';
import type {
  CartItem,
  CheckoutReceipt,
  PaymentMethod,
  Product,
  ProductCategory,
} from '@/types/database';

const CATEGORIES: Array<'All' | ProductCategory> = [
  'All',
  'Produce',
  'Dairy',
  'Bakery',
  'Meat',
  'Pantry',
];

const TAX_RATE = 0.07;
const CART_STORAGE_KEY = 'freshmart_cart_v1';

const PROMO_CODES: Record<string, number> = {
  FRESH10: 0.1,  // 10% off
  SAVE5: 5,      // Flat $5 off
};

export default function StorefrontPage() {
  const supabase = useMemo(() => createClient(), []);

  // Catalog state
  const [products, setProducts] = useState<Product[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  // Filters
  const [selectedCategory, setSelectedCategory] = useState<'All' | ProductCategory>('All');
  const [organicOnly, setOrganicOnly] = useState(false);
  const [searchQuery, setSearchQuery] = useState('');

  // Per-product selector quantities
  const [selectedQty, setSelectedQty] = useState<Record<number, number>>({});

  // Cart state
  const [cart, setCart] = useState<CartItem[]>([]);
  const [cartHydrated, setCartHydrated] = useState(false);
  const [isCartOpen, setIsCartOpen] = useState(false);

  // Promo & Checkout state
  const [promoInput, setPromoInput] = useState('');
  const [appliedPromo, setAppliedPromo] = useState<string | null>(null);
  const [isCheckoutOpen, setIsCheckoutOpen] = useState(false);
  const [paymentMethod, setPaymentMethod] = useState<PaymentMethod>('Credit Card');
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [checkoutError, setCheckoutError] = useState<string | null>(null);
  const [receipt, setReceipt] = useState<CheckoutReceipt | null>(null);

  // Fetch products
  const fetchProducts = async () => {
    setLoading(true);
    setError(null);
    const { data, error: fetchError } = await supabase
      .from('products')
      .select('*')
      .order('name', { ascending: true });

    if (fetchError) {
      setError(fetchError.message);
    } else if (data) {
      setProducts(data as Product[]);
      setSelectedQty((prev) => {
        const next = { ...prev };
        for (const p of data as Product[]) {
          if (next[p.product_id] === undefined) {
            next[p.product_id] = p.unit === 'kg' ? 0.5 : 1;
          }
        }
        return next;
      });
    }
    setLoading(false);
  };

  useEffect(() => {
    fetchProducts();
  }, []);

  // Hydrate & persist cart in localStorage
  useEffect(() => {
    try {
      const saved = localStorage.getItem(CART_STORAGE_KEY);
      if (saved) {
        setCart(JSON.parse(saved));
      }
    } catch {
      // Ignore malformed storage
    } finally {
      setCartHydrated(true);
    }
  }, []);

  useEffect(() => {
    if (cartHydrated) {
      localStorage.setItem(CART_STORAGE_KEY, JSON.stringify(cart));
    }
  }, [cart, cartHydrated]);

  // Filtered products
  const filteredProducts = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    return products.filter((p) => {
      if (selectedCategory !== 'All' && p.category !== selectedCategory) return false;
      if (organicOnly && !p.is_organic) return false;
      if (q && !p.name.toLowerCase().includes(q) && !p.sku.toLowerCase().includes(q)) {
        return false;
      }
      return true;
    });
  }, [products, selectedCategory, organicOnly, searchQuery]);

  // Smart quantity helpers
  const updateCardQty = (product: Product, rawValue: number) => {
    const max = product.stock_quantity;
    if (max <= 0) return;

    let clamped = Math.max(product.unit === 'kg' ? 0.25 : 1, Math.min(max, rawValue));
    if (product.unit !== 'kg') {
      clamped = Math.floor(clamped);
    } else {
      clamped = Math.round(clamped * 1000) / 1000;
    }
    setSelectedQty((prev) => ({ ...prev, [product.product_id]: clamped }));
  };

  const addToCart = (product: Product) => {
    if (product.stock_quantity <= 0) return;
    const qtyToAdd = selectedQty[product.product_id] ?? (product.unit === 'kg' ? 0.5 : 1);

    setCart((prev) => {
      const existing = prev.find((item) => item.product.product_id === product.product_id);
      if (existing) {
        const merged = Math.min(
          product.stock_quantity,
          Math.round((existing.quantity + qtyToAdd) * 1000) / 1000
        );
        return prev.map((item) =>
          item.product.product_id === product.product_id ? { ...item, quantity: merged } : item
        );
      }
      return [...prev, { product, quantity: Math.min(product.stock_quantity, qtyToAdd) }];
    });
    setIsCartOpen(true);
  };

  const updateCartItemQty = (productId: number, newQty: number) => {
    if (newQty <= 0) {
      setCart((prev) => prev.filter((item) => item.product.product_id !== productId));
      return;
    }
    setCart((prev) =>
      prev.map((item) => {
        if (item.product.product_id !== productId) return item;
        const capped = Math.min(item.product.stock_quantity, newQty);
        const normalized =
          item.product.unit === 'kg' ? Math.round(capped * 1000) / 1000 : Math.floor(capped);
        return { ...item, quantity: Math.max(item.product.unit === 'kg' ? 0.25 : 1, normalized) };
      })
    );
  };

  const removeFromCart = (productId: number) => {
    setCart((prev) => prev.filter((item) => item.product.product_id !== productId));
  };

  // Cart totals
  const subtotal = useMemo(
    () => cart.reduce((sum, item) => sum + item.product.price * item.quantity, 0),
    [cart]
  );

  const discountAmount = useMemo(() => {
    if (!appliedPromo) return 0;
    const value = PROMO_CODES[appliedPromo];
    if (!value) return 0;
    const raw = value < 1 ? subtotal * value : value;
    return Math.min(subtotal, Math.round(raw * 100) / 100);
  }, [appliedPromo, subtotal]);

  const taxAmount = useMemo(
    () => Math.round(Math.max(subtotal - discountAmount, 0) * TAX_RATE * 100) / 100,
    [subtotal, discountAmount]
  );

  const finalTotal = useMemo(
    () => Math.round((Math.max(subtotal - discountAmount, 0) + taxAmount) * 100) / 100,
    [subtotal, discountAmount, taxAmount]
  );

  const totalCartItems = cart.length;

  const handleApplyPromo = (e: React.FormEvent) => {
    e.preventDefault();
    const code = promoInput.trim().toUpperCase();
    if (PROMO_CODES[code]) {
      setAppliedPromo(code);
    } else {
      alert('Invalid promo code. Try FRESH10 (10% off) or SAVE5 ($5 off).');
    }
  };

  // Atomic checkout via Supabase RPC
  const handleCheckoutSubmit = async () => {
    if (cart.length === 0) return;
    setIsSubmitting(true);
    setCheckoutError(null);

    const payload = cart.map((item) => ({
      product_id: item.product.product_id,
      quantity: item.quantity,
    }));

    const { data, error: rpcError } = await supabase.rpc('process_checkout', {
      p_items: payload,
      p_payment_method: paymentMethod,
      p_discount_amount: discountAmount,
      p_customer_id: null,
    });

    setIsSubmitting(false);

    if (rpcError) {
      setCheckoutError(rpcError.message);
      return;
    }

    setReceipt(data as CheckoutReceipt);
    setCart([]);
    setAppliedPromo(null);
    setPromoInput('');
    setIsCheckoutOpen(false);
    setIsCartOpen(false);
    await fetchProducts();
  };

  const downloadReceiptTxt = () => {
    if (!receipt) return;
    const lines = [
      'FRESHMART GROCERY - DIGITAL RECEIPT',
      `Transaction: ${receipt.transaction_code}`,
      `Date: ${new Date(receipt.sale_date).toLocaleString()}`,
      `Payment: ${receipt.payment_method}`,
      '----------------------------------------',
      ...receipt.items.map(
        (i) =>
          `${i.name} (${i.quantity} ${i.unit} x $${Number(i.unit_price).toFixed(2)}) = $${Number(
            i.subtotal
          ).toFixed(2)}`
      ),
      '----------------------------------------',
      `Subtotal: $${Number(receipt.subtotal).toFixed(2)}`,
      `Discount: -$${Number(receipt.discount_amount).toFixed(2)}`,
      `Tax (7%): $${Number(receipt.tax_amount).toFixed(2)}`,
      `TOTAL:    $${Number(receipt.total_amount).toFixed(2)}`,
    ];
    const blob = new Blob([lines.join('\n')], { type: 'text/plain;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `${receipt.transaction_code}.txt`;
    a.click();
    URL.revokeObjectURL(url);
  };

  return (
    <div className="min-h-screen bg-slate-50 text-slate-900">
      {/* Top Navbar */}
      <header className="sticky top-0 z-30 border-b border-slate-200 bg-white/95 backdrop-blur">
        <div className="mx-auto flex max-w-7xl items-center justify-between px-4 py-3 sm:px-6">
          <div className="flex items-center gap-2.5">
            <div className="flex h-9 w-9 items-center justify-center rounded-lg bg-emerald-600 text-white">
              <Store className="h-5 w-5" />
            </div>
            <div>
              <h1 className="text-lg font-bold tracking-tight text-slate-900">FreshMart</h1>
              <p className="text-xs text-slate-500">Fresh Groceries &amp; Daily Essentials</p>
            </div>
          </div>

          <div className="flex items-center gap-3">
            <Link
              href="/admin"
              className="inline-flex items-center gap-1.5 rounded-lg border border-slate-200 px-3 py-2 text-sm font-medium text-slate-700 hover:bg-slate-100"
            >
              <LayoutDashboard className="h-4 w-4" />
              <span className="hidden sm:inline">Admin / POS</span>
            </Link>

            <button
              onClick={() => setIsCartOpen(true)}
              className="relative inline-flex items-center gap-2 rounded-lg bg-emerald-600 px-4 py-2 text-sm font-semibold text-white shadow-sm hover:bg-emerald-700"
            >
              <ShoppingCart className="h-4 w-4" />
              <span>Cart</span>
              {totalCartItems > 0 && (
                <span className="ml-0.5 rounded-full bg-white px-2 py-0.5 text-xs font-bold text-emerald-700">
                  {totalCartItems}
                </span>
              )}
            </button>
          </div>
        </div>
      </header>

      {/* Main Content */}
      <main className="mx-auto max-w-7xl px-4 py-6 sm:px-6">
        {/* Search & Filters */}
        <div className="mb-6 flex flex-col gap-4 rounded-xl border border-slate-200 bg-white p-4 shadow-sm md:flex-row md:items-center md:justify-between">
          <div className="relative flex-1">
            <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
            <input
              type="text"
              value={searchQuery}
              onChange={(e) => setSearchQuery(e.target.value)}
              placeholder="Search by product name or SKU..."
              className="w-full rounded-lg border border-slate-300 py-2 pl-9 pr-4 text-sm focus:border-emerald-500 focus:outline-none focus:ring-1 focus:ring-emerald-500"
            />
          </div>

          <div className="flex flex-wrap items-center gap-2">
            {CATEGORIES.map((cat) => (
              <button
                key={cat}
                onClick={() => setSelectedCategory(cat)}
                className={`rounded-full px-3.5 py-1.5 text-xs font-semibold transition ${
                  selectedCategory === cat
                    ? 'bg-emerald-600 text-white'
                    : 'bg-slate-100 text-slate-700 hover:bg-slate-200'
                }`}
              >
                {cat}
              </button>
            ))}

            <button
              onClick={() => setOrganicOnly((v) => !v)}
              className={`inline-flex items-center gap-1.5 rounded-full border px-3.5 py-1.5 text-xs font-semibold transition ${
                organicOnly
                  ? 'border-emerald-600 bg-emerald-50 text-emerald-700'
                  : 'border-slate-300 bg-white text-slate-700 hover:bg-slate-50'
              }`}
            >
              <Leaf className="h-3.5 w-3.5" />
              Organic Only
            </button>
          </div>
        </div>

        {/* Product Grid */}
        {loading ? (
          <div className="grid grid-cols-1 gap-5 sm:grid-cols-2 lg:grid-cols-4">
            {Array.from({ length: 8 }).map((_, idx) => (
              <div
                key={idx}
                className="h-80 animate-pulse rounded-xl border border-slate-200 bg-white p-4"
              />
            ))}
          </div>
        ) : error ? (
          <div className="rounded-xl border border-red-200 bg-red-50 p-6 text-center text-sm text-red-700">
            Failed to load products: {error}
          </div>
        ) : filteredProducts.length === 0 ? (
          <div className="rounded-xl border border-slate-200 bg-white p-12 text-center text-slate-500">
            No products match your current filters.
          </div>
        ) : (
          <div className="grid grid-cols-1 gap-5 sm:grid-cols-2 lg:grid-cols-4">
            {filteredProducts.map((product) => {
              const outOfStock = product.stock_quantity <= 0;
              const currentQty =
                selectedQty[product.product_id] ?? (product.unit === 'kg' ? 0.5 : 1);

              return (
                <div
                  key={product.product_id}
                  className="flex flex-col overflow-hidden rounded-xl border border-slate-200 bg-white shadow-sm transition hover:shadow-md"
                >
                  <div className="relative h-44 w-full bg-slate-100">
                    {product.image_url ? (
                      <img
                        src={product.image_url}
                        alt={product.name}
                        className="h-full w-full object-cover"
                      />
                    ) : (
                      <div className="flex h-full items-center justify-center text-xs text-slate-400">
                        No Image
                      </div>
                    )}

                    <div className="absolute left-2.5 top-2.5 flex flex-wrap gap-1.5">
                      <span className="rounded-md bg-white/90 px-2 py-0.5 text-[11px] font-semibold text-slate-700 shadow-sm">
                        {product.category}
                      </span>
                      {product.is_organic && (
                        <span className="inline-flex items-center gap-1 rounded-md bg-emerald-600 px-2 py-0.5 text-[11px] font-semibold text-white shadow-sm">
                          <Leaf className="h-3 w-3" />
                          Organic
                        </span>
                      )}
                    </div>

                    {outOfStock && (
                      <div className="absolute inset-0 flex items-center justify-center bg-slate-900/50">
                        <span className="rounded-full bg-red-600 px-3 py-1 text-xs font-bold uppercase tracking-wide text-white">
                          Out of Stock
                        </span>
                      </div>
                    )}
                  </div>

                  <div className="flex flex-1 flex-col p-4">
                    <div className="mb-1 flex items-start justify-between gap-2">
                      <h2 className="font-semibold text-slate-900 line-clamp-1">{product.name}</h2>
                      <span className="text-xs text-slate-400">{product.sku}</span>
                    </div>

                    <div className="mb-3 flex items-baseline justify-between">
                      <p className="text-lg font-bold text-emerald-700">
                        ${Number(product.price).toFixed(2)}
                        <span className="text-xs font-normal text-slate-500">
                          {' '}
                          / {product.unit}
                        </span>
                      </p>
                      <span className="text-xs text-slate-500">
                        Stock: {product.stock_quantity} {product.unit}
                      </span>
                    </div>

                    {/* Smart Quantity Selector */}
                    <div className="mt-auto space-y-2.5">
                      {product.unit === 'kg' ? (
                        <div className="space-y-1.5">
                          <div className="flex gap-1">
                            {[0.25, 0.5, 1.0].map((preset) => (
                              <button
                                key={preset}
                                type="button"
                                disabled={outOfStock || preset > product.stock_quantity}
                                onClick={() => updateCardQty(product, preset)}
                                className={`flex-1 rounded border py-1 text-xs font-medium transition ${
                                  currentQty === preset
                                    ? 'border-emerald-600 bg-emerald-50 text-emerald-700'
                                    : 'border-slate-200 text-slate-600 hover:bg-slate-50'
                                } disabled:opacity-40`}
                              >
                                {preset} kg
                              </button>
                            ))}
                          </div>
                          <div className="flex items-center gap-1.5">
                            <input
                              type="number"
                              step="0.05"
                              min="0.25"
                              max={product.stock_quantity}
                              disabled={outOfStock}
                              value={currentQty}
                              onChange={(e) =>
                                updateCardQty(product, parseFloat(e.target.value) || 0.25)
                              }
                              className="w-full rounded-md border border-slate-300 px-2.5 py-1 text-xs focus:border-emerald-500 focus:outline-none"
                            />
                            <span className="text-xs text-slate-500">kg</span>
                          </div>
                        </div>
                      ) : (
                        <div className="flex items-center justify-between rounded-lg border border-slate-200 px-2 py-1">
                          <button
                            type="button"
                            disabled={outOfStock || currentQty <= 1}
                            onClick={() => updateCardQty(product, currentQty - 1)}
                            className="rounded p-1 text-slate-600 hover:bg-slate-100 disabled:opacity-40"
                          >
                            <Minus className="h-3.5 w-3.5" />
                          </button>
                          <span className="text-sm font-semibold">
                            {currentQty} {product.unit}
                          </span>
                          <button
                            type="button"
                            disabled={outOfStock || currentQty >= product.stock_quantity}
                            onClick={() => updateCardQty(product, currentQty + 1)}
                            className="rounded p-1 text-slate-600 hover:bg-slate-100 disabled:opacity-40"
                          >
                            <Plus className="h-3.5 w-3.5" />
                          </button>
                        </div>
                      )}

                      <button
                        type="button"
                        disabled={outOfStock}
                        onClick={() => addToCart(product)}
                        className="w-full rounded-lg bg-slate-900 py-2 text-sm font-semibold text-white transition hover:bg-emerald-600 disabled:cursor-not-allowed disabled:bg-slate-300"
                      >
                        {outOfStock ? 'Out of Stock' : 'Add to Cart'}
                      </button>
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </main>

      {/* Slide-Over Shopping Cart */}
      {isCartOpen && (
        <div className="fixed inset-0 z-40 flex justify-end bg-slate-900/50 backdrop-blur-xs">
          <div className="flex h-full w-full max-w-md flex-col bg-white shadow-2xl">
            <div className="flex items-center justify-between border-b border-slate-200 px-5 py-4">
              <h2 className="text-lg font-bold">Your Cart ({totalCartItems})</h2>
              <button
                onClick={() => setIsCartOpen(false)}
                className="rounded-lg p-1.5 text-slate-500 hover:bg-slate-100"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            <div className="flex-1 overflow-y-auto p-5">
              {cart.length === 0 ? (
                <div className="flex h-full flex-col items-center justify-center text-center text-slate-400">
                  <ShoppingCart className="mb-3 h-10 w-10" />
                  <p className="text-sm">Your cart is empty.</p>
                </div>
              ) : (
                <div className="space-y-4">
                  {cart.map(({ product, quantity }) => (
                    <div
                      key={product.product_id}
                      className="flex items-center justify-between gap-3 rounded-lg border border-slate-200 p-3"
                    >
                      <div className="min-w-0 flex-1">
                        <p className="truncate text-sm font-semibold text-slate-900">
                          {product.name}
                        </p>
                        <p className="text-xs text-slate-500">
                          ${Number(product.price).toFixed(2)} / {product.unit}
                        </p>
                      </div>

                      <div className="flex items-center gap-2">
                        <button
                          onClick={() =>
                            updateCartItemQty(
                              product.product_id,
                              quantity - (product.unit === 'kg' ? 0.25 : 1)
                            )
                          }
                          className="rounded border border-slate-200 p-1 hover:bg-slate-100"
                        >
                          <Minus className="h-3 w-3" />
                        </button>
                        <span className="w-14 text-center text-xs font-semibold">
                          {quantity} {product.unit}
                        </span>
                        <button
                          onClick={() =>
                            updateCartItemQty(
                              product.product_id,
                              quantity + (product.unit === 'kg' ? 0.25 : 1)
                            )
                          }
                          className="rounded border border-slate-200 p-1 hover:bg-slate-100"
                        >
                          <Plus className="h-3 w-3" />
                        </button>
                      </div>

                      <div className="text-right">
                        <p className="text-sm font-bold">
                          ${(product.price * quantity).toFixed(2)}
                        </p>
                        <button
                          onClick={() => removeFromCart(product.product_id)}
                          className="text-xs text-red-500 hover:underline"
                        >
                          <Trash2 className="ml-auto mt-1 h-3.5 w-3.5" />
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>

            {cart.length > 0 && (
              <div className="border-t border-slate-200 bg-slate-50 p-5 space-y-4">
                <form onSubmit={handleApplyPromo} className="flex gap-2">
                  <div className="relative flex-1">
                    <Tag className="pointer-events-none absolute left-2.5 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-slate-400" />
                    <input
                      type="text"
                      value={promoInput}
                      onChange={(e) => setPromoInput(e.target.value)}
                      placeholder="Promo (FRESH10 or SAVE5)"
                      className="w-full rounded-lg border border-slate-300 bg-white py-1.5 pl-8 pr-3 text-xs focus:border-emerald-500 focus:outline-none"
                    />
                  </div>
                  <button
                    type="submit"
                    className="rounded-lg border border-slate-300 bg-white px-3 py-1.5 text-xs font-semibold hover:bg-slate-100"
                  >
                    Apply
                  </button>
                </form>

                <div className="space-y-1.5 text-sm">
                  <div className="flex justify-between text-slate-600">
                    <span>Subtotal</span>
                    <span>${subtotal.toFixed(2)}</span>
                  </div>
                  {discountAmount > 0 && (
                    <div className="flex justify-between text-emerald-600">
                      <span>Discount ({appliedPromo})</span>
                      <span>-${discountAmount.toFixed(2)}</span>
                    </div>
                  )}
                  <div className="flex justify-between text-slate-600">
                    <span>Tax (7%)</span>
                    <span>${taxAmount.toFixed(2)}</span>
                  </div>
                  <div className="flex justify-between border-t border-slate-200 pt-2 text-base font-bold text-slate-900">
                    <span>Total</span>
                    <span>${finalTotal.toFixed(2)}</span>
                  </div>
                </div>

                <button
                  onClick={() => {
                    setCheckoutError(null);
                    setIsCheckoutOpen(true);
                  }}
                  className="w-full rounded-lg bg-emerald-600 py-3 text-sm font-bold text-white shadow-sm hover:bg-emerald-700"
                >
                  Proceed to Checkout
                </button>
              </div>
            )}
          </div>
        </div>
      )}

      {/* Checkout Modal */}
      {isCheckoutOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4">
          <div className="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl">
            <div className="mb-4 flex items-center justify-between">
              <h3 className="text-lg font-bold">Complete Order</h3>
              <button
                onClick={() => setIsCheckoutOpen(false)}
                className="rounded-lg p-1 text-slate-400 hover:bg-slate-100"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            <p className="mb-3 text-sm text-slate-600">Select a payment method:</p>
            <div className="mb-5 grid grid-cols-3 gap-2.5">
              {(
                [
                  { label: 'Credit Card', icon: CreditCard },
                  { label: 'Mobile Pay', icon: Smartphone },
                  { label: 'Cash', icon: Banknote },
                ] as const
              ).map(({ label, icon: Icon }) => (
                <button
                  key={label}
                  type="button"
                  onClick={() => setPaymentMethod(label)}
                  className={`flex flex-col items-center gap-1.5 rounded-xl border p-3 text-xs font-semibold transition ${
                    paymentMethod === label
                      ? 'border-emerald-600 bg-emerald-50 text-emerald-700'
                      : 'border-slate-200 text-slate-600 hover:bg-slate-50'
                  }`}
                >
                  <Icon className="h-5 w-5" />
                  {label}
                </button>
              ))}
            </div>

            <div className="mb-5 rounded-xl bg-slate-50 p-4 text-sm">
              <div className="flex justify-between font-bold text-slate-900">
                <span>Amount Due</span>
                <span>${finalTotal.toFixed(2)}</span>
              </div>
            </div>

            {checkoutError && (
              <div className="mb-4 rounded-lg bg-red-50 p-3 text-xs text-red-700">
                {checkoutError}
              </div>
            )}

            <button
              disabled={isSubmitting}
              onClick={handleCheckoutSubmit}
              className="w-full rounded-lg bg-emerald-600 py-3 text-sm font-bold text-white hover:bg-emerald-700 disabled:opacity-60"
            >
              {isSubmitting ? 'Processing Order...' : `Pay $${finalTotal.toFixed(2)}`}
            </button>
          </div>
        </div>
      )}

      {/* Printable Digital Receipt Modal */}
      {receipt && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4">
          <div className="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl">
            <div className="mb-4 flex items-center justify-between print:hidden">
              <div className="flex items-center gap-2 text-emerald-600">
                <CheckCircle2 className="h-6 w-6" />
                <h3 className="text-lg font-bold text-slate-900">Order Confirmed</h3>
              </div>
              <button
                onClick={() => setReceipt(null)}
                className="rounded-lg p-1 text-slate-400 hover:bg-slate-100"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            <div className="rounded-xl border border-dashed border-slate-300 bg-slate-50 p-4 font-mono text-xs">
              <p className="text-center text-sm font-bold">FRESHMART GROCERY</p>
              <p className="text-center text-slate-500">{receipt.transaction_code}</p>
              <p className="mb-3 text-center text-slate-500">
                {new Date(receipt.sale_date).toLocaleString()} • {receipt.payment_method}
              </p>

              <div className="space-y-1.5 border-y border-dashed border-slate-300 py-3">
                {receipt.items.map((item) => (
                  <div key={item.product_id} className="flex justify-between gap-2">
                    <span className="truncate">
                      {item.name} ({item.quantity} {item.unit})
                    </span>
                    <span className="shrink-0">${Number(item.subtotal).toFixed(2)}</span>
                  </div>
                ))}
              </div>

              <div className="mt-3 space-y-1">
                <div className="flex justify-between">
                  <span>Subtotal</span>
                  <span>${Number(receipt.subtotal).toFixed(2)}</span>
                </div>
                {Number(receipt.discount_amount) > 0 && (
                  <div className="flex justify-between text-emerald-700">
                    <span>Discount</span>
                    <span>-${Number(receipt.discount_amount).toFixed(2)}</span>
                  </div>
                )}
                <div className="flex justify-between">
                  <span>Tax (7%)</span>
                  <span>${Number(receipt.tax_amount).toFixed(2)}</span>
                </div>
                <div className="flex justify-between border-t border-slate-300 pt-1.5 text-sm font-bold">
                  <span>TOTAL</span>
                  <span>${Number(receipt.total_amount).toFixed(2)}</span>
                </div>
              </div>
            </div>

            <div className="mt-5 flex gap-2.5 print:hidden">
              <button
                onClick={() => window.print()}
                className="flex flex-1 items-center justify-center gap-1.5 rounded-lg border border-slate-300 py-2.5 text-sm font-semibold hover:bg-slate-50"
              >
                <Printer className="h-4 w-4" />
                Print
              </button>
              <button
                onClick={downloadReceiptTxt}
                className="flex flex-1 items-center justify-center gap-1.5 rounded-lg bg-slate-900 py-2.5 text-sm font-semibold text-white hover:bg-slate-800"
              >
                <Download className="h-4 w-4" />
                Download
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
