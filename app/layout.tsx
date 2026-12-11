import type { Metadata, Viewport } from 'next';
import AuthGate from '@/components/AuthGate';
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
  themeColor: '#ffffff',
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="th">
      <body>
        <AuthGate>{children}</AuthGate>
      </body>
    </html>
  );
}
