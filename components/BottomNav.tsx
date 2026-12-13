'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';

// Back office only: selling happens in the phone app.
const TABS = [
  { href: '/stock', label: 'สต็อก' },
  { href: '/summary', label: 'สรุปรายได้' },
  { href: '/branches', label: 'สาขา' },
  { href: '/users', label: 'ผู้ใช้' },
];

/** Phones: tabs along the bottom. Hidden from 768px, where SideNav takes over. */
export default function BottomNav() {
  const path = usePathname();
  return (
    <nav className="fixed inset-x-0 bottom-0 z-30 border-t border-line bg-white pb-[env(safe-area-inset-bottom)] md:hidden">
      <div className="mx-auto grid h-14 max-w-xl grid-cols-4">
        {TABS.map(({ href, label }) => {
          const active = path.startsWith(href);
          return (
            <Link
              key={href}
              href={href}
              className={`flex items-center justify-center border-t-2 text-[15px] ${
                active ? 'border-brand bg-brand-soft font-bold text-brand' : 'border-transparent font-medium text-slate-500 hover:text-brand'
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

/** Tablets and computers: the same tabs down the left side, with the shop's name. */
export function SideNav({ shop, owner }: { shop: string; owner: string }) {
  const path = usePathname();
  return (
    <nav className="fixed inset-y-0 left-0 z-30 hidden w-52 flex-col border-r border-line bg-white md:flex">
      <div className="border-b border-line px-5 py-4">
        <p className="truncate font-bold">{shop}</p>
        <p className="text-sm text-slate-500">หลังบ้าน</p>
      </div>
      <div className="flex flex-col py-2">
        {TABS.map(({ href, label }) => {
          const active = path.startsWith(href);
          return (
            <Link
              key={href}
              href={href}
              className={`border-l-2 px-5 py-3 text-[15px] ${
                active ? 'border-brand bg-brand-soft font-bold text-brand' : 'border-transparent font-medium text-slate-600 hover:bg-canvas hover:text-brand'
              }`}
            >
              {label}
            </Link>
          );
        })}
      </div>
      <p className="mt-auto truncate border-t border-line px-5 py-3 text-sm text-slate-500">{owner}</p>
    </nav>
  );
}
