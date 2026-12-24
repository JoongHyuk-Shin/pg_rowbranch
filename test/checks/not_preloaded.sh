#!/bin/bash
set -euo pipefail
db=${CHECK_DB:-rowbranch_not_preloaded}
export PGUSER=${PGUSER:-postgres}
wanted='ERROR:  pg_rowbranch must be loaded through shared_preload_libraries'

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
said=$(psql -X -q -d "$db" -c 'CREATE EXTENSION pg_rowbranch' 2>&1 || true)
echo "not_preloaded: said=$(head -n 1 <<< "$said")"
if [ "$(head -n 1 <<< "$said")" != "$wanted" ]; then
  echo "not_preloaded: FAIL"
  exit 1
fi
echo "not_preloaded: PASS"
