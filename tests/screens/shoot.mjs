// Screenshots of the website and the app at several screen sizes, against the
// local Supabase stand-in (tests/mock). Fails if any database call fails or a
// page throws; reports pages wider than the screen as warnings.
//   WEB_URL=http://127.0.0.1:3005 APP_URL=http://127.0.0.1:8099 node tests/screens/shoot.mjs out/
import { chromium } from 'playwright';
import { mkdirSync, writeFileSync } from 'node:fs';

const out = process.argv[2] || 'screens';
const WEB = process.env.WEB_URL;
const APP = process.env.APP_URL;
const API = process.env.API_URL || 'http://127.0.0.1:54321';
const OWNER = '00000000-0000-0000-0000-00000000000a';

const SIZES = [
  { name: 'phone-small', width: 360, height: 740 },
  { name: 'phone', width: 412, height: 915 },
  { name: 'phone-landscape', width: 740, height: 360 },
  { name: 'tablet', width: 768, height: 1024 },
  { name: 'tablet-landscape', width: 1024, height: 768 },
  { name: 'desktop', width: 1280, height: 800 },
];
const WEB_PAGES = ['/stock', '/stock/moves', '/stock/buy', '/stock/report', '/summary', '/users', '/branches', '/branches/prices'];

const problems = [];
const warnings = [];
mkdirSync(out, { recursive: true });
const browser = await chromium.launch(process.env.CHROME ? { executablePath: process.env.CHROME } : {});

function watch(page, where) {
  page.on('response', (r) => {
    if (r.url().startsWith(API) && r.status() >= 400 && !r.url().includes('/storage/')) {
      problems.push(`${where}: ${r.status()} ${new URL(r.url()).pathname}`);
    }
  });
  page.on('requestfailed', (r) => {
    // Leaving a page cancels its calls (ERR_ABORTED); photos are not checked.
    if (!r.url().startsWith(API) || r.url().includes('/storage/') || page.offline) return;
    if ((r.failure()?.errorText ?? '').includes('ERR_ABORTED')) return;
    problems.push(`${where}: no answer from ${new URL(r.url()).pathname}`);
  });
  page.on('pageerror', (e) => problems.push(`${where}: page error ${e.message}`));
  // A screen that never reached the database (say, stuck on sign-in) is a failure too.
  let answered = 0;
  page.on('response', (r) => {
    if (r.url().startsWith(API) && r.url().includes('/rpc/my_profile') && r.status() < 400) answered++;
  });
  return () => {
    if (!answered) problems.push(`${where}: never loaded the signed-in profile`);
  };
}

if (WEB) {
  for (const size of SIZES) {
    const ctx = await browser.newContext({ viewport: { width: size.width, height: size.height } });
    const page = await ctx.newPage();
    const reached = watch(page, `web ${size.name}`);
    // Cloudflare's check only works on the real site: a stand-in widget
    // that passes at once, so sign-in can go ahead here.
    await ctx.route('https://challenges.cloudflare.com/**', (route) =>
      route.fulfill({
        contentType: 'application/javascript',
        body: `window.turnstile = {
          render(el, o) { el.textContent = 'CAPTCHA (stand-in)'; setTimeout(() => o.callback('test-token'), 50); return 'w1'; },
          reset() {},
        };`,
      }),
    );
    await page.goto(`${WEB}/login`);
    const button = page.locator('form button');
    await button.and(page.locator(':enabled')).waitFor({ timeout: 15000 });
    if (size.name === 'phone') await page.screenshot({ path: `${out}/web-${size.name}-login.png` });
    const inputs = page.locator('input');
    await inputs.nth(0).fill('rene@example.com');
    await inputs.nth(1).fill('123456');
    await button.click();
    await page.waitForURL((u) => !u.pathname.startsWith('/login'), { timeout: 15000 });
    for (const path of WEB_PAGES) {
      await page.goto(WEB + path);
      await page.waitForLoadState('networkidle');
      await page.waitForTimeout(500);
      const slug = path.replaceAll('/', '-').replace(/^-/, '');
      await page.screenshot({ path: `${out}/web-${size.name}-${slug}.png`, fullPage: true });
      const wide = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
      if (wide > 1) warnings.push(`web ${size.name} ${path}: ${wide}px wider than the screen`);
    }
    // VAT (v8): the month's output tax, and a full tax invoice ready to print.
    await page.goto(WEB + '/summary');
    await page.waitForLoadState('networkidle');
    await page.getByRole('button', { name: 'พิมพ์ใบกำกับภาษี' }).first().click();
    await page.waitForTimeout(300);
    await page.screenshot({ path: `${out}/web-${size.name}-tax-invoice.png` });
    await page.getByRole('button', { name: 'ปิด' }).first().click();
    await page.getByRole('button', { name: 'ภาษีขาย' }).click();
    await page.waitForLoadState('networkidle');
    await page.waitForTimeout(300);
    await page.screenshot({ path: `${out}/web-${size.name}-summary-vat.png`, fullPage: true });
    // Branches (v10): every branch together, side by side; then back to the main branch.
    await page.evaluate(() => localStorage.setItem('branch_report_v1', '0'));
    await page.goto(WEB + '/summary');
    await page.waitForLoadState('networkidle');
    await page.waitForTimeout(500);
    await page.screenshot({ path: `${out}/web-${size.name}-summary-all-branches.png`, fullPage: true });
    const wideAll = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
    if (wideAll > 1) warnings.push(`web ${size.name} /summary all branches: ${wideAll}px wider than the screen`);
    await page.evaluate(() => localStorage.removeItem('branch_report_v1'));
    // v11: each branch's own page (opened from its block), and filling a branch up from the main one.
    await page.goto(WEB + '/branches');
    await page.waitForLoadState('networkidle');
    const blocks = await page.locator('main a[href^="/branches/view?id="]').evaluateAll((as) =>
      as.map((a) => a.getAttribute('href')).filter((h) => /^\/branches\/view\?id=\d+$/.test(h)),
    );
    if (blocks.length < 2) problems.push(`web ${size.name} /branches: ${blocks.length} branch blocks, want 2`);
    for (const [i, href] of blocks.slice(0, 2).entries()) {
      await page.goto(WEB + href);
      await page.waitForLoadState('networkidle');
      await page.waitForTimeout(500);
      await page.screenshot({ path: `${out}/web-${size.name}-branch-${i + 1}.png`, fullPage: true });
      const w = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
      if (w > 1) warnings.push(`web ${size.name} ${href}: ${w}px wider than the screen`);
      if (i === 1) {
        await page.getByRole('button', { name: 'บิลขาย' }).click();
        await page.waitForLoadState('networkidle');
        await page.waitForTimeout(300);
        await page.screenshot({ path: `${out}/web-${size.name}-branch-2-bills.png`, fullPage: true });
        await page.getByRole('button', { name: 'สต็อก', exact: true }).click();
        await page.getByRole('button', { name: 'เติมสต็อกจากสาขาหลัก' }).click();
        await page.waitForLoadState('networkidle');
        await page.locator('input[inputmode="decimal"]').nth(2).fill('2');
        await page.waitForTimeout(300);
        await page.screenshot({ path: `${out}/web-${size.name}-branch-2-transfer.png` });
        await page.getByRole('button', { name: 'ปิด' }).first().click();
      }
    }
    reached();
    await ctx.close();
  }
}

if (APP) {
  // shared_preferences on the web stores the JSON text JSON-encoded once more.
  const session = JSON.stringify(
    JSON.stringify({ access_token: OWNER, refresh_token: 'r-' + OWNER, expires_at: 4102444800, user: { id: OWNER } }),
  );
  // Every size in the light look; a phone and a tablet also in the dark look.
  const runs = SIZES.filter((s) => s.name !== 'desktop').flatMap((s) =>
    s.name === 'phone' || s.name === 'tablet-landscape'
      ? [{ ...s, look: 'light' }, { ...s, name: `${s.name}-dark`, look: 'dark' }]
      : [{ ...s, look: 'light' }],
  );
  for (const size of runs) {
    const ctx = await browser.newContext({ viewport: { width: size.width, height: size.height } });
    const page = await ctx.newPage();
    const reached = watch(page, `app ${size.name}`);
    await page.goto(APP);
    await page.evaluate(
      ([s, look]) => {
        localStorage.clear();
        localStorage.setItem('flutter.auth_session_v1', s);
        localStorage.setItem('flutter.look_v1', JSON.stringify(look));
      },
      [session, size.look],
    );
    await page.reload();
    await page.waitForTimeout(6000);
    await page.screenshot({ path: `${out}/app-${size.name}-1-sell.png` });
    if (size.width >= 900 && size.look === 'light') {
      // Cart open beside the products: water twice and a coke (the first
      // tile is rice by the kilo, which asks for a weight instead).
      for (const x of [293, 293, 438]) await page.mouse.click(x, 190);
      await page.waitForTimeout(800);
      await page.screenshot({ path: `${out}/app-${size.name}-1b-cart.png` });
    }
    // The owner's tabs: sell, stock, summary, account. Phones have them along
    // the bottom in equal parts; from 600px wide they run down the left side,
    // 72px each (mobile/lib/layout.dart, main.dart).
    for (const [i, name] of [[1, '2-stock'], [2, '3-summary']]) {
      if (size.width >= 600) await page.mouse.click(44, 72 * i + 36);
      else await page.mouse.click((size.width / 4) * (i + 0.5), size.height - 25);
      await page.waitForTimeout(2000);
      await page.screenshot({ path: `${out}/app-${size.name}-${name}.png` });
    }
    // From here on Flutter's accessibility tree is switched on, so buttons can
    // be found by their words instead of by position.
    await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
    await page.waitForTimeout(500);
    // The summary opens on the overview (v11): numbers, live chart, table.
    // Tap a point on the chart, then go to the day's bills.
    await page.getByText('7 วัน', { exact: true }).first().click();
    await page.waitForTimeout(1500);
    await page.screenshot({ path: `${out}/app-${size.name}-3a-overview-week.png` });
    await page.getByText('วันนี้', { exact: true }).first().click();
    await page.waitForTimeout(1500);
    await page.getByText('รายวัน', { exact: true }).first().click();
    await page.waitForTimeout(1500);
    await page.screenshot({ path: `${out}/app-${size.name}-3b-summary-day.png` });
    // Refund sheet of the first bill that can still be refunded (still on the summary).
    await page.getByRole('button', { name: 'คืนเงิน', exact: true }).first().click();
    await page.waitForTimeout(1200);
    await page.getByRole('button', { name: 'คืนทั้งหมด' }).click();
    await page.waitForTimeout(500);
    await page.screenshot({ path: `${out}/app-${size.name}-4-refund.png` });
    await page.getByRole('button', { name: 'ปิด' }).first().click();
    await page.waitForTimeout(800);
    // The product page: a product with a colour button and a barcode.
    await page.getByText('สต็อก', { exact: true }).first().click();
    await page.waitForTimeout(1500);
    await page.getByText('กาแฟกระป๋อง').first().click();
    await page.waitForTimeout(1200);
    await page.getByRole('button', { name: 'แก้ไข' }).click();
    await page.waitForTimeout(1500);
    await page.screenshot({ path: `${out}/app-${size.name}-5-product.png` });
    await page.mouse.move(size.width / 2, size.height / 2);
    await page.mouse.wheel(0, 2000);
    await page.waitForTimeout(800);
    await page.screenshot({ path: `${out}/app-${size.name}-5b-product-end.png` });

    // Receipts (v10): today's bills; on a wide screen the receipt beside them.
    const semantics = async () => {
      await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
      await page.waitForTimeout(500);
    };
    await page.reload();
    await page.waitForTimeout(5000);
    await semantics();
    await page.getByRole('button', { name: 'ใบเสร็จ', exact: true }).click();
    await page.waitForTimeout(1500);
    await page.screenshot({ path: `${out}/app-${size.name}-6-receipts.png` });

    // A handheld barcode scanner types the code and presses Enter: the
    // product goes into the bill (v11). Water's barcode is set in demo.sql.
    await page.getByRole('button', { name: 'กลับ' }).click();
    await page.waitForTimeout(800);
    // First an unknown code: the box keeps the focus and the code is
    // selected, so the next scan replaces it.
    const cartQty = () =>
      page.evaluate(() => {
        const raw = localStorage.getItem('flutter.stock_cart_v1');
        const c = raw ? JSON.parse(JSON.parse(raw)) : { lines: [] };
        return (c.lines ?? []).find((l) => l.product_id === 1)?.quantity ?? 0;
      });
    const water = await cartQty();
    const box = page.getByRole('textbox').first();
    await box.click();
    await page.waitForTimeout(300);
    for (const code of ['9990001112223', '8851952350017']) {
      await page.keyboard.type(code);
      await page.keyboard.press('Enter');
      await page.waitForTimeout(800);
    }
    await page.screenshot({ path: `${out}/app-${size.name}-6b-barcode-typed.png` });
    if ((await cartQty()) !== water + 1) problems.push(`app ${size.name}: typed barcode did not add one water`);

    // No internet: every call to the database fails. One bill was sold on
    // this phone meanwhile and waits to be sent. The app opens from what it
    // kept, shows the bill as not synced, and sends it once the internet is back.
    page.offline = true;
    await ctx.route(`${API}/**`, (r) => r.abort('internetdisconnected'));
    await page.evaluate((owner) => {
      const read = (k) => JSON.parse(JSON.parse(localStorage.getItem('flutter.' + k)));
      const p = read('stock_products_v1').find((x) => x.unit !== 'kg' && x.track_stock !== false && x.stock_quantity > 1);
      const tag = JSON.parse(localStorage.getItem('flutter.device_tag'));
      const sale = {
        items: [{ product_id: p.product_id, quantity: 1, unit_price: p.price, name: p.name, unit: p.unit }],
        pay: 'cash',
        discount: 0,
        client_id: crypto.randomUUID(),
        receipt_no: `${tag}-000901`,
        sold_at: new Date().toISOString(),
        offline: true,
      };
      const box = { pending: [{ kind: 'sale', payload: sale, at: sale.sold_at }], failed: [] };
      localStorage.setItem(`flutter.outbox_v1_${owner}`, JSON.stringify(JSON.stringify(box)));
    }, OWNER);
    await page.reload();
    await page.waitForTimeout(5000);
    await page.screenshot({ path: `${out}/app-${size.name}-7-offline-sell.png` });
    await semantics();
    await page.getByRole('button', { name: 'ใบเสร็จ', exact: true }).click();
    await page.waitForTimeout(1500);
    await page.screenshot({ path: `${out}/app-${size.name}-8-offline-receipts.png` });
    if (!(await page.getByText('ยังไม่ซิงค์').count())) problems.push(`app ${size.name}: offline bill not on the receipts page`);
    if (size.look === 'light' && (size.name === 'phone' || size.name === 'tablet-landscape')) {
      // Back online: within 15 seconds the bill goes to the database.
      await ctx.unroute(`${API}/**`);
      page.offline = false;
      await page.waitForTimeout(18000);
      await page.screenshot({ path: `${out}/app-${size.name}-9-synced.png` });
      if (await page.getByText('ยังไม่ซิงค์').count()) problems.push(`app ${size.name}: bill still not synced online`);
    }
    reached();
    await ctx.close();
  }
}

await browser.close();
const report = [
  `Screens in ${out}`,
  problems.length ? `PROBLEMS:\n${problems.join('\n')}` : 'No failed database calls or page errors.',
  warnings.length ? `WARNINGS (wider than the screen):\n${warnings.join('\n')}` : 'Nothing wider than the screen.',
].join('\n\n');
writeFileSync(`${out}/report.txt`, report + '\n');
console.log(report);
for (const w of warnings) console.log(`::warning::${w}`);
process.exit(problems.length ? 1 : 0);
