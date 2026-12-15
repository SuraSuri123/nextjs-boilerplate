'use client';

import { useEffect, useRef, useState } from 'react';
import { signIn, signOut } from '@/lib/api';
import { errorText } from '@/lib/format';

// Cloudflare Turnstile: the bot check on sign-in. Supabase Auth verifies the
// token on its server (Authentication → Attack Protection → CAPTCHA).
// Left empty, the page signs in without it.
// The site key is public (it is in every page that shows the check); the
// secret key lives only in Supabase Auth settings.
const TURNSTILE_KEY = process.env.NEXT_PUBLIC_TURNSTILE_SITE_KEY || '0x4AAAAAAGqerEq2irxGTD-n';

type Turnstile = {
  render: (el: HTMLElement, opts: Record<string, unknown>) => string;
  reset: (id?: string) => void;
};

declare global {
  interface Window {
    turnstile?: Turnstile;
  }
}

export default function LoginPage() {
  const [login, setLogin] = useState('');
  const [password, setPassword] = useState('');
  const [token, setToken] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const box = useRef<HTMLDivElement>(null);
  const widget = useRef<string | null>(null);

  useEffect(() => {
    if (new URLSearchParams(location.search).get('staff')) {
      setError('เว็บนี้สำหรับเจ้าของร้าน พนักงานใช้แอพในมือถือ');
    }
  }, []);

  useEffect(() => {
    if (!TURNSTILE_KEY) return;
    const draw = () => {
      if (!box.current || !window.turnstile || widget.current) return;
      widget.current = window.turnstile.render(box.current, {
        sitekey: TURNSTILE_KEY,
        language: 'th',
        callback: (t: string) => setToken(t),
        'expired-callback': () => setToken(''),
        'error-callback': () => setToken(''),
      });
    };
    if (window.turnstile) return draw();
    const s = document.createElement('script');
    s.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
    s.async = true;
    s.onload = draw;
    document.head.appendChild(s);
  }, []);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const me = await signIn(login, password, token || undefined);
      if (me.role !== 'owner') {
        await signOut();
        throw new Error('เว็บนี้สำหรับเจ้าของร้าน พนักงานใช้แอพในมือถือ');
      }
      // A full load so the page guard sees the new session cookie.
      location.replace('/stock');
    } catch (err) {
      setError(errorText(err));
      setPassword('');
      setToken('');
      if (TURNSTILE_KEY) window.turnstile?.reset(widget.current ?? undefined);
      setBusy(false);
    }
  }

  return (
    <main className="mx-auto max-w-sm px-5 pt-16">
      <h1 className="text-2xl font-bold">ร้านของชำ</h1>
      <p className="mt-1 text-sm text-slate-500">หลังบ้าน · เข้าสู่ระบบ</p>
      <form onSubmit={submit} className="mt-8 space-y-4">
        <label className="block">
          <span className="text-sm font-medium">อีเมลหรือชื่อผู้ใช้</span>
          <input
            className="field mt-1"
            autoComplete="username"
            autoCapitalize="none"
            spellCheck={false}
            value={login}
            onChange={(e) => setLogin(e.target.value)}
            required
          />
        </label>
        <label className="block">
          <span className="text-sm font-medium">รหัสผ่าน</span>
          <input
            className="field mt-1"
            type="password"
            autoComplete="current-password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            required
          />
        </label>
        {TURNSTILE_KEY && <div ref={box} className="min-h-[65px]" />}
        {error && <p className="border-l-2 border-red-600 pl-3 text-sm text-red-700">{error}</p>}
        <button className="btn-primary w-full" disabled={busy || (!!TURNSTILE_KEY && !token)}>
          {busy ? 'กำลังเข้าสู่ระบบ…' : 'เข้าสู่ระบบ'}
        </button>
      </form>
    </main>
  );
}
