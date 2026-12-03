#!/bin/bash
set -euo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -c "DROP DATABASE IF EXISTS rb_concurrent" -c "CREATE DATABASE rb_concurrent"
export PGDATABASE=rb_concurrent
q() { psql -X -q -At -v ON_ERROR_STOP=1 "$@"; }
expect() {
  if [ "$2" != "$3" ]; then echo "FAIL $1: expected [$3], got [$2]"; exit 1; fi
  echo "PASS $1"
}
q -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL)" \
  -c "INSERT INTO items VALUES (1, 'a'), (2, 'b')" -c "SELECT rowbranch.enable('items')" >/dev/null

q -c "BEGIN; SELECT rowbranch.create_branch('f1'); SELECT pg_sleep(2); COMMIT;" >/dev/null &
sleep 0.5
q -c "UPDATE items SET val = 'B' WHERE id = 2"
wait
expect "main overwrites a row while a branch of it is being created" \
  "$(q -c "SET rowbranch.branch = 'f1'" -c "SELECT string_agg(id || ':' || val, ' ' ORDER BY id) FROM items")" "1:a 2:b"

log=$(mktemp)
q -c "BEGIN ISOLATION LEVEL REPEATABLE READ" -c "SELECT count(*) FROM items" -c "SELECT pg_sleep(2)" \
  -c "UPDATE items SET val = 'A' WHERE id = 1" -c "COMMIT" >/dev/null 2>"$log" &
sleep 0.5
q -c "SELECT rowbranch.create_branch('f3')" >/dev/null
wait || true
echo "repeatable read writer: $(cat "$log")"
expect "repeatable read writer started before a branch of main was created" \
  "$(q -c "SET rowbranch.branch = 'f3'" -c "SELECT string_agg(id || ':' || val, ' ' ORDER BY id) FROM items")" "1:a 2:B"
