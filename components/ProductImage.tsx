/* eslint-disable @next/next/no-img-element -- small Supabase Storage files, already sized on upload */

/** Product photo, or nothing. Square, no frame. */
export default function ProductImage({ url, size = 44, alt = '' }: { url: string | null; size?: number; alt?: string }) {
  if (!url) return <span aria-hidden style={{ width: size, height: size }} className="shrink-0" />;
  return (
    <img
      src={url}
      alt={alt}
      width={size}
      height={size}
      loading="lazy"
      decoding="async"
      className="shrink-0 bg-slate-50 object-cover"
      style={{ width: size, height: size }}
    />
  );
}
