'use client';

import { useCallback, useEffect, useState } from 'react';

type Msg = { text: string; kind: 'ok' | 'error' };

/** Small message above the bottom bar. Replaces alert(). */
export function useToast() {
  const [msg, setMsg] = useState<Msg | null>(null);
  useEffect(() => {
    if (!msg) return;
    const t = setTimeout(() => setMsg(null), msg.kind === 'error' ? 5000 : 2500);
    return () => clearTimeout(t);
  }, [msg]);
  const show = useCallback((text: string, kind: Msg['kind'] = 'ok') => setMsg({ text, kind }), []);
  const node = msg ? (
    <div
      role="status"
      onClick={() => setMsg(null)}
      className={`fixed inset-x-4 bottom-[calc(5rem+env(safe-area-inset-bottom))] z-50 mx-auto max-w-md rounded-none px-4 py-3 text-center text-sm font-medium text-white shadow-lg ${
        msg.kind === 'error' ? 'bg-red-600' : 'bg-slate-900'
      }`}
    >
      {msg.text}
    </div>
  ) : null;
  return { show, node };
}
