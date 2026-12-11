'use client';

import { useEffect, useRef, useState } from 'react';

// Bot check for the Android app: the app opens this page in the phone's
// WebView and receives the Turnstile token through its "Captcha" channel.
// Supabase Auth checks the token when the app signs in.
// The site key is public (it is in every page that shows the check); the
// secret key lives only in Supabase Auth settings.
const TURNSTILE_KEY = process.env.NEXT_PUBLIC_TURNSTILE_SITE_KEY || '0x4AAAAAAGqerEq2irxGTD-n';

type Win = Window & {
  turnstile?: { render: (el: HTMLElement, opts: Record<string, unknown>) => string };
  Captcha?: { postMessage: (s: string) => void };
};

export default function CaptchaPage() {
  const box = useRef<HTMLDivElement>(null);
  const [done, setDone] = useState(false);

  useEffect(() => {
    const w = window as Win;
    if (!TURNSTILE_KEY) return;
    const draw = () => {
      if (!box.current || !w.turnstile || box.current.childElementCount) return;
      w.turnstile.render(box.current, {
        sitekey: TURNSTILE_KEY,
        language: 'th',
        callback: (token: string) => {
          setDone(true);
          w.Captcha?.postMessage(token);
        },
      });
    };
    if (w.turnstile) return draw();
    const s = document.createElement('script');
    s.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
    s.async = true;
    s.onload = draw;
    document.head.appendChild(s);
  }, []);

  return (
    <main className="px-5 pt-10">
      {TURNSTILE_KEY ? (
        <>
          <p className="mb-4 text-slate-500">{done ? 'ยืนยันแล้ว กำลังกลับไปที่แอพ…' : 'รอสักครู่…'}</p>
          <div ref={box} />
        </>
      ) : (
        <p className="text-slate-500">ยังไม่ได้ตั้งค่า Turnstile</p>
      )}
    </main>
  );
}
