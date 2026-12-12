// Edge Function "admin-users": the owner adds staff, sets their PIN and
// switches accounts on or off. These need the Auth admin key, which must
// never be in the website or the app, so they run here on Supabase.
//
// Deploy: Supabase Dashboard → Edge Functions → Deploy a new function →
// name "admin-users" → paste this file. SUPABASE_URL and the keys are
// provided by Supabase automatically. Browsers may call it only from the
// shop's website; to add another address set the secret ALLOWED_ORIGINS
// (comma separated) in Edge Functions → Secrets.

import { createClient } from 'jsr:@supabase/supabase-js@2';

const URL = Deno.env.get('SUPABASE_URL')!;
const SECRET =
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') ?? '{}').default;
const PUBLIC_KEY =
  Deno.env.get('SUPABASE_ANON_KEY') ?? JSON.parse(Deno.env.get('SUPABASE_PUBLISHABLE_KEYS') ?? '{}').default;
const ALLOWED = (Deno.env.get('ALLOWED_ORIGINS') ?? 'https://nextjs-boilerplate-zeta-kohl-49.vercel.app')
  .split(',')
  .map((s) => s.trim().replace(/\/$/, ''))
  .filter(Boolean);

const STAFF_DOMAIN = 'staff.local';
const USERNAME = /^[a-z0-9_]{3,30}$/;
const PIN = /^[0-9]{6,12}$/;
const PERMS = [
  'can_void',
  'can_receive',
  'can_adjust',
  'can_edit_products',
  'can_view_history',
  'can_view_reports',
] as const;

function cors(origin: string | null): Record<string, string> {
  const h: Record<string, string> = { Vary: 'Origin' };
  if (origin && ALLOWED.includes(origin)) {
    h['Access-Control-Allow-Origin'] = origin;
    h['Access-Control-Allow-Headers'] = 'authorization, x-client-info, apikey, content-type';
    h['Access-Control-Allow-Methods'] = 'POST, OPTIONS';
    h['Access-Control-Max-Age'] = '600';
  }
  return h;
}

function reply(origin: string | null, status: number, body: unknown) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors(origin), 'Content-Type': 'application/json; charset=utf-8' },
  });
}

const fail = (origin: string | null, status: number, message: string) => reply(origin, status, { error: message });

Deno.serve(async (req) => {
  const origin = req.headers.get('Origin');
  // Browsers: only our own website. Calls without Origin are not from a
  // browser page and still need the owner's sign-in below.
  if (origin && !ALLOWED.includes(origin)) return new Response('forbidden', { status: 403 });
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors(origin) });
  if (req.method !== 'POST') return fail(origin, 405, 'method not allowed');

  // Who is calling? Must be an active owner.
  const auth = req.headers.get('Authorization') ?? '';
  if (!auth.startsWith('Bearer ')) return fail(origin, 401, 'กรุณาเข้าสู่ระบบ');
  const asCaller = createClient(URL, PUBLIC_KEY, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: me, error: meError } = await asCaller.rpc('my_profile');
  if (meError || !me) return fail(origin, 401, 'กรุณาเข้าสู่ระบบ');
  if (me.role !== 'owner') return fail(origin, 403, 'เฉพาะเจ้าของร้าน');

  const admin = createClient(URL, SECRET, { auth: { persistSession: false, autoRefreshToken: false } });

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return fail(origin, 400, 'ข้อมูลไม่ถูกต้อง');
  }

  // A staff member of the caller's own shop (never the owner himself).
  async function staffOfMyShop(userId: unknown) {
    if (typeof userId !== 'string' || !/^[0-9a-f-]{36}$/.test(userId)) return null;
    const { data } = await admin
      .from('staff')
      .select('user_id, role, store_id')
      .eq('user_id', userId)
      .eq('store_id', me.store_id)
      .eq('role', 'staff')
      .maybeSingle();
    return data;
  }

  switch (body.action) {
    case 'create': {
      const username = String(body.username ?? '').trim().toLowerCase();
      const name = String(body.display_name ?? '').trim();
      const pin = String(body.pin ?? '');
      if (!USERNAME.test(username)) return fail(origin, 400, 'ชื่อผู้ใช้: a-z 0-9 _ 3 ถึง 30 ตัว');
      if (!name || name.length > 60) return fail(origin, 400, 'กรุณาใส่ชื่อ (ไม่เกิน 60 ตัว)');
      if (!PIN.test(pin)) return fail(origin, 400, 'PIN ต้องเป็นตัวเลข 6 ถึง 12 หลัก');
      const perms = (body.perms ?? {}) as Record<string, unknown>;

      const { data: created, error } = await admin.auth.admin.createUser({
        email: `${username}@${STAFF_DOMAIN}`,
        password: pin,
        email_confirm: true,
        app_metadata: { store_id: me.store_id },
        user_metadata: { display_name: name },
      });
      if (error || !created.user) {
        const taken = /already|exists|registered/i.test(error?.message ?? '');
        return fail(origin, 400, taken ? 'ชื่อผู้ใช้นี้มีคนใช้แล้ว' : `สร้างบัญชีไม่สำเร็จ: ${error?.message}`);
      }
      const row: Record<string, unknown> = {
        user_id: created.user.id,
        store_id: me.store_id,
        username,
        display_name: name,
        role: 'staff',
      };
      for (const p of PERMS) if (typeof perms[p] === 'boolean') row[p] = perms[p];
      // v10: the branch the person works at (left out: the main branch)
      if (body.branch_id !== undefined && body.branch_id !== null) {
        const branchId = Number(body.branch_id);
        const { data: branch } = Number.isInteger(branchId)
          ? await admin
              .from('branches')
              .select('branch_id')
              .eq('branch_id', branchId)
              .eq('store_id', me.store_id)
              .eq('is_active', true)
              .maybeSingle()
          : { data: null };
        if (!branch) {
          await admin.auth.admin.deleteUser(created.user.id);
          return fail(origin, 400, 'ไม่พบสาขานี้');
        }
        row.branch_id = branchId;
      }
      const { error: insError } = await admin.from('staff').insert(row);
      if (insError) {
        await admin.auth.admin.deleteUser(created.user.id);
        const taken = insError.code === '23505';
        return fail(origin, 400, taken ? 'ชื่อผู้ใช้นี้มีคนใช้แล้ว' : 'บันทึกพนักงานไม่สำเร็จ');
      }
      return reply(origin, 200, { user_id: created.user.id });
    }

    case 'set_pin': {
      const pin = String(body.pin ?? '');
      if (!PIN.test(pin)) return fail(origin, 400, 'PIN ต้องเป็นตัวเลข 6 ถึง 12 หลัก');
      if (!(await staffOfMyShop(body.user_id))) return fail(origin, 404, 'ไม่พบพนักงาน');
      const { error } = await admin.auth.admin.updateUserById(body.user_id as string, { password: pin });
      if (error) return fail(origin, 400, `เปลี่ยน PIN ไม่สำเร็จ: ${error.message}`);
      return reply(origin, 200, { ok: true });
    }

    case 'set_active': {
      const active = body.active === true;
      if (!(await staffOfMyShop(body.user_id))) return fail(origin, 404, 'ไม่พบพนักงาน');
      // Switch off in the shop first (takes effect on the next request),
      // then block sign-in and refresh in Auth.
      const { error } = await asCaller.rpc('staff_update', { p_user_id: body.user_id, p_is_active: active });
      if (error) return fail(origin, 400, error.message);
      const { error: banError } = await admin.auth.admin.updateUserById(body.user_id as string, {
        ban_duration: active ? 'none' : '876000h',
      });
      if (banError) return fail(origin, 400, `ปิดการเข้าสู่ระบบไม่สำเร็จ: ${banError.message}`);
      return reply(origin, 200, { ok: true });
    }

    default:
      return fail(origin, 400, 'ไม่รู้จักคำสั่ง');
  }
});
