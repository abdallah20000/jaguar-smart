#!/bin/bash
# Local test of the Tuya Suez system script on an EMPTY Postgres (never touches Supabase).
#   supabase/tuya-system/test/run.sh        (needs a local Postgres you can reach as the `postgres` OS user)
# 1. empty database + stand-ins for what Supabase provides (test/stubs.sql)
# 2. the project's current team schema: supabase/migrations 001 → 112 (the materials/shahi files are skipped)
# 3. the script, twice (it must be safe to run again)   4. test/smoke.sql
set -euo pipefail
cd "$(dirname "$0")/.."
DB=${DB:-tuya_sys_test}
run() { su postgres -c "psql -q -v ON_ERROR_STOP=1 -d $DB" < "$1"; }
su postgres -c "dropdb --if-exists $DB" 2>/dev/null; su postgres -c "createdb $DB"
run test/stubs.sql
for f in ../migrations/00[1-9]_*.sql ../migrations/10[4-9]_*.sql ../migrations/11*.sql; do
  case "$f" in *shahi*|*materials*) continue;; esac
  run "$f" > /dev/null 2>&1 || { echo "baseline failed: $f"; run "$f"; exit 1; }
done
echo "baseline ok"
run tuya_suez_system_114_126.sql 2>&1 | grep -v "skipping" || true
run tuya_suez_system_114_126.sql 2>&1 | grep -v "skipping" || true
echo "script ran twice"
run test/smoke.sql
