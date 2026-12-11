// Runs before every page: no session cookie → the sign-in page.
// This only steers the browser; the real lock is in the database, where
// every function checks who is calling and what they may do.

import { createServerClient, type CookieOptions } from '@supabase/ssr';
import { NextResponse, type NextRequest } from 'next/server';

export async function proxy(request: NextRequest) {
  let response = NextResponse.next({ request });
  const supabase = createServerClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
    {
      cookies: {
        getAll() {
          return request.cookies.getAll();
        },
        setAll(cookiesToSet: { name: string; value: string; options: CookieOptions }[]) {
          cookiesToSet.forEach(({ name, value }) => request.cookies.set(name, value));
          response = NextResponse.next({ request });
          cookiesToSet.forEach(({ name, value, options }) => response.cookies.set(name, value, options));
        },
      },
    }
  );

  // getUser() asks Supabase Auth, so an expired or forged cookie does not pass,
  // and it refreshes the session cookie when needed.
  const {
    data: { user },
  } = await supabase.auth.getUser();

  const open = ['/login', '/captcha'].includes(request.nextUrl.pathname);
  if (!user && !open) {
    const url = request.nextUrl.clone();
    url.pathname = '/login';
    url.search = '';
    return NextResponse.redirect(url);
  }
  return response;
}

export const config = {
  // Everything except Next.js files and the icon.
  matcher: ['/((?!_next/static|_next/image|favicon.ico).*)'],
};
