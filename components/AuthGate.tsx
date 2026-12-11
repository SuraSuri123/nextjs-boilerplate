'use client';

import { createContext, useContext, useEffect, useState } from 'react';
import { usePathname, useRouter } from 'next/navigation';
import BottomNav, { SideNav } from '@/components/BottomNav';
import { myProfile, signOut } from '@/lib/api';
import { errorText } from '@/lib/format';
import type { Profile } from '@/types/database';

const ProfileContext = createContext<Profile | null>(null);

/** The signed-in owner. Only used below AuthGate, where it is always set. */
export function useProfile(): Profile {
  return useContext(ProfileContext)!;
}

/**
 * The website is the back office: owners only. Staff use the app.
 * The database checks every call anyway; this keeps the screens honest.
 */
export default function AuthGate({ children }: { children: React.ReactNode }) {
  const path = usePathname();
  const router = useRouter();
  const onLogin = path === '/login' || path === '/captcha';
  const [me, setMe] = useState<Profile | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (onLogin) return;
    let live = true;
    myProfile()
      .then(async (p) => {
        if (!live) return;
        if (!p || p.role !== 'owner') {
          await signOut();
          router.replace(p ? '/login?staff=1' : '/login');
          return;
        }
        setMe(p);
      })
      .catch((e) => live && setError(errorText(e)));
    return () => {
      live = false;
    };
  }, [onLogin, router]);

  if (onLogin) return <>{children}</>;
  if (error) {
    return (
      <div className="p-6 text-center">
        <p className="text-red-700">{error}</p>
        <button className="btn-ghost mt-4" onClick={() => location.reload()}>
          ลองอีกครั้ง
        </button>
      </div>
    );
  }
  if (!me) return <div className="p-6 text-center text-slate-500">กำลังโหลด…</div>;
  return (
    <ProfileContext.Provider value={me}>
      {/* Phones: one column over the bottom tabs. From 768px: tabs on the left
          and a wider column, still short enough to read a row at a glance. */}
      <div className="md:pl-52">
        <div className="mx-auto min-h-dvh max-w-xl pb-[calc(4rem+env(safe-area-inset-bottom))] md:max-w-3xl md:pb-8">
          {children}
        </div>
      </div>
      <SideNav shop={me.store_name} owner={me.display_name} />
      <BottomNav />
    </ProfileContext.Provider>
  );
}
