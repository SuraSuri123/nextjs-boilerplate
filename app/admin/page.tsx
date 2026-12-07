'use client';

import React, { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import {
  DollarSign,
  ShoppingBag,
  TrendingUp,
  AlertTriangle,
  Plus,
  Trash2,
  Save,
  RotateCcw,
  ArrowUpDown,
  Store,
  X,
} from 'lucide-react';
import { createClient } from '@/lib/supabase/client';
import type {
  PaymentMethod,
  Product,
  ProductCategory,
  ProductUnit,
  SaleStatus,
  SaleWithItems,
} from '@/types/database';

type SortField = 'name' | 'category' | 'price' | 'stock_quantity';

const CATEGORY_LABELS: Record<ProductCategory, string> = {
  Produce: 'ผักและผลไม้',
  Dairy: 'นมและผลิตภัณฑ์จากนม',
  Bakery: 'เบเกอรี่',
  Meat: 'เนื้อสัตว์',
  Pantry: 'ของแห้งและเครื่องปรุง',
};

const UNIT_LABELS: Record<ProductUnit, string> = {
  kg: 'กก.',
  item: 'ชิ้น',
  pack: 'แพ็ก',
};

const PAYMENT_LABELS: Record<PaymentMethod, string> = {
  'Credit Card': 'บัตรเครดิต',
  'Mobile Pay': 'สแกนจ่าย / Mobile Pay',
  Cash: 'เงินสด',
};

const STATUS_LABELS: Record<SaleStatus, string> = {
  completed: 'สำเร็จ',
  pending: 'รอดำเนินการ',
  refunded: 'คืนเงินแล้ว',
};

const formatBaht = (amount: number) =>
  `฿${Number(amount).toLocaleString('th-TH', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  })}`;

export default function AdminDashboardPage() {
  const supabase = useMemo(() => createClient(), []);

  const [products, setProducts] = useState<Product[]>([]);
  const [sales, setSales] = useState<SaleWithItems[]>([]);
  const [loading, setLoading] = useState(true);

  const [sortField, setSortField] = useState<SortField>('name');
  const [sortAsc, setSortAsc] = useState(true);
  const [edits, setEdits] = useState<Record<number, { price: string; stock_quantity: string }>>({});

  const [isAddOpen, setIsAddOpen] = useState(false);
  const [newProduct, setNewProduct] = useState({
    sku: '',
    name: '',
    category: 'Produce' as ProductCategory,
    unit: 'item' as ProductUnit,
    price: '',
    cost_price: '',
    stock_quantity: '',
    is_organic: false,
    image_url: '',
  });

  const loadDashboard = async () => {
    setLoading(true);
    const [prodRes, salesRes] = await Promise.all([
      supabase.from('products').select('*').order('product_id', { ascending: true }),
      supabase
        .from('sales')
        .select('*, sale_items(*, products(name, sku, unit, cost_price))')
        .order('sale_date', { ascending: false })
        .limit(50),
    ]);

    if (prodRes.data) {
      const list = prodRes.data as Product[];
      setProducts(list);
      const initialEdits: Record<number, { price: string; stock_quantity: string }> = {};
      list.forEach((p) => {
        initialEdits[p.product_id] = {
          price: String(p.price),
          stock_quantity: String(p.stock_quantity),
        };
      });
      setEdits(initialEdits);
    }

    if (salesRes.data) {
      setSales(salesRes.data as SaleWithItems[]);
    }
    setLoading(false);
  };

  useEffect(() => {
    loadDashboard();
  }, []);

  const kpis = useMemo(() => {
    const completedSales = sales.filter((s) => s.status === 'completed');
    const totalRevenue = completedSales.reduce((acc, s) => acc + Number(s.total_amount), 0);
    const totalOrders = completedSales.length;

    const netProfit = completedSales.reduce((acc, sale) => {
      const itemProfit = (sale.sale_items || []).reduce((sum, item) => {
        const cost = Number(item.products?.cost_price ?? 0);
        return sum + (Number(item.unit_price) - cost) * Number(item.quantity);
      }, 0);
      return acc + itemProfit - Number(sale.discount_amount ?? 0);
    }, 0);

    const lowStockCount = products.filter((p) => p.stock_quantity < 10).length;
    return { totalRevenue, totalOrders, netProfit, lowStockCount };
  }, [sales, products]);

  const sortedProducts = useMemo(() => {
    return [...products].sort((a, b) => {
      const valA = a[sortField];
      const valB = b[sortField];
      if (typeof valA === 'number' && typeof valB === 'number') {
        return sortAsc ? valA - valB : valB - valA;
      }
      return sortAsc
        ? String(valA).localeCompare(String(valB))
        : String(valB).localeCompare(String(valA));
    });
  }, [products, sortField, sortAsc]);

  const toggleSort = (field: SortField) => {
    if (sortField === field) {
      setSortAsc(!sortAsc);
    } else {
      setSortField(field);
      setSortAsc(true);
    }
  };

  const handleSaveProduct = async (productId: number) => {
    const draft = edits[productId];
    if (!draft) return;

    const { error } = await supabase
      .from('products')
      .update({
        price: parseFloat(draft.price),
        stock_quantity: parseInt(draft.stock_quantity, 10),
        updated_at: new Date().toISOString(),
      })
      .eq('product_id', productId);

    if (error) {
      alert(`อัปเดตไม่สำเร็จ: ${error.message}`);
    } else {
      await loadDashboard();
    }
  };

  const handleDeleteProduct = async (productId: number, name: string) => {
    if (!confirm(`ต้องการลบ "${name}" ออกจากคลังสินค้าหรือไม่?`)) return;
    const { error } = await supabase.from('products').delete().eq('product_id', productId);
    if (error) {
      alert(`ลบไม่สำเร็จ: ${error.message}`);
    } else {
      await loadDashboard();
    }
  };

  const handleCreateProduct = async (e: React.FormEvent) => {
    e.preventDefault();
    const { error } = await supabase.from('products').insert({
      sku: newProduct.sku.trim(),
      name: newProduct.name.trim(),
      category: newProduct.category,
      unit: newProduct.unit,
      price: parseFloat(newProduct.price),
      cost_price: parseFloat(newProduct.cost_price),
      stock_quantity: parseInt(newProduct.stock_quantity, 10),
      is_organic: newProduct.is_organic,
      image_url: newProduct.image_url.trim() || null,
    });

    if (error) {
      alert(`เพิ่มสินค้าไม่สำเร็จ: ${error.message}`);
      return;
    }

    setIsAddOpen(false);
    setNewProduct({
      sku: '',
      name: '',
      category: 'Produce',
      unit: 'item',
      price: '',
      cost_price: '',
      stock_quantity: '',
      is_organic: false,
      image_url: '',
    });
    await loadDashboard();
  };

  const handleRefundSale = async (saleId: number, txnCode: string) => {
    if (!confirm(`ยืนยันการคืนเงินคำสั่งซื้อ ${txnCode} และคืนสต็อกสินค้าหรือไม่?`)) return;
    const { error } = await supabase.rpc('refund_sale', { p_sale_id: saleId });
    if (error) {
      alert(`คืนเงินไม่สำเร็จ: ${error.message}`);
    } else {
      await loadDashboard();
    }
  };

  return (
    <div className="min-h-screen bg-slate-50 text-slate-900">
      <header className="border-b border-slate-200 bg-white">
        <div className="mx-auto flex max-w-7xl items-center justify-between px-4 py-4 sm:px-6">
          <div>
            <h1 className="text-xl font-bold text-slate-900">แดชบอร์ดผู้ดูแลระบบ &amp; POS</h1>
            <p className="text-xs text-slate-500">สรุปยอดขาย คลังสินค้า และประวัติการคืนเงิน</p>
          </div>
          <Link
            href="/"
            className="inline-flex items-center gap-1.5 rounded-none border border-slate-300 px-3.5 py-2 text-sm font-medium text-slate-700 hover:bg-slate-100"
          >
            <Store className="h-4 w-4" />
            กลับไปหน้าร้าน
          </Link>
        </div>
      </header>

      <main className="mx-auto max-w-7xl space-y-8 px-4 py-6 sm:px-6">
        {/* การ์ด KPI */}
        <section className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
          <div className="rounded-none border border-slate-200 bg-white p-5 shadow-sm">
            <div className="flex items-center justify-between text-slate-500">
              <span className="text-xs font-semibold uppercase">ยอดขายรวม</span>
              <DollarSign className="h-4 w-4 text-emerald-600" />
            </div>
            <p className="mt-2 text-2xl font-bold">{formatBaht(kpis.totalRevenue)}</p>
          </div>

          <div className="rounded-none border border-slate-200 bg-white p-5 shadow-sm">
            <div className="flex items-center justify-between text-slate-500">
              <span className="text-xs font-semibold uppercase">คำสั่งซื้อสำเร็จ</span>
              <ShoppingBag className="h-4 w-4 text-blue-600" />
            </div>
            <p className="mt-2 text-2xl font-bold">{kpis.totalOrders}</p>
          </div>

          <div className="rounded-none border border-slate-200 bg-white p-5 shadow-sm">
            <div className="flex items-center justify-between text-slate-500">
              <span className="text-xs font-semibold uppercase">กำไรสุทธิ</span>
              <TrendingUp className="h-4 w-4 text-emerald-600" />
            </div>
            <p className="mt-2 text-2xl font-bold text-emerald-700">{formatBaht(kpis.netProfit)}</p>
          </div>

          <div className="rounded-none border border-slate-200 bg-white p-5 shadow-sm">
            <div className="flex items-center justify-between text-slate-500">
              <span className="text-xs font-semibold uppercase">สินค้าใกล้หมด (&lt; 10)</span>
              <AlertTriangle className="h-4 w-4 text-amber-500" />
            </div>
            <p className="mt-2 text-2xl font-bold text-amber-600">{kpis.lowStockCount}</p>
          </div>
        </section>

        {/* ตารางจัดการคลังสินค้า */}
        <section className="rounded-none border border-slate-200 bg-white shadow-sm">
          <div className="flex items-center justify-between border-b border-slate-200 px-5 py-4">
            <h2 className="text-base font-bold">จัดการคลังสินค้า</h2>
            <button
              onClick={() => setIsAddOpen(true)}
              className="inline-flex items-center gap-1.5 rounded-none bg-emerald-600 px-3.5 py-2 text-xs font-semibold text-white hover:bg-emerald-700"
            >
              <Plus className="h-4 w-4" />
              เพิ่มสินค้าใหม่
            </button>
          </div>

          <div className="overflow-x-auto">
            <table className="w-full text-left text-sm">
              <thead className="bg-slate-50 text-xs uppercase text-slate-500">
                <tr>
                  <th className="px-4 py-3">รหัส SKU</th>
                  <th className="cursor-pointer px-4 py-3" onClick={() => toggleSort('name')}>
                    <span className="inline-flex items-center gap-1">
                      ชื่อสินค้า <ArrowUpDown className="h-3 w-3" />
                    </span>
                  </th>
                  <th className="cursor-pointer px-4 py-3" onClick={() => toggleSort('category')}>
                    <span className="inline-flex items-center gap-1">
                      หมวดหมู่ <ArrowUpDown className="h-3 w-3" />
                    </span>
                  </th>
                  <th className="cursor-pointer px-4 py-3" onClick={() => toggleSort('price')}>
                    <span className="inline-flex items-center gap-1">
                      ราคา (฿) <ArrowUpDown className="h-3 w-3" />
                    </span>
                  </th>
                  <th
                    className="cursor-pointer px-4 py-3"
                    onClick={() => toggleSort('stock_quantity')}
                  >
                    <span className="inline-flex items-center gap-1">
                      คงเหลือ <ArrowUpDown className="h-3 w-3" />
                    </span>
                  </th>
                  <th className="px-4 py-3 text-right">จัดการ</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-200">
                {loading ? (
                  <tr>
                    <td colSpan={6} className="px-4 py-8 text-center text-slate-400">
                      กำลังโหลดข้อมูลสินค้า...
                    </td>
                  </tr>
                ) : (
                  sortedProducts.map((p) => {
                    const draft = edits[p.product_id] ?? {
                      price: String(p.price),
                      stock_quantity: String(p.stock_quantity),
                    };
                    return (
                      <tr key={p.product_id} className="hover:bg-slate-50">
                        <td className="px-4 py-3 font-mono text-xs text-slate-500">{p.sku}</td>
                        <td className="px-4 py-3 font-medium">
                          {p.name}{' '}
                          {p.is_organic && (
                            <span className="ml-1 rounded-none bg-emerald-100 px-1.5 py-0.5 text-[10px] font-semibold text-emerald-700">
                              ออร์แกนิก
                            </span>
                          )}
                        </td>
                        <td className="px-4 py-3 text-slate-600">
                          {CATEGORY_LABELS[p.category] ?? p.category}
                        </td>
                        <td className="px-4 py-3">
                          <input
                            type="number"
                            step="0.01"
                            value={draft.price}
                            onChange={(e) =>
                              setEdits((prev) => ({
                                ...prev,
                                [p.product_id]: { ...draft, price: e.target.value },
                              }))
                            }
                            className="w-24 rounded-none border border-slate-300 px-2 py-1 text-xs"
                          />
                        </td>
                        <td className="px-4 py-3">
                          <div className="flex items-center gap-1.5">
                            <input
                              type="number"
                              value={draft.stock_quantity}
                              onChange={(e) =>
                                setEdits((prev) => ({
                                  ...prev,
                                  [p.product_id]: { ...draft, stock_quantity: e.target.value },
                                }))
                              }
                              className={`w-20 rounded-none border px-2 py-1 text-xs ${
                                p.stock_quantity < 10
                                  ? 'border-amber-400 bg-amber-50'
                                  : 'border-slate-300'
                              }`}
                            />
                            <span className="text-xs text-slate-500">
                              {UNIT_LABELS[p.unit] ?? p.unit}
                            </span>
                          </div>
                        </td>
                        <td className="px-4 py-3 text-right">
                          <div className="inline-flex items-center gap-2">
                            <button
                              onClick={() => handleSaveProduct(p.product_id)}
                              title="บันทึก"
                              className="rounded-none bg-slate-900 p-1.5 text-white hover:bg-emerald-600"
                            >
                              <Save className="h-3.5 w-3.5" />
                            </button>
                            <button
                              onClick={() => handleDeleteProduct(p.product_id, p.name)}
                              title="ลบสินค้า"
                              className="rounded-none border border-red-200 p-1.5 text-red-600 hover:bg-red-50"
                            >
                              <Trash2 className="h-3.5 w-3.5" />
                            </button>
                          </div>
                        </td>
                      </tr>
                    );
                  })
                )}
              </tbody>
            </table>
          </div>
        </section>

        {/* ประวัติคำสั่งซื้อ */}
        <section className="rounded-none border border-slate-200 bg-white shadow-sm">
          <div className="border-b border-slate-200 px-5 py-4">
            <h2 className="text-base font-bold">ประวัติคำสั่งซื้อและใบเสร็จล่าสุด</h2>
          </div>

          <div className="divide-y divide-slate-200">
            {sales.length === 0 ? (
              <p className="px-5 py-8 text-center text-sm text-slate-400">
                ยังไม่มีประวัติการขาย
              </p>
            ) : (
              sales.map((sale) => (
                <div key={sale.sale_id} className="p-5">
                  <div className="flex flex-wrap items-center justify-between gap-3">
                    <div>
                      <div className="flex items-center gap-2.5">
                        <span className="font-mono text-sm font-bold">{sale.transaction_code}</span>
                        <span
                          className={`rounded-none px-2.5 py-0.5 text-xs font-semibold ${
                            sale.status === 'completed'
                              ? 'bg-emerald-100 text-emerald-700'
                              : sale.status === 'refunded'
                              ? 'bg-red-100 text-red-700'
                              : 'bg-amber-100 text-amber-700'
                          }`}
                        >
                          {STATUS_LABELS[sale.status] ?? sale.status}
                        </span>
                      </div>
                      <p className="mt-0.5 text-xs text-slate-500">
                        {new Date(sale.sale_date).toLocaleString('th-TH')} •{' '}
                        {PAYMENT_LABELS[sale.payment_method] ?? sale.payment_method}
                      </p>
                    </div>

                    <div className="flex items-center gap-3">
                      <span className="text-base font-bold">{formatBaht(sale.total_amount)}</span>
                      {sale.status !== 'refunded' && (
                        <button
                          onClick={() => handleRefundSale(sale.sale_id, sale.transaction_code)}
                          className="inline-flex items-center gap-1 rounded-none border border-red-200 px-3 py-1.5 text-xs font-semibold text-red-600 hover:bg-red-50"
                        >
                          <RotateCcw className="h-3.5 w-3.5" />
                          คืนเงิน
                        </button>
                      )}
                    </div>
                  </div>

                  {sale.sale_items && sale.sale_items.length > 0 && (
                    <div className="mt-3 rounded-none bg-slate-50 p-3 text-xs text-slate-600">
                      {sale.sale_items.map((item) => (
                        <div key={item.sale_item_id} className="flex justify-between py-0.5">
                          <span>
                            {item.products?.name ?? `สินค้า #${item.product_id}`} × {item.quantity}{' '}
                            {item.products?.unit
                              ? UNIT_LABELS[item.products.unit] ?? item.products.unit
                              : ''}
                          </span>
                          <span>{formatBaht(item.subtotal)}</span>
                        </div>
                      ))}
                    </div>
                  )}
                </div>
              ))
            )}
          </div>
        </section>
      </main>

      {/* หน้าต่างเพิ่มสินค้าใหม่ */}
      {isAddOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/60 p-4">
          <form
            onSubmit={handleCreateProduct}
            className="w-full max-w-md space-y-3 rounded-none bg-white p-6 shadow-xl"
          >
            <div className="flex items-center justify-between">
              <h3 className="text-lg font-bold">เพิ่มสินค้าใหม่</h3>
              <button
                type="button"
                onClick={() => setIsAddOpen(false)}
                className="rounded-none p-1 text-slate-400 hover:bg-slate-100"
              >
                <X className="h-5 w-5" />
              </button>
            </div>

            <div className="grid grid-cols-2 gap-3">
              <input
                required
                placeholder="รหัส SKU (เช่น PRD-101)"
                value={newProduct.sku}
                onChange={(e) => setNewProduct({ ...newProduct, sku: e.target.value })}
                className="rounded-none border border-slate-300 px-3 py-2 text-sm"
              />
              <input
                required
                placeholder="ชื่อสินค้า"
                value={newProduct.name}
                onChange={(e) => setNewProduct({ ...newProduct, name: e.target.value })}
                className="rounded-none border border-slate-300 px-3 py-2 text-sm"
              />
            </div>

            <div className="grid grid-cols-2 gap-3">
              <select
                value={newProduct.category}
                onChange={(e) =>
                  setNewProduct({ ...newProduct, category: e.target.value as ProductCategory })
                }
                className="rounded-none border border-slate-300 px-3 py-2 text-sm"
              >
                {(['Produce', 'Dairy', 'Bakery', 'Meat', 'Pantry'] as const).map((c) => (
                  <option key={c} value={c}>
                    {CATEGORY_LABELS[c]}
                  </option>
                ))}
              </select>

              <select
                value={newProduct.unit}
                onChange={(e) =>
                  setNewProduct({ ...newProduct, unit: e.target.value as ProductUnit })
                }
                className="rounded-none border border-slate-300 px-3 py-2 text-sm"
              >
                {(['item', 'kg', 'pack'] as const).map((u) => (
                  <option key={u} value={u}>
                    {UNIT_LABELS[u]}
                  </option>
                ))}
              </select>
            </div>

            <div className="grid grid-cols-3 gap-3">
              <input
                required
                type="number"
                step="0.01"
                placeholder="ราคาขาย (฿)"
                value={newProduct.price}
                onChange={(e) => setNewProduct({ ...newProduct, price: e.target.value })}
                className="rounded-none border border-slate-300 px-3 py-2 text-sm"
              />
              <input
                required
                type="number"
                step="0.01"
                placeholder="ราคาทุน (฿)"
                value={newProduct.cost_price}
                onChange={(e) => setNewProduct({ ...newProduct, cost_price: e.target.value })}
                className="rounded-none border border-slate-300 px-3 py-2 text-sm"
              />
              <input
                required
                type="number"
                placeholder="จำนวนสต็อก"
                value={newProduct.stock_quantity}
                onChange={(e) => setNewProduct({ ...newProduct, stock_quantity: e.target.value })}
                className="rounded-none border border-slate-300 px-3 py-2 text-sm"
              />
            </div>

            <input
              placeholder="ลิงก์รูปภาพ URL (ไม่บังคับ)"
              value={newProduct.image_url}
              onChange={(e) => setNewProduct({ ...newProduct, image_url: e.target.value })}
              className="w-full rounded-none border border-slate-300 px-3 py-2 text-sm"
            />

            <label className="flex items-center gap-2 text-sm">
              <input
                type="checkbox"
                checked={newProduct.is_organic}
                onChange={(e) => setNewProduct({ ...newProduct, is_organic: e.target.checked })}
              />
              สินค้าออร์แกนิก
            </label>

            <button
              type="submit"
              className="w-full rounded-none bg-emerald-600 py-2.5 text-sm font-bold text-white hover:bg-emerald-700"
            >
              บันทึกสินค้า
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
