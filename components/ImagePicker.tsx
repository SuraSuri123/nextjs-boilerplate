'use client';

/* eslint-disable @next/next/no-img-element -- small Supabase Storage files or a local preview */
import { useRef } from 'react';
import { ImagePlus } from 'lucide-react';

/** Photo of a product with "choose / change / remove" as plain text actions. */
export default function ImagePicker({
  url,
  busy,
  onPick,
  onRemove,
}: {
  url: string | null;
  busy?: boolean;
  onPick: (file: File) => void;
  onRemove?: () => void;
}) {
  const input = useRef<HTMLInputElement>(null);
  return (
    <div className="flex items-center gap-4">
      <button
        type="button"
        onClick={() => input.current?.click()}
        disabled={busy}
        aria-label={url ? 'เปลี่ยนรูปสินค้า' : 'เพิ่มรูปสินค้า'}
        className="flex h-20 w-20 shrink-0 items-center justify-center bg-slate-50 text-slate-400 disabled:opacity-50"
      >
        {url ? (
          <img src={url} alt="" className="h-20 w-20 object-cover" />
        ) : (
          <ImagePlus className="h-7 w-7" strokeWidth={1.5} />
        )}
      </button>
      <div className="flex flex-col items-start gap-1 text-sm">
        <button type="button" disabled={busy} onClick={() => input.current?.click()} className="font-semibold text-brand disabled:opacity-50">
          {busy ? 'กำลังบันทึกรูป…' : url ? 'เปลี่ยนรูป' : 'ถ่ายหรือเลือกรูป'}
        </button>
        {url && onRemove && !busy && (
          <button type="button" onClick={onRemove} className="text-slate-500">
            ลบรูป
          </button>
        )}
        <span className="text-xs text-slate-400">ย่อรูปให้อัตโนมัติก่อนอัปโหลด</span>
      </div>
      <input
        ref={input}
        type="file"
        accept="image/*"
        hidden
        onChange={(e) => {
          const f = e.target.files?.[0];
          e.target.value = '';
          if (f) onPick(f);
        }}
      />
    </div>
  );
}
