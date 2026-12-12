'use client';

import { useEffect, useState } from 'react';
import { listBranches } from '@/lib/api';
import { setBranch, useReportBranch, useStockBranch } from '@/lib/branch';
import type { Branch } from '@/types/database';

/**
 * Which branch the page shows (v10). Hidden while the shop has one branch.
 * kind "stock": one branch at a time. kind "report": also "ทุกสาขา" (0).
 */
export default function BranchPicker({ kind, className = '' }: { kind: 'stock' | 'report'; className?: string }) {
  const [list, setList] = useState<Branch[]>([]);
  const stock = useStockBranch();
  const report = useReportBranch();
  const chosen = kind === 'stock' ? stock : report;

  useEffect(() => {
    let live = true;
    listBranches()
      .then((all) => {
        if (!live) return;
        const open = all.filter((b) => b.is_active);
        setList(open);
        // a branch closed since it was picked: back to the main branch
        // or "every branch" once only one is left
        if (chosen === 0 ? open.length < 2 : chosen && !open.some((b) => b.branch_id === chosen)) {
          setBranch(kind, null);
        }
      })
      .catch(() => live && setList([]));
    return () => {
      live = false;
    };
  }, [kind, chosen]);

  if (list.length < 2) return null;
  const main = list.find((b) => b.is_main);
  const value = chosen ?? main?.branch_id ?? 0;

  return (
    <label className={`flex items-center gap-2 text-sm ${className}`}>
      <span className="shrink-0 text-slate-500">สาขา</span>
      <select
        value={value}
        onChange={(e) => {
          const v = Number(e.target.value);
          setBranch(kind, v === main?.branch_id ? null : v);
        }}
        className="field h-9 min-w-0 flex-1 py-0 font-semibold"
      >
        {list.map((b) => (
          <option key={b.branch_id} value={b.branch_id}>
            {b.name}
            {b.is_main ? ' (หลัก)' : ''}
          </option>
        ))}
        {kind === 'report' && <option value={0}>ทุกสาขารวมกัน</option>}
      </select>
    </label>
  );
}
