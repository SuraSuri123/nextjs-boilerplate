'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';

const TABS = [
  { href: '/stock', label: 'สินค้า' },
  { href: '/stock/moves', label: 'ประวัติ' },
  { href: '/stock/buy', label: 'ต้องซื้อ' },
  { href: '/stock/report', label: 'รายงาน' },
];

/** Second row of tabs inside the stock section. */
export default function StockTabs({ badge }: { badge?: number }) {
  const path = usePathname();
  return (
    <div className="grid grid-cols-4 border-b border-slate-200 bg-white">
      {TABS.map(({ href, label }) => {
        const active = path === href;
        return (
          <Link
            key={href}
            href={href}
            className={`relative py-2.5 text-center text-sm font-semibold ${
              active ? 'text-emerald-700' : 'text-slate-500'
            }`}
          >
            {label}
            {href === '/stock/buy' && !!badge && (
              <span className="ml-1 bg-amber-500 px-1.5 text-xs font-bold text-white">{badge}</span>
            )}
            {active && <span className="absolute inset-x-3 bottom-0 h-0.5 bg-emerald-700" />}
          </Link>
        );
      })}
    </div>
  );
}
