#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_statement_writes" -c "CREATE DATABASE rb_statement_writes"
export PGDATABASE=rb_statement_writes
q() { psql -X -q -At "$@" 2>&1; }
rows() { q -c "SET rowbranch.branch='$1'" -c "SELECT string_agg(id || ':' || val, ' ' ORDER BY id) FROM items"; }
diffs() { q -c "SELECT string_agg(pk->>'id' || ' ' || op || ' ' || coalesce(old_row->>'val', '-') || '>' || coalesce(new_row->>'val', '-'), ', ' ORDER BY (pk->>'id')::int) FROM rowbranch.diff('$1')"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

q -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL)" \
  -c "INSERT INTO items VALUES (1,'a'),(2,'b'),(3,'c'),(4,'d')" -c "SELECT rowbranch.enable('items')" \
  -c "SELECT rowbranch.create_branch('f')" >/dev/null

q -c "BEGIN" -c "UPDATE items SET val = 'M1' WHERE id = 1" -c "SELECT pg_sleep(1.5)" -c "COMMIT" >/dev/null &
sleep 0.5
q -c "SET rowbranch.branch='f'" -c "UPDATE items SET val = 'F1' WHERE id = 1" >/dev/null
wait
check "concurrent overwrite of a pushed row keeps its base" "$(diffs f)" "1 update a>F1"

q -c "UPDATE items SET val = 'M2' WHERE id = 2" >/dev/null
q -c "SET rowbranch.branch='f'" -c "UPDATE items SET val = val || 'f' WHERE id IN (2, 3)" >/dev/null
check "overwrite of a pushed row keeps its base" "$(diffs f)" "1 update a>F1, 2 update b>bf, 3 update c>cf"

q -c "SELECT rowbranch.create_branch('g', 'f')" >/dev/null
q -c "SET rowbranch.branch='f'" -c "UPDATE items SET val = val || '+'" -c "DELETE FROM items WHERE id = 4" >/dev/null
check "child keeps its parent's rows from before the fork" "$(rows g)" "1:F1 2:bf 3:cf 4:d"
check "child diff stays empty" "$(diffs g)" ""
check "parent sees its own writes" "$(rows f)" "1:F1+ 2:bf+ 3:cf+"

q -c "SET rowbranch.branch='g'" -c "UPDATE items SET id = 5 - id WHERE id IN (1, 4)" >/dev/null
check "key swap within one statement" "$(rows g)" "1:d 2:bf 3:cf 4:F1"
check "insert of a visible key" "$(q -c "SET rowbranch.branch='g'" -c "INSERT INTO items VALUES (2, 'x')" | grep -o 'duplicate key' )" "duplicate key"
check "duplicate keys in one insert" "$(q -c "SET rowbranch.branch='g'" -c "INSERT INTO items VALUES (7, 'x'), (7, 'y')" | grep -o 'duplicate key')" "duplicate key"
check "insert of a key the branch deleted" "$(q -c "SET rowbranch.branch='f'" -c "INSERT INTO items VALUES (4, 'D')" -c "SELECT val FROM items WHERE id = 4")" "D"
check "child still sees the old row" "$(rows g)" "1:d 2:bf 3:cf 4:F1"
check "main unchanged" "$(rows main)" "1:M1 2:M2 3:c 4:d"
twice="UPDATE items SET val = s.v FROM (VALUES (2, 'x'), (2, 'x')) s(id, v) WHERE items.id = s.id"
check "one statement updating an inherited row twice" "$(q -c "SET rowbranch.branch='g'" -c "$twice" -c "SELECT val FROM items WHERE id = 2")" "x"
check "one statement updating an own row twice" "$(q -c "SET rowbranch.branch='g'" -c "${twice//x/y}" -c "SELECT val FROM items WHERE id = 2")" "y"
exit $status
