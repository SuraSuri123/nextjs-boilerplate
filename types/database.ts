// Shapes of the rows and function results in supabase/schema.sql.
// Keep this file in step with the schema: a Rust API or Flutter app can mirror it.

export type ProductUnit = 'item' | 'kg' | 'pack';
export type PaymentMethod = 'cash' | 'transfer' | 'mixed';
export type SaleStatus = 'completed' | 'voided';

export interface Product {
  product_id: number;
  sku: string | null;
  name: string;
  category: string;
  unit: ProductUnit;
  price: number;
  cost_price: number;
  stock_quantity: number;
  low_stock_at: number;
  image_url: string | null;
  is_active: boolean;
  created_at: string;
  updated_at: string;
  /** Sold without VAT (v8). */
  vat_exempt?: boolean;
  /** v9: barcode; false = sold without counting stock; sell-screen button look. */
  barcode?: string | null;
  track_stock?: boolean;
  tile_mode?: 'color' | 'image';
  tile_color?: string | null;
  tile_shape?: string;
}

export interface SaleItem {
  sale_item_id: number;
  sale_id: number;
  product_id: number;
  product_name: string;
  unit: ProductUnit;
  quantity: number;
  unit_price: number;
  unit_cost: number;
  subtotal: number;
  vat_exempt?: boolean;
}

export interface Sale {
  sale_id: number;
  sale_date: string;
  payment_method: PaymentMethod;
  receipt_no?: string | null;
  subtotal: number;
  discount_amount: number;
  total_amount: number;
  cash_amount?: number;
  transfer_amount?: number;
  cash_received?: number | null;
  cost_amount: number;
  status: SaleStatus;
  voided_at: string | null;
  created_by_name?: string | null;
  voided_by_name?: string | null;
  offline?: boolean;
  check_note?: string | null;
  /** VAT split (v8): total = vat_base + vat_amount + exempt_amount. Null rate = sold without VAT. */
  vat_rate?: number | null;
  vat_base?: number;
  vat_amount?: number;
  exempt_amount?: number;
  doc_kind?: 'receipt' | 'abb_tax_invoice';
  pos_no?: string | null;
  tax_invoice?: TaxInvoice | null;
  /** v9: money given back so far, and each refund. */
  refunded_amount?: number;
  refunds?: Refund[];
  /** v10: the branch that sold it */
  branch_id?: number;
  branch_name?: string;
  sale_items: SaleItem[];
}

/** One refund of a bill (v9): some or all of its lines given back. */
export interface Refund {
  refund_id: number;
  refunded_at: string;
  amount: number;
  cash_amount: number;
  transfer_amount: number;
  reason: string | null;
  created_by_name: string | null;
  items: { sale_item_id: number; product_id: number; quantity: number; amount: number }[];
}

/** A full tax invoice made for a customer who asked (v8). */
export interface TaxInvoice {
  invoice_id: number;
  invoice_no: string;
  issued_at: string;
  buyer_name: string;
  buyer_address: string;
  buyer_tax_id: string | null;
  buyer_branch: string | null;
  /** The seller as printed when the invoice was made. */
  seller_name?: string | null;
  seller_address?: string | null;
  seller_tax_id?: string | null;
  seller_branch?: string | null;
  replaces_no: string | null;
  replaces_reason?: string | null;
}

/** A phone or tablet that sells (v8). */
export interface PosDevice {
  tag: string;
  name: string | null;
  machine_no: string | null;
  first_seen: string;
  last_seen: string;
  branch_id?: number;
  branch_name?: string;
}

/** Output tax of one month (v8), for the monthly VAT return. */
export interface VatReport {
  month: string;
  /** v10: the branch the report is for (each branch files its own return). */
  branch?: { branch_id: number; name: string; tax_id: string | null; branch_no: string; seller_name: string | null };
  days: { day: string; bills: number; total: number; exempt: number; base: number; vat: number }[];
  totals: { bills: number; total: number; exempt: number; base: number; vat: number };
  no_vat_bills: number;
  invoices: {
    invoice_no: string;
    issued_at: string;
    receipt_no: string | null;
    sale_id: number;
    buyer_name: string;
    buyer_tax_id: string | null;
    base: number;
    vat: number;
    exempt: number;
    total: number;
    cancelled: boolean;
  }[];
}

/** One cash-drawer shift from the app (v7). */
export interface Shift {
  shift_id: string;
  device_tag: string;
  opened_at: string;
  opened_by_name: string | null;
  closed_at: string | null;
  closed_by_name: string | null;
  opening_cash: number;
  counted_cash: number | null;
  note: string | null;
  bills: number;
  sales_total: number;
  cash_sales: number;
  transfer_sales: number;
  cash_in: number;
  cash_out: number;
  expected_cash: number;
  difference: number | null;
}

export interface SummaryRow {
  period: string; // YYYY-MM-DD (first day of month when grouped by month)
  bills: number;
  revenue: number;
  cost: number;
  profit: number;
  cash: number;
  transfer: number;
  /** v9: refunds made in the period (already taken off revenue). */
  refunds?: number;
}

export interface ProductInput {
  product_id: number | null;
  name: string;
  category: string;
  unit: ProductUnit;
  price: number;
  cost_price: number;
  low_stock_at: number;
  sku: string | null;
  initial_stock: number;
  /** Undefined keeps what the product had. */
  vat_exempt?: boolean;
}

export type MoveReason =
  | 'sale'
  | 'void'
  | 'refund'
  | 'receive'
  | 'adjust'
  | 'create'
  | 'waste'
  | 'use'
  | 'lost'
  | 'return'
  | 'transfer_in'
  | 'transfer_out';
export type RemoveReason = 'waste' | 'use' | 'lost' | 'return';

export interface StockMove {
  movement_id: number;
  product_id: number;
  change: number;
  reason: MoveReason;
  sale_id: number | null;
  note: string | null;
  balance: number | null; // stock right after the change (null for rows made before v3)
  unit_cost: number | null;
  created_at: string;
  products?: { name: string; unit: ProductUnit } | null;
  created_by_name?: string | null;
  other_branch_name?: string | null; // v11: transfers name the other branch
}

export interface ReceiveLine {
  product_id: number;
  quantity: number;
  unit_cost?: number | null;
}

export interface StockReportRow {
  product_id: number;
  name: string;
  category: string;
  unit: ProductUnit;
  is_active: boolean;
  cost_price: number;
  opening: number;
  received: number;
  received_value: number;
  sold: number;
  removed: number;
  removed_value: number;
  adjusted: number;
  closing: number;
  transferred: number; // v11: + from the main branch, - sent to other branches
}

export interface ProductSalesRow {
  product_id: number;
  name: string;
  category: string;
  unit: ProductUnit;
  quantity: number;
  bills: number;
  revenue: number; // after each bill's discount, shared by line value
  cost: number;
  profit: number;
}

export interface StaffPerms {
  can_void: boolean;
  can_receive: boolean;
  can_adjust: boolean;
  can_edit_products: boolean;
  can_view_history: boolean;
  can_view_reports: boolean;
}

export type Role = 'owner' | 'staff';

/** The signed-in person (my_profile). For the owner every permission is true. */
export interface Profile extends StaffPerms {
  user_id: string;
  username: string;
  display_name: string;
  role: Role;
  store_id: number;
  store_name: string;
  receipt?: ReceiptSettings;
  /** v10 */
  branch_id?: number;
  branch_name?: string;
  branch_main?: boolean;
  sees_all_branches?: boolean;
}

/** One branch of the shop (v10). The main branch runs products and stock for all. */
export interface Branch {
  branch_id: number;
  name: string;
  is_main: boolean;
  is_active: boolean;
  receipt_name: string | null;
  receipt_address: string | null;
  receipt_phone: string | null;
  receipt_footer: string | null;
  vat_registered: boolean;
  vat_rate: number;
  tax_id: string | null;
  branch_no: string;
  tax_invoice: boolean;
  staff: number | null;
}

/** What branch_save takes: receipt and tax keys as in save_store_settings. */
export interface BranchInput {
  branch_id?: number | null;
  name?: string;
  is_active?: boolean;
  receipt_name?: string | null;
  receipt_address?: string | null;
  receipt_phone?: string | null;
  receipt_footer?: string | null;
  vat_registered?: boolean;
  vat_rate?: number;
  tax_id?: string | null;
  branch_no?: string | null;
  tax_invoice?: boolean;
}

/** A product's price and stock at each branch (price_table). */
export interface PriceRow {
  product_id: number;
  name: string;
  category: string;
  unit: ProductUnit;
  is_active: boolean;
  track_stock: boolean;
  branches: {
    branch_id: number;
    price: number;
    cost_price: number;
    stock_quantity: number;
    low_stock_at: number;
    is_sold: boolean;
  }[];
}

/** One branch's totals between two dates (branch_summary). */
export interface BranchTotals {
  branch_id: number;
  name: string;
  is_main: boolean;
  is_active: boolean;
  bills: number;
  revenue: number;
  cost: number;
  profit: number;
  cash: number;
  transfer: number;
  refunds: number;
}

/** What the shop's receipts say (v6). */
export interface ReceiptSettings {
  name: string;
  address: string | null;
  phone: string | null;
  footer: string | null;
  vat_registered?: boolean;
  vat_rate?: number;
  tax_id?: string | null;
  branch_no?: string;
  tax_invoice?: boolean;
  machines?: Record<string, string>;
}

export interface StaffMember extends StaffPerms {
  user_id: string;
  username: string;
  display_name: string;
  role: Role;
  is_active: boolean;
  created_at: string;
  last_sign_in_at: string | null;
  branch_id?: number;
  branch_name?: string;
}

/** One branch card (branch_overview, v11). */
export interface BranchCard {
  branch_id: number;
  name: string;
  is_main: boolean;
  is_active: boolean;
  staff: number | null;
  today: { bills: number; revenue: number; profit: number };
  month: { bills: number; revenue: number; profit: number };
  days: { day: string; revenue: number }[];
  stock: { products: number; low: number; out: number; value: number };
}
