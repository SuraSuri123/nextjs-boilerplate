import type { Metadata, Viewport } from 'next';
import BottomNav from '@/components/BottomNav';
import './globals.css';

export const metadata: Metadata = {
  title: 'ร้านของชำ · สต็อกและยอดขาย',
  description: 'บันทึกการขาย นับสต็อก และสรุปรายได้รายวัน รายเดือน',
  appleWebApp: { capable: true, title: 'ร้านของชำ', statusBarStyle: 'default' },
};

export const viewport: Viewport = {
  width: 'device-width',
  initialScale: 1,
  viewportFit: 'cover',
  themeColor: '#047857',
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="th">
      <body>
        <div className="mx-auto min-h-dvh max-w-xl pb-[calc(4rem+env(safe-area-inset-bottom))]">{children}</div>
        <BottomNav />
      </body>
    </html>
  );
}
