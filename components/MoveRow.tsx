import { MOVE_LABELS, dateTimeLabel, qty } from '@/lib/format';
import type { StockMove } from '@/types/database';

/** One line of the stock ledger: what happened, how much, and what was left. */
export default function MoveRow({ move: m, unit, name }: { move: StockMove; unit: string; name?: string }) {
  return (
    <li className="flex items-center gap-3 px-4 py-2.5">
      <div className="min-w-0 flex-1">
        {name && <p className="truncate font-medium">{name}</p>}
        <p className="truncate text-sm">
          <span className="font-medium text-slate-700">
            {m.reason === 'transfer_out' && m.other_branch_name
              ? `ส่งไป${m.other_branch_name}`
              : m.reason === 'transfer_in' && m.other_branch_name
                ? `รับจาก${m.other_branch_name}`
                : MOVE_LABELS[m.reason] ?? m.reason}
          </span>
          {m.sale_id ? <span className="text-slate-500"> · บิล #{m.sale_id}</span> : null}
          {m.note ? <span className="text-slate-500"> · {m.note}</span> : null}
        </p>
        <p className="text-xs text-slate-400">{dateTimeLabel(m.created_at)}</p>
      </div>
      <div className="text-right tabular-nums">
        <p className={`font-semibold ${m.change < 0 ? 'text-red-600' : 'text-brand'}`}>
          {m.change > 0 ? '+' : ''}
          {qty(m.change)}
        </p>
        {m.balance !== null && (
          <p className="text-xs text-slate-500">
            เหลือ {qty(m.balance)} {unit}
          </p>
        )}
      </div>
    </li>
  );
}
