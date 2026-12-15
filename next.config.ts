import type { NextConfig } from 'next';

// The website is plain files (out/) served by Cloudflare Pages: every page
// talks to Supabase from the browser, so no server is needed. Redirects live
// in public/_redirects and the security headers are written to out/_headers
// by scripts/cloudflare-headers.mjs after the build.
const nextConfig: NextConfig = {
  output: 'export',
  poweredByHeader: false,
};

export default nextConfig;
