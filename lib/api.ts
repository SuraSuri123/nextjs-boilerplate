// The only file that talks to the database. Pages call these functions.
// To move to a Rust API later, keep these signatures and swap the bodies.
// v5: every call needs a signed-in member of the shop, and every read and
// write is a database function (no table is read directly).

import { createClient } from '@/lib/supabase/client';
import { reportBranch, resetBranches, stockBranch } from '@/lib/branch';
import type {
  Branch,
  BranchInput,
  BranchTotals,
  PriceRow,
  Profile,
  StaffMember,
  StaffPerms,
  MoveReason,
  PosDevice,
  Product,
  ProductInput,
  ProductSalesRow,
  ReceiveLine,
  RemoveReason,
  Sale,
  Shift,
  StockMove,
  StockReportRow,
  SummaryRow,
  TaxInvoice,
  VatReport,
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

// v10: stock calls go to the branch picked on the stock pages, reports to the
// one picked on the summary pages (lib/branch.ts). Nothing picked = the
// owner's own (main) branch, exactly as before branches.
const sb = () => (stockBranch() === null ? {} : { p_branch: stockBranch() });
const rb = () => (reportBranch() === null ? {} : { p_branch: reportBranch() });
/** Reports that are always about one branch: "every branch" falls back to the main one. */
const rb1 = () => (reportBranch() ? { p_branch: reportBranch() } : {});
const productCache = () => PRODUCT_CACHE + (stockBranch() === null ? '' : `_b${stockBranch()}`);

// ---------------------------------------------------------------------
// Sign-in and people (v5)
// ---------------------------------------------------------------------

/** Staff sign in with a username; behind it is <username>@staff.local. */
export const STAFF_DOMAIN = 'staff.local';

let profile: Promise<Profile | null> | null = null;

/** Who is signed in, which shop, what they may do. Null = not a member. */
/** Whether this browser holds a sign-in at all (read locally, no network call). */
export async function hasSession(): Promise<boolean> {
  const { data } = await db().auth.getSession();
  return !!data.session;
}

export function myProfile(fresh = false): Promise<Profile | null> {
  if (fresh || !profile) {
    profile = unwrap<Profile | null>(db().rpc('my_profile')).catch((e) => {
      profile = null;
      throw e;
    });
  }
  return profile;
}

export async function signIn(login: string, password: string, captchaToken?: string): Promise<Profile> {
  const id = login.trim().toLowerCase();
  const email = id.includes('@') ? id : `${id}@${STAFF_DOMAIN}`;
  const { error } = await db().auth.signInWithPassword({ email, password, options: { captchaToken } });
  if (error) {
    throw new Error(/invalid/i.test(error.message) ? 'ชื่อผู้ใช้หรือรหัสผ่านไม่ถูกต้อง' : error.message);
  }
  let me = await myProfile(true);
  if (!me) {
    // The very first sign-in becomes the owner (only while the shop has none).
    me = await unwrap<Profile | null>(db().rpc('claim_owner', {})).catch(() => null);
    profile = Promise.resolve(me);
  }
  if (!me) {
    await signOut();
    throw new Error('บัญชีนี้ยังไม่ได้รับสิทธิ์ใช้งานร้าน');
  }
  return me;
}

export async function signOut(): Promise<void> {
  profile = null;
  try {
    for (const k of Object.keys(localStorage)) if (k.startsWith(PRODUCT_CACHE)) localStorage.removeItem(k);
    resetBranches();
  } catch {
    // ignore
  }
  await db().auth.signOut();
}

export async function listStaff(): Promise<StaffMember[]> {
  return unwrap<StaffMember[]>(db().rpc('staff_list'));
}

/** The shop's name and what its receipts say (owner only). */
export function saveStoreSettings(s: {
  name: string;
  receipt_name: string | null;
  receipt_address: string | null;
  receipt_phone: string | null;
  receipt_footer: string | null;
  vat_registered?: boolean;
  vat_rate?: number;
  tax_id?: string | null;
  branch_no?: string | null;
  tax_invoice?: boolean;
}) {
  return unwrap<void>(db().rpc('save_store_settings', { p: s }));
}

/** Phones and tablets that sell, with their machine numbers (owner only, v8). */
export function listDevices(): Promise<PosDevice[]> {
  return unwrap<PosDevice[]>(db().rpc('device_list'));
}

export function saveDevice(tag: string, name: string | null, machineNo: string | null): Promise<void> {
  return unwrap(db().rpc('save_device', { p_tag: tag, p_name: name, p_machine_no: machineNo }));
}

/** A full tax invoice for one bill (owner only, v8). */
export function issueTaxInvoice(
  saleId: number,
  buyer: { buyer_name: string; buyer_address: string; buyer_tax_id: string | null; buyer_branch: string | null }
): Promise<TaxInvoice> {
  return unwrap<TaxInvoice>(db().rpc('issue_tax_invoice', { p_sale_id: saleId, p: buyer }));
}

export function cancelTaxInvoice(invoiceId: number, reason: string | null): Promise<void> {
  return unwrap(db().rpc('cancel_tax_invoice', { p_invoice_id: invoiceId, p_reason: reason }));
}

/** Output tax of the month that holds `day` (YYYY-MM-DD), v8. */
export async function vatReport(day: string): Promise<VatReport> {
  const r = await unwrap<VatReport>(db().rpc('vat_report', { p_month: day, ...rb1() }));
  return {
    ...r,
    days: r.days.map((d) => num(d, ['bills', 'total', 'exempt', 'base', 'vat'])),
    totals: num(r.totals, ['bills', 'total', 'exempt', 'base', 'vat']),
    invoices: r.invoices.map((i) => num(i, ['base', 'vat', 'exempt', 'total'])),
  };
}

/** v10: perms may carry branch_id to move the person to another branch. */
export function updateStaff(
  userId: string,
  change: { display_name?: string; perms?: Partial<StaffPerms> & { branch_id?: number } }
) {
  return unwrap<void>(
    db().rpc('staff_update', {
      p_user_id: userId,
      p_display_name: change.display_name ?? null,
      p_perms: change.perms ?? null,
      p_is_active: null,
    })
  );
}

/** Adding people, PINs and switching accounts off need the Auth admin: Edge Function. */
async function adminUsers<T>(body: Record<string, unknown>): Promise<T> {
  const { data, error } = await db().functions.invoke('admin-users', { body });
  if (error) {
    let message = error.message;
    try {
      const ctx = (error as { context?: Response }).context;
      if (ctx) message = ((await ctx.json()) as { error?: string }).error ?? message;
    } catch {
      // keep the general message
    }
    throw new Error(message);
  }
  return data as T;
}

export function createStaff(input: {
  username: string;
  display_name: string;
  pin: string;
  perms: StaffPerms;
  branch_id?: number;
}) {
  return adminUsers<{ user_id: string }>({ action: 'create', ...input });
}

export function setStaffPin(userId: string, pin: string) {
  return adminUsers<{ ok: true }>({ action: 'set_pin', user_id: userId, pin });
}

export function setStaffActive(userId: string, active: boolean) {
  return adminUsers<{ ok: true }>({ action: 'set_active', user_id: userId, active });
}

/** Last product list saved on this phone, for an instant first screen. */
export function cachedProducts(): Product[] | null {
  try {
    const raw = localStorage.getItem(productCache());
    return raw ? (JSON.parse(raw) as Product[]) : null;
  } catch {
    return null;
  }
}

export async function listProducts(): Promise<Product[]> {
  const cache = productCache();
  const rows = await unwrap<Product[]>(db().rpc('list_products', { p_active: true, ...sb() }));
  const list = rows.map((p) => num(p, ['price', 'cost_price', 'stock_quantity', 'low_stock_at']));
  try {
    localStorage.setItem(cache, JSON.stringify(list));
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
      ...(p.vat_exempt === undefined ? {} : { p_vat_exempt: p.vat_exempt }),
      // v10: price, cost and first stock are for the branch on screen
      ...(stockBranch() === null ? {} : { p_extra: { branch_id: stockBranch() } }),
    })
  );
}

export function archiveProduct(productId: number): Promise<void> {
  return unwrap(db().rpc('archive_product', { p_product_id: productId }));
}

export function receiveStock(productId: number, quantity: number, unitCost: number | null, note: string | null) {
  return unwrap<number>(
    db().rpc('receive_stock', {
      p_product_id: productId,
      p_quantity: quantity,
      p_unit_cost: unitCost,
      p_note: note,
      ...sb(),
    })
  );
}

export function adjustStock(productId: number, counted: number, note: string | null) {
  return unwrap<number>(
    db().rpc('adjust_stock', { p_product_id: productId, p_counted: counted, p_note: note, ...sb() })
  );
}

/** Gives back everything not yet refunded of a bill (v9); the app can refund single lines. */
export function refundSale(saleId: number, pay: 'cash' | 'transfer', reason: string | null): Promise<unknown> {
  return unwrap(
    db().rpc('refund_sale', {
      p: { sale_id: saleId, pay, reason, client_id: crypto.randomUUID() },
    })
  );
}

/** Sales of one Thai day (YYYY-MM-DD), newest first. */
export async function salesOfDay(day: string): Promise<Sale[]> {
  const rows = await unwrap<Sale[]>(db().rpc('sales_of_day', { p_day: day, ...rb() }));
  return rows.map((s) => ({
    ...num(s, ['subtotal', 'discount_amount', 'total_amount', 'cost_amount', 'vat_base', 'vat_amount', 'exempt_amount']),
    vat_rate: s.vat_rate == null ? null : Number(s.vat_rate),
    refunded_amount: Number(s.refunded_amount ?? 0),
    refunds: (s.refunds ?? []).map((r) => num(r, ['amount', 'cash_amount', 'transfer_amount'])),
    sale_items: s.sale_items.map((i) => num(i, ['quantity', 'unit_price', 'unit_cost', 'subtotal'])),
  }));
}

/** Cash-drawer shifts opened on one Thai day (owner report, v7). */
export async function shiftsOfDay(day: string): Promise<Shift[]> {
  const rows = await unwrap<Shift[]>(db().rpc('shifts_of_day', { p_day: day, ...rb() }));
  return rows.map((r) => ({
    ...num(r, ['opening_cash', 'sales_total', 'cash_sales', 'transfer_sales', 'cash_in', 'cash_out', 'expected_cash']),
    counted_cash: r.counted_cash == null ? null : Number(r.counted_cash),
    difference: r.difference == null ? null : Number(r.difference),
  }));
}

/** Totals per day or per month between two dates (inclusive). */
export async function incomeSummary(from: string, to: string, group: 'day' | 'month'): Promise<SummaryRow[]> {
  const rows = await unwrap<SummaryRow[]>(
    db().rpc('income_summary', { p_from: from, p_to: to, p_group: group, ...rb() })
  );
  return rows.map((r) => num(r, ['bills', 'revenue', 'cost', 'profit', 'cash', 'transfer', 'refunds']));
}

// ---------------------------------------------------------------------
// Stock management (v3)
// ---------------------------------------------------------------------

/** Products taken off the sell screen, so they can be brought back. */
export async function listHiddenProducts(): Promise<Product[]> {
  const rows = await unwrap<Product[]>(db().rpc('list_products', { p_active: false, ...sb() }));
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
    db().rpc('remove_stock', {
      p_product_id: productId,
      p_quantity: quantity,
      p_reason: reason,
      p_note: note,
      ...sb(),
    })
  );
}

export function receiveStockBatch(items: ReceiveLine[], note: string | null) {
  return unwrap<number>(db().rpc('receive_stock_batch', { p_items: items, p_note: note, ...sb() }));
}

/** Stock movements, newest first. Dates are Thai days (YYYY-MM-DD), inclusive. */
export async function listMoves(opts: {
  from: string;
  to: string;
  productId?: number;
  reasons?: MoveReason[];
  limit?: number;
}): Promise<StockMove[]> {
  const rows = await unwrap<StockMove[]>(
    db().rpc('list_moves', {
      p_from: opts.from,
      p_to: opts.to,
      p_product_id: opts.productId ?? null,
      p_reasons: opts.reasons?.length ? opts.reasons : null,
      p_limit: opts.limit ?? 300,
      ...sb(),
    })
  );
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
    db().rpc('product_moves', { p_product_id: productId, p_limit: limit, ...sb() })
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
  const rows = await unwrap<StockReportRow[]>(db().rpc('stock_report', { p_from: from, p_to: to, ...sb() }));
  return rows.map((r) =>
    num(r, ['cost_price', 'opening', 'received', 'received_value', 'sold', 'removed', 'removed_value', 'adjusted', 'closing', 'transferred'])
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
  const me = await myProfile();
  if (!me) throw new Error('กรุณาเข้าสู่ระบบ');
  const path = `s${me.store_id}/p${productId}/${Date.now()}.${ext}`;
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
  const rows = await unwrap<ProductSalesRow[]>(db().rpc('product_sales', { p_from: from, p_to: to, ...rb() }));
  return rows.map((r) => num(r, ['quantity', 'bills', 'revenue', 'cost', 'profit']));
}

// ---------------------------------------------------------------------
// Branches (v10)
// ---------------------------------------------------------------------

let branches: Promise<Branch[]> | null = null;

/** The shop's branches, main first. Kept until something changes them. */
export function listBranches(fresh = false): Promise<Branch[]> {
  if (fresh || !branches) {
    branches = unwrap<Branch[]>(db().rpc('branch_list'))
      .then((rows) => rows.map((b) => num(b, ['vat_rate'])))
      .catch((e) => {
        branches = null;
        throw e;
      });
  }
  return branches;
}

/** Adds a branch (no branch_id) or changes one. Returns its id. */
export async function saveBranch(b: BranchInput): Promise<number> {
  const id = await unwrap<number>(db().rpc('save_branch', { p: b }));
  branches = null;
  profile = null;
  return Number(id);
}

/** Every product with its price, stock and on/off switch at every branch. */
export async function priceTable(): Promise<PriceRow[]> {
  const rows = await unwrap<PriceRow[]>(db().rpc('price_table'));
  return rows.map((r) => ({
    ...r,
    branches: (r.branches ?? []).map((b) => num(b, ['price', 'cost_price', 'stock_quantity', 'low_stock_at'])),
  }));
}

export function saveBranchPrices(
  rows: { product_id: number; branch_id: number; price?: number; low_stock_at?: number; is_sold?: boolean }[]
): Promise<number> {
  return unwrap<number>(db().rpc('save_branch_prices', { p_rows: rows }));
}

/** Each branch's sales, cost and profit side by side between two Thai dates. */
export async function branchSummary(from: string, to: string): Promise<BranchTotals[]> {
  const rows = await unwrap<BranchTotals[]>(db().rpc('branch_summary', { p_from: from, p_to: to }));
  return rows.map((r) =>
    num(r, ['bills', 'revenue', 'cost', 'profit', 'cash', 'transfer', 'refunds', 'products', 'stock_value', 'low_items', 'out_items'])
  );
}

// ---------------------------------------------------------------------
// One branch's own page (v11): these name the branch outright instead of
// using the branch picked on the stock or summary pages.
// ---------------------------------------------------------------------

/** Products on sale at one branch, with that branch's price and stock. */
export async function branchProducts(branchId: number): Promise<Product[]> {
  const rows = await unwrap<Product[]>(db().rpc('list_products', { p_active: true, p_branch: branchId }));
  return rows.map((p) => num(p, ['price', 'cost_price', 'stock_quantity', 'low_stock_at']));
}

/** Daily totals of one branch between two Thai dates. */
export async function branchIncome(branchId: number, from: string, to: string): Promise<SummaryRow[]> {
  const rows = await unwrap<SummaryRow[]>(
    db().rpc('income_summary', { p_from: from, p_to: to, p_group: 'day', p_branch: branchId })
  );
  return rows.map((r) => num(r, ['bills', 'revenue', 'cost', 'profit', 'cash', 'transfer', 'refunds']));
}

/** Bills of one branch on one Thai day, newest first. */
export async function branchSales(branchId: number, day: string): Promise<Sale[]> {
  const rows = await unwrap<Sale[]>(db().rpc('sales_of_day', { p_day: day, p_branch: branchId }));
  return rows.map((s) => ({
    ...num(s, ['subtotal', 'discount_amount', 'total_amount', 'cost_amount']),
    refunded_amount: Number(s.refunded_amount ?? 0),
    sale_items: s.sale_items.map((i) => num(i, ['quantity', 'unit_price', 'unit_cost', 'subtotal'])),
  }));
}

/** Best sellers of one branch between two Thai dates. */
export async function branchProductSales(branchId: number, from: string, to: string): Promise<ProductSalesRow[]> {
  const rows = await unwrap<ProductSalesRow[]>(
    db().rpc('product_sales', { p_from: from, p_to: to, p_branch: branchId })
  );
  return rows.map((r) => num(r, ['quantity', 'bills', 'revenue', 'cost', 'profit']));
}

/** The main branch sends goods to another branch: main's stock goes down, the branch's up. */
export function transferStock(
  toBranch: number,
  items: { product_id: number; quantity: number }[],
  note: string | null,
  clientId: string
) {
  return unwrap<number>(
    db().rpc('transfer_stock', { p_to: toBranch, p_items: items, p_note: note, p_client_id: clientId })
  );
}
