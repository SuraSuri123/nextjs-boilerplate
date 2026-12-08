import type { MoveReason, PaymentMethod, ProductUnit, RemoveReason } from '@/types/database';

export const UNIT_LABELS: Record<ProductUnit, string> = {
  item: 'ชิ้น',
  kg: 'กก.',
  pack: 'แพ็ก',
};

export const PAYMENT_LABELS: Record<PaymentMethod, string> = {
  cash: 'เงินสด',
  transfer: 'โอน/สแกน',
};

const bahtFmt = new Intl.NumberFormat('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const qtyFmt = new Intl.NumberFormat('th-TH', { maximumFractionDigits: 3 });

export const baht = (n: number) => `฿${bahtFmt.format(Number(n) || 0)}`;
export const qty = (n: number) => qtyFmt.format(Number(n) || 0);

/** Line total in baht, rounded like the database: round(price * qty, 2). */
export const lineTotal = (price: number, quantity: number) =>
  Math.round(Number(price) * 100 * Number(quantity)) / 100;

const TZ = 'Asia/Bangkok';

/** Today's date in Thailand as YYYY-MM-DD. */
export const todayTH = () => new Intl.DateTimeFormat('en-CA', { timeZone: TZ }).format(new Date());

export const dayLabel = (ymd: string) =>
  new Date(`${ymd}T12:00:00+07:00`).toLocaleDateString('th-TH', {
    timeZone: TZ,
    weekday: 'short',
    day: 'numeric',
    month: 'short',
  });

export const monthLabel = (ym: string) =>
  new Date(`${ym}-15T12:00:00+07:00`).toLocaleDateString('th-TH', {
    timeZone: TZ,
    month: 'long',
    year: 'numeric',
  });

export const timeLabel = (iso: string) =>
  new Date(iso).toLocaleTimeString('th-TH', { timeZone: TZ, hour: '2-digit', minute: '2-digit' });

/** Last day of a YYYY-MM month as YYYY-MM-DD. */
export const monthEnd = (ym: string) => {
  const [y, m] = ym.split('-').map(Number);
  const d = new Date(Date.UTC(y, m, 0)).getUTCDate();
  return `${ym}-${String(d).padStart(2, '0')}`;
};

/** Shift a YYYY-MM-DD date by n days. */
export const addDays = (ymd: string, n: number) => {
  const d = new Date(`${ymd}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
};

/** Shift a YYYY-MM month by n months. */
export const addMonths = (ym: string, n: number) => {
  const [y, m] = ym.split('-').map(Number);
  const d = new Date(Date.UTC(y, m - 1 + n, 1));
  return d.toISOString().slice(0, 7);
};

export const errorText = (e: unknown) =>
  e instanceof Error ? e.message : typeof e === 'object' && e && 'message' in e ? String((e as { message: unknown }).message) : String(e);

export const MOVE_LABELS: Record<MoveReason, string> = {
  sale: 'ขาย',
  void: 'ยกเลิกบิล',
  receive: 'รับเข้า',
  adjust: 'ปรับยอดนับ',
  create: 'ยอดตั้งต้น',
  waste: 'เสีย/หมดอายุ',
  use: 'ใช้เอง',
  lost: 'สูญหาย',
  return: 'คืนผู้ขาย',
};

export const REMOVE_REASONS: RemoveReason[] = ['waste', 'use', 'lost', 'return'];

export const isOut = (p: { stock_quantity: number }) => p.stock_quantity <= 0;
export const isLow = (p: { stock_quantity: number; low_stock_at: number }) =>
  !isOut(p) && p.stock_quantity <= p.low_stock_at;

/** Date and time in Thai, e.g. "8 ธ.ค. 14:05". */
export const dateTimeLabel = (iso: string) =>
  new Date(iso).toLocaleString('th-TH', {
    timeZone: TZ,
    day: 'numeric',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
  });
