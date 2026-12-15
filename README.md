# ร้านของชำ · สต็อกและยอดขาย

เว็บสำหรับร้านของชำเล็ก ๆ ใช้งานบนมือถือเป็นหลัก ไม่ต้องล็อกอิน ไม่มีใบเสร็จ

- **ขาย** (`/`) แตะสินค้าเพื่อใส่รายการ สินค้าชั่งน้ำหนักใส่เป็น กก. เลือกเงินสดหรือโอน คิดเงินทอนให้
- **สต็อก** (`/stock`) ดูของเหลือแยกตามหมวด ของใกล้หมด รับของเข้า (ทีละชิ้นหรือหลายรายการพร้อมกัน) เอาของออกพร้อมเหตุผล (เสีย/หมดอายุ ใช้เอง สูญหาย คืนผู้ขาย) นับสต็อก เพิ่ม แก้ไข เลิกขายและนำกลับมาขาย แก้ชื่อหรือรวมหมวด ใส่หรือเปลี่ยนรูปสินค้า (ย่อรูปบนมือถือให้เหลือราว 20-40 KB ก่อนอัปโหลด)
  - **ประวัติ** (`/stock/moves`) ความเคลื่อนไหวสต็อกทุกครั้ง พร้อมยอดคงเหลือหลังรายการ กรองตามวันและประเภท
  - **ต้องซื้อ** (`/stock/buy`) รายการของหมดและใกล้หมด จำนวนแนะนำ ส่งต่อ/คัดลอกรายการ และกด "ซื้อมาแล้ว" เพื่อรับเข้าทั้งหมด
  - **รายงาน** (`/stock/report`) รายเดือน: ต้นงวด รับเข้า ขาย เอาออก ปรับยอด ปลายงวด และมูลค่าของเสีย/หาย
- **สรุปรายได้** (`/summary`) รายวัน รายเดือน และรายสินค้า (สินค้าไหนขายได้เท่าไร กำไรเท่าไร): รายได้ ต้นทุน กำไร จำนวนบิล เงินสดและโอน ยกเลิกบิลที่บันทึกผิดได้

## ติดตั้ง (Setup)

1. สร้างโปรเจกต์ที่ [supabase.com](https://supabase.com) (ฟรี)
2. เปิด SQL Editor วางไฟล์ `supabase/schema.sql` แล้วกด Run (รันซ้ำได้: ถ้าอัปเดตโค้ดเวอร์ชันใหม่ ให้รันไฟล์นี้อีกครั้ง ข้อมูลเดิมไม่หาย)
3. คัดลอก `.env.example` เป็น `.env.local` แล้วใส่ URL และ anon key จาก Project Settings → API
4. `npm install` แล้ว `npm run dev` เปิด http://localhost:3000
5. ขึ้นเว็บจริง: Cloudflare Pages, build command `npm run build`, output `out`, ใส่ตัวแปร env ชุดเดียวกัน

## โครงสร้าง (Structure)

- `supabase/schema.sql` tables and all write functions (checkout, void, receive, count, summaries). Money is `numeric`, days are Asia/Bangkok, every stock change is logged in `stock_movements`.
- `lib/api.ts` the only file that talks to the database. A Rust API or the Flutter app can call the same SQL functions.
- `app/page.tsx` sell, `app/stock/*` stock (products, history, buy list, report), `app/summary/page.tsx` income summary.

## หมายเหตุ

ไม่มีล็อกอิน: ใครมีลิงก์เว็บก็บันทึกการขายและแก้สต็อกได้ อย่าแชร์ลิงก์ให้คนนอก
