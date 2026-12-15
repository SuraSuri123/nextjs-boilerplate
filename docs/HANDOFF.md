# คู่มือส่งมอบระบบ stock&sales สำหรับ Developer

อัปเดตล่าสุด 15 ธ.ค. 2026 · ฉบับแก้ไขได้ (Claude Doc) อยู่กับ Rene ไฟล์นี้เป็นสำเนาในรีโป

## สรุป

ระบบนี้คือ POS ขายหน้าร้านและจัดการสต็อกสำหรับร้านของชำไทยขนาดเล็ก (หลายสาขาได้) มี 3 ส่วนที่ใช้ฐานข้อมูลเดียวกัน: เว็บหลังร้าน (Next.js บน Vercel), แอป Android หน้าร้าน (Flutter) และฐานข้อมูล Supabase (Postgres) ที่เก็บกฎธุรกิจทั้งหมดไว้ในฟังก์ชัน SQL

สิ่งที่ต้องส่งมอบให้ developer คนใหม่มี 5 อย่าง:

1. **โค้ด**: รีโป GitHub `SuraSuri123/nextjs-boilerplate` (branch `main`, ล่าสุด PR #24) มีทั้งเว็บ แอป (`mobile/`) schema (`supabase/schema.sql` v11b) เทสต์ และ CI
2. **ฐานข้อมูล**: Supabase project `GroceryStore` (ref `wottlcasgqhrcupiamxa`) พร้อมข้อมูลจริงของร้าน และ Edge Function `admin-users`
3. **การ deploy**: Vercel project ของเว็บ, GitHub Actions ที่ build และเซ็น APK, GitHub Releases ที่ใช้แจก APK
4. **ความลับ (secrets)**: Android signing keystore + รหัสผ่าน, Supabase secret/service key, Cloudflare Turnstile secret ส่งมอบแยกทางที่ปลอดภัย ไม่ใส่ในเอกสารหรือรีโป
5. **ความรู้**: เอกสารนี้ + `AGENTS.md` + `README.md` ในรีโป (สำเนาในรีโปคือ docs/HANDOFF.md) ส่วนไฟล์ SQL/คู่มือเก่าแต่ละเวอร์ชันเป็นแค่ประวัติ (schema.sql ใน main คือเวอร์ชันล่าสุดครบ) Rene เก็บไว้ในโฟลเดอร์โปรเจกต์ `stock-web/v*/`

## ภาพรวมระบบและสถาปัตยกรรม

```mermaid
flowchart TB
  GH["GitHub<br/>โค้ด + Actions (CI, build APK)<br/>APK แจกที่ Releases"]
  WEB["เว็บหลังร้าน<br/>Next.js 16 บน Vercel<br/>เจ้าของร้านเท่านั้น"]
  APP["แอปหน้าร้าน<br/>Flutter Android<br/>พนักงาน ขายออฟไลน์ได้"]
  GH -- deploy --> WEB
  GH -- APK --> APP
  subgraph SB["Supabase project GroceryStore"]
    AUTH["Auth<br/>อีเมล / username+PIN<br/>Turnstile CAPTCHA"]
    RPC["RPC (PostgREST)<br/>ฟังก์ชันใน schema.sql<br/>เช็คสิทธิ์ + rate limit"]
    ST["Storage<br/>bucket product-images"]
    EF["Edge Function<br/>admin-users"]
    PG["Postgres: ตารางทั้งหมด RLS เปิด เข้าตรงไม่ได้"]
    RPC --> PG
  end
  WEB -- "HTTPS: Auth + RPC" --> SB
  APP -- "HTTPS: Auth + RPC" --> SB
```

เว็บและแอปไม่มี backend ของตัวเอง: ทั้งคู่เรียกฟังก์ชัน SQL ใน Supabase ผ่าน PostgREST (RPC) ด้วย publishable key และ JWT ของผู้ใช้ ตารางอ่านเขียนตรงไม่ได้ การเปลี่ยนกฎธุรกิจจึงทำที่ `supabase/schema.sql` แล้วเว็บและแอปได้พร้อมกัน งานเดียวที่ต้องใช้ secret key คือจัดการบัญชีพนักงาน ซึ่งรันใน Edge Function `admin-users`

โครงสร้างรีโป:

| โฟลเดอร์ | เนื้อหา |
| --- | --- |
| `app/` | หน้าเว็บ: `stock`, `summary`, `branches`, `users`, `login`, `captcha` |
| `components/` | ส่วนประกอบ UI เช่น Sheet, BranchPicker, LineChart, TaxInvoice, VatReport |
| `lib/` | `api.ts` (จุดเดียวที่คุยกับ DB), `format.ts`, `image.ts`, `branch.ts`, `supabase/client.ts` |
| `proxy.ts` | ส่งคนที่ยังไม่ล็อกอินไป `/login` (การล็อกจริงอยู่ที่ฐานข้อมูล) |
| `mobile/lib/` | แอป: `api.dart`, `net.dart` (HTTP), `outbox.dart` (บิลออฟไลน์), `local_copies.dart`, `shift.dart`, `screens/` |
| `supabase/` | `schema.sql`, `functions/admin-users/`, `tests/` (เทสต์ SQL + `run.sh`) |
| `tests/` | `mock/` (ตัวแทน Supabase), `screens/` (ถ่ายภาพหน้าจอด้วย Playwright) |
| `.github/workflows/` | `checks.yml`, `android.yml` |
| `.claude/agents/reviewer.md` | checklist รีวิวโค้ดก่อนส่ง PR |

## ฟีเจอร์และกฎทางธุรกิจ

กฎทั้งหมดบังคับในฐานข้อมูล (ฟังก์ชัน SQL) ไม่ใช่ในหน้าเว็บหรือแอป ถ้าจะเปลี่ยนกฎ ให้แก้ที่ `supabase/schema.sql` ก่อนเสมอ

| เรื่อง | กฎที่ใช้อยู่ |
| --- | --- |
| เงินและจำนวน | เงินเป็น `numeric(12,2)` จำนวนเป็น `numeric(12,3)` ห้ามใช้ float ปัดบาท 2 ตำแหน่ง |
| วันที่ | นับวันตามเวลาไทย Asia/Bangkok ทุกรายงาน |
| ราคาและต้นทุนในบิล | บิลเก็บราคาและต้นทุน ณ ตอนขาย กำไรย้อนหลังจึงไม่เปลี่ยนเมื่อแก้ราคา |
| สต็อก | ทุกการเปลี่ยนสต็อกผ่านฟังก์ชันและบันทึกใน `stock_movements` (มียอดคงเหลือหลังรายการ + ต้นทุน) เหตุผล: sale, void, refund, receive, adjust, waste, use, lost, return, transfer\_out/in |
| ขายตอนของหมด | ขายออนไลน์ห้ามสต็อกติดลบ ยกเว้นบิลออฟไลน์ที่ส่งมาทีหลัง รับเสมอแล้วติด `check_note` ให้เจ้าของตรวจ |
| สินค้าไม่นับสต็อก | `track_stock = false` ขายได้ไม่จำกัด ไม่ลดสต็อก |
| ใบเสร็จ | เลขจากเครื่อง (`TAG-000001`) + `client_id` (UUID) ทำให้ส่งซ้ำไม่นับซ้ำ (idempotent) |
| ชำระเงิน | เงินสด โอน หรือผสม คิดเงินทอนให้ ส่วนลดท้ายบิลเป็นบาท แบ่งตามมูลค่าแต่ละบรรทัด |
| คืนเงิน | คืนบางรายการหรือทั้งบิล เงินและสต็อกกลับ นับในวันที่คืน ไม่ใช่วันที่ขาย คืนเงินสดออกจากลิ้นชักของคนที่กดคืน |
| กะและลิ้นชัก | เปิดกะ ใส่/เอาเงินออก ปิดกะนับเงิน ระบบเทียบยอดที่ควรมี |
| VAT | ราคาหน้าชั้นรวม VAT แล้ว (แยกด้วย ×7/107) สินค้ายกเว้น VAT ได้ บิลปกติพิมพ์ "ใบเสร็จรับเงิน" ใบกำกับภาษีอย่างย่อเปิดได้เมื่อมีเลขเครื่อง POS จากกรมสรรพากร (สวิตช์ในตั้งค่า ยังปิดอยู่) ใบกำกับเต็มรูปออกโดยเจ้าของ รายงานภาษีขายรายเดือนสำหรับ ภ.พ.30 |
| สาขา | ราคาและสต็อกแยกต่อสาขา (`branch_stock`) ข้อมูลภาษีแยกต่อสาขา สาขาหลักเป็นทั้งร้านและคลัง เติมสต็อกสาขาย่อยต้องโอนจากสาขาหลัก (สต็อกหลักลด) สาขาย่อยเห็นเฉพาะของที่เคยได้รับ และไม่เห็นสต็อกสาขาอื่น |
| ผู้ใช้และสิทธิ์ | เจ้าของ (owner) คนแรกที่ล็อกอินรับสิทธิ์ผ่าน `claim_owner()` พนักงานล็อกอินด้วย username + PIN 6-12 หลัก อยู่สาขาเดียว สิทธิ์ย่อย: void, receive, adjust, edit\_products, view\_history, view\_reports (receive/adjust/edit\_products ต้องอยู่สาขาหลัก) เว็บใช้ได้เฉพาะเจ้าของ |
| ความเป็นส่วนตัว | ใบเสร็จของแคชเชียร์เก็บแค่เลขใบกำกับ ข้อมูลผู้ซื้อ (PDPA) เห็นเฉพาะเจ้าของ |

หน้าจอหลัก: เว็บมี สต็อก (`/stock`, ประวัติ, ต้องซื้อ, รายงานรายเดือน), สรุปรายได้ (`/summary` รายวัน รายเดือน รายสินค้า VAT), สาขา (`/branches`, หน้าสาขา, ตารางราคา), ผู้ใช้ (`/users`) และตั้งค่าร้าน แอปมี ขาย (ตาราง tile + ค้นหา + สแกนบาร์โค้ด), ใบเสร็จ, คืนเงิน, กะ, สต็อก, แก้สินค้า, สรุป (ภาพรวม + กราฟ real-time)

## Functional requirements

ทุกข้อด้านล่างมีอยู่แล้วในระบบ developer ต้องรักษาให้ทำงานได้เหมือนเดิมเมื่อแก้โค้ด (ถือเป็น acceptance criteria ของการส่งมอบ)

| รหัส | ความต้องการ | ที่ไหน |
| --- | --- | --- |
| FR-01 | เข้าสู่ระบบด้วย Supabase Auth: เจ้าของด้วยอีเมล พนักงานด้วย username + PIN (อีเมลจริงคือ `username@staff.local`) ปิดการสมัครเอง | web, app |
| FR-02 | เจ้าของเพิ่ม/ปิดพนักงาน ตั้ง PIN ย้ายสาขา และเปิดปิดสิทธิ์รายคน ผ่าน Edge Function `admin-users` | web |
| FR-03 | ขาย: เลือกสินค้าจาก tile/ค้นหา/บาร์โค้ด สินค้าชั่งน้ำหนักใส่ กก. ส่วนลดท้ายบิล เงินสด/โอน/ผสม คิดเงินทอน ได้ใบเสร็จเลขต่อเนื่อง | app |
| FR-04 | ขายออฟไลน์ได้: บิลเก็บในเครื่อง (outbox) แสดงป้าย "ยังไม่ซิงค์" ส่งอัตโนมัติเมื่อกลับมาออนไลน์ ไม่นับซ้ำ | app |
| FR-05 | คืนเงินบางรายการหรือทั้งบิล เงินและสต็อกกลับ (ต้องมีสิทธิ์ void) | app |
| FR-06 | เปิด/ปิดกะ นับเงินลิ้นชัก บันทึกเงินเข้าออก | app, web ดูสรุป |
| FR-07 | สินค้า: เพิ่ม แก้ เลิกขาย นำกลับ รูป (ย่อเหลือ 480px WebP/JPEG ก่อนอัปโหลด) บาร์โค้ด หมวด หน่วย นับ/ไม่นับสต็อก สีหรือรูปบน tile | web, app |
| FR-08 | สต็อก: รับเข้าทีละรายการหรือหลายรายการ เอาออกพร้อมเหตุผล นับสต็อก ประวัติพร้อมยอดคงเหลือ รายการต้องซื้อ (แนะนำ 2 เท่าของจุดเตือน) | web, app |
| FR-09 | สาขา: เพิ่ม/แก้สาขา ราคาต่อสาขา โอนสต็อกจากสาขาหลักไปสาขาย่อยแบบได้ทั้งหมดหรือไม่ได้เลย หน้าสาขาแสดง KPI กราฟ สต็อก บิล สินค้าขายดี | web |
| FR-10 | รายงาน: สรุปรายวัน รายเดือน รายสินค้า (รายได้ ต้นทุน กำไร จำนวนบิล เงินสด/โอน) รายงานสต็อกรายเดือน (ต้นงวด รับ ขาย ออก ปรับ ปลายงวด) รวมทุกสาขาได้เฉพาะคนสาขาหลัก | web, app |
| FR-11 | VAT: ตั้งเลขผู้เสียภาษี (ตรวจ checksum 13 หลัก) เลขสาขา อัตรา ลงทะเบียนเครื่อง POS ออก/ยกเลิกใบกำกับเต็มรูป รายงานภาษีขายรายเดือนต่อสาขา | web |
| FR-12 | ภาพรวมในแอป: KPI 6 ช่องเทียบช่วงก่อน กราฟยอดขาย รีเฟรชทุก 15 วินาทีเมื่อเปิดหน้าอยู่และออนไลน์ | app |
| FR-13 | ธีมมืด (dark mode) ในแอป | app |
| FR-14 | ติดตั้ง APK จากลิงก์ถาวร `releases/latest/download/stock-app.apk` และอัปเดตทับได้โดยไม่ต้องถอนแอป | app |

## Non-functional requirements

เจ้าของให้ความสำคัญ 3 อย่างเรียงตามนี้: เร็ว แม่นยำ เบา งานใหม่ทุกชิ้นต้องผ่านข้อกำหนดด้านล่าง

| รหัส | ด้าน | ข้อกำหนด |
| --- | --- | --- |
| NFR-01 | ความแม่นยำ | ยอดเงิน ส่วนลด เงินทอน VAT คืนเงิน และสต็อกคำนวณที่ฐานข้อมูลเท่านั้น บันทึกครั้งเดียว ส่งซ้ำไม่นับซ้ำ ทุกการเปลี่ยนแปลงเงิน/สต็อกต้องมีเทสต์ใน `supabase/tests/` |
| NFR-02 | ความเร็ว | กดขาย 1 บิล = 1 RPC call หน้าจอหลักโหลดด้วย RPC เดียวเท่าที่ทำได้ หน้าขายในแอปต้องใช้ได้ต่อแม้เน็ตช้าหรือหลุด |
| NFR-03 | เบา | APK เฉพาะ arm64 + R8 + obfuscate (ราว 8-18 MB) ไม่ใช้ icon font, ไม่ใช้ supabase\_flutter (เรียก HTTPS เองใน `lib/net.dart`) เว็บไม่ใช้ icon library เพิ่ม dependency ใหม่ต้องมีเหตุผล รูปสินค้าย่อเหลือ 20-40 KB |
| NFR-04 | Mobile-first ทุกขนาดจอ | เว็บ: มือถือ 360px ถึง desktop 1280px แอป: มือถือถึง tablet ทั้งแนวตั้งและแนวนอน CI ถ่ายภาพหน้าจอ 6 ขนาดทุก PR |
| NFR-05 | ภาษาไทย | UI ทั้งหมดเป็นภาษาไทย ตัวเลข/วันที่แบบไทย (ปีพุทธศักราชในเลขใบกำกับ) ปุ่มเป็นคำ ไม่ใช้ไอคอน ข้อความ error จาก SQL เป็นภาษาไทย |
| NFR-06 | ออฟไลน์ | แอปเปิดและขายได้ตอนไม่มีเน็ต (ต้องเคยเปิดออนไลน์ 1 ครั้ง) เก็บบิลตัวเอง 3 วัน สำเนาคำตอบรวมไม่เกิน 1.5 MB เว็บไม่ต้องออฟไลน์ |
| NFR-07 | ความปลอดภัย | RLS เปิดทุกตาราง ไม่มี grant ตรงให้ `anon`/`authenticated` อ่าน/เขียนผ่าน RPC เท่านั้น ทุกฟังก์ชันเช็กสิทธิ์ด้วย `private.need()` และ `store_id` rate limit 240/นาที/ผู้ใช้ 600/นาที/IP ผ่าน `private.check_request` secret key อยู่ฝั่ง server เท่านั้น |
| NFR-08 | อัปเดตไม่สะดุด | `schema.sql` รันซ้ำบนฐานข้อมูลจริงได้เสมอโดยข้อมูลไม่หาย APK เก่าต้องยังขายได้หลังอัปเดต schema (พารามิเตอร์ใหม่ต้องมีค่า default) |
| NFR-09 | หน้าตา | ห้ามดูเหมือน AI ทำ ห้ามลอกหน้าตาแอปอื่น (เช่น Loyverse) เว็บ: พื้นเทา `#eceef1` 60% บล็อกขาว+ตัวอักษร `#17191c` 30% เขียว `#1f6b40` 10% เฉพาะสิ่งที่กดได้ มุมเหลี่ยม ไม่มีเงา |
| NFR-10 | ค่าใช้จ่าย | อยู่ใน free tier ได้ (Supabase Free, Vercel Hobby, GitHub Actions ฟรีเพราะรีโป public) |

## Tech stack และเวอร์ชัน

เวอร์ชันตามไฟล์ใน `main` วันที่ 15 ธ.ค. 2026 อัปเกรดได้แต่ต้องให้ CI ผ่านทั้งหมดก่อน

| ส่วน | เทคโนโลยี | เวอร์ชัน | ไฟล์ที่กำหนด |
| --- | --- | --- | --- |
| เว็บ | Next.js (App Router) + React + TypeScript | Next 16.2.4, React 19.2.4, TS 5 | `package.json` |
| เว็บ CSS | Tailwind CSS | 4 | `postcss.config.mjs`, `app/globals.css` |
| เว็บ ↔ DB | `@supabase/supabase-js`, `@supabase/ssr` | 2.49, 0.5 | `lib/api.ts`, `lib/supabase/client.ts`, `proxy.ts` |
| แอป | Flutter / Dart | Flutter 3.50.2, Dart ^3.14.2 | `mobile/pubspec.yaml`, workflows |
| แอป UI | `material_ui` (Material แยกแพ็กเกจใน Flutter 3.50) ไม่มี icon font | 1.1 | `mobile/lib/ui.dart`, `looks.dart` |
| แอป แพ็กเกจอื่น | http, shared\_preferences, image, image\_picker, mobile\_scanner (ML Kit แบบ unbundled), webview\_flutter (CAPTCHA) | ตาม `pubspec.lock` | `mobile/pubspec.yaml` |
| Android build | Gradle Kotlin DSL, Java 21, arm64 เท่านั้น | applicationId `com.stocksales.stock_app` | `mobile/android/app/build.gradle.kts` |
| ฐานข้อมูล | Supabase (Postgres, Auth, Storage, Edge Functions) | Postgres 16 ใน CI | `supabase/schema.sql` |
| Edge Function | Deno + `jsr:@supabase/supabase-js@2` | — | `supabase/functions/admin-users/index.ts` |
| Bot check | Cloudflare Turnstile ผ่าน Supabase Auth CAPTCHA | — | `/captcha` page, `.env` |
| CI | GitHub Actions: `checks.yml` (database, web, screens), `android.yml` (build + publish APK) | Node 22, Postgres 16 | `.github/workflows/` |
| Hosting | Vercel (เว็บ), GitHub Releases (APK) | — | — |

เรื่องที่ต้องรู้ก่อนแก้โค้ด: Next.js 16 ใช้ `proxy.ts` แทน `middleware.ts` และมี breaking changes หลายจุด ให้อ่าน `node_modules/next/dist/docs/` ก่อนเขียน (ตามที่ `AGENTS.md` บอก)

## การติดตั้งเพื่อพัฒนา (local setup)

แนะนำให้พัฒนากับฐานข้อมูลในเครื่องหรือ Supabase project แยก (dev) ห้ามทดสอบกับฐานข้อมูลจริงของร้าน

สิ่งที่ต้องมี: Node 22, Postgres 16 (`psql`), Flutter 3.50.2, Java 21, Android SDK (ถ้าจะ build APK เอง), บัญชี Supabase สำหรับ dev

### ฐานข้อมูล dev

1. สร้าง Supabase project ใหม่สำหรับ dev
2. SQL Editor → วาง `supabase/schema.sql` ทั้งไฟล์ → Run
3. Authentication → ปิด sign-ups แล้วสร้างผู้ใช้เจ้าของ 1 คน (คนแรกที่ล็อกอินเว็บจะเป็น owner ผ่าน `claim_owner()`)
4. Edge Functions → deploy `supabase/functions/admin-users/index.ts` ชื่อ `admin-users` ปิด Verify JWT และตั้ง secret `ALLOWED_ORIGINS` เป็น URL เว็บ dev (เช่น `http://localhost:3000`)

### เว็บ

```
cp .env.example .env.local   # ใส่ URL + publishable key ของ project dev
npm install
npm run dev                  # http://localhost:3000
npm run lint && npx next build
```

### แอป

```
cd mobile
cp supabase.json supabase.dev.json   # แก้ URL/KEY เป็น project dev อย่า commit
flutter pub get
flutter analyze && flutter test
flutter run --dart-define-from-file=supabase.dev.json
flutter build apk --release --target-platform android-arm64 --obfuscate --split-debug-info=build/symbols --dart-define-from-file=supabase.json
```

### เทสต์ฐานข้อมูล (ต้องผ่านก่อนทุก PR)

```
export PGHOST=localhost PGPORT=5432 PGUSER=postgres PGPASSWORD=postgres
supabase/tests/run.sh                          # ติดตั้งใหม่ (รัน schema 2 รอบ)
supabase/tests/run.sh path/to/old-schema.sql   # อัปเกรดจากเวอร์ชันก่อน
```

`00_platform.sql` จำลอง role/schema ของ Supabase (anon, authenticated, service\_role, auth.uid()) จึงรันบน Postgres ธรรมดาได้ ตอนนี้มีราว 320 เทสต์

### ดูหน้าจอโดยไม่ใช้ Supabase จริง

`tests/mock/server.mjs` เป็นตัวแทน Supabase Auth + PostgREST บน Postgres ในเครื่อง (รหัสทุกคน 123456) ขั้นตอนเต็มดูได้จาก job `screens` ใน `.github/workflows/checks.yml`: สร้าง DB `screens` + `02_seed.sql` + `tests/screens/demo.sql` → รัน mock ที่พอร์ต 54321 → `next build && next start` (dev mode ใช้ไม่ได้เพราะ CSP) → `flutter build web` → `node tests/screens/shoot.mjs` ถ่ายภาพ 6 ขนาด

## Env vars และ secrets

ค่าที่เป็น public อยู่ในรีโปได้ ค่าที่เป็น secret ห้ามอยู่ในรีโป เอกสาร แชท หรืออีเมล เอกสารนี้จึงบอกแค่ชื่อและที่เก็บ ไม่มีค่าจริง

| ชื่อ | ประเภท | อยู่ที่ | ใช้ทำอะไร |
| --- | --- | --- | --- |
| `NEXT_PUBLIC_SUPABASE_URL` | public | Vercel env, `.env.local` | URL ของ Supabase |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | public | Vercel env, `.env.local` | publishable key (ไม่ใช่ secret key) |
| `NEXT_PUBLIC_TURNSTILE_SITE_KEY` | public | Vercel env | site key ของ Cloudflare Turnstile (ว่าง = ไม่เช็ก bot) |
| `SUPABASE_URL`, `SUPABASE_KEY`, `CAPTCHA_URL` | public | `mobile/supabase.json` (แทนที่ได้ด้วย GitHub repo variables `SUPABASE_URL`/`SUPABASE_KEY`) | ค่าที่ฝังใน APK |
| `ANDROID_KEYSTORE_BASE64` | **secret** | GitHub repo secrets | keystore ที่เซ็น APK (base64) |
| `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD` | **secret** | GitHub repo secrets | รหัส keystore และ key |
| `ANDROID_KEY_ALIAS` | secret (ไม่ลับมาก) | GitHub repo secrets | alias ของ key |
| Supabase secret / service\_role key | **secret** | Supabase ใส่ให้ Edge Function อัตโนมัติ | สร้าง/แก้ผู้ใช้ Auth ห้ามอยู่ในเว็บหรือแอปเด็ดขาด |
| `ALLOWED_ORIGINS` | config | Supabase → Edge Functions → Secrets | origin ที่เรียก `admin-users` ได้ (default คือ URL Vercel ปัจจุบัน) ต้องแก้เมื่อย้ายโดเมน |
| Turnstile secret key | **secret** | Supabase → Authentication → Bot protection | ตรวจ CAPTCHA ฝั่ง server |
| รหัสผ่านฐานข้อมูล Postgres | **secret** | Supabase → Database settings | เชื่อมต่อตรงหรือสำรองข้อมูล |

**Android signing key สำคัญที่สุด** ถ้าหายหรือสร้างใหม่ ทุกเครื่องต้องถอนแอปแล้วลงใหม่ (บิลออฟไลน์ที่ยังไม่ซิงค์จะหาย) ตอนนี้ไฟล์ `.jks` และรหัสผ่านอยู่ในโฟลเดอร์โปรเจกต์ `stock-app/signing/` (รหัสเป็นไฟล์ข้อความ) วิธีส่งมอบที่แนะนำ:

1. เก็บ `.jks` + รหัสใน password manager (เช่น Bitwarden/1Password) แชร์ให้ developer ใหม่ผ่านทางนั้น หรือส่งไฟล์และรหัสคนละช่องทาง
2. เก็บสำเนาสำรองออฟไลน์อย่างน้อย 1 ที่ แล้วลบไฟล์ `passwords.txt` ออกจากโฟลเดอร์โปรเจกต์
3. key ตัวนี้เปลี่ยนไม่ได้ถ้าไม่อยากให้ทุกเครื่องลงใหม่ ถ้าสงสัยว่าหลุด ให้สร้าง key ใหม่แล้ววางแผนให้ทุกเครื่องซิงค์บิลให้หมดก่อนถอนแอป

หลังส่งมอบเสร็จ ให้ rotate สิ่งที่เปลี่ยนได้: Supabase secret key (แล้วรีดีพลอย Edge Function), รหัสฐานข้อมูล, Turnstile secret, รหัสผ่านบัญชีเจ้าของร้าน และ PIN ที่ developer เคยรู้

## Database schema และลำดับ migration

ระบบไม่มีไฟล์ migration แยก ทั้งฐานข้อมูลคือไฟล์เดียว `supabase/schema.sql` (ราว 3,200 บรรทัด) ที่รันซ้ำได้ การอัปเดตทุกครั้งคือวางไฟล์เวอร์ชันใหม่ทั้งไฟล์ใน SQL Editor แล้วกด Run ตรวจเมื่อ 15 ธ.ค. 2026 แล้ว: ฐานข้อมูลจริงมีฟังก์ชันของ v11b (`transfer_stock`, `private.carried`) ครบ ตรงกับ `main`

### ตารางหลัก

| กลุ่ม | ตาราง |
| --- | --- |
| ร้านและคน | `stores` (ตั้งค่าร้าน VAT ใบเสร็จ), `branches` (ข้อมูลภาษีต่อสาขา, `is_main`), `staff` (บทบาท สิทธิ์ สาขา), `pos_devices` (เครื่อง POS, tag ใบเสร็จ, เลขเครื่องสรรพากร) |
| สินค้าและสต็อก | `products` (แคตตาล็อกกลาง), `branch_stock` (ราคา จำนวน ต้นทุนเฉลี่ย จุดเตือน ต่อสาขา), `stock_movements` (บัญชีเคลื่อนไหว), `stock_transfers` (กันโอนซ้ำ) |
| ขาย | `sales`, `sale_items`, `refunds`, `refund_items`, `tax_invoices` |
| กะ | `shifts`, `shift_cash_moves` |
| ภายใน | schema `private` (helper เช่น `private.me`, `private.need`, `private.at_main`, `private.check_request`, ตาราง `private.rate_hits`) ไม่เปิดผ่าน API |
| Storage | bucket `product-images` (public read) |

ทุกแถวมี `store_id` (เตรียมรองรับหลายร้านในฐานเดียว) และแทบทุกแถวมี `branch_id` ฟังก์ชันส่วนใหญ่รับ `p_branch` (null = สาขาของผู้เรียก, 0 = ทุกสาขา เฉพาะรายงานและเฉพาะคนสาขาหลัก)

### ประวัติเวอร์ชัน schema

| เวอร์ชัน | PR | เพิ่มอะไร |
| --- | --- | --- |
| v11b | #24 | สาขาย่อยเห็นเฉพาะสินค้าที่ได้รับ (`private.carried`) |
| v11 | #23 | โอนสต็อกหลัก → ย่อย (`transfer_stock`) สถิติสาขาใน `branch_summary` |
| v10 | #22 | หลายสาขา ราคา/สต็อกต่อสาขา |
| v9 | #16 | คืนเงินบางรายการ บาร์โค้ด track\_stock หน้าตา tile |
| v8 | #14 | VAT ใบกำกับภาษี เครื่อง POS |
| v7 | #8, #9, #10 | กะ บิลออฟไลน์ แก้ rate limiter (read-only transaction, service\_role) |
| v6 | #7 | ใบเสร็จ `checkout_sale` จ่ายผสม |
| v5 | #5 | Auth, staff, RLS, RPC-only, rate limit, `store_id` |
| v4 | #3 | รูปสินค้า ยอดขายรายสินค้า |
| v1-v3 | #2 | สต็อก ขาย สรุปพื้นฐาน |

### กฎการแก้ schema

1. แก้ที่ `supabase/schema.sql` เท่านั้น เพิ่มบรรทัด `v12: ...` ในหัวไฟล์
2. ทุกคำสั่งต้องรันซ้ำได้บนฐานที่มีข้อมูลจริง: `if not exists`, `create or replace`, backfill ก่อนตั้ง `not null` หรือ constraint
3. ตารางใหม่: เปิด RLS ไม่ grant ตรง ฟังก์ชันใหม่: `security definer`, เช็ก `private.need(...)` และ `store_id`, `grant execute` เฉพาะ role ที่ต้องใช้ ฟังก์ชัน `stable` ห้ามเขียน (PostgREST รันแบบ read-only)
4. เพิ่มเทสต์ใน `supabase/tests/` รวมเคสคนไม่มีสิทธิ์ถูกปฏิเสธ รัน `run.sh` แบบใหม่และแบบอัปเกรดจากเวอร์ชันก่อน
5. ลำดับปล่อยจริง: สำรองฐานข้อมูล → merge PR → รัน schema.sql บนฐานจริงทันที (เว็บ deploy อัตโนมัติตอน merge) → รีดีพลอย Edge Function ถ้าแก้ → แจ้งให้อัปเดต APK ถ้าแอปเปลี่ยน

ตัวเลือกในอนาคต: ย้ายไปใช้ Supabase CLI migrations (`supabase/migrations/`) เพื่อรันอัตโนมัติจาก CI ได้ โดยเริ่มจาก baseline = schema.sql ปัจจุบัน

## Deployment

ปล่อยจริงมี 4 ที่ แต่ละที่ทำแยกกัน เว็บและ APK อัตโนมัติ ฐานข้อมูลและ Edge Function ทำด้วยมือ

| ส่วน | วิธีปล่อย | หมายเหตุ |
| --- | --- | --- |
| เว็บ | Vercel ต่อกับ GitHub: push/merge เข้า `main` = production, PR = preview | URL ปัจจุบัน `https://nextjs-boilerplate-zeta-kohl-49.vercel.app` ต้องตั้ง env 3 ตัวใน Vercel ทั้ง Production และ Preview |
| ฐานข้อมูล | คนที่มีสิทธิ์ Supabase วาง `supabase/schema.sql` ใน SQL Editor → Run หลัง merge | สำรองก่อนทุกครั้ง (Database → Backups หรือ `pg_dump`) |
| Edge Function | Dashboard → Edge Functions → `admin-users` → วางโค้ด → Deploy หรือ `supabase functions deploy admin-users --no-verify-jwt` | ต้องปิด Verify JWT (ฟังก์ชันตรวจ token เอง) ชื่อต้องเป็น `admin-users` เท่านั้น |
| APK | `android.yml`: ทุก push ที่แก้ `mobile/**` บน `main` → analyze + test + build + เซ็น → GitHub Release `apk-<run>` เป็น latest | ลิงก์ถาวร `https://github.com/SuraSuri123/nextjs-boilerplate/releases/latest/download/stock-app.apk` กด build เองได้ด้วย workflow\_dispatch PR build ไม่ publish |

### การเซ็น APK

- CI ถอด `ANDROID_KEYSTORE_BASE64` เป็นไฟล์ชั่วคราวแล้วเซ็นด้วย secret อีก 3 ตัว ถ้าไม่มี secret จะได้ APK เซ็นด้วย debug key ซึ่งอัปเดตทับของเดิมไม่ได้ และจะไม่ถูก publish
- `.gitignore` กัน `*.jks`, `*.keystore`, `key.properties` ไว้แล้ว ห้าม commit
- ถ้าย้ายรีโปไปบัญชีอื่น secret ไม่ตามไปในบางกรณี ต้องตั้ง 4 ตัวใหม่ด้วย key ตัวเดิม และลิงก์ดาวน์โหลด APK จะเปลี่ยนตามชื่อรีโปใหม่

### CI ทุก PR (`checks.yml`)

- `database`: รัน `supabase/tests/run.sh` ทั้งแบบติดตั้งใหม่และอัปเกรด
- `web`: lint + `next build`
- `screens`: ถ่ายภาพเว็บและแอป 6 ขนาด ได้เป็น artifact `screens` (เก็บ 14 วัน)

### แผนหนีไฟเมื่อปล่อยพัง

- เว็บ: Vercel → Deployments → เลือกตัวก่อน → Promote/Rollback
- ฐานข้อมูล: รัน schema.sql เวอร์ชันก่อนไม่ลบสิ่งที่เพิ่มมา ต้องเขียน SQL ย้อนกลับเองหรือ restore backup
- APK: revert โค้ดใน main แล้วให้ CI build ใหม่ (versionCode = เลข run ของ Actions จึงเพิ่มขึ้นเสมอ APK ตัวเก่ามีเลขต่ำกว่า ติดตั้งทับตัวใหม่ไม่ได้)

## บัญชีและสิทธิ์ที่ต้องโอน

ทุกบัญชีตอนนี้เป็นของ Rene ทางเลือกที่แนะนำคือ **ร้านหรือ Rene ถือความเป็นเจ้าของต่อ แล้วเชิญ developer เป็นสมาชิก** เพื่อไม่ต้องย้ายข้อมูลและ URL ไม่เปลี่ยน โอนขาดเฉพาะเมื่อ developer จะดูแลแทนทั้งหมด

| บริการ | ตอนนี้ | เชิญเป็นสมาชิก | โอนขาด | ผลกระทบถ้าโอนขาด |
| --- | --- | --- | --- | --- |
| GitHub repo `SuraSuri123/nextjs-boilerplate` (public) | บัญชีส่วนตัว Rene | Settings → Collaborators → Write/Maintain | Settings → Transfer ownership | URL repo และลิงก์ APK เปลี่ยน (GitHub redirect ให้ แต่ควรแจ้งเครื่องทุกเครื่อง) ต้องตั้ง secrets 4 ตัวใหม่ แอป GitHub ของ Vercel ต้องต่อใหม่ |
| GitHub Actions secrets/variables | ใน repo | ผู้มีสิทธิ์ Admin แก้ได้ | ตั้งใหม่หลังโอน | ไม่มีใครอ่านค่าเดิมได้ ต้องมีไฟล์ keystore + รหัสจากช่องทางปลอดภัย |
| Vercel project | บัญชี Rene (น่าจะเป็นแผน Hobby ฟรี ต้องตรวจ) | ต้องเป็น Team (Pro) ถึงเชิญได้ | Project Settings → Transfer | Hobby ใช้เชิงพาณิชย์ไม่ได้ตามเงื่อนไข Vercel ร้านค้าควรใช้ Pro หรือย้ายไปบัญชีร้าน ต้องตั้ง env 3 ตัว + domain ใหม่ |
| Supabase project `GroceryStore` (`wottlcasgqhrcupiamxa`) | org ของ Rene | Organization → Team → Invite (Developer/Admin) | Project Settings → Transfer project ไป org อื่น | URL และ key ไม่เปลี่ยน ข้อมูลอยู่ครบ ควร rotate secret key หลังโอน |
| Cloudflare Turnstile widget | บัญชี Cloudflare ของ Rene | เพิ่มสมาชิกบัญชี | สร้าง widget ใหม่ในบัญชีใหม่ | ต้องเปลี่ยน site key ในเว็บ + secret ใน Supabase Auth |
| Android signing key | ไฟล์ในโฟลเดอร์โปรเจกต์ + GitHub secrets | — | ส่งไฟล์ + รหัสแยกช่องทาง | ดูหัวข้อ Env vars และ secrets |
| บัญชีเจ้าของร้านในระบบ (owner) | อีเมลของเจ้าของ | developer ใช้บัญชีพนักงานทดสอบของตัวเอง | — | อย่าให้ developer ใช้บัญชี owner จริง |
| โดเมน (ถ้ามีในอนาคต) | ยังใช้ `*.vercel.app` | — | — | ถ้าเพิ่มโดเมน ต้องแก้ `ALLOWED_ORIGINS` และ hostname ใน Turnstile |

สิ่งที่ต้องคุยกันในสัญญาส่งมอบ: ใครเป็นเจ้าของโค้ดและข้อมูลลูกค้า, license ของโค้ด (ตอนนี้ repo เป็น public และยังไม่มีไฟล์ LICENSE), ใครจ่ายค่าบริการรายเดือน, ข้อตกลงรักษาความลับข้อมูลร้าน (PDPA)

## ปัญหาที่รู้อยู่และงานค้าง

ปัญหาที่รบกวนการใช้งานจริงมากที่สุดคือ CAPTCHA ตอนล็อกอิน รายการเรียงจากสำคัญมากไปน้อย (สถานะ ณ 15 ธ.ค. 2026)

| เรื่อง | สถานะ | ต้องทำ |
| --- | --- | --- |
| Cloudflare Turnstile ตอนล็อกอิน | 12 ธ.ค. เปิด CAPTCHA ใน Supabase แล้วล็อกอินแอปล้มทุกครั้ง `captcha_failed (invalid-input-response)` คาดว่า provider ยังเป็น hCaptcha หรือ secret ผิด widget แนะนำให้ปิดไว้ก่อน ยังไม่ได้ยืนยันสถานะปัจจุบัน | ตรวจว่า Supabase Auth ตั้ง provider = Turnstile + secret ของ widget เดียวกับ site key + hostname Vercel ทดสอบทั้งเว็บและแอป (แอปใช้ WebView เปิด `/captcha`) ก่อนเปิดจริง |
| เลขใบกำกับภาษีอย่างย่ออาจข้าม | เมื่อบิลถูกปฏิเสธหลังใช้เลขไปแล้ว | ต้องแก้ก่อนเปิดสวิตช์ใบกำกับอย่างย่อ (กรมสรรพากรต้องการเลขต่อเนื่อง) |
| ยังไม่ได้อนุมัติเครื่อง POS จากกรมสรรพากร | สวิตช์ tax invoice ปิด พิมพ์ใบเสร็จรับเงิน | เมื่อได้เลขเครื่อง: ลงทะเบียนเครื่องในเว็บ เปิดสวิตช์ ตรวจรูปแบบใบกำกับกับนักบัญชี |
| ยังไม่มีแผนสำรองและทดสอบ restore | Supabase Free ไม่มี backup ที่ดาวน์โหลดได้ | ตั้ง `pg_dump` ตามเวลา (เช่น GitHub Actions เก็บไฟล์เข้ารหัส) หรืออัปเกรด Pro และทดสอบ restore อย่างน้อย 1 ครั้ง |
| ล็อกอินผิดซ้ำไม่ล็อก PIN | สัญญาไว้ในแผนแต่ยังไม่ทำ มีแค่ rate limit ของ Supabase Auth | เพิ่ม PIN lockout หรือพึ่ง CAPTCHA |
| แอปไม่มีตัวเลือกสาขาในหน้าสต็อก | พนักงานสาขาหลักรับเข้าได้เฉพาะสาขาตัวเอง โอนสต็อกทำได้เฉพาะในเว็บ | เพิ่มในแอปถ้าร้านต้องการ |
| เปอร์เซ็นต์ 7/30 วันในหน้าภาพรวม | เทียบวันนี้ที่ยังไม่จบกับวันเต็ม | แก้สูตรให้เทียบช่วงเวลาเดียวกัน |
| เปิด track\_stock กลับ | จำนวนเก่าค้างอยู่ | บังคับนับสต็อกหรือเตือน |
| APK รุ่นเก่ายังใช้คำว่า "ยกเลิกบิล" | แก้ใน APK ใหม่แล้ว | ตรวจทุกเครื่องใช้ APK ล่าสุด |
| pre-release `apk-21` ที่ค้างจากการทดสอบ | ยังอยู่ใน Releases | ลบทิ้ง |
| `README.md` เก่า | ยังเขียนว่า "ไม่ต้องล็อกอิน ไม่มีใบเสร็จ" ซึ่งไม่จริงแล้ว | ให้อ้างอิง `docs/HANDOFF.md` และเขียนใหม่ |
| กล้องสแกนบาร์โค้ด | ML Kit แบบ unbundled ต้องมี Google Play services และเน็ตตอนใช้ครั้งแรก | ทดสอบบนเครื่องจริงของร้าน |

บทเรียนที่เคยพังมาแล้ว (อย่าให้เกิดซ้ำ):

- PostgREST รันฟังก์ชัน `stable` แบบ read-only ตัว rate limiter (`private.check_request`) จึงต้องข้ามเมื่อ `transaction_read_only` เปิด และต้อง grant ให้ `service_role` ด้วย ไม่งั้นล็อกอินและเพิ่มพนักงานพัง
- PR ซ้อนกัน (stacked) ถูก merge เข้า branch ผิด 2 ครั้ง: ให้ทุก PR ชี้ `main` แล้วเขียนว่า "merge หลัง #N"
- ดู error จริงจาก Supabase → Logs (postgres\_logs, auth\_logs) ไม่ใช่จากข้อความที่แอปแสดง
- Edge Function เคย deploy ผิดชื่อ (`admin-user`) และเปิด Verify JWT ไว้ ทำให้เพิ่มพนักงานไม่ได้

## Roadmap

เป้าหมายระยะยาวคือ POS ระดับเดียวกับแอป POS เชิงพาณิชย์ แต่หน้าตาและชื่อเป็นของเราเอง ลำดับด้านล่างมาจากแผนที่ Rene อนุมัติ (11 ธ.ค. 2026) ตัดขั้นที่เสร็จแล้วออก ควรคุยกับ Rene ก่อนเริ่มแต่ละขั้น เพราะลำดับเคยเปลี่ยนตามความต้องการของร้าน

เสร็จแล้ว: auth + ความปลอดภัย, แยกเว็บหลังร้าน/แอปหน้าร้าน, หน้า POS + ใบเสร็จ, ออฟไลน์ + กะ, CI + reviewer, ทุกขนาดจอ, VAT, คืนเงิน, dark mode, บาร์โค้ด, กราฟ, หลายสาขา + โอนสต็อก

ที่เหลือ:

1. **ปิดงานค้าง** ในหัวข้อก่อนหน้า (CAPTCHA, backup, เลขใบกำกับข้าม, PIN lockout)
2. **สินค้าขั้นสูง**: ตัวเลือก (variants), modifiers, สินค้าชุด (composite), นำเข้า/ส่งออก CSV
3. **การขายเต็มรูปแบบ**: ส่วนลดสำเร็จรูป, พักบิล, PromptPay QR, PIN ผู้จัดการอนุมัติ, ใบลดหนี้ (credit note) เมื่อคืนเงินบิลที่มีใบกำกับ (ตรวจว่ามีแล้วหรือยัง)
4. **เครื่องพิมพ์และลิ้นชัก**: Bluetooth ESC/POS 58mm พิมพ์เป็นรูปเพื่อภาษาไทย (รอรุ่นเครื่องจากร้าน)
5. **สมาชิกและแต้ม**: ค่าเริ่มต้น 25 บาท = 1 แต้ม, 10 แต้ม = 1 บาท, แลกแต้มเฉพาะออนไลน์
6. **สต็อกขั้นสูง**: ผู้ขาย (suppliers), ใบสั่งซื้อ (PO), นับสต็อกทั้งร้าน
7. **พนักงาน**: ลงเวลาเข้าออกงาน
8. **รายงานเพิ่ม**: ตามพนักงาน ตามช่วงเวลา ส่งออกไฟล์
9. **แจ้งเตือนและสำรองข้อมูล**: สรุปรายวัน/สัปดาห์/เดือนเป็น local notification เปิดปิดได้
10. **หลายร้าน (multi-store service)**: ใช้ `store_id` ที่เตรียมไว้แล้ว เปิดให้ร้านอื่นใช้ฐานเดียวกัน

ไม่ต้องทำ: ฟีเจอร์ร้านอาหาร (ร้านเป็นร้านของชำ) ทางเลือกระยะยาวที่ Rene เคยพูดถึง: API เขียนด้วย Rust แทนการเรียก Supabase ตรง (จุดเปลี่ยนคือ `lib/api.ts` และ `mobile/lib/api.dart` เท่านั้น)

## Coding conventions และวิธีทำงาน

### โค้ด

- **กฎธุรกิจอยู่ใน SQL** เว็บและแอปแค่แสดงผลและเรียก RPC ห้ามคำนวณเงิน/สต็อกที่ฝั่ง client แล้วเชื่อผลนั้น (ยกเว้นบิลออฟไลน์ที่ server ตรวจซ้ำ)
- **จุดเดียวที่คุยกับฐานข้อมูล**: เว็บ `lib/api.ts`, แอป `mobile/lib/api.dart` (ผ่าน `mobile/lib/net.dart`) ห้ามเรียก Supabase จากไฟล์อื่น
- **TypeScript/TSX**: single quotes, กว้างราว 120 ตัวอักษร รีโปไม่มี Prettier config **อย่ารัน Prettier ค่า default** เพราะจะเปลี่ยนทั้งไฟล์ ใช้ `npm run lint` แทน
- **Dart**: `flutter analyze` ต้องสะอาด (`analysis_options.yaml` + flutter\_lints) Material มาจาก `package:material_ui/material_ui.dart` ไม่ใช้ไอคอน ปุ่มเป็นคำ
- **SQL**: ชื่อพารามิเตอร์ `p_...` ตัวแปร `v_...` helper อยู่ schema `private` ข้อความ error เป็นภาษาไทยที่เจ้าของร้านอ่านเข้าใจ คำอธิบายในโค้ดเป็นภาษาอังกฤษง่าย ๆ
- **การเพิ่มพารามิเตอร์ให้ RPC** ต้องมี default เสมอ เพราะ APK รุ่นเก่าที่ยังไม่อัปเดตต้องยังเรียกได้
- **หน้าตา**: ตาม NFR-09 ใช้ utility class ที่มีใน `app/globals.css` (`card`, `card-link`, `seg`, `seg-on`, `rows`, `tab`, `icon-btn`) และ `mobile/lib/ui.dart` / `looks.dart` ก่อนสร้างใหม่

### การทำงานกับ Git

- ทุกงานทำใน branch แยก เปิด PR เข้า `main` เท่านั้น ไม่ทำ stacked PR
- ก่อนส่ง PR ให้เจ้าของ merge (ตาม `AGENTS.md`): `supabase/tests/run.sh` ผ่านทั้งติดตั้งใหม่และอัปเกรด, รัน reviewer (`.claude/agents/reviewer.md` หรือคนรีวิวตาม checklist ในไฟล์นั้น), Checks เขียว, ดูภาพ `screens` ทุกขนาด
- ใน PR เขียนภาษาไทยให้เจ้าของร้านอ่านได้: มีอะไรใหม่, ต้องรัน SQL ไหม, ต้องลง APK ใหม่ไหม, สิ่งที่ต้องลองบนมือถือจริง (กล้อง เครื่องพิมพ์ เน็ตหลุด ค่าใน dashboard)
- ทุกครั้งที่ schema เปลี่ยน ให้เตรียมคู่มือภาษาไทยสั้น ๆ สำหรับเจ้าของ (ตัวอย่าง `stock-web/v11/README-th.md`)

### การคุยกับเจ้าของ

- สื่อสารภาษาไทย ส่งภาพหน้าจอประกอบ
- งานใหญ่เสนอแผนก่อน รออนุมัติแล้วค่อยเขียนโค้ด
- SQL ที่แก้ฐานข้อมูลจริง ให้เจ้าของหรือผู้ดูแลที่ตกลงกันเป็นคนกด Run และสำรองก่อนทุกครั้ง

## Checklist วันส่งมอบ

ทำตามลำดับ ติ๊กทีละข้อเมื่อเสร็จ

**Rene ทำก่อนส่งมอบ**

- [ ] ตัดสินใจว่าจะเชิญเป็นสมาชิก หรือโอนความเป็นเจ้าของขาด และเขียนข้อตกลง (ความเป็นเจ้าของโค้ด license ค่าบริการ PDPA)
- [ ] สำรองฐานข้อมูลจริง 1 ชุด (`pg_dump`) เก็บไว้เอง
- [ ] ย้าย keystore + รหัสไป password manager แล้วแชร์ให้ developer ทางนั้น
- [ ] เชิญ developer เข้า GitHub repo, Supabase org, Vercel (team), Cloudflare
- [ ] ส่งลิงก์เอกสารนี้ + ไฟล์ `docs/HANDOFF.md` ในรีโป

**Developer ทำในสัปดาห์แรก**

- [ ] clone รีโป ติดตั้งตามหัวข้อ local setup และรัน `supabase/tests/run.sh` ผ่าน
- [ ] สร้าง Supabase project dev แยก เปิดเว็บและแอปต่อกับ dev ได้
- [ ] เปิด PR เล็ก ๆ 1 อัน (เช่น แก้ `README.md`) ให้ Checks เขียว และ Vercel preview ขึ้น
- [ ] กด build APK ผ่าน workflow\_dispatch แล้วติดตั้งทับแอปเดิมบนมือถือทดสอบได้ (ยืนยันว่า signing ถูก)
- [ ] ตั้ง backup อัตโนมัติและทดสอบ restore ลง project dev
- [ ] แก้ CAPTCHA และยืนยันกับ Rene ว่าล็อกอินทุกเครื่องได้

**หลังส่งมอบเสร็จ**

- [ ] rotate Supabase secret key, รหัสฐานข้อมูล, Turnstile secret และรหัสผ่านที่แชร์กันระหว่างส่งมอบ
- [ ] ถอดสิทธิ์คนที่ไม่ได้ดูแลแล้วออกจากทุกบริการ
