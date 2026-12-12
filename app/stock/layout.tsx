'use client';

import { Fragment } from 'react';
import { useStockBranch } from '@/lib/branch';

// v10: picking another branch (in StockTabs) loads the stock pages again for it.
export default function StockLayout({ children }: { children: React.ReactNode }) {
  const branch = useStockBranch();
  return <Fragment key={branch ?? 'main'}>{children}</Fragment>;
}
