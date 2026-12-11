'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { BarChart3, Boxes, ShoppingCart, Users } from 'lucide-react';

const TABS = [
  { href: '/', label: 'ขาย', icon: ShoppingCart },
  { href: '/stock', label: 'สต็อก', icon: Boxes },
  { href: '/summary', label: 'สรุปรายได้', icon: BarChart3 },
  { href: '/users', label: 'ผู้ใช้', icon: Users },
];

export default function BottomNav() {
  const path = usePathname();
  return (
    <nav className="fixed inset-x-0 bottom-0 z-30 border-t border-line bg-white pb-[env(safe-area-inset-bottom)]">
      <div className="mx-auto grid h-16 max-w-xl grid-cols-4">
        {TABS.map(({ href, label, icon: Icon }) => {
          const active = href === '/' ? path === '/' : path.startsWith(href);
          return (
            <Link
              key={href}
              href={href}
              className={`flex flex-col items-center justify-center gap-0.5 text-xs font-medium ${
                active ? 'text-brand' : 'text-slate-500'
              }`}
            >
              <Icon className="h-6 w-6" strokeWidth={active ? 2.4 : 1.8} />
              {label}
            </Link>
          );
        })}
      </div>
    </nav>
  );
}
