// Writes out/_headers for Cloudflare Pages after `next build`.
// The browser may only talk to our own site, our Supabase project and the
// Cloudflare bot check. Next.js needs inline scripts for its own start-up.
import { writeFileSync } from 'node:fs';

const supabase = process.env.NEXT_PUBLIC_SUPABASE_URL;
if (!supabase) {
  // On Cloudflare Pages (CF_PAGES=1) a missing URL means a broken site: stop the deploy.
  // Elsewhere (e.g. a Vercel preview without the variable) just say so.
  console.error('NEXT_PUBLIC_SUPABASE_URL is not set: the site could not reach the database.');
  if (process.env.CF_PAGES) process.exit(1);
  process.exit(0);
}
const turnstile = 'https://challenges.cloudflare.com';

const csp = [
  "default-src 'self'",
  `script-src 'self' 'unsafe-inline' ${turnstile}`,
  "style-src 'self' 'unsafe-inline'",
  `img-src 'self' data: blob: ${supabase}`,
  `connect-src 'self' ${supabase} ${supabase.replace('https://', 'wss://')}`,
  `frame-src ${turnstile}`,
  "font-src 'self'",
  "object-src 'none'",
  "base-uri 'self'",
  "form-action 'self'",
  "frame-ancestors 'none'",
].join('; ');

const headers = {
  'Content-Security-Policy': csp,
  'Strict-Transport-Security': 'max-age=63072000; includeSubDomains',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Referrer-Policy': 'strict-origin-when-cross-origin',
  'Permissions-Policy': 'camera=(self), microphone=(), geolocation=()',
};

const lines = ['/*', ...Object.entries(headers).map(([k, v]) => `  ${k}: ${v}`)];
writeFileSync('out/_headers', lines.join('\n') + '\n');
console.log('Wrote out/_headers');
