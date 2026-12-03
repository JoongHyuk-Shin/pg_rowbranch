#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_row_shapes" -c "CREATE DATABASE rb_row_shapes"
export PGDATABASE=rb_row_shapes
q() { psql -X -q -At "$@" 2>&1; }
on_f() { q -c "SET rowbranch.branch='f'" "$@"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

q -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TYPE pair AS (a text, b int)" \
  -c "CREATE TABLE items (id int PRIMARY KEY, c pair, n int)" \
  -c "INSERT INTO items VALUES (1, ROW('x', 1), 0), (2, ROW('y', 2), 0), (3, ROW('z', 3), 0)" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.create_branch('f')" >/dev/null

on_f -c "UPDATE items SET n = 1 WHERE id = 1" >/dev/null
check "a whole row in SET of a row the branch holds" \
  "$(on_f -c "UPDATE items s SET c = ROW(to_jsonb(s)::text, 0) WHERE id = 1 RETURNING (c).a")" \
  '{"c": {"a": "x", "b": 1}, "n": 1, "id": 1}'
q -c "CREATE FUNCTION label(items) RETURNS int LANGUAGE sql AS 'SELECT \$1.n * 10'" >/dev/null
check "a function of the row in field notation" "$(on_f -c "UPDATE items s SET n = 2 WHERE id = 1 RETURNING s.label")" "20"
check "old of a row inherited from main" "$(on_f -c "UPDATE items SET n = 5 WHERE id = 2 RETURNING old")" '(2,"(y,2)",0)'

q -c "SET rowbranch.branch='f'" -c "BEGIN" -c "UPDATE items SET n = n + 1 WHERE id = 3" -c "SELECT pg_sleep(1.5)" -c "COMMIT" >/dev/null &
sleep 0.5
on_f -c "UPDATE items s SET n = n + 10 WHERE id = 3 RETURNING s" >/dev/null
wait
check "an update returning the whole row waits for the other writer" "$(on_f -c "SELECT n FROM items WHERE id = 3")" "11"
exit $status
