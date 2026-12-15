#!/usr/bin/env bash
# Builds a blank copy of this system to hand to another developer:
# no git history, no shop data, no keys, and nothing that points at this
# shop's Supabase project, website, GitHub repo or signing key.
#   scripts/make-clean-copy.sh [output.zip]   (default: stock-pos-clean.zip)
# Run from a clean checkout; it copies the committed files of HEAD only.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
out="$(realpath -m "${1:-stock-pos-clean.zip}")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
dir="$work/stock-pos"
mkdir -p "$dir"
git -C "$root" archive HEAD | tar -x -C "$dir"
cd "$dir"

rm -f scripts/make-clean-copy.sh
rmdir scripts 2>/dev/null || true

# App: Supabase settings become placeholders.
cat > mobile/supabase.json <<'JSON'
{
  "SUPABASE_URL": "https://YOUR-PROJECT.supabase.co",
  "SUPABASE_KEY": "YOUR-PUBLISHABLE-KEY",
  "CAPTCHA_URL": ""
}
JSON

# Website: no built-in Turnstile site key (empty = no bot check).
sed -i "s/process.env.NEXT_PUBLIC_TURNSTILE_SITE_KEY || '[^']*'/process.env.NEXT_PUBLIC_TURNSTILE_SITE_KEY || ''/" \
  app/login/page.tsx app/captcha/page.tsx

# Edge Function: no built-in website address; ALLOWED_ORIGINS must be set.
sed -i "s|Deno.env.get('ALLOWED_ORIGINS') ?? '[^']*'|Deno.env.get('ALLOWED_ORIGINS') ?? ''|" \
  supabase/functions/admin-users/index.ts
sed -i "s|shop's website; to add another address set the secret ALLOWED_ORIGINS|addresses in the secret ALLOWED_ORIGINS|" \
  supabase/functions/admin-users/index.ts

# Workflow comments: no links to this repository.
sed -i 's|https://github.com/[A-Za-z0-9_.-]*/[A-Za-z0-9_.-]*/releases|https://github.com/<owner>/<repo>/releases|g' \
  .github/workflows/android.yml

# Names of people.
sed -i 's/before it reaches Rene/before it reaches the shop owner/' .github/workflows/checks.yml
sed -i 's/ (Rene, [0-9-]*)//' mobile/pubspec.yaml
grep -rlI 'rene' supabase/tests tests/screens mobile/test | xargs -r sed -i \
  -e 's/rene@example\.com/boss@example.com/g' -e "s/'rene'/'boss'/g" -e "s/'Rene'/'Boss'/g" -e 's/owner rene/owner boss/'

# README: point at the setup manual.
cat > README.md <<'MD'
# ร้านของชำ · POS สต็อกและยอดขาย

เว็บหลังร้าน (Next.js) + แอปหน้าร้าน Android (Flutter) + ฐานข้อมูล Supabase

เริ่มที่ [docs/HANDOFF.md](docs/HANDOFF.md): ภาพรวม, requirements, ติดตั้งตั้งแต่ศูนย์ทีละขั้น, deployment และงานค้าง
กติกาก่อนเปิด pull request อยู่ใน [AGENTS.md](AGENTS.md)
MD

# Anything still pointing at the old setup stops the build.
if grep -rnIiE 'wottlcas|sb_publishable_|zeta-kohl|SuraSuri|0x4AAAA|Rene' . ; then
  echo "Old account details left in the copy (above)." >&2
  exit 1
fi

cd "$work"
rm -f "$out"
zip -qr "$out" stock-pos
echo "Wrote $out"
