'use client';

import { useEffect, useMemo, useState } from 'react';
import { ChevronLeft, ChevronRight } from 'lucide-react';
import MoveRow from '@/components/MoveRow';
import StockTabs from '@/components/StockTabs';
import { useToast } from '@/components/Toast';
import { listMoves } from '@/lib/api';
import { UNIT_LABELS, addDays, baht, dayLabel, errorText, todayTH } from '@/lib/format';
import type { MoveReason, StockMove } from '@/types/database';

type Kind = 'all' | 'in' | 'sale' | 'out' | 'adjust';
const KINDS: { key: Kind; label: string; reasons?: MoveReason[] }[] = [
  { key: 'all', label: 'ทั้งหมด' },
  { key: 'in', label: 'รับเข้า', reasons: ['receive', 'create'] },
  { key: 'sale', label: 'ขาย', reasons: ['sale', 'void'] },
  { key: 'out', label: 'เอาออก', reasons: ['waste', 'use', 'lost', 'return'] },
  { key: 'adjust', label: 'ปรับยอด', reasons: ['adjust'] },
];
const RANGES = [
  { days: 1, label: 'วันเดียว' },
  { days: 7, label: '7 วัน' },
  { days: 30, label: '30 วัน' },
];

export default function MovesPage() {
  const [to, setTo] = useState(todayTH);
  const [days, setDays] = useState(1);
  const [kind, setKind] = useState<Kind>('all');
  const [loaded, setLoaded] = useState<{ key: string; moves: StockMove[] } | null>(null);
  const toast = useToast();
  const showToast = toast.show;
  const from = addDays(to, 1 - days);
  const today = todayTH();

  useEffect(() => {
    let live = true;
    const k = `${from}|${to}|${kind}`;
    listMoves({ from, to, reasons: KINDS.find((x) => x.key === kind)?.reasons })
      .then((data) => live && setLoaded({ key: k, moves: data }))
      .catch((e) => {
        if (!live) return;
        setLoaded({ key: k, moves: [] });
        showToast(`โหลดประวัติไม่สำเร็จ: ${errorText(e)}`, 'error');
      });
    return () => {
      live = false;
    };
  }, [from, to, kind, showToast]);
  const moves = loaded?.key === `${from}|${to}|${kind}` ? loaded.moves : null;

  const totals = useMemo(() => {
    const t = { in: 0, out: 0, outValue: 0 };
    for (const m of moves ?? []) {
      if (m.reason === 'receive' || m.reason === 'create') t.in += Number(m.unit_cost ?? 0) * m.change;
      if (['waste', 'use', 'lost', 'return'].includes(m.reason)) {
        t.out += 1;
        t.outValue += Number(m.unit_cost ?? 0) * -m.change;
      }
    }
    return t;
  }, [moves]);

  return (
    <>
      <header className="sticky top-0 z-20 bg-slate-100/95 backdrop-blur">
        <StockTabs />
        <div className="space-y-2 px-4 pb-2 pt-3">
          <div className="flex items-center gap-2">
            <button onClick={() => setTo(addDays(to, -days))} className="btn-ghost px-2.5 py-2" aria-label="ก่อนหน้า">
              <ChevronLeft className="h-5 w-5" />
            </button>
            <p className="flex-1 text-center font-semibold">
              {days === 1 ? dayLabel(to) : `${dayLabel(from)} – ${dayLabel(to)}`}
            </p>
            <button
              disabled={to >= today}
              onClick={() => setTo(addDays(to, days) > today ? today : addDays(to, days))}
              className="btn-ghost px-2.5 py-2"
              aria-label="ถัดไป"
            >
              <ChevronRight className="h-5 w-5" />
            </button>
          </div>
          <div className="grid grid-cols-3 gap-1">
            {RANGES.map((r) => (
              <button
                key={r.days}
                onClick={() => setDays(r.days)}
                className={`rounded-none py-1.5 text-sm font-medium ${
                  days === r.days ? 'bg-slate-900 text-white' : 'bg-white text-slate-700 ring-1 ring-slate-200'
                }`}
              >
                {r.label}
              </button>
            ))}
          </div>
          <div className="-mx-4 flex gap-1 overflow-x-auto px-4 [scrollbar-width:none]">
            {KINDS.map((k) => (
              <button
                key={k.key}
                onClick={() => setKind(k.key)}
                className={`shrink-0 rounded-none px-3 py-1.5 text-sm font-medium ${
                  kind === k.key ? 'bg-emerald-700 text-white' : 'bg-white text-slate-700 ring-1 ring-slate-200'
                }`}
              >
                {k.label}
              </button>
            ))}
          </div>
        </div>
      </header>

      <main className="px-4 pb-4 pt-1">
        {moves && moves.length > 0 && (
          <p className="mb-2 text-sm text-slate-500">
            {moves.length} รายการ
            {totals.in > 0 && (
              <>
                {' · '}รับเข้ามูลค่า <span className="font-semibold text-slate-900">{baht(totals.in)}</span>
              </>
            )}
            {totals.out > 0 && (
              <>
                {' · '}เอาออกมูลค่า <span className="font-semibold text-red-600">{baht(totals.outValue)}</span>
              </>
            )}
          </p>
        )}
        {moves === null ? (
          <div className="card h-64 animate-pulse" />
        ) : moves.length === 0 ? (
          <p className="py-12 text-center text-slate-500">ไม่มีความเคลื่อนไหวในช่วงนี้</p>
        ) : (
          <ul className="card divide-y divide-slate-100 overflow-hidden">
            {moves.map((m) => (
              <MoveRow
                key={m.movement_id}
                move={m}
                name={m.products?.name ?? `สินค้า #${m.product_id}`}
                unit={m.products ? UNIT_LABELS[m.products.unit] : ''}
              />
            ))}
          </ul>
        )}
        {moves && moves.length >= 300 && (
          <p className="mt-2 text-center text-xs text-slate-500">แสดง 300 รายการล่าสุด เลือกช่วงวันให้สั้นลงเพื่อดูทั้งหมด</p>
        )}
      </main>
      {toast.node}
    </>
  );
}
