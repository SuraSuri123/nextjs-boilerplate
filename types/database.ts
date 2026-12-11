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
  sale_items: SaleItem[];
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
}

export type MoveReason = 'sale' | 'void' | 'receive' | 'adjust' | 'create' | 'waste' | 'use' | 'lost' | 'return';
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
}

/** What the shop's receipts say (v6). */
export interface ReceiptSettings {
  name: string;
  address: string | null;
  phone: string | null;
  footer: string | null;
}

export interface StaffMember extends StaffPerms {
  user_id: string;
  username: string;
  display_name: string;
  role: Role;
  is_active: boolean;
  created_at: string;
  last_sign_in_at: string | null;
}
