import type { MoveReason, PaymentMethod, ProductUnit, RemoveReason } from '@/types/database';

export const UNIT_LABELS: Record<ProductUnit, string> = {
  item: 'ชิ้น',
  kg: 'กก.',
  pack: 'แพ็ก',
};

export const PAYMENT_LABELS: Record<PaymentMethod, string> = {
  cash: 'เงินสด',
  transfer: 'โอน/สแกน',
  mixed: 'เงินสด+โอน',
};

const bahtFmt = new Intl.NumberFormat('th-TH', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const qtyFmt = new Intl.NumberFormat('th-TH', { maximumFractionDigits: 3 });

export const baht = (n: number) => `฿${bahtFmt.format(Number(n) || 0)}`;
export const qty = (n: number) => qtyFmt.format(Number(n) || 0);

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
  void: 'คืนเงิน (ทั้งบิล)',
  refund: 'คืนเงิน',
  receive: 'รับเข้า',
  adjust: 'ปรับยอดนับ',
  create: 'ยอดตั้งต้น',
  waste: 'เสีย/หมดอายุ',
  use: 'ใช้เอง',
  lost: 'สูญหาย',
  return: 'คืนผู้ขาย',
  transfer_out: 'ส่งไปสาขา',
  transfer_in: 'รับจากสาขาหลัก',
};

export const REMOVE_REASONS: RemoveReason[] = ['waste', 'use', 'lost', 'return'];

/** Products sold without counting stock (v9 track_stock false) are never out or low. */
export const isOut = (p: { stock_quantity: number; track_stock?: boolean }) =>
  p.track_stock !== false && p.stock_quantity <= 0;
export const isLow = (p: { stock_quantity: number; low_stock_at: number; track_stock?: boolean }) =>
  p.track_stock !== false && !isOut(p) && p.stock_quantity <= p.low_stock_at;

/** Date and time in Thai, e.g. "8 ธ.ค. 14:05". */
export const dateTimeLabel = (iso: string) =>
  new Date(iso).toLocaleString('th-TH', {
    timeZone: TZ,
    day: 'numeric',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
  });

const TH_DIGITS = ['', 'หนึ่ง', 'สอง', 'สาม', 'สี่', 'ห้า', 'หก', 'เจ็ด', 'แปด', 'เก้า'];
const TH_PLACES = ['', 'สิบ', 'ร้อย', 'พัน', 'หมื่น', 'แสน'];

/** Reads a whole number in Thai words, e.g. 121 → หนึ่งร้อยยี่สิบเอ็ด. */
function thaiNumber(n: number, whole = n): string {
  if (n >= 1_000_000) {
    return thaiNumber(Math.floor(n / 1_000_000)) + 'ล้าน' + thaiNumber(n % 1_000_000, whole);
  }
  const s = String(n);
  let out = '';
  for (let i = 0; i < s.length; i++) {
    const d = Number(s[i]);
    const place = s.length - 1 - i;
    if (d === 0) continue;
    if (place === 1 && d === 1) out += 'สิบ';
    else if (place === 1 && d === 2) out += 'ยี่สิบ';
    else if (place === 0 && d === 1 && whole > 9) out += 'เอ็ด';
    else out += TH_DIGITS[d] + TH_PLACES[place];
  }
  return out;
}

/** Money in Thai words for tax invoices, e.g. 141.30 → หนึ่งร้อยสี่สิบเอ็ดบาทสามสิบสตางค์. */
export function bahtText(amount: number): string {
  const cents = Math.round(Math.abs(amount) * 100);
  const b = Math.floor(cents / 100);
  const st = cents % 100;
  const baht = b === 0 ? (st === 0 ? 'ศูนย์บาท' : '') : thaiNumber(b) + 'บาท';
  return baht + (st === 0 ? 'ถ้วน' : thaiNumber(st) + 'สตางค์');
}

/** Full Thai date with the Buddhist year, e.g. "11 ธันวาคม 2569" (for tax invoices). */
export const fullDateLabel = (iso: string) =>
  new Date(iso).toLocaleDateString('th-TH', { timeZone: TZ, day: 'numeric', month: 'long', year: 'numeric' });
