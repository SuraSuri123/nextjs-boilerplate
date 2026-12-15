# คู่มือระบบ stock&sales สำหรับ Developer (ติดตั้งเองตั้งแต่ศูนย์)

ฉบับวันที่ 15 ธ.ค. 2026

## สรุป

ระบบนี้คือ POS ขายหน้าร้านและจัดการสต็อกสำหรับร้านของชำไทยขนาดเล็ก (หลายสาขาได้) มี 3 ส่วนที่ใช้ฐานข้อมูลเดียวกัน: เว็บหลังร้าน (Next.js), แอป Android หน้าร้าน (Flutter) และฐานข้อมูล Supabase (Postgres) ที่เก็บกฎธุรกิจทั้งหมดไว้ในฟังก์ชัน SQL

สิ่งที่ได้รับเป็นซอร์สโค้ดเปล่า ไม่ผูกกับบัญชีหรือเซิร์ฟเวอร์ของผู้พัฒนาเดิม:

1. **ไม่มี** ประวัติ git, ข้อมูลร้าน, บัญชีผู้ใช้, รหัสผ่าน, signing key หรือ URL/key ของ Supabase เดิม ค่าที่ต้องใส่เองเป็น placeholder ทั้งหมด (`YOUR-...`)
2. **ต้องสมัครและตั้งค่าเอง**: GitHub repo, Supabase project, โฮสต์เว็บ (แนะนำ Vercel) + โดเมน, Cloudflare Turnstile (ถ้าต้องการกันบอท), Android signing key ของตัวเอง
3. ทำตามหัวข้อ "ติดตั้งตั้งแต่ศูนย์" ทีละขั้นแล้วจะได้ระบบที่ใช้งานได้ครบ ร้านเริ่มจากข้อมูลว่าง
4. ไม่มีความช่วยเหลือหรือบริการต่อเนื่องจากผู้พัฒนาเดิม เอกสารนี้ + `AGENTS.md` + เทสต์ในโค้ดคือแหล่งความรู้ทั้งหมด

## ภาพรวมระบบและสถาปัตยกรรม

```mermaid
flowchart TB
  GH["GitHub<br/>โค้ด + Actions (CI, build APK)<br/>APK แจกที่ Releases"]
  WEB["เว็บหลังร้าน<br/>Next.js 16 (เช่น Vercel)<br/>เจ้าของร้านเท่านั้น"]
  APP["แอปหน้าร้าน<br/>Flutter Android<br/>พนักงาน ขายออฟไลน์ได้"]
  GH -- deploy --> WEB
  GH -- APK --> APP
  subgraph SB["Supabase project ของคุณ"]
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
| FR-14 | ติดตั้ง APK จากลิงก์ GitHub Release ล่าสุด และอัปเดตทับได้โดยไม่ต้องถอนแอป (เซ็นด้วย key เดิมเสมอ) | app |

## Non-functional requirements

เจ้าของร้านให้ความสำคัญ 3 อย่างเรียงตามนี้: เร็ว แม่นยำ เบา งานใหม่ทุกชิ้นต้องผ่านข้อกำหนดด้านล่าง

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
| NFR-10 | ค่าใช้จ่าย | เริ่มใน free tier ได้ (Supabase Free, GitHub Free) ร้านจริงดูหัวข้อ "บริการที่ต้องสมัครเอง" ห้ามเพิ่มบริการที่มีค่ารายเดือนโดยไม่จำเป็น |

## Tech stack และเวอร์ชัน

เวอร์ชันตามซอร์สชุดนี้ (15 ธ.ค. 2026) อัปเกรดได้แต่ต้องให้ CI ผ่านทั้งหมดก่อน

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

## ติดตั้งตั้งแต่ศูนย์

ทำตามลำดับ 1 ถึง 8 ใช้เวลาราวครึ่งวัน สิ่งที่ต้องมีในเครื่อง: Node 22, Flutter 3.50.2, Java 21, Android SDK (ถ้าจะ build APK ในเครื่อง), Postgres 16 (`psql`, สำหรับรันเทสต์)

### 1. ตั้งชื่อและตัวตนของแอป

ทำก่อนอย่างอื่น เพราะเปลี่ยนทีหลังแล้วเครื่องที่ลงแอปไปแล้วต้องถอนลงใหม่

- `mobile/android/app/build.gradle.kts`: เปลี่ยน `applicationId` (และ `namespace` ถ้าต้องการ) จาก `com.stocksales.stock_app` เป็นชื่อโดเมนของคุณกลับด้าน เช่น `com.yourshop.pos` ถ้าเปลี่ยน `namespace` ต้องย้ายโฟลเดอร์ `mobile/android/app/src/main/kotlin/...` และแก้บรรทัด `package` ใน `MainActivity.kt` ให้ตรง
- ชื่อแอปที่แสดงบนมือถือ: `android:label` ใน `mobile/android/app/src/main/AndroidManifest.xml`
- ชื่อเว็บ: `metadata` ใน `app/layout.tsx`
- ไอคอนแอป: `mobile/android/app/src/main/res/mipmap-*`

### 2. GitHub repo

1. สร้าง repo ใหม่ของคุณ (แนะนำ private) แล้ว `git init`, `git add -A`, `git commit`, `git push` ซอร์สชุดนี้ขึ้นไป
2. Settings → Actions: เปิดใช้ Actions (repo private ได้ Actions ฟรีราว 2,000 นาที/เดือน ใช้ราว 13 นาทีต่อ push)

### 3. Supabase project

1. สร้าง project ใหม่ที่ [supabase.com](https://supabase.com) เลือก region ใกล้ไทย (เช่น Singapore)
2. SQL Editor → วางไฟล์ `supabase/schema.sql` ทั้งไฟล์ → Run (ไฟล์เดียวจบ ไม่ต้องรันเวอร์ชันเก่าไล่ลำดับ รันซ้ำได้)
3. Authentication → Sign In / Providers → Email: **ปิด** "Allow new users to sign up" และปิด "Confirm email"
4. Authentication → Users → Add user → ใส่อีเมลและรหัสผ่านของเจ้าของร้าน (เลือก Auto Confirm) คนแรกที่ล็อกอินเว็บจะได้เป็นเจ้าของร้านอัตโนมัติ (`claim_owner()`) จึงต้องให้เจ้าของจริงล็อกอินก่อนคนอื่น
5. Project Settings → API Keys: จด Project URL และ publishable key (ใช้ในเว็บและแอป) ห้ามใช้ secret key ในเว็บหรือแอป
6. Edge Functions → Deploy a new function → ชื่อ `admin-users` (ต้องชื่อนี้) → วางโค้ด `supabase/functions/admin-users/index.ts` → **ปิด** Verify JWT → Deploy หรือใช้ CLI: `supabase functions deploy admin-users --no-verify-jwt`
7. Edge Functions → Secrets: ตั้ง `ALLOWED_ORIGINS` = URL เว็บของคุณ เช่น `https://pos.yourshop.com` (หลายค่าคั่นด้วย comma, ใส่ `http://localhost:3000` เพิ่มตอนพัฒนา) ถ้าไม่ตั้ง การเพิ่มพนักงานจากเว็บจะถูกปฏิเสธ

### 4. เว็บบน Vercel + โดเมน

1. Vercel → Add New Project → Import repo ของคุณ (framework Next.js ตรวจเจอเอง)
2. Environment Variables (ทั้ง Production และ Preview): `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY` (publishable key), `NEXT_PUBLIC_TURNSTILE_SITE_KEY` (เว้นว่างได้ถ้ายังไม่ใช้ CAPTCHA)
3. Deploy แล้ว Settings → Domains → เพิ่มโดเมนของคุณและตั้ง DNS ตามที่ Vercel บอก
4. กลับไปแก้ `ALLOWED_ORIGINS` ใน Supabase ให้ตรงโดเมนจริง
5. Vercel Hobby (ฟรี) ห้ามใช้เชิงพาณิชย์ตามเงื่อนไขของ Vercel ร้านค้าจริงควรใช้แผน Pro หรือโฮสต์อื่นที่รัน Next.js 16 ได้

### 5. Cloudflare Turnstile (ไม่บังคับ แนะนำ)

1. Cloudflare → Turnstile → Add widget → hostname = โดเมนเว็บของคุณ → ได้ site key และ secret key
2. ใส่ site key ใน Vercel (`NEXT_PUBLIC_TURNSTILE_SITE_KEY`) แล้ว redeploy
3. ใส่ `CAPTCHA_URL` = `https://<โดเมนของคุณ>/captcha` ใน `mobile/supabase.json` แล้ว build APK ใหม่ ติดตั้งให้ทุกเครื่องก่อน
4. ค่อยเปิด Supabase → Authentication → Attack Protection → CAPTCHA: provider = **Turnstile** + secret key ของ widget เดียวกัน ถ้าเปิดก่อนแอปทุกเครื่องอัปเดต ล็อกอินจะล้มด้วย `captcha_failed`

### 6. Android signing key ของคุณเอง

สร้างครั้งเดียวและเก็บไว้ตลอดอายุแอป ถ้าหาย เครื่องที่ลงแอปไปแล้วอัปเดตทับไม่ได้ ต้องถอนลงใหม่ (บิลออฟไลน์ที่ยังไม่ซิงค์จะหาย)

```
keytool -genkeypair -v -keystore release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias stockapp
base64 -w0 release.jks > release.jks.b64
```

- เก็บ `release.jks` + รหัสผ่านใน password manager และสำรองไว้อีกที่ ห้าม commit (`.gitignore` กันไว้แล้ว)
- GitHub repo → Settings → Secrets and variables → Actions → New repository secret: `ANDROID_KEYSTORE_BASE64` (เนื้อหา `release.jks.b64`), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (`stockapp`), `ANDROID_KEY_PASSWORD`

### 7. ค่า Supabase ในแอป

แก้ `mobile/supabase.json` (หรือตั้ง repo variables `SUPABASE_URL`, `SUPABASE_KEY` ใน GitHub ซึ่งจะทับค่าในไฟล์ตอน build):

```
{
  "SUPABASE_URL": "https://<project-ref>.supabase.co",
  "SUPABASE_KEY": "<publishable key>",
  "CAPTCHA_URL": ""
}
```

publishable key เป็นค่าสาธารณะ (ฝังใน APK และเว็บอยู่แล้ว) commit ได้ ความปลอดภัยจริงอยู่ที่ RLS และการเช็กสิทธิ์ในฟังก์ชัน SQL

### 8. Build APK และเปิดร้าน

1. push เข้า `main` หรือ Actions → Android APK → Run workflow
2. build ที่เซ็นด้วย key ของคุณจะถูก publish เป็น GitHub Release `apk-<เลข run>` ลิงก์ดาวน์โหลดถาวร: `https://github.com/<owner>/<repo>/releases/latest/download/stock-app.apk` (repo private ต้องล็อกอิน GitHub ถึงโหลดได้ ถ้าจะแจกให้เครื่องร้านโดยไม่ล็อกอิน ให้โฮสต์ไฟล์ APK ที่อื่น เช่น Supabase Storage หรือเว็บของคุณ)
3. ล็อกอินเว็บด้วยบัญชีเจ้าของ → หน้า สาขา: สาขาหลักถูกสร้างไว้แล้ว กด ตั้งค่า ใส่ชื่อร้าน ข้อมูลภาษี หัวใบเสร็จ → เพิ่มสินค้า → เพิ่มพนักงาน (username + PIN) ที่หน้า ผู้ใช้
4. ลงแอปในเครื่องร้าน ล็อกอินด้วย username + PIN ของพนักงาน เปิดออนไลน์ 1 ครั้งก่อนใช้งานออฟไลน์

### เครื่องพัฒนา (local)

ใช้ Supabase project แยกสำหรับ dev ห้ามทดสอบกับฐานข้อมูลจริงของร้าน

```
cp .env.example .env.local        # ใส่ URL + publishable key ของ project dev
npm install
npm run dev                       # http://localhost:3000
npm run lint && npx next build

cd mobile
flutter pub get
flutter analyze && flutter test
flutter run --dart-define-from-file=supabase.dev.json   # สำเนา supabase.json ที่ชี้ project dev (อย่า commit)
```

### เทสต์ฐานข้อมูล (ต้องผ่านก่อนทุก merge)

```
export PGHOST=localhost PGPORT=5432 PGUSER=postgres PGPASSWORD=postgres
supabase/tests/run.sh                          # ติดตั้งใหม่ (รัน schema 2 รอบ)
supabase/tests/run.sh path/to/old-schema.sql   # อัปเกรดจาก schema เวอร์ชันก่อนของคุณ
```

`00_platform.sql` จำลอง role/schema ของ Supabase (anon, authenticated, service\_role, auth.uid()) จึงรันบน Postgres ธรรมดาได้ มีราว 320 เทสต์ เก็บสำเนา `schema.sql` ที่ใช้งานจริงทุกเวอร์ชันไว้ เพื่อใช้เทสต์การอัปเกรด

### ดูหน้าจอโดยไม่ใช้ Supabase จริง

`tests/mock/server.mjs` เป็นตัวแทน Supabase Auth + PostgREST บน Postgres ในเครื่อง (รหัสทุกคน 123456) ขั้นตอนเต็มดูได้จาก job `screens` ใน `.github/workflows/checks.yml`: สร้าง DB `screens` + `02_seed.sql` + `tests/screens/demo.sql` → รัน mock ที่พอร์ต 54321 → `next build && next start` (dev mode ใช้ไม่ได้เพราะ CSP) → `flutter build web` → `node tests/screens/shoot.mjs` ถ่ายภาพ 6 ขนาด

## Env vars และ secrets

ค่าที่เป็น public อยู่ในโค้ดได้ ค่าที่เป็น secret ห้ามอยู่ในโค้ด เอกสาร แชท หรืออีเมล ทุกค่าเป็นของคุณเองทั้งหมด

| ชื่อ | ประเภท | ตั้งที่ | ใช้ทำอะไร |
| --- | --- | --- | --- |
| `NEXT_PUBLIC_SUPABASE_URL` | public | Vercel env, `.env.local` | URL ของ Supabase |
| `NEXT_PUBLIC_SUPABASE_ANON_KEY` | public | Vercel env, `.env.local` | publishable key (ไม่ใช่ secret key) |
| `NEXT_PUBLIC_TURNSTILE_SITE_KEY` | public | Vercel env | site key ของ Turnstile (ว่าง = ไม่เช็กบอท) |
| `SUPABASE_URL`, `SUPABASE_KEY`, `CAPTCHA_URL` | public | `mobile/supabase.json` หรือ GitHub repo variables `SUPABASE_URL`/`SUPABASE_KEY` | ค่าที่ฝังใน APK |
| `ANDROID_KEYSTORE_BASE64` | **secret** | GitHub repo secrets | keystore ที่เซ็น APK (base64) |
| `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_PASSWORD` | **secret** | GitHub repo secrets | รหัส keystore และ key |
| `ANDROID_KEY_ALIAS` | secret | GitHub repo secrets | alias ของ key |
| Supabase secret / service\_role key | **secret** | Supabase ใส่ให้ Edge Function อัตโนมัติ | สร้าง/แก้บัญชีพนักงาน ห้ามอยู่ในเว็บหรือแอปเด็ดขาด |
| `ALLOWED_ORIGINS` | config | Supabase → Edge Functions → Secrets | origin ที่เรียก `admin-users` ได้ (บังคับตั้ง) |
| Turnstile secret key | **secret** | Supabase → Authentication → Attack Protection | ตรวจ CAPTCHA ฝั่ง server |
| รหัสผ่านฐานข้อมูล Postgres | **secret** | Supabase → Database settings | `pg_dump` สำรองข้อมูล |

ถ้า APK ถูก build โดยไม่มี 4 secret ของ Android จะได้ APK เซ็นด้วย debug key ซึ่งอัปเดตทับไม่ได้และจะไม่ถูก publish

## Database schema และลำดับ migration

ระบบไม่มีไฟล์ migration แยก ทั้งฐานข้อมูลคือไฟล์เดียว `supabase/schema.sql` (ราว 3,200 บรรทัด) ที่รันซ้ำได้ การอัปเดตทุกครั้งคือวางไฟล์เวอร์ชันใหม่ทั้งไฟล์ใน SQL Editor แล้วกด Run ติดตั้งใหม่ใช้ไฟล์ปัจจุบัน (v11b) ไฟล์เดียวพอ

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

บรรทัดหัวไฟล์ `schema.sql` อธิบายแต่ละเวอร์ชัน เวอร์ชันถัดไปของคุณคือ v12

| เวอร์ชัน | เพิ่มอะไร |
| --- | --- |
| v11b | สาขาย่อยเห็นเฉพาะสินค้าที่ได้รับ (`private.carried`) |
| v11 | โอนสต็อกหลัก → ย่อย (`transfer_stock`) สถิติสาขาใน `branch_summary` |
| v10 | หลายสาขา ราคา/สต็อกต่อสาขา |
| v9 | คืนเงินบางรายการ บาร์โค้ด track\_stock หน้าตา tile |
| v8 | VAT ใบกำกับภาษี เครื่อง POS |
| v7 | กะ บิลออฟไลน์ แก้ rate limiter (read-only transaction, service\_role) |
| v6 | ใบเสร็จ `checkout_sale` จ่ายผสม |
| v5 | Auth, staff, RLS, RPC-only, rate limit, `store_id` |
| v4 | รูปสินค้า ยอดขายรายสินค้า |
| v1-v3 | สต็อก ขาย สรุปพื้นฐาน |

### กฎการแก้ schema

1. แก้ที่ `supabase/schema.sql` เท่านั้น เพิ่มบรรทัด `v12: ...` ในหัวไฟล์
2. ทุกคำสั่งต้องรันซ้ำได้บนฐานที่มีข้อมูลจริง: `if not exists`, `create or replace`, backfill ก่อนตั้ง `not null` หรือ constraint
3. ตารางใหม่: เปิด RLS ไม่ grant ตรง ฟังก์ชันใหม่: `security definer`, เช็ก `private.need(...)` และ `store_id`, `grant execute` เฉพาะ role ที่ต้องใช้ ฟังก์ชัน `stable` ห้ามเขียน (PostgREST รันแบบ read-only)
4. เพิ่มเทสต์ใน `supabase/tests/` รวมเคสคนไม่มีสิทธิ์ถูกปฏิเสธ รัน `run.sh` แบบใหม่และแบบอัปเกรดจากเวอร์ชันก่อน
5. ลำดับปล่อยจริง: สำรองฐานข้อมูล → merge PR → รัน schema.sql บนฐานจริงทันที (เว็บ deploy อัตโนมัติตอน merge) → รีดีพลอย Edge Function ถ้าแก้ → แจ้งให้อัปเดต APK ถ้าแอปเปลี่ยน

ตัวเลือกในอนาคต: ย้ายไปใช้ Supabase CLI migrations (`supabase/migrations/`) เพื่อรันอัตโนมัติจาก CI ได้ โดยเริ่มจาก baseline = schema.sql ปัจจุบัน

## Deployment

หลังติดตั้งครั้งแรก การปล่อยเวอร์ชันใหม่มี 4 ส่วน เว็บและ APK อัตโนมัติ ฐานข้อมูลและ Edge Function ทำด้วยมือ

| ส่วน | วิธีปล่อย | หมายเหตุ |
| --- | --- | --- |
| เว็บ | Vercel ต่อกับ GitHub: merge เข้า `main` = production, PR = preview | ตั้ง env 3 ตัวทั้ง Production และ Preview |
| ฐานข้อมูล | วาง `supabase/schema.sql` ใน SQL Editor → Run ทันทีหลัง merge | สำรองก่อนทุกครั้ง (`pg_dump` หรือ Backups ของแผน Pro) |
| Edge Function | deploy `admin-users` ใหม่เมื่อไฟล์เปลี่ยน | ปิด Verify JWT ทุกครั้ง |
| APK | `android.yml`: push ที่แก้ `mobile/**` บน `main` → analyze + test + build + เซ็น → GitHub Release `apk-<run>` เป็น latest | build เองได้ด้วย Run workflow, PR build ไม่ publish |

versionCode ของ APK = เลข run ของ Actions จึงเพิ่มขึ้นเสมอ

### CI ทุก PR (`checks.yml`)

- `database`: รัน `supabase/tests/run.sh` แบบติดตั้งใหม่ (เพิ่มแบบอัปเกรดได้เมื่อมี schema เวอร์ชันก่อนเก็บไว้)
- `web`: lint + `next build`
- `screens`: ถ่ายภาพเว็บและแอป 6 ขนาด ได้เป็น artifact `screens` (เก็บ 14 วัน)

### แผนหนีไฟเมื่อปล่อยพัง

- เว็บ: Vercel → Deployments → เลือกตัวก่อน → Promote/Rollback
- ฐานข้อมูล: รัน schema.sql เวอร์ชันก่อนไม่ลบสิ่งที่เพิ่มมา ต้องเขียน SQL ย้อนกลับเองหรือ restore backup
- APK: revert โค้ดใน main แล้วให้ CI build ใหม่ (APK ตัวเก่ามีเลขต่ำกว่า ติดตั้งทับตัวใหม่ไม่ได้)

## บริการที่ต้องสมัครเอง

ทุกบริการเปิดในชื่อของผู้รับช่วง (หรือของร้าน) ไม่มีบัญชีใดเชื่อมกับผู้พัฒนาเดิม

| บริการ | ใช้ทำอะไร | แผนที่พอ | หมายเหตุ |
| --- | --- | --- | --- |
| GitHub | เก็บโค้ด, CI, build APK, แจก APK | Free (private repo มี Actions ~2,000 นาที/เดือน) | ใช้ร่วมกับ Vercel |
| Supabase | ฐานข้อมูล, Auth, Storage รูปสินค้า, Edge Function | Free เริ่มได้ ร้านจริงแนะนำ Pro (backup รายวัน, project ไม่ถูก pause เมื่อไม่มีคนใช้ 7 วัน) | region Singapore |
| Vercel (หรือโฮสต์ Next.js อื่น) | เว็บหลังร้าน | Pro สำหรับใช้เชิงพาณิชย์ | ต้องรองรับ Next.js 16 |
| ผู้ให้บริการโดเมน | โดเมนเว็บ | — | ตั้ง DNS ตาม Vercel |
| Cloudflare | Turnstile CAPTCHA | Free | ไม่บังคับ |
| Password manager | เก็บ keystore และรหัสต่าง ๆ | — | สำรองไว้นอกเครื่องอย่างน้อย 1 ที่ |

ค่าธรรมเนียมและเงื่อนไขแผนเปลี่ยนได้ ตรวจที่เว็บผู้ให้บริการก่อนสมัคร

## ปัญหาที่รู้อยู่และงานค้าง

รายการในโค้ดที่ยังไม่เสร็จหรือมีข้อจำกัด เรียงจากสำคัญมากไปน้อย

| เรื่อง | สถานะ | ต้องทำ |
| --- | --- | --- |
| ยังไม่มีระบบสำรองข้อมูลอัตโนมัติ | ไม่มีในโค้ด | ตั้ง `pg_dump` ตามเวลา (เช่น GitHub Actions เก็บไฟล์เข้ารหัส) หรือใช้ Supabase Pro และทดสอบ restore อย่างน้อย 1 ครั้งก่อนเปิดร้าน |
| เลขใบกำกับภาษีอย่างย่ออาจข้าม | เมื่อบิลถูกปฏิเสธหลังใช้เลขไปแล้ว | ต้องแก้ก่อนเปิดสวิตช์ใบกำกับอย่างย่อ (กรมสรรพากรต้องการเลขต่อเนื่อง) |
| ใบกำกับภาษีอย่างย่อต้องได้รับอนุมัติ | สวิตช์ tax invoice ปิดเป็นค่าเริ่มต้น พิมพ์ใบเสร็จรับเงิน | เมื่อร้านได้เลขเครื่อง POS จากกรมสรรพากร: ลงทะเบียนเครื่องในเว็บ เปิดสวิตช์ ตรวจรูปแบบกับนักบัญชี |
| ล็อกอินผิดซ้ำไม่ล็อก PIN | ยังไม่ทำ มีแค่ rate limit ของ Supabase Auth และของระบบ | เพิ่ม PIN lockout หรือเปิด CAPTCHA |
| CAPTCHA ตั้งผิดแล้วล็อกอินไม่ได้ทุกเครื่อง | เคยเกิด: provider ไม่ใช่ Turnstile หรือ secret คนละ widget | ทำตามขั้นที่ 5 ตามลำดับ ทดสอบทั้งเว็บและแอป |
| แอปไม่มีตัวเลือกสาขาในหน้าสต็อก | พนักงานสาขาหลักรับเข้าได้เฉพาะสาขาตัวเอง โอนสต็อกทำได้เฉพาะในเว็บ | เพิ่มถ้าร้านต้องการ |
| เปอร์เซ็นต์ 7/30 วันในหน้าภาพรวม | เทียบวันนี้ที่ยังไม่จบกับวันเต็ม | แก้สูตรให้เทียบช่วงเวลาเดียวกัน |
| เปิด track_stock กลับ | จำนวนเก่าค้างอยู่ | บังคับนับสต็อกหรือเตือน |
| กล้องสแกนบาร์โค้ด | ML Kit แบบ unbundled ต้องมี Google Play services และเน็ตตอนใช้ครั้งแรก | ทดสอบบนเครื่องจริงของร้าน |
| `README.md` | เนื้อหาบางส่วนเก่า (เขียนตอนยังไม่มีล็อกอินและใบเสร็จ) | ใช้เอกสารนี้แทน แล้วเขียน README ใหม่ |

บทเรียนจากการพัฒนาที่ผ่านมา (อย่าให้เกิดซ้ำ):

- PostgREST รันฟังก์ชัน `stable` แบบ read-only ตัว rate limiter (`private.check_request`) จึงต้องข้ามเมื่อ `transaction_read_only` เปิด และต้อง grant ให้ `service_role` ด้วย ไม่งั้นล็อกอินและเพิ่มพนักงานพัง (โค้ดปัจจุบันแก้แล้ว อย่าถอดออก)
- Edge Function ต้องชื่อ `admin-users` และปิด Verify JWT ไม่งั้นเพิ่มพนักงานไม่ได้
- ดู error จริงจาก Supabase → Logs (postgres\_logs, auth\_logs) ไม่ใช่จากข้อความที่แอปแสดง
- PR ซ้อนกัน (stacked) เคยถูก merge เข้า branch ผิด: ให้ทุก PR ชี้ `main`

## Roadmap

เป้าหมายระยะยาวคือ POS ระดับเดียวกับแอป POS เชิงพาณิชย์ แต่หน้าตาและชื่อเป็นของตัวเอง (ห้ามลอกแอปอื่น) ลำดับด้านล่างมาจากแผนเดิม ตัดขั้นที่เสร็จแล้วออก ปรับตามความต้องการของร้านที่ใช้จริง

เสร็จแล้ว: auth + ความปลอดภัย, แยกเว็บหลังร้าน/แอปหน้าร้าน, หน้า POS + ใบเสร็จ, ออฟไลน์ + กะ, CI + reviewer, ทุกขนาดจอ, VAT, คืนเงิน, dark mode, บาร์โค้ด, กราฟ, หลายสาขา + โอนสต็อก

ที่เหลือ:

1. **ปิดงานค้าง** ในหัวข้อก่อนหน้า (CAPTCHA, backup, เลขใบกำกับข้าม, PIN lockout)
2. **สินค้าขั้นสูง**: ตัวเลือก (variants), modifiers, สินค้าชุด (composite), นำเข้า/ส่งออก CSV
3. **การขายเต็มรูปแบบ**: ส่วนลดสำเร็จรูป, พักบิล, PromptPay QR, PIN ผู้จัดการอนุมัติ, ใบลดหนี้ (credit note) เมื่อคืนเงินบิลที่มีใบกำกับ (ตรวจว่ามีแล้วหรือยัง)
4. **เครื่องพิมพ์และลิ้นชัก**: Bluetooth ESC/POS 58mm พิมพ์เป็นรูปเพื่อภาษาไทย (เลือกรุ่นเครื่องกับร้าน)
5. **สมาชิกและแต้ม**: ค่าเริ่มต้น 25 บาท = 1 แต้ม, 10 แต้ม = 1 บาท, แลกแต้มเฉพาะออนไลน์
6. **สต็อกขั้นสูง**: ผู้ขาย (suppliers), ใบสั่งซื้อ (PO), นับสต็อกทั้งร้าน
7. **พนักงาน**: ลงเวลาเข้าออกงาน
8. **รายงานเพิ่ม**: ตามพนักงาน ตามช่วงเวลา ส่งออกไฟล์
9. **แจ้งเตือนและสำรองข้อมูล**: สรุปรายวัน/สัปดาห์/เดือนเป็น local notification เปิดปิดได้
10. **หลายร้าน (multi-store service)**: ใช้ `store_id` ที่เตรียมไว้แล้ว เปิดให้ร้านอื่นใช้ฐานเดียวกัน

ไม่ต้องทำ: ฟีเจอร์ร้านอาหาร (ร้านเป็นร้านของชำ) ทางเลือกระยะยาว: API เขียนด้วย Rust แทนการเรียก Supabase ตรง (จุดเปลี่ยนคือ `lib/api.ts` และ `mobile/lib/api.dart` เท่านั้น)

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
- ทุกครั้งที่ schema เปลี่ยน ให้เตรียมคู่มือภาษาไทยสั้น ๆ สำหรับเจ้าของ บอกว่าต้องรัน SQL ไหม ต้องลง APK ใหม่ไหม และต้องลองอะไรบนเครื่องจริง

### การคุยกับเจ้าของ

- สื่อสารภาษาไทย ส่งภาพหน้าจอประกอบ
- งานใหญ่เสนอแผนก่อน รออนุมัติแล้วค่อยเขียนโค้ด
- SQL ที่แก้ฐานข้อมูลจริง ให้เจ้าของหรือผู้ดูแลที่ตกลงกันเป็นคนกด Run และสำรองก่อนทุกครั้ง

## Checklist ติดตั้งและเปิดใช้งาน

ทำตามลำดับ ติ๊กทีละข้อเมื่อเสร็จ

**ตั้งค่า**

- [ ] เปลี่ยน applicationId ชื่อแอป ชื่อเว็บ ไอคอน (ขั้นที่ 1)
- [ ] สร้าง GitHub repo ของตัวเองแล้ว push ซอร์ส
- [ ] สร้าง Supabase project, รัน `schema.sql`, ปิด sign-ups, สร้างบัญชีเจ้าของ
- [ ] deploy Edge Function `admin-users` (ปิด Verify JWT) และตั้ง `ALLOWED_ORIGINS`
- [ ] ตั้ง Vercel + env 3 ตัว + โดเมน
- [ ] สร้าง signing key ของตัวเอง เก็บใน password manager ใส่ 4 secret ใน GitHub
- [ ] แก้ `mobile/supabase.json` แล้ว build APK ที่เซ็นแล้ว

**ทดสอบก่อนเปิดร้าน**

- [ ] `supabase/tests/run.sh` ผ่าน และ Checks ใน GitHub เขียว
- [ ] เจ้าของล็อกอินเว็บได้ และกลายเป็น owner
- [ ] เพิ่มพนักงาน 1 คน แล้วล็อกอินแอปด้วย username + PIN ได้
- [ ] ขาย 1 บิลออนไลน์ และ 1 บิลตอนปิดเน็ต แล้วเปิดเน็ตดูว่าซิงค์ครั้งเดียว
- [ ] คืนเงิน 1 รายการ ดูสต็อกและยอดในสรุปรายวัน
- [ ] ติดตั้ง APK เวอร์ชันถัดไปทับของเดิมได้ (ยืนยันว่า signing ถูก)
- [ ] ตั้งสำรองข้อมูลและทดสอบ restore ลง project dev

**ถ้าจะเปิด CAPTCHA**

- [ ] ทุกเครื่องลง APK ที่มี `CAPTCHA_URL` แล้ว จึงเปิด CAPTCHA ใน Supabase และทดสอบล็อกอินทั้งเว็บและแอป
