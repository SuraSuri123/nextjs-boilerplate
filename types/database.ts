// Shapes of the rows and function results in supabase/schema.sql.
// Keep this file in step with the schema: a Rust API or Flutter app can mirror it.

export type ProductUnit = 'item' | 'kg' | 'pack';
export type PaymentMethod = 'cash' | 'transfer';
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
  subtotal: number;
  discount_amount: number;
  total_amount: number;
  cost_amount: number;
  status: SaleStatus;
  voided_at: string | null;
  sale_items: SaleItem[];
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

export interface CartLine {
  product_id: number;
  quantity: number;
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
