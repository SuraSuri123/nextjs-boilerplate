'use client';

import { useEffect, useMemo, useState } from 'react';
import StockTabs from '@/components/StockTabs';
import { useToast } from '@/components/Toast';
import { stockReport } from '@/lib/api';
import { UNIT_LABELS, addMonths, baht, errorText, monthEnd, monthLabel, qty, todayTH } from '@/lib/format';
import type { StockReportRow } from '@/types/database';

const COLS: { key: keyof StockReportRow; label: string }[] = [
  { key: 'opening', label: 'ต้นงวด' },
  { key: 'received', label: 'รับเข้า' },
  { key: 'transferred', label: 'โอน' },
  { key: 'sold', label: 'ขาย' },
  { key: 'removed', label: 'เอาออก' },
  { key: 'adjusted', label: 'ปรับ' },
  { key: 'closing', label: 'ปลายงวด' },
];

export default function StockReportPage() {
  const thisMonth = todayTH().slice(0, 7);
  const [month, setMonth] = useState(thisMonth);
  const [loaded, setLoaded] = useState<{ key: string; rows: StockReportRow[] } | null>(null);
  const [onlyMoved, setOnlyMoved] = useState(true);
  const toast = useToast();
  const showToast = toast.show;

  useEffect(() => {
    let live = true;
    const k = month;
    stockReport(`${month}-01`, monthEnd(month))
      .then((data) => live && setLoaded({ key: k, rows: data }))
      .catch((e) => {
        if (!live) return;
        setLoaded({ key: k, rows: [] });
        showToast(`โหลดรายงานไม่สำเร็จ: ${errorText(e)}`, 'error');
      });
    return () => {
      live = false;
    };
  }, [month, showToast]);
  const rows = loaded?.key === month ? loaded.rows : null;

  const t = useMemo(() => {
    const r = rows ?? [];
    return {
      opening: r.reduce((s, x) => s + Math.max(0, x.opening) * x.cost_price, 0),
      closing: r.reduce((s, x) => s + Math.max(0, x.closing) * x.cost_price, 0),
      received: r.reduce((s, x) => s + x.received_value, 0),
      removed: r.reduce((s, x) => s + x.removed_value, 0),
      losses: r.filter((x) => x.removed > 0).sort((a, b) => b.removed_value - a.removed_value),
    };
  }, [rows]);

  const shown = (rows ?? []).filter(
    (r) => !onlyMoved || r.received || r.transferred || r.sold || r.removed || r.adjusted
  );

  return (
    <>
      <header className="sticky top-0 z-20 border-b border-line bg-white/95 backdrop-blur">
        <StockTabs />
        <div className="flex items-center gap-2 px-4 py-1">
          <button onClick={() => setMonth(addMonths(month, -1))} className="icon-btn -ml-2" aria-label="เดือนก่อน">
            <span aria-hidden className="text-2xl leading-none">‹</span>
          </button>
          <p className="flex-1 text-center font-semibold">{monthLabel(month)}</p>
          <button
            disabled={month >= thisMonth}
            onClick={() => setMonth(addMonths(month, 1))}
            className="icon-btn -mr-2"
            aria-label="เดือนถัดไป"
          >
            <span aria-hidden className="text-2xl leading-none">›</span>
          </button>
        </div>
      </header>

      <main className="space-y-3 px-4 pb-4">
        {rows === null ? (
          <div className="h-64 animate-pulse bg-slate-50" />
        ) : (
          <>
            <dl className="-mx-4 divide-y divide-line border-b border-line">
              <Stat label="มูลค่าสต็อกต้นเดือน" value={baht(t.opening)} />
              <Stat label="รับเข้า (ทุน)" value={`+${baht(t.received)}`} tone="text-brand" />
              <Stat label="เสีย / หาย / ใช้เอง (ทุน)" value={`−${baht(t.removed)}`} tone="text-red-600" />
              <Stat label="มูลค่าสต็อกปลายเดือน" value={baht(t.closing)} strong />
            </dl>
            <p className="text-xs text-slate-500">มูลค่าต้นและปลายเดือนคิดจากราคาทุนปัจจุบัน</p>

            {t.losses.length > 0 && (
              <section className="pt-2">
                <h2 className="mb-1 font-semibold">ของที่เอาออก (ไม่ใช่การขาย)</h2>
                <ul className="rows -mx-4 divide-y divide-line text-sm">
                  {t.losses.map((r) => (
                    <li key={r.product_id} className="flex justify-between gap-2 px-4 py-2">
                      <span className="truncate">{r.name}</span>
                      <span className="shrink-0 tabular-nums text-slate-600">
                        {qty(r.removed)} {UNIT_LABELS[r.unit]} · <span className="text-red-600">{baht(r.removed_value)}</span>
                      </span>
                    </li>
                  ))}
                </ul>
              </section>
            )}

            <div className="flex items-center justify-between pt-2">
              <h2 className="font-semibold">เข้า-ออกรายสินค้า</h2>
              <label className="flex items-center gap-2 text-sm text-slate-600">
                <input type="checkbox" checked={onlyMoved} onChange={(e) => setOnlyMoved(e.target.checked)} className="h-4 w-4 rounded-none accent-brand" />
                เฉพาะที่เคลื่อนไหว
              </label>
            </div>

            {shown.length === 0 ? (
              <p className="py-8 text-center text-slate-500">ไม่มีความเคลื่อนไหวในเดือนนี้</p>
            ) : (
              <ul className="rows -mx-4 divide-y divide-line">
                <li className="grid grid-cols-7 px-3 py-1.5 text-center text-[11px] font-semibold text-slate-500">
                  {COLS.map((c) => (
                    <span key={c.key}>{c.label}</span>
                  ))}
                </li>
                {shown.map((r, i) => (
                  <li key={r.product_id}>
                    {(i === 0 || shown[i - 1].category !== r.category) && (
                      <p className="group-label px-3">{r.category}</p>
                    )}
                    <div className="px-3 py-2">
                      <p className="truncate text-sm font-medium">
                        {r.name}
                        <span className="ml-1 font-normal text-slate-400">
                          ({UNIT_LABELS[r.unit]}){r.is_active ? '' : ' · เลิกขาย'}
                        </span>
                      </p>
                      <div className="mt-0.5 grid grid-cols-7 text-center text-sm tabular-nums">
                        {COLS.map((c) => {
                          const v = Number(r[c.key]);
                          const tone =
                            (c.key === 'received' || (c.key === 'transferred' && v > 0)) && v
                              ? 'text-brand'
                              : c.key === 'transferred' && v < 0
                                ? 'text-amber-700'
                              : (c.key === 'sold' || c.key === 'removed') && v
                                ? 'text-red-600'
                                : c.key === 'closing'
                                  ? 'font-semibold'
                                  : v
                                    ? ''
                                    : 'text-slate-300';
                          return (
                            <span key={c.key} className={tone}>
                              {(c.key === 'adjusted' || c.key === 'transferred') && v > 0 ? '+' : ''}
                              {qty(v)}
                            </span>
                          );
                        })}
                      </div>
                    </div>
                  </li>
                ))}
              </ul>
            )}
          </>
        )}
      </main>
      {toast.node}
    </>
  );
}

function Stat({ label, value, tone = 'text-ink', strong }: { label: string; value: string; tone?: string; strong?: boolean }) {
  return (
    <div className={`flex items-baseline justify-between px-4 py-2.5 ${strong ? 'font-bold' : ''}`}>
      <dt className={strong ? '' : 'text-slate-600'}>{label}</dt>
      <dd className={`tabular-nums ${strong ? 'text-lg' : 'font-semibold'} ${tone}`}>{value}</dd>
    </div>
  );
}
