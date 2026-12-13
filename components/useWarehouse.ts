'use client';

import { useEffect, useState } from 'react';
import { branchProducts, listBranches } from '@/lib/api';
import { useStockBranch } from '@/lib/branch';
import type { Product } from '@/types/database';

/**
 * v11: when the stock pages look at a branch other than the main one, goods
 * come from the main branch (the warehouse) instead of being received.
 * Returns that branch (null at the main branch) and, once loaded, the main
 * branch's stock to send from.
 */
export function useWarehouse(): {
  /** false until we know whether the picked branch is the main one */
  ready: boolean;
  to: { branch_id: number; name: string } | null;
  mainName: string;
  source: Product[] | null;
} {
  const picked = useStockBranch();
  const [state, setState] = useState<{
    key: number | null;
    to: { branch_id: number; name: string } | null;
    mainName: string;
    source: Product[] | null;
  }>({ key: null, to: null, mainName: 'สาขาหลัก', source: null });

  useEffect(() => {
    let live = true;
    if (picked === null) return;
    listBranches()
      .then(async (list) => {
        const b = list.find((x) => x.branch_id === picked);
        const main = list.find((x) => x.is_main);
        if (!live) return;
        if (!b || b.is_main || !main) {
          setState({ key: picked, to: null, mainName: main?.name ?? 'สาขาหลัก', source: null });
          return;
        }
        const to = { branch_id: b.branch_id, name: b.name };
        setState({ key: picked, to, mainName: main.name, source: null });
        const source = await branchProducts(main.branch_id);
        if (live) setState({ key: picked, to, mainName: main.name, source });
      })
      .catch(() => live && setState((s) => ({ ...s, key: picked, to: null, source: null })));
    return () => {
      live = false;
    };
  }, [picked]);

  if (picked === null) return { ready: true, to: null, mainName: state.mainName, source: null };
  if (state.key !== picked) return { ready: false, to: null, mainName: state.mainName, source: null };
  return { ready: true, to: state.to, mainName: state.mainName, source: state.source };
}
