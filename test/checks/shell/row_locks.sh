#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_row_locks" -c "DROP ROLE IF EXISTS rb_locker" -c "CREATE DATABASE rb_row_locks"
export PGDATABASE=rb_row_locks
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
rows() { q -c "SET rowbranch.branch = '$1'" -c "SELECT string_agg(id || '=' || val, ' ' ORDER BY id) FROM items"; }

q -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL)" \
  -c "INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 6) g" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.create_branch('f')" -c "SELECT rowbranch.create_branch('g')" \
  -c "SET rowbranch.branch = 'f'" -c "UPDATE items SET val = 'own' || id WHERE id IN (3, 6)" \
  -c "RESET rowbranch.branch" -c "UPDATE items SET val = 'main4' WHERE id = 4" >/dev/null

check "a lock on f of a row main overwrote after the fork returns f's version" \
  "$(q -c "SET rowbranch.branch = 'f'" -c "SELECT val FROM items WHERE id = 4 FOR UPDATE")" "v4"
check "rows f locked and never wrote are not in diff" \
  "$(q -c "SELECT string_agg(pk ->> 'id' || ':' || op, ' ' ORDER BY pk ->> 'id') FROM rowbranch.diff('f')")" "3:update 6:update"
check "nor in conflicts, though main changed one of them" "$(q -c "SELECT count(*) FROM rowbranch.conflicts('f')")" "0"
check "nor in merge" "$(q -c "SELECT rowbranch.merge('f')")" "2"
check "main keeps its own value of the locked row" "$(rows main)" "1=v1 2=v2 3=own3 4=main4 5=v5 6=own6"

q -c "SET rowbranch.branch = 'g'" -c "BEGIN" -c "SELECT id FROM items ORDER BY id LIMIT 1 FOR UPDATE" -c "SELECT pg_sleep(2)" -c "COMMIT" >/dev/null &
sleep 0.7
check "ORDER BY ... LIMIT 1 FOR UPDATE leaves the rows it did not return unlocked" \
  "$(q -c "SET rowbranch.branch = 'g'" -c "SET lock_timeout = '300ms'" -c "UPDATE items SET val = 'g2' WHERE id = 2" | tail -1)" ""
wait

DATA=$(q -c "SELECT data_rel::oid FROM rowbranch.enabled WHERE user_rel = 'items'::regclass")
q -c "CREATE ROLE rb_locker" -c "GRANT SELECT (id), UPDATE (val) ON items TO rb_locker" -c "GRANT USAGE ON SCHEMA rowbranch TO rb_locker" >/dev/null
check "a direct call returns no column the caller may not read" \
  "$(q -c "SET rowbranch.branch = 'g'" -c "SET SESSION AUTHORIZATION rb_locker" \
       -c "SELECT r.id || ':' || coalesce(r.val, 'null') FROM rowbranch.lock_row(ROW(5, 'forged')::items, $DATA, 4, 0) r")" "5:null"
check "and stores the branch's row, not the values it was given" "$(rows g)" "1=v1 2=g2 3=v3 4=v4 5=v5 6=v6"
check "nor a row for a role without UPDATE on the table" \
  "$(q -c "SET rowbranch.branch = 'g'" -c "REVOKE UPDATE (val) ON items FROM rb_locker" -c "SET SESSION AUTHORIZATION rb_locker" \
       -c "SELECT rowbranch.lock_row(ROW(1, NULL)::items, $DATA, 4, 0)" | tail -1)" "ERROR:  42501"

q -c "CREATE TABLE other (k int)" -c "INSERT INTO other VALUES (2), (5)" -c "GRANT SELECT ON other TO rb_locker" \
  -c "GRANT UPDATE (val) ON items TO rb_locker" -c "SELECT rowbranch.create_branch('h')" >/dev/null
check "a lock in a subquery needs SELECT on the columns the statement reads" \
  "$(q -c "SET rowbranch.branch = 'h'" -c "SET SESSION AUTHORIZATION rb_locker" -c "SELECT s.id FROM (SELECT id FROM items WHERE id = 6 FOR UPDATE) s")" "6"
check "and no more than a table would" \
  "$(q -c "SET rowbranch.branch = 'h'" -c "SET SESSION AUTHORIZATION rb_locker" -c "SELECT s.val FROM (SELECT val FROM items WHERE id = 6 FOR UPDATE) s" | tail -1)" "ERROR:  42501"
check "a lock in a correlated subquery locks the row of each outer row" \
  "$(q -c "SET rowbranch.branch = 'h'" -c "SELECT string_agg(o.k || ':' || (SELECT val FROM items i WHERE i.id = o.k FOR UPDATE), ' ' ORDER BY o.k) FROM other o")" "2:v2 5:v5"
q -c "SET rowbranch.branch = 'h'" -c "BEGIN" -c "SELECT i.id FROM items i JOIN other o ON o.k = i.id WHERE i.id = 5 FOR UPDATE OF i" -c "SELECT pg_sleep(2)" -c "COMMIT" >/dev/null &
sleep 0.7
check "FOR UPDATE OF in a join leaves a row its WHERE excludes unlocked" \
  "$(q -c "SET rowbranch.branch = 'h'" -c "SET lock_timeout = '300ms'" -c "UPDATE items SET val = 'h2' WHERE id = 2" | tail -1)" ""
wait
queue="WITH n AS (SELECT id FROM items WHERE id = 1 FOR UPDATE) UPDATE items i SET val = 'q1' FROM n WHERE i.id = n.id RETURNING i.id"
check "an UPDATE ... FROM a locking WITH updates the row it locked on a branch that inherits it" \
  "$(q -c "SET rowbranch.branch = 'h'" -c "BEGIN" -c "$queue" -c "ROLLBACK")" "1"
check "and EXPLAIN plans it on the path it runs on" \
  "$(q -c "SET rowbranch.branch = 'h'" -c "EXPLAIN (COSTS OFF) $queue" | head -1 | cut -d' ' -f1-3)" "Insert on data_$DATA"
exit $status
