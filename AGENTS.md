<!-- BEGIN:nextjs-agent-rules -->
# This is NOT the Next.js you know

This version has breaking changes — APIs, conventions, and file structure may all differ from your training data. Read the relevant guide in `node_modules/next/dist/docs/` before writing any code. Heed deprecation notices.
<!-- END:nextjs-agent-rules -->

# Before a pull request goes to the shop owner

1. `supabase/tests/run.sh` passes (fresh install and, for schema changes,
   `supabase/tests/run.sh <previous schema.sql>`). New database behaviour gets
   a test in `supabase/tests/`, including a refusal for someone without the right.
2. Run the `reviewer` agent (`.claude/agents/reviewer.md`) on the branch and fix
   every **must fix**. Put a short summary of its findings in the PR.
3. The Checks workflow is green; look at the `screens` artifact at every size.
4. Camera, Bluetooth printer, a real network drop and settings in the Supabase,
   Cloudflare and Vercel dashboards cannot be checked here: list in the PR what
   the owner must try on a real phone.
