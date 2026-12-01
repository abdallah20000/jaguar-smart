#!/bin/bash
# Local test of the Tuya Suez system script on an EMPTY Postgres (never touches Supabase).
#   supabase/tuya-system/test/run.sh        (needs a local Postgres you can reach as the `postgres` OS user)
# Then tuya_suez_127_128.sql twice + smoke_127_128.sql, in both.
# A. fresh project:   stubs + the project's team schema (supabase/migrations 001 → 112) + the script twice + smoke.sql
# B. old install:     the same, with the older sys_ tables and functions found on the real database (test/old_install.sql) first;
#                     after the script its sys_ schema must be identical to A's
set -euo pipefail
cd "$(dirname "$0")/.."
run() { su postgres -c "psql -q -v ON_ERROR_STOP=1 -d $DB" < "$1"; }
shape() { su postgres -c "psql -X -q -At -d $DB" < test/expected.sql; }
base() {
  su postgres -c "dropdb --if-exists $DB" 2>/dev/null; su postgres -c "createdb $DB"
  run test/stubs.sql
  for f in ../migrations/00[1-9]_*.sql ../migrations/10[4-9]_*.sql ../migrations/11*.sql; do
    case "$f" in *shahi*|*materials*) continue;; esac
    run "$f" > /dev/null 2>&1 || { echo "baseline failed: $f"; run "$f"; exit 1; }
  done
}
script() { run tuya_suez_system_114_126.sql 2>&1 | { grep -v "skipping" || true; }; }

DB=${DB:-tuya_sys_test}; base; echo "A. fresh project: baseline ok"
script
if [ "$(shape)" != "$(cat parts/expected_schema.json 2>/dev/null)" ]; then
  shape > parts/expected_schema.json
  echo "parts/expected_schema.json was out of date and is now rewritten: run build.mjs again, then this test again"; exit 2
fi
script; echo "A. script ran twice"
run test/smoke.sql
run tuya_suez_127_128.sql; run tuya_suez_127_128.sql; echo "A. 127+128 ran twice"
run test/smoke_127_128.sql
if run tuya_suez_system_114_126.sql > /dev/null 2>&1; then echo "A. the base script must refuse to run after 127+128"; exit 1; fi

DB=${DB}_old; base; run test/old_install.sql; echo "B. old install: baseline ok"
script; script; echo "B. script ran twice"
# same functions, columns, constraints, indexes and triggers as a fresh install (column order aside);
# the only thing allowed on top is a column the old install had and this version does not use — columns are never dropped
shape | python3 -c '
import json, sys
want, got = json.load(open("parts/expected_schema.json")), json.load(sys.stdin)
key = lambda x: json.dumps(x, sort_keys=True, ensure_ascii=False)
bad = []
for k in want:
    w, g = {key(x) for x in want[k]}, {key(x) for x in got[k]}
    bad += ["missing %s %s" % (k, x) for x in sorted(w - g)]
    if k != "columns": bad += ["extra %s %s" % (k, x) for x in sorted(g - w)]
    else: print("B. kept old column(s):", ", ".join(sorted(json.loads(x)["t"] + "." + json.loads(x)["c"] for x in g - w)) or "none")
if bad: print("B. the sys_ schema differs from a fresh install:\n" + "\n".join(bad)); sys.exit(1)
print("B. sys_ schema matches a fresh install")'
run test/smoke.sql
run tuya_suez_127_128.sql; run tuya_suez_127_128.sql; echo "B. 127+128 ran twice"
run test/smoke_127_128.sql
