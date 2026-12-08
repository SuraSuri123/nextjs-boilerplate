import type { NextConfig } from 'next';

const nextConfig: NextConfig = {
  poweredByHeader: false,
  async redirects() {
    return [{ source: '/admin', destination: '/summary', permanent: false }];
  },
};

export default nextConfig;
