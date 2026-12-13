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
    <nav className="fixed inset-x-0 bottom-0 z-30 border-t border-line bg-white/95 backdrop-blur pb-[env(safe-area-inset-bottom)] md:hidden">
      <div className="mx-auto grid h-14 max-w-xl grid-cols-4">
        {TABS.map(({ href, label }) => {
          const active = path.startsWith(href);
          return (
            <Link
              key={href}
              href={href}
              className="flex items-center justify-center px-1"
            >
              <span
                className={`whitespace-nowrap rounded-full px-2.5 py-1.5 text-[14px] min-[400px]:px-3 min-[400px]:text-[15px] ${
                  active ? 'bg-brand-soft font-bold text-brand' : 'font-medium text-slate-500 active:bg-navy-soft'
                }`}
              >
                {label}
              </span>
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
    <nav className="fixed inset-y-0 left-0 z-30 hidden w-52 flex-col bg-navy text-white md:flex">
      <div className="border-b border-white/10 px-5 py-5">
        <p className="truncate text-lg font-bold">{shop}</p>
        <p className="text-sm text-white/60">หลังบ้าน</p>
      </div>
      <div className="flex flex-col gap-1 p-3">
        {TABS.map(({ href, label }) => {
          const active = path.startsWith(href);
          return (
            <Link
              key={href}
              href={href}
              className={`rounded-lg px-4 py-2.5 text-[15px] ${
                active ? 'bg-brand font-bold text-white shadow-sm' : 'font-medium text-white/75 hover:bg-white/10 hover:text-white'
              }`}
            >
              {label}
            </Link>
          );
        })}
      </div>
      <p className="mt-auto truncate border-t border-white/10 px-5 py-3 text-sm text-white/60">{owner}</p>
    </nav>
  );
}
