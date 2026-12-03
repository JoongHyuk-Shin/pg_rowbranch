#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_stored_images" -c "CREATE DATABASE rb_stored_images"
export PGDATABASE=rb_stored_images
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

q -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE prices (id int PRIMARY KEY, ratio float8, label text)" \
  -c "INSERT INTO prices VALUES (1, 0, 'a')" -c "SELECT rowbranch.enable('prices')" -c "SELECT rowbranch.create_branch('f')" >/dev/null
q -c "UPDATE prices SET ratio = '-0' WHERE id = 1" >/dev/null
q -c "SET rowbranch.branch='f'" -c "UPDATE prices SET label = 'A' WHERE id = 1" >/dev/null
check "main set 0 to -0 and f changed another column of the row" "$(q -c "SELECT pk ->> 'id' FROM rowbranch.conflicts('f')")" "1"
q -c "SELECT rowbranch.merge('f')" >/dev/null
check "main after merging f" "$(q -c "SELECT ratio::text, label FROM prices")" "-0|a"
exit $status
