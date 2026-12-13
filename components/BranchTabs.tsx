'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';

const TABS = [
  { href: '/branches', label: 'สาขาทั้งหมด' },
  { href: '/branches/prices', label: 'ราคาแต่ละสาขา' },
];

/** Second row of tabs inside the branches section (v10). */
export default function BranchTabs() {
  const path = usePathname();
  return (
    <div className="grid grid-cols-2 border-b border-line bg-white">
      {TABS.map(({ href, label }) => {
        const active = path === href;
        return (
          <Link
            key={href}
            href={href}
            className={`relative py-2.5 text-center text-sm font-semibold ${active ? 'text-brand' : 'text-slate-500 hover:text-ink'}`}
          >
            {label}
            {active && <span className="absolute inset-x-3 bottom-0 h-0.5 rounded-full bg-brand" />}
          </Link>
        );
      })}
    </div>
  );
}
