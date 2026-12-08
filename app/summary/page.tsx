'use client';

import { useCallback, useEffect, useState } from 'react';
import { ChevronLeft, ChevronRight, RotateCcw } from 'lucide-react';
import { useToast } from '@/components/Toast';
import { incomeSummary, salesOfDay, voidSale } from '@/lib/api';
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
import type { Sale, SummaryRow } from '@/types/database';

type Mode = 'day' | 'month';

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
    }),
    EMPTY
  );

export default function SummaryPage() {
  const [mode, setMode] = useState<Mode>('day');
  const [day, setDay] = useState(todayTH);
  const [month, setMonth] = useState(() => todayTH().slice(0, 7));

  return (
    <>
      <header className="sticky top-0 z-20 space-y-2 bg-slate-100/95 px-4 pb-2 pt-3 backdrop-blur">
        <div className="grid grid-cols-2 gap-1 rounded-none bg-slate-200 p-1">
          {(['day', 'month'] as const).map((m) => (
            <button
              key={m}
              onClick={() => setMode(m)}
              className={`rounded-none py-2 font-semibold ${mode === m ? 'bg-white shadow-sm' : 'text-slate-600'}`}
            >
              {m === 'day' ? 'รายวัน' : 'รายเดือน'}
            </button>
          ))}
        </div>
        {mode === 'day' ? (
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
      <main className="px-4 pb-4 pt-1">
        {mode === 'day' ? (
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
    <div className="flex items-center justify-between">
      <button onClick={onPrev} aria-label="ก่อนหน้า" className="rounded-none p-2 active:bg-slate-200">
        <ChevronLeft className="h-6 w-6" />
      </button>
      <p className="font-semibold">{label}</p>
      <button onClick={onNext} disabled={nextDisabled} aria-label="ถัดไป" className="rounded-none p-2 active:bg-slate-200 disabled:opacity-30">
        <ChevronRight className="h-6 w-6" />
      </button>
    </div>
  );
}

function Totals({ t }: { t: SummaryRow }) {
  return (
    <section className="card mb-4 p-4">
      <p className="text-sm text-slate-500">รายได้</p>
      <p className="text-3xl font-bold tabular-nums">{baht(t.revenue)}</p>
      <div className="mt-3 grid grid-cols-3 gap-2 text-sm">
        <div>
          <p className="text-slate-500">กำไร</p>
          <p className={`font-semibold tabular-nums ${t.profit < 0 ? 'text-red-600' : 'text-emerald-700'}`}>{baht(t.profit)}</p>
        </div>
        <div>
          <p className="text-slate-500">ต้นทุน</p>
          <p className="font-semibold tabular-nums">{baht(t.cost)}</p>
        </div>
        <div>
          <p className="text-slate-500">จำนวนบิล</p>
          <p className="font-semibold tabular-nums">{t.bills}</p>
        </div>
        <div>
          <p className="text-slate-500">{PAYMENT_LABELS.cash}</p>
          <p className="font-semibold tabular-nums">{baht(t.cash)}</p>
        </div>
        <div>
          <p className="text-slate-500">{PAYMENT_LABELS.transfer}</p>
          <p className="font-semibold tabular-nums">{baht(t.transfer)}</p>
        </div>
      </div>
    </section>
  );
}

function DayView({ day }: { day: string }) {
  const [totals, setTotals] = useState<SummaryRow>(EMPTY);
  const [sales, setSales] = useState<Sale[] | null>(null);
  const [busyId, setBusyId] = useState<number | null>(null);
  const toast = useToast();
  const showToast = toast.show;

  const load = useCallback(async () => {
    try {
      const [rows, list] = await Promise.all([incomeSummary(day, day, 'day'), salesOfDay(day)]);
      setTotals(sumRows(rows));
      setSales(list);
    } catch (e) {
      showToast(`โหลดไม่สำเร็จ: ${errorText(e)}`, 'error');
      setSales([]);
    }
  }, [day, showToast]);

  useEffect(() => {
    load();
  }, [load]);

  const cancel = async (s: Sale) => {
    if (!confirm(`ยกเลิกบิลเวลา ${timeLabel(s.sale_date)} ยอด ${baht(s.total_amount)}? สินค้าจะคืนเข้าสต็อก`)) return;
    setBusyId(s.sale_id);
    try {
      await voidSale(s.sale_id);
      showToast('ยกเลิกบิลแล้ว');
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
      <h2 className="mb-2 font-semibold">รายการขาย</h2>
      {sales === null ? (
        <div className="space-y-2">
          {Array.from({ length: 4 }).map((_, i) => (
            <div key={i} className="card h-20 animate-pulse" />
          ))}
        </div>
      ) : sales.length === 0 ? (
        <p className="py-8 text-center text-slate-500">ไม่มีการขายในวันนี้</p>
      ) : (
        <ul className="space-y-2">
          {sales.map((s) => {
            const voided = s.status === 'voided';
            return (
              <li key={s.sale_id} className={`card p-3 ${voided ? 'opacity-60' : ''}`}>
                <div className="flex items-center justify-between">
                  <p className="text-sm text-slate-500">
                    {timeLabel(s.sale_date)} · {PAYMENT_LABELS[s.payment_method]}
                    {voided && <span className="ml-2 font-semibold text-red-600">ยกเลิกแล้ว</span>}
                  </p>
                  <p className={`font-bold tabular-nums ${voided ? 'line-through' : ''}`}>{baht(s.total_amount)}</p>
                </div>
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
                </ul>
                {!voided && (
                  <button
                    onClick={() => cancel(s)}
                    disabled={busyId === s.sale_id}
                    className="mt-2 inline-flex items-center gap-1 rounded-none px-2 py-1 text-sm text-red-600 active:bg-red-50 disabled:opacity-50"
                  >
                    <RotateCcw className="h-4 w-4" /> ยกเลิกบิล
                  </button>
                )}
              </li>
            );
          })}
        </ul>
      )}
      {toast.node}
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
      {error && <p className="mb-3 rounded-none bg-red-50 p-3 text-sm text-red-700">โหลดไม่สำเร็จ: {error}</p>}
      <Totals t={totals} />
      {rows && rows.length > 0 && (
        <p className="mb-2 text-sm text-slate-500">
          เฉลี่ยต่อวันที่ขาย {baht(totals.revenue / rows.length)} · กำไร {baht(totals.profit / rows.length)}
        </p>
      )}
      <h2 className="mb-2 font-semibold">แยกตามวัน</h2>
      {rows === null ? (
        <div className="card h-64 animate-pulse" />
      ) : rows.length === 0 ? (
        <p className="py-8 text-center text-slate-500">ไม่มีการขายในเดือนนี้</p>
      ) : (
        <ul className="card divide-y divide-slate-100 overflow-hidden">
          {[...rows].reverse().map((r) => (
            <li key={r.period}>
              <button onClick={() => onPickDay(r.period)} className="w-full px-4 py-2.5 text-left active:bg-slate-50">
                <div className="flex items-baseline justify-between">
                  <span className="font-medium">{dayLabel(r.period)}</span>
                  <span className="font-semibold tabular-nums">{baht(r.revenue)}</span>
                </div>
                <div className="mt-1 flex items-center gap-2">
                  <div className="h-1.5 flex-1 overflow-hidden rounded-none bg-slate-100">
                    <div className="h-full rounded-none bg-emerald-600" style={{ width: `${(r.revenue / max) * 100}%` }} />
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
