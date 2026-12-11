// Stand-in for Supabase (Auth + PostgREST RPC) on a local Postgres, for
// screenshots and on-screen tests. It behaves like PostgREST where it mattered
// for bugs we have had: it runs the rate-limit hook before every call, runs
// stable functions in a read-only transaction, and sets the same request
// settings. Every password is 123456. Not for real use.
import http from 'node:http';
import pg from 'pg';

const { Pool } = pg;

// Sign-in looks up users with the test runner's account (Supabase Auth is a
// separate server too); API calls connect as "authenticator", not a
// superuser, and switch to anon/authenticated the way PostgREST does.
const database = process.env.PGDATABASE || 'screens';
const authPool = new Pool({ database });
const apiPool = new Pool({ database, user: 'authenticator', password: process.env.AUTHENTICATOR_PASSWORD });
const PORT = Number(process.env.MOCK_PORT || 54321);
// Only pages served from this machine may call it.
const localOrigin = /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/;
const cors = (origin) =>
  origin && localOrigin.test(origin)
    ? {
        'access-control-allow-origin': origin,
        'access-control-allow-headers': '*',
        'access-control-allow-methods': 'GET, POST, OPTIONS',
        vary: 'Origin',
      }
    : {};
const argName = /^[a-z_][a-z0-9_]{0,62}$/;
const uuidRe = /^[0-9a-f-]{36}$/;
const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
// supabase-js (the website) wants a JWT; the app is happy with the bare id.
const jwt = (id) =>
  `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64({ sub: id, role: 'authenticated', aud: 'authenticated', exp: 4102444800, iat: 1765400000 })}.c2ln`;
const subOf = (h) => {
  const t = (h || '').replace('Bearer ', '');
  if (!t.includes('.')) return t;
  try {
    return JSON.parse(Buffer.from(t.split('.')[1], 'base64url')).sub || '';
  } catch {
    return '';
  }
};
const send = (res, code, obj) => {
  res.writeHead(code, { 'content-type': 'application/json', ...cors(res.req.headers.origin) });
  res.end(obj === undefined ? '' : JSON.stringify(obj));
};

async function auth(req, res, u, body) {
  if (u.pathname === '/auth/v1/token') {
    const b = JSON.parse(body || '{}');
    let id;
    if (u.searchParams.get('grant_type') === 'refresh_token') {
      id = String(b.refresh_token || '').slice(2);
    } else {
      const r = await authPool.query('select id from auth.users where email = $1', [b.email]);
      if (!r.rows.length || b.password !== '123456') {
        return send(res, 400, { code: 400, error_code: 'invalid_credentials', msg: 'Invalid login credentials' });
      }
      id = r.rows[0].id;
    }
    const web = /supabase-js/.test(req.headers['x-client-info'] || '');
    return send(res, 200, {
      access_token: web ? jwt(id) : id,
      token_type: 'bearer',
      refresh_token: 'r-' + id,
      expires_in: 3600,
      expires_at: 4102444800,
      user: { id, aud: 'authenticated', role: 'authenticated' },
    });
  }
  if (u.pathname === '/auth/v1/user') {
    const id = subOf(req.headers.authorization);
    return uuidRe.test(id) ? send(res, 200, { id, aud: 'authenticated', role: 'authenticated' }) : send(res, 401, { msg: 'no' });
  }
  if (u.pathname.startsWith('/auth/v1/logout')) return send(res, 204);
  return send(res, 404, { msg: 'not found' });
}

async function rpc(req, res, fn, body) {
  const params = body ? JSON.parse(body) : {};
  if (!argName.test(fn) || !Object.keys(params).every((k) => argName.test(k))) {
    return send(res, 400, { code: 'PGRST100', message: 'bad function or argument name' });
  }
  const sub = subOf(req.headers.authorization);
  const role = uuidRe.test(sub) ? 'authenticated' : 'anon';
  const c = await apiPool.connect();
  try {
    const meta = await c.query(
      `select proretset, provolatile from pg_proc where proname = $1 and pronamespace = 'public'::regnamespace limit 1`,
      [fn],
    );
    if (!meta.rows.length) return send(res, 404, { code: 'PGRST202', message: `no function ${fn}` });
    await c.query(meta.rows[0].provolatile !== 'v' ? 'begin read only' : 'begin');
    await c.query(`set local role ${role}`);
    const claims = role === 'authenticated' ? { sub, role } : { role };
    await c.query(
      `select set_config('request.jwt.claims', $1, true), set_config('request.jwt.claim.sub', $2, true),
              set_config('request.method', 'POST', true), set_config('request.headers', $3, true)`,
      [JSON.stringify(claims), role === 'authenticated' ? sub : '', JSON.stringify({ 'x-forwarded-for': '127.0.0.1' })],
    );
    await c.query('select private.check_request()');
    const keys = Object.keys(params);
    const vals = keys.map((k) => {
      const v = params[k];
      if (v === null) return null;
      if (Array.isArray(v) && v.every((x) => typeof x === 'string')) {
        return '{' + v.map((x) => JSON.stringify(x)).join(',') + '}';
      }
      return typeof v === 'object' ? JSON.stringify(v) : String(v);
    });
    const args = keys.map((k, i) => `${k} => $${i + 1}`).join(', ');
    const q = meta.rows[0].proretset
      ? `select coalesce(jsonb_agg(to_jsonb(t)), '[]') as r from public.${fn}(${args}) t`
      : `select to_jsonb(public.${fn}(${args})) as r`;
    const r = await c.query(q, vals);
    await c.query('commit');
    const v = r.rows[0].r;
    return v === null ? send(res, 204) : send(res, 200, v);
  } catch (e) {
    await c.query('rollback').catch(() => {});
    console.error(`rpc ${fn}: ${e.message}`);
    return send(res, 400, { code: e.code, message: e.message });
  } finally {
    c.release();
  }
}

http
  .createServer((req, res) => {
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', async () => {
      const body = Buffer.concat(chunks).toString();
      const u = new URL(req.url, 'http://x');
      try {
        const origin = req.headers.origin;
        if (origin && !localOrigin.test(origin)) return send(res, 403, { message: 'not from this machine' });
        if (req.method === 'OPTIONS') return send(res, 204);
        if (u.pathname.startsWith('/auth/v1/')) return await auth(req, res, u, body);
        if (u.pathname.startsWith('/storage/v1/')) return send(res, 404, { message: 'no files in the stand-in' });
        const m = u.pathname.match(/^\/rest\/v1\/rpc\/(\w+)$/);
        if (m) return await rpc(req, res, m[1], body);
        return send(res, 404, { message: 'not found ' + u.pathname });
      } catch (e) {
        send(res, 500, { message: String(e) });
      }
    });
  })
  .listen(PORT, '127.0.0.1', () => console.log(`Supabase stand-in on ${PORT}`));
