export type ProductCategory = 'Produce' | 'Dairy' | 'Bakery' | 'Meat' | 'Pantry';
export type ProductUnit = 'kg' | 'item' | 'pack';
export type PaymentMethod = 'Credit Card' | 'Cash' | 'Mobile Pay';
export type SaleStatus = 'completed' | 'pending' | 'refunded';

export interface Product {
  product_id: number;
  sku: string;
  name: string;
  category: ProductCategory;
  unit: ProductUnit;
  price: number;
  cost_price: number;
  stock_quantity: number;
  is_organic: boolean;
  image_url: string | null;
  created_at: string;
  updated_at: string;
}

export interface Sale {
  sale_id: number;
  transaction_code: string;
  customer_id: number | null;
  total_amount: number;
  tax_amount: number;
  discount_amount: number;
  payment_method: PaymentMethod;
  status: SaleStatus;
  sale_date: string;
}

export interface SaleItem {
  sale_item_id: number;
  sale_id: number;
  product_id: number;
  quantity: number;
  unit_price: number;
  subtotal: number;
  products?: Pick<Product, 'name' | 'sku' | 'unit' | 'cost_price'> | null;
}

export interface SaleWithItems extends Sale {
  sale_items: SaleItem[];
}

export interface CartItem {
  product: Product;
  quantity: number;
}

export interface ReceiptItem {
  product_id: number;
  sku: string;
  name: string;
  unit: ProductUnit;
  quantity: number;
  unit_price: number;
  subtotal: number;
}

export interface CheckoutReceipt {
  sale_id: number;
  transaction_code: string;
  sale_date: string;
  payment_method: PaymentMethod;
  status: SaleStatus;
  subtotal: number;
  discount_amount: number;
  tax_amount: number;
  total_amount: number;
  items: ReceiptItem[];
}
