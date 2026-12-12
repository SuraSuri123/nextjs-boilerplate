'use client';

// v10: which branch the back office is looking at. Two choices, kept on this
// computer: the stock pages (one branch; null = the main branch) and the
// summary pages (null = the main branch, 0 = every branch together).
// lib/api.ts reads them, so every call goes to the branch on screen.

import { useSyncExternalStore } from 'react';

type Key = 'stock' | 'report';
const STORAGE: Record<Key, string> = { stock: 'branch_stock_v1', report: 'branch_report_v1' };
const listeners = new Set<() => void>();
const current: Record<Key, number | null | undefined> = { stock: undefined, report: undefined };

function read(key: Key): number | null {
  if (current[key] === undefined) {
    let v: number | null = null;
    try {
      const raw = localStorage.getItem(STORAGE[key]);
      v = raw === null ? null : Number(raw);
      if (!Number.isInteger(v) || (v as number) < 0) v = null;
    } catch {
      v = null;
    }
    current[key] = v;
  }
  return current[key] ?? null;
}

export const stockBranch = () => read('stock');
export const reportBranch = () => read('report');

export function setBranch(key: Key, value: number | null) {
  current[key] = value;
  try {
    if (value === null) localStorage.removeItem(STORAGE[key]);
    else localStorage.setItem(STORAGE[key], String(value));
  } catch {
    // the choice simply lasts until the page is closed
  }
  listeners.forEach((l) => l());
}

/** Forget both choices (signing out, or a branch that no longer exists). */
export function resetBranches() {
  setBranch('stock', null);
  setBranch('report', null);
}

function subscribe(l: () => void) {
  listeners.add(l);
  return () => listeners.delete(l);
}

export function useStockBranch(): number | null {
  return useSyncExternalStore(subscribe, stockBranch, () => null);
}

export function useReportBranch(): number | null {
  return useSyncExternalStore(subscribe, reportBranch, () => null);
}
