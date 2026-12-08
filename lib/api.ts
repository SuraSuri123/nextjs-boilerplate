// The only file that talks to the database. Pages call these functions.
// To move to a Rust API later, keep these signatures and swap the bodies.

import { createClient } from '@/lib/supabase/client';
import type {
  CartLine,
  MoveReason,
  PaymentMethod,
  Product,
  ProductInput,
  ProductSalesRow,
  ReceiveLine,
  RemoveReason,
  Sale,
  StockMove,
  StockReportRow,
  SummaryRow,
} from '@/types/database';

let client: ReturnType<typeof createClient> | null = null;
const db = () => (client ??= createClient());

async function unwrap<T>(p: PromiseLike<{ data: T | null; error: { message: string } | null }>): Promise<T> {
  const { data, error } = await p;
  if (error) throw new Error(error.message);
  return data as T;
}

const BUCKET = 'product-images';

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

// ---------------------------------------------------------------------
// Stock management (v3)
// ---------------------------------------------------------------------

/** Products taken off the sell screen, so they can be brought back. */
export async function listHiddenProducts(): Promise<Product[]> {
  const rows = await unwrap<Product[]>(
    db().from('products').select('*').eq('is_active', false).order('name')
  );
  return rows.map((p) => num(p, ['price', 'cost_price', 'stock_quantity', 'low_stock_at']));
}

export function restoreProduct(productId: number): Promise<void> {
  return unwrap(db().rpc('restore_product', { p_product_id: productId }));
}

export function renameCategory(oldName: string, newName: string) {
  return unwrap<number>(db().rpc('rename_category', { p_old: oldName, p_new: newName }));
}

export function removeStock(productId: number, quantity: number, reason: RemoveReason, note: string | null) {
  return unwrap<number>(
    db().rpc('remove_stock', { p_product_id: productId, p_quantity: quantity, p_reason: reason, p_note: note })
  );
}

export function receiveStockBatch(items: ReceiveLine[], note: string | null) {
  return unwrap<number>(db().rpc('receive_stock_batch', { p_items: items, p_note: note }));
}

/** Stock movements, newest first. Dates are Thai days (YYYY-MM-DD), inclusive. */
export async function listMoves(opts: {
  from: string;
  to: string;
  productId?: number;
  reasons?: MoveReason[];
  limit?: number;
}): Promise<StockMove[]> {
  const from = new Date(`${opts.from}T00:00:00+07:00`).toISOString();
  const to = new Date(new Date(`${opts.to}T00:00:00+07:00`).getTime() + 86_400_000).toISOString();
  let q = db()
    .from('stock_movements')
    .select('*, products(name, unit)')
    .gte('created_at', from)
    .lt('created_at', to)
    .order('movement_id', { ascending: false })
    .limit(opts.limit ?? 300);
  if (opts.productId) q = q.eq('product_id', opts.productId);
  if (opts.reasons?.length) q = q.in('reason', opts.reasons);
  const rows = await unwrap<StockMove[]>(q);
  return rows.map((m) => ({
    ...m,
    change: Number(m.change),
    balance: m.balance === null ? null : Number(m.balance),
    unit_cost: m.unit_cost === null ? null : Number(m.unit_cost),
  }));
}

/** Last movements of one product, newest first. */
export async function productMoves(productId: number, limit = 50): Promise<StockMove[]> {
  const rows = await unwrap<StockMove[]>(
    db()
      .from('stock_movements')
      .select('*')
      .eq('product_id', productId)
      .order('movement_id', { ascending: false })
      .limit(limit)
  );
  return rows.map((m) => ({
    ...m,
    change: Number(m.change),
    balance: m.balance === null ? null : Number(m.balance),
    unit_cost: m.unit_cost === null ? null : Number(m.unit_cost),
  }));
}

/** In / out / opening / closing per product between two Thai dates (inclusive). */
export async function stockReport(from: string, to: string): Promise<StockReportRow[]> {
  const rows = await unwrap<StockReportRow[]>(db().rpc('stock_report', { p_from: from, p_to: to }));
  return rows.map((r) =>
    num(r, ['cost_price', 'opening', 'received', 'received_value', 'sold', 'removed', 'removed_value', 'adjusted', 'closing'])
  );
}

// ---------------------------------------------------------------------
// Product images (v4): Supabase Storage, public bucket "product-images"
// ---------------------------------------------------------------------

/** Storage path of a photo URL from our bucket, or null for any other URL. */
function imagePath(url: string | null): string | null {
  const mark = `/storage/v1/object/public/${BUCKET}/`;
  const i = url ? url.indexOf(mark) : -1;
  return url && i >= 0 ? decodeURIComponent(url.slice(i + mark.length)) : null;
}

/** Upload an already shrunk photo, point the product at it, remove the old one. */
export async function setProductImage(productId: number, image: Blob, oldUrl: string | null): Promise<string> {
  const ext = image.type === 'image/webp' ? 'webp' : 'jpg';
  const path = `p${productId}/${Date.now()}.${ext}`;
  const store = db().storage.from(BUCKET);
  const { error } = await store.upload(path, image, { contentType: image.type, cacheControl: '31536000' });
  if (error) throw new Error(error.message);
  const url = store.getPublicUrl(path).data.publicUrl;
  await unwrap(db().rpc('set_product_image', { p_product_id: productId, p_image_url: url }));
  const old = imagePath(oldUrl);
  if (old) await store.remove([old]); // best effort: a leftover file only costs space
  return url;
}

export async function removeProductImage(productId: number, oldUrl: string | null): Promise<void> {
  await unwrap(db().rpc('set_product_image', { p_product_id: productId, p_image_url: null }));
  const old = imagePath(oldUrl);
  if (old) await db().storage.from(BUCKET).remove([old]);
}

/** Sales, cost and profit per product between two Thai dates (inclusive). */
export async function productSales(from: string, to: string): Promise<ProductSalesRow[]> {
  const rows = await unwrap<ProductSalesRow[]>(db().rpc('product_sales', { p_from: from, p_to: to }));
  return rows.map((r) => num(r, ['quantity', 'bills', 'revenue', 'cost', 'profit']));
}
