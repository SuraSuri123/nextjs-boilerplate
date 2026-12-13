'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import BranchPicker from '@/components/BranchPicker';

const TABS = [
  { href: '/stock', label: 'สินค้า' },
  { href: '/stock/moves', label: 'ประวัติ' },
  { href: '/stock/buy', label: 'ต้องซื้อ' },
  { href: '/stock/report', label: 'รายงาน' },
];

/** Second row of tabs inside the stock section, under the branch choice (v10). */
export default function StockTabs({ badge }: { badge?: number }) {
  const path = usePathname();
  return (
    <>
      <BranchPicker kind="stock" className="border-b border-line px-4 py-2" />
      <div className="grid grid-cols-4 border-b border-line bg-white">
        {TABS.map(({ href, label }) => {
          const active = path === href;
          return (
            <Link
              key={href}
              href={href}
              className={`relative py-2.5 text-center text-sm font-semibold ${
                active ? 'text-brand' : 'text-slate-500 hover:text-ink'
              }`}
            >
              {label}
              {href === '/stock/buy' && !!badge && (
                <span className="ml-1 text-xs font-bold text-amber-600">{badge}</span>
              )}
              {active && <span className="absolute inset-x-3 bottom-0 h-0.5 rounded-full bg-brand" />}
            </Link>
          );
        })}
      </div>
    </>
  );
}
