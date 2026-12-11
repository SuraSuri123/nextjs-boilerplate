'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';

// Back office only: selling happens in the phone app.
const TABS = [
  { href: '/stock', label: 'สต็อก' },
  { href: '/summary', label: 'สรุปรายได้' },
  { href: '/users', label: 'ผู้ใช้' },
];

export default function BottomNav() {
  const path = usePathname();
  return (
    <nav className="fixed inset-x-0 bottom-0 z-30 border-t border-line bg-white pb-[env(safe-area-inset-bottom)]">
      <div className="mx-auto grid h-14 max-w-xl grid-cols-3">
        {TABS.map(({ href, label }) => {
          const active = path.startsWith(href);
          return (
            <Link
              key={href}
              href={href}
              className={`flex items-center justify-center border-t-2 text-[15px] ${
                active ? 'border-brand font-bold text-brand' : 'border-transparent font-medium text-slate-500'
              }`}
            >
              {label}
            </Link>
          );
        })}
      </div>
    </nav>
  );
}
