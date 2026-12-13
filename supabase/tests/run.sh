#!/usr/bin/env bash
# Database tests: builds a throwaway database and checks money, stock and
# permissions. Uses the usual PG* variables (PGHOST, PGPORT, PGUSER).
#   supabase/tests/run.sh                 fresh install (schema.sql run twice)
#   supabase/tests/run.sh old-schema.sql  upgrade: old schema first, then ours
set -euo pipefail
export PGOPTIONS="${PGOPTIONS:-} -c client_min_messages=warning"
here="$(cd "$(dirname "$0")" && pwd)"
db="stock_test_$$"
psql -q -d postgres -c "create database $db" >/dev/null
trap 'psql -q -d postgres -c "drop database if exists $db" >/dev/null 2>&1 || true' EXIT
run() { psql -X -q -v ON_ERROR_STOP=1 -d "$db" "$@"; }

run -f "$here/00_platform.sql" >/dev/null
if [ -n "${1:-}" ]; then
  # Upgrade: the old schema with the shop's data already in it, then ours.
  echo "== upgrade from $1"
  run -f "$1" >/dev/null
  run -f "$here/02_seed.sql" >/dev/null
fi
run -f "$here/../schema.sql" >/dev/null
run -f "$here/../schema.sql" >/dev/null   # safe to run again
run -f "$here/01_helpers.sql" -f "$here/02_seed.sql" >/dev/null

if [ -n "${1:-}" ]; then
  # Bills already sold on the old version come through unchanged.
  udb="${db}_bills"
  psql -q -d postgres -c "create database $udb" >/dev/null
  trap 'psql -q -d postgres -c "drop database if exists $db" >/dev/null 2>&1 || true; psql -q -d postgres -c "drop database if exists $udb" >/dev/null 2>&1 || true' EXIT
  urun() { psql -X -q -v ON_ERROR_STOP=1 -d "$udb" "$@"; }
  urun -f "$here/00_platform.sql" >/dev/null
  urun -f "$1" >/dev/null
  urun -f "$here/02_seed.sql" >/dev/null
  urun -f "$here/upgrade_bills.sql" >/dev/null
  urun -f "$here/../schema.sql" >/dev/null
  urun -f "$here/../schema.sql" >/dev/null
  urun -v after=1 -f "$here/upgrade_bills.sql" || { echo "database tests FAILED"; exit 1; }
fi

# One psql session for all tests so the :as_* shortcuts carry over.
cat "$here/03_actors.sql" "$here"/[1-8]*.sql "$here/99_report.sql" \
  | run ${TEST_ECHO:-} -v VERBOSITY=terse -P tuples_only=on -P format=unaligned 2>&1 \
  | grep -v '^t$' || { echo "database tests FAILED"; exit 1; }

# Updates must still go in once the shop has used every feature (transfers,
# refunds, branches): the same schema.sql again over the tested database.
run -f "$here/../schema.sql" >/dev/null || { echo "schema.sql cannot be run again over used data"; exit 1; }
echo "schema.sql runs again over the tested data"
