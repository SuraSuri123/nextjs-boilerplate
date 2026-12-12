'use client';

import { useCallback, useEffect, useState } from 'react';
import { useProfile } from '@/components/AuthGate';
import BranchPicker from '@/components/BranchPicker';
import ProductSales from '@/components/ProductSales';
import { IssueTaxInvoiceSheet, TaxInvoicePrint } from '@/components/TaxInvoice';
import { useToast } from '@/components/Toast';
import VatReport from '@/components/VatReport';
import { branchSummary, cancelTaxInvoice, incomeSummary, refundSale, salesOfDay, shiftsOfDay } from '@/lib/api';
import { useReportBranch } from '@/lib/branch';
import {
  PAYMENT_LABELS,
  UNIT_LABELS,
  addDays,
  addMonths,
  baht,
  dayLabel,
  errorText,
  monthEnd,
  monthLabel,
  qty,
  timeLabel,
  todayTH,
} from '@/lib/format';
import type { BranchTotals, Sale, Shift, SummaryRow, TaxInvoice } from '@/types/database';

type Mode = 'day' | 'month' | 'product' | 'vat';
const MODES: { key: Mode; label: string }[] = [
  { key: 'day', label: 'รายวัน' },
  { key: 'month', label: 'รายเดือน' },
  { key: 'product', label: 'รายสินค้า' },
  { key: 'vat', label: 'ภาษีขาย' },
];

const EMPTY: SummaryRow = { period: '', bills: 0, revenue: 0, cost: 0, profit: 0, cash: 0, transfer: 0 };

const sumRows = (rows: SummaryRow[]): SummaryRow =>
  rows.reduce(
    (a, r) => ({
      period: a.period,
      bills: a.bills + r.bills,
      revenue: a.revenue + r.revenue,
      cost: a.cost + r.cost,
      profit: a.profit + r.profit,
      cash: a.cash + r.cash,
      transfer: a.transfer + r.transfer,
      refunds: (a.refunds ?? 0) + Number(r.refunds ?? 0),
    }),
    EMPTY
  );

export default function SummaryPage() {
  const [mode, setMode] = useState<Mode>('day');
  const [day, setDay] = useState(todayTH);
  const [month, setMonth] = useState(() => todayTH().slice(0, 7));
  const [range, setRange] = useState<'day' | 'month'>('month');
  const byDay = mode === 'day' || (mode === 'product' && range === 'day');
  // Always there: a shop that switched VAT off can still read its old months.
  const modes = MODES;
  // v10: one branch, or every branch together (0)
  const branch = useReportBranch();
  const all = branch === 0;

  return (
    <>
      <header className="sticky top-0 z-20 border-b border-line bg-white/95 px-4 backdrop-blur">
        <div className="flex border-b border-line">
          {modes.map(({ key: m, label }) => (
            <button
              key={m}
              onClick={() => setMode(m)}
              className={`-mb-px flex-1 border-b-2 py-2.5 text-sm font-semibold ${
                mode === m ? 'border-ink text-ink' : 'border-transparent text-slate-500'
              }`}
            >
              {label}
            </button>
          ))}
        </div>
        <BranchPicker kind="report" className="pt-2" />
        {mode === 'product' && (
          <div className="flex gap-4 pt-1">
            {(['month', 'day'] as const).map((r) => (
              <button key={r} onClick={() => setRange(r)} className={`tab ${range === r ? 'tab-on' : ''}`}>
                {r === 'month' ? 'ทั้งเดือน' : 'วันเดียว'}
              </button>
            ))}
          </div>
        )}
        {byDay ? (
          <Stepper
            label={day === todayTH() ? `วันนี้ · ${dayLabel(day)}` : dayLabel(day)}
            onPrev={() => setDay(addDays(day, -1))}
            onNext={() => setDay(addDays(day, 1))}
            nextDisabled={day >= todayTH()}
          />
        ) : (
          <Stepper
            label={monthLabel(month)}
            onPrev={() => setMonth(addMonths(month, -1))}
            onNext={() => setMonth(addMonths(month, 1))}
            nextDisabled={month >= todayTH().slice(0, 7)}
          />
        )}
      </header>
      <main key={`b${branch ?? 'main'}`} className="px-4 pb-4">
        {all && mode === 'day' && <BranchCompare from={day} to={day} />}
        {all && mode === 'month' && <BranchCompare from={`${month}-01`} to={monthEnd(month)} />}
        {mode === 'vat' && all ? (
          <p className="py-10 text-center text-slate-500">
            แต่ละสาขายื่นภาษีแยกกัน
            <br />
            เลือกสาขาด้านบนเพื่อดูรายงานภาษีขาย
          </p>
        ) : mode === 'vat' ? (
          <VatReport key={month} month={month} />
        ) : mode === 'product' ? (
          byDay ? <ProductSales from={day} to={day} /> : <ProductSales from={`${month}-01`} to={monthEnd(month)} />
        ) : mode === 'day' ? (
          <DayView key={day} day={day} />
        ) : (
          <MonthView
            key={month}
            month={month}
            onPickDay={(d) => {
              setDay(d);
              setMode('day');
            }}
          />
        )}
      </main>
    </>
  );
}

function Stepper({
  label,
  onPrev,
  onNext,
  nextDisabled,
}: {
  label: string;
  onPrev: () => void;
  onNext: () => void;
  nextDisabled: boolean;
}) {
  return (
    <div className="flex items-center justify-between py-1">
      <button onClick={onPrev} aria-label="ก่อนหน้า" className="icon-btn -ml-2">
        <span aria-hidden className="text-2xl leading-none">‹</span>
      </button>
      <p className="font-semibold">{label}</p>
      <button onClick={onNext} disabled={nextDisabled} aria-label="ถัดไป" className="icon-btn -mr-2">
        <span aria-hidden className="text-2xl leading-none">›</span>
      </button>
    </div>
  );
}

function Totals({ t }: { t: SummaryRow }) {
  return (
    <section className="mb-5 pt-4">
      <p className="text-sm text-slate-500">รายได้ · {t.bills} บิล</p>
      <p className="text-4xl font-bold tracking-tight tabular-nums">{baht(t.revenue)}</p>
      <dl className="rows -mx-4 mt-3 divide-y divide-line text-sm">
        {(t.refunds ?? 0) > 0 && <Row label="คืนเงิน" value={`-${baht(t.refunds ?? 0)}`} tone="text-red-600" />}
        <Row label="ต้นทุน" value={baht(t.cost)} />
        <Row label="กำไร" value={baht(t.profit)} tone={t.profit < 0 ? 'text-red-600' : 'text-brand'} />
        <Row label={PAYMENT_LABELS.cash} value={baht(t.cash)} />
        <Row label={PAYMENT_LABELS.transfer} value={baht(t.transfer)} />
      </dl>
    </section>
  );
}

function Row({ label, value, tone = '' }: { label: string; value: string; tone?: string }) {
  return (
    <div className="flex justify-between px-4 py-2">
      <dt className="text-slate-600">{label}</dt>
      <dd className={`font-semibold tabular-nums ${tone}`}>{value}</dd>
    </div>
  );
}

function DayView({ day }: { day: string }) {
  const all = useReportBranch() === 0;
  const [totals, setTotals] = useState<SummaryRow>(EMPTY);
  const [sales, setSales] = useState<Sale[] | null>(null);
  const [shifts, setShifts] = useState<Shift[]>([]);
  const [busyId, setBusyId] = useState<number | null>(null);
  const [issuing, setIssuing] = useState<Sale | null>(null);
  const [printing, setPrinting] = useState<{ sale: Sale; invoice: TaxInvoice; original: boolean } | null>(null);
  const me = useProfile();
  const vatShop = me.receipt?.vat_registered === true;
  const owner = me.role === 'owner'; // only the owner issues and cancels tax invoices
  const toast = useToast();
  const showToast = toast.show;

  const load = useCallback(async () => {
    try {
      const [rows, list] = await Promise.all([incomeSummary(day, day, 'day'), salesOfDay(day)]);
      setTotals(sumRows(rows));
      setSales(list);
      // Staff without the report permission simply see no shifts.
      setShifts(await shiftsOfDay(day).catch(() => []));
    } catch (e) {
      showToast(`โหลดไม่สำเร็จ: ${errorText(e)}`, 'error');
      setSales([]);
    }
  }, [day, showToast]);

  useEffect(() => {
    load();
  }, [load]);

  const refund = async (s: Sale) => {
    const left = s.total_amount - (s.refunded_amount ?? 0);
    if (
      !confirm(
        `คืนเงินบิลเวลา ${timeLabel(s.sale_date)} ${baht(left)} ${s.payment_method === 'transfer' ? 'โดยโอนคืน' : 'เป็นเงินสด'}? สินค้าที่เหลือในบิลจะคืนเข้าสต็อก\n(คืนบางรายการทำได้ในแอพ)`
      )
    )
      return;
    setBusyId(s.sale_id);
    try {
      await refundSale(s.sale_id, s.payment_method === 'transfer' ? 'transfer' : 'cash', null);
      showToast('คืนเงินแล้ว');
      await load();
    } catch (e) {
      showToast(errorText(e), 'error');
    } finally {
      setBusyId(null);
    }
  };

  const cancelInvoice = async (s: Sale) => {
    const inv = s.tax_invoice!;
    const reason = prompt(
      `ยกเลิกใบกำกับภาษีเลขที่ ${inv.invoice_no}\nใบเดิมเก็บไว้เป็นยกเลิก แล้วออกใบใหม่ได้\n\nเหตุผล (พิมพ์บนใบใหม่) เช่น ชื่อผู้ซื้อผิด`
    );
    if (reason === null) return;
    setBusyId(s.sale_id);
    try {
      await cancelTaxInvoice(inv.invoice_id, reason.trim() || null);
      showToast('ยกเลิกใบกำกับภาษีแล้ว');
      await load();
    } catch (e) {
      showToast(errorText(e), 'error');
    } finally {
      setBusyId(null);
    }
  };

  return (
    <>
      <Totals t={totals} />
      {shifts.length > 0 && <Shifts list={shifts} />}
      <h2 className="mb-1 font-semibold">รายการขาย</h2>
      {sales === null ? (
        <div className="-mx-4">
          {Array.from({ length: 4 }).map((_, i) => (
            <div key={i} className="h-20 animate-pulse border-b border-line bg-slate-50" />
          ))}
        </div>
      ) : sales.length === 0 ? (
        <p className="py-8 text-center text-slate-500">ไม่มีการขายในวันนี้</p>
      ) : (
        <ul className="rows -mx-4 divide-y divide-line">
          {sales.map((s) => {
            const refunds = s.refunds ?? [];
            const voided =
              s.status === 'voided' ||
              s.sale_items.every(
                (i) =>
                  refunds.reduce(
                    (t, r) => t + r.items.filter((x) => x.sale_item_id === i.sale_item_id).reduce((q, x) => q + Number(x.quantity), 0),
                    0
                  ) >= i.quantity
              );
            const partly = !voided && refunds.length > 0;
            return (
              <li key={s.sale_id} className={`px-4 py-3 ${voided ? 'opacity-60' : ''}`}>
                <div className="flex items-center justify-between">
                  <p className="text-sm text-slate-500">
                    {s.receipt_no ?? `#${s.sale_id}`} · {timeLabel(s.sale_date)} ·{' '}
                    {s.payment_method === 'mixed'
                      ? `สด ${baht(s.cash_amount ?? 0)} + โอน ${baht(s.transfer_amount ?? 0)}`
                      : PAYMENT_LABELS[s.payment_method]}
                    {all && s.branch_name && <span className="ml-2 font-medium text-ink">{s.branch_name}</span>}
                    {s.offline && <span className="ml-2 text-amber-700">ออฟไลน์</span>}
                    {voided && <span className="ml-2 font-semibold text-red-600">คืนเงินแล้ว</span>}
                    {partly && <span className="ml-2 font-semibold text-red-600">คืนเงินบางส่วน</span>}
                  </p>
                  <p className={`font-bold tabular-nums ${voided ? 'line-through' : ''}`}>{baht(s.total_amount)}</p>
                </div>
                {s.check_note && !voided && (
                  <p className="mt-1 border-l-2 border-amber-600 pl-2 text-sm text-amber-800">ต้องตรวจ: {s.check_note}</p>
                )}
                <ul className="mt-1 text-sm text-slate-700">
                  {s.sale_items.map((i) => (
                    <li key={i.sale_item_id} className="flex justify-between gap-2">
                      <span className="truncate">
                        {i.product_name} × {qty(i.quantity)} {UNIT_LABELS[i.unit]}
                      </span>
                      <span className="tabular-nums">{baht(i.subtotal)}</span>
                    </li>
                  ))}
                  {s.discount_amount > 0 && (
                    <li className="flex justify-between text-slate-500">
                      <span>ส่วนลด</span>
                      <span className="tabular-nums">-{baht(s.discount_amount)}</span>
                    </li>
                  )}
                  {refunds.map((r) => (
                    <li key={`r${r.refund_id}`} className="flex justify-between gap-2 text-red-600">
                      <span className="truncate">
                        คืนเงิน {timeLabel(r.refunded_at)}
                        {r.reason ? ` · ${r.reason}` : ''}
                      </span>
                      <span className="tabular-nums">-{baht(r.amount)}</span>
                    </li>
                  ))}
                  {s.vat_rate != null && (
                    <li className="flex justify-between text-slate-500">
                      <span>
                        {s.doc_kind === 'abb_tax_invoice' ? 'ใบกำกับภาษีอย่างย่อ · ' : ''}VAT {qty(s.vat_rate)}%
                      </span>
                      <span className="tabular-nums">{baht(s.vat_amount ?? 0)}</span>
                    </li>
                  )}
                </ul>
                {s.tax_invoice && (
                  <p className="mt-1 text-sm">
                    ใบกำกับภาษีเต็มรูป {s.tax_invoice.invoice_no} · {s.tax_invoice.buyer_name}
                  </p>
                )}
                {!voided && (
                  <div className="-ml-1 mt-1 flex flex-wrap gap-x-5">
                    {s.tax_invoice ? (
                      <>
                        <button
                          onClick={() => setPrinting({ sale: s, invoice: s.tax_invoice!, original: false })}
                          className="py-2 text-sm font-semibold text-brand"
                        >
                          พิมพ์ใบกำกับภาษี
                        </button>
                        {owner && (
                          <button
                            onClick={() => cancelInvoice(s)}
                            disabled={busyId === s.sale_id}
                            className="py-2 text-sm text-red-600 disabled:opacity-50"
                          >
                            ยกเลิกใบกำกับภาษี
                          </button>
                        )}
                      </>
                    ) : (
                      <>
                        {owner && vatShop && s.vat_rate != null && (
                          <button onClick={() => setIssuing(s)} className="py-2 text-sm font-semibold text-brand">
                            ออกใบกำกับภาษีเต็มรูป
                          </button>
                        )}
                        {me.can_void && (
                          <button
                            onClick={() => refund(s)}
                            disabled={busyId === s.sale_id}
                            className="py-2 text-sm text-red-600 disabled:opacity-50"
                          >
                            คืนเงิน
                          </button>
                        )}
                      </>
                    )}
                  </div>
                )}
              </li>
            );
          })}
        </ul>
      )}
      {issuing && (
        <IssueTaxInvoiceSheet
          sale={issuing}
          onClose={() => setIssuing(null)}
          onIssued={(invoice) => {
            setPrinting({ sale: issuing, invoice, original: true });
            setIssuing(null);
            load();
          }}
          onError={(msg) => showToast(msg, 'error')}
        />
      )}
      {printing && (
        <TaxInvoicePrint
          sale={printing.sale}
          invoice={printing.invoice}
          original={printing.original}
          onClose={() => setPrinting(null)}
        />
      )}
      {toast.node}
    </>
  );
}

function Shifts({ list }: { list: Shift[] }) {
  return (
    <>
      <h2 className="mb-1 font-semibold">กะและลิ้นชักเงิน</h2>
      <ul className="rows -mx-4 mb-4 divide-y divide-line">
        {list.map((sh) => {
          const diff = sh.difference;
          return (
            <li key={sh.shift_id} className="px-4 py-3 text-sm">
              <div className="flex items-baseline justify-between">
                <p className="font-medium">
                  เครื่อง {sh.device_tag} · {timeLabel(sh.opened_at)}–{sh.closed_at ? timeLabel(sh.closed_at) : 'ยังเปิดอยู่'}
                </p>
                <p className="font-semibold tabular-nums">{baht(sh.sales_total)}</p>
              </div>
              <p className="text-slate-500">
                {sh.opened_by_name ?? '-'}
                {sh.closed_by_name && sh.closed_by_name !== sh.opened_by_name ? ` / ปิดโดย ${sh.closed_by_name}` : ''} ·{' '}
                {sh.bills} บิล · สด {baht(sh.cash_sales)} · โอน {baht(sh.transfer_sales)}
              </p>
              <dl className="mt-1 grid grid-cols-2 gap-x-4 text-slate-700">
                <dt>เงินทอนตั้งต้น</dt>
                <dd className="text-right tabular-nums">{baht(sh.opening_cash)}</dd>
                {(sh.cash_in > 0 || sh.cash_out > 0) && (
                  <>
                    <dt>เงินเข้า / ออก</dt>
                    <dd className="text-right tabular-nums">
                      {baht(sh.cash_in)} / -{baht(sh.cash_out)}
                    </dd>
                  </>
                )}
                <dt>ควรมีในลิ้นชัก</dt>
                <dd className="text-right tabular-nums">{baht(sh.expected_cash)}</dd>
                {sh.counted_cash != null && (
                  <>
                    <dt>นับได้จริง</dt>
                    <dd className="text-right tabular-nums">{baht(sh.counted_cash)}</dd>
                    <dt>ขาด / เกิน</dt>
                    <dd
                      className={`text-right font-semibold tabular-nums ${
                        diff == null || diff === 0 ? '' : diff < 0 ? 'text-red-600' : 'text-amber-700'
                      }`}
                    >
                      {diff == null || diff === 0 ? 'ตรง' : diff < 0 ? `ขาด ${baht(-diff)}` : `เกิน ${baht(diff)}`}
                    </dd>
                  </>
                )}
              </dl>
              {sh.note && <p className="mt-1 text-slate-500">หมายเหตุ: {sh.note}</p>}
            </li>
          );
        })}
      </ul>
    </>
  );
}

function MonthView({ month, onPickDay }: { month: string; onPickDay: (day: string) => void }) {
  const [rows, setRows] = useState<SummaryRow[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    incomeSummary(`${month}-01`, monthEnd(month), 'day')
      .then((r) => live && (setRows(r), setError(null)))
      .catch((e) => live && (setError(errorText(e)), setRows([])));
    return () => {
      live = false;
    };
  }, [month]);

  const totals = sumRows(rows ?? []);
  const max = Math.max(1, ...(rows ?? []).map((r) => r.revenue));

  return (
    <>
      {error && <p className="my-3 border-l-2 border-red-600 pl-3 text-sm text-red-700">โหลดไม่สำเร็จ: {error}</p>}
      <Totals t={totals} />
      {rows && rows.length > 0 && (
        <p className="mb-2 text-sm text-slate-500">
          เฉลี่ยต่อวันที่ขาย {baht(totals.revenue / rows.length)} · กำไร {baht(totals.profit / rows.length)}
        </p>
      )}
      <h2 className="mb-1 font-semibold">แยกตามวัน</h2>
      {rows === null ? (
        <div className="h-64 animate-pulse bg-slate-50" />
      ) : rows.length === 0 ? (
        <p className="py-8 text-center text-slate-500">ไม่มีการขายในเดือนนี้</p>
      ) : (
        <ul className="rows -mx-4 divide-y divide-line">
          {[...rows].reverse().map((r) => (
            <li key={r.period}>
              <button onClick={() => onPickDay(r.period)} className="w-full px-4 py-2.5 text-left active:bg-brand-soft">
                <div className="flex items-baseline justify-between">
                  <span className="font-medium">{dayLabel(r.period)}</span>
                  <span className="font-semibold tabular-nums">{baht(r.revenue)}</span>
                </div>
                <div className="mt-1 flex items-center gap-2">
                  <div className="h-1 flex-1">
                    <div className="h-full bg-brand" style={{ width: `${(r.revenue / max) * 100}%` }} />
                  </div>
                  <span className="w-32 text-right text-xs text-slate-500 tabular-nums">
                    {r.bills} บิล · กำไร {baht(r.profit)}
                  </span>
                </div>
              </button>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}

/** Every branch side by side (v10), shown above the totals when "ทุกสาขา" is picked. */
function BranchCompare({ from, to }: { from: string; to: string }) {
  const [rows, setRows] = useState<BranchTotals[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    branchSummary(from, to)
      .then((r) => live && setRows(r))
      .catch((e) => live && setError(errorText(e)));
    return () => {
      live = false;
    };
  }, [from, to]);

  if (error) return <p className="py-3 text-sm text-red-600">โหลดยอดแต่ละสาขาไม่สำเร็จ: {error}</p>;
  if (!rows) return <p className="py-3 text-sm text-slate-500">กำลังโหลดยอดแต่ละสาขา…</p>;
  const best = Math.max(1, ...rows.map((r) => r.revenue));
  return (
    <section className="pt-3">
      <h2 className="mb-1 font-semibold">แยกตามสาขา</h2>
      <div className="-mx-4 overflow-x-auto">
        <table className="rows w-full text-sm tabular-nums">
          <thead className="text-left text-xs text-slate-500">
            <tr>
              <th className="px-4 py-2 font-semibold">สาขา</th>
              <th className="px-2 py-2 text-right font-semibold">บิล</th>
              <th className="px-2 py-2 text-right font-semibold">ยอดขาย</th>
              <th className="py-2 pl-2 pr-4 text-right font-semibold sm:pr-2">กำไร</th>
              <th className="hidden px-2 py-2 text-right font-semibold sm:table-cell">เงินสด</th>
              <th className="hidden px-4 py-2 text-right font-semibold sm:table-cell">โอน</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-line border-t border-line">
            {rows.map((r) => (
              <tr key={r.branch_id} className={r.is_active ? '' : 'text-slate-400'}>
                <td className="px-4 py-2">
                  <p className="font-medium">
                    {r.name}
                    {!r.is_active && ' (ปิดแล้ว)'}
                  </p>
                  <div className="mt-1 h-1.5 bg-slate-100">
                    <div className="h-full bg-brand" style={{ width: `${(Math.max(0, r.revenue) / best) * 100}%` }} />
                  </div>
                </td>
                <td className="px-2 py-2 text-right">{r.bills}</td>
                <td className="px-2 py-2 text-right font-semibold">{baht(r.revenue)}</td>
                <td className={`py-2 pl-2 pr-4 text-right sm:pr-2 ${r.profit < 0 ? 'text-red-600' : ''}`}>
                  {baht(r.profit)}
                </td>
                <td className="hidden px-2 py-2 text-right sm:table-cell">{baht(r.cash)}</td>
                <td className="hidden px-4 py-2 text-right sm:table-cell">{baht(r.transfer)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </section>
  );
}
