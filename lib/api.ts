// The only file that talks to the database. Pages call these functions.
// To move to a Rust API later, keep these signatures and swap the bodies.

import { createClient } from '@/lib/supabase/client';
import type { CartLine, PaymentMethod, Product, ProductInput, Sale, SummaryRow } from '@/types/database';

let client: ReturnType<typeof createClient> | null = null;
const db = () => (client ??= createClient());

async function unwrap<T>(p: PromiseLike<{ data: T | null; error: { message: string } | null }>): Promise<T> {
  const { data, error } = await p;
  if (error) throw new Error(error.message);
  return data as T;
}

const num = <T extends object>(row: T, keys: (keyof T)[]) => {
  for (const k of keys) (row as Record<keyof T, unknown>)[k] = Number(row[k]);
  return row;
};

const PRODUCT_CACHE = 'stock_products_v1';

/** Last product list saved on this phone, for an instant first screen. */
export function cachedProducts(): Product[] | null {
  try {
    const raw = localStorage.getItem(PRODUCT_CACHE);
    return raw ? (JSON.parse(raw) as Product[]) : null;
  } catch {
    return null;
  }
}

export async function listProducts(): Promise<Product[]> {
  const rows = await unwrap<Product[]>(
    db().from('products').select('*').eq('is_active', true).order('name')
  );
  const list = rows.map((p) => num(p, ['price', 'cost_price', 'stock_quantity', 'low_stock_at']));
  try {
    localStorage.setItem(PRODUCT_CACHE, JSON.stringify(list));
  } catch {
    // storage full or blocked: the cache is optional
  }
  return list;
}

export function saveProduct(p: ProductInput): Promise<number> {
  return unwrap(
    db().rpc('save_product', {
      p_product_id: p.product_id,
      p_name: p.name,
      p_category: p.category,
      p_unit: p.unit,
      p_price: p.price,
      p_cost_price: p.cost_price,
      p_low_stock_at: p.low_stock_at,
      p_sku: p.sku,
      p_initial_stock: p.initial_stock,
    })
  );
}

export function archiveProduct(productId: number): Promise<void> {
  return unwrap(db().rpc('archive_product', { p_product_id: productId }));
}

export function receiveStock(productId: number, quantity: number, unitCost: number | null, note: string | null) {
  return unwrap<number>(
    db().rpc('receive_stock', { p_product_id: productId, p_quantity: quantity, p_unit_cost: unitCost, p_note: note })
  );
}

export function adjustStock(productId: number, counted: number, note: string | null) {
  return unwrap<number>(db().rpc('adjust_stock', { p_product_id: productId, p_counted: counted, p_note: note }));
}

export function checkout(items: CartLine[], payment: PaymentMethod, discount: number) {
  return unwrap<{ sale_id: number; total_amount: number }>(
    db().rpc('process_checkout', { p_items: items, p_payment_method: payment, p_discount_amount: discount })
  );
}

export function voidSale(saleId: number): Promise<void> {
  return unwrap(db().rpc('void_sale', { p_sale_id: saleId }));
}

/** Sales of one Thai day (YYYY-MM-DD), newest first. */
export async function salesOfDay(day: string): Promise<Sale[]> {
  const from = new Date(`${day}T00:00:00+07:00`).toISOString();
  const to = new Date(new Date(from).getTime() + 86_400_000).toISOString();
  const rows = await unwrap<Sale[]>(
    db()
      .from('sales')
      .select('*, sale_items(*)')
      .gte('sale_date', from)
      .lt('sale_date', to)
      .order('sale_date', { ascending: false })
  );
  return rows.map((s) => ({
    ...num(s, ['subtotal', 'discount_amount', 'total_amount', 'cost_amount']),
    sale_items: s.sale_items.map((i) => num(i, ['quantity', 'unit_price', 'unit_cost', 'subtotal'])),
  }));
}

/** Totals per day or per month between two dates (inclusive). */
export async function incomeSummary(from: string, to: string, group: 'day' | 'month'): Promise<SummaryRow[]> {
  const rows = await unwrap<SummaryRow[]>(
    db().rpc('income_summary', { p_from: from, p_to: to, p_group: group })
  );
  return rows.map((r) => num(r, ['bills', 'revenue', 'cost', 'profit', 'cash', 'transfer']));
}
