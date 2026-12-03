#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_deep_reads" -c "CREATE DATABASE rb_deep_reads" || exit 1
export PGDATABASE=rb_deep_reads
q() { psql -X -q -At -v ON_ERROR_STOP=1 "$@" 2>&1; }
status=0
check() {
  if [ -z "$3" ] || grep -qi 'error' <<<"$3"; then echo "FAIL $1: the plain tables gave [$3]"; status=1
  elif [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi
}
both() { q -c "SET rowbranch.branch = '$1'" -c "${2//TBL/items}" >/dev/null; q -c "${2//TBL/p_$1}" >/dev/null; }
fork() { q -c "SELECT rowbranch.create_branch('$1', '$2')" -c "CREATE TABLE p_$1 AS SELECT * FROM p_$2" >/dev/null; }
ROWS="SELECT string_agg(id || '=' || val, ' ' ORDER BY id) FROM"
rows() { q -c "SET rowbranch.branch = '$1'" -c "$ROWS items"; }
plain() { q -c "$ROWS p_$1"; }

q -c "CREATE EXTENSION pg_rowbranch" -c "SET client_min_messages = warning" -c "DROP ROLE IF EXISTS rb_deep_reader" \
  -c "CREATE ROLE rb_deep_reader" -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL)" \
  -c "INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 30) g" \
  -c "CREATE TABLE p_main AS SELECT * FROM items" -c "SELECT rowbranch.enable('items')" >/dev/null || exit 1
check "items is enabled" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "1"
fork f main
both f "UPDATE TBL SET val = 'f' WHERE id <= 6; DELETE FROM TBL WHERE id IN (7, 8); INSERT INTO TBL VALUES (101, 'f101')"
both main "UPDATE TBL SET val = 'm-late' WHERE id = 9; DELETE FROM TBL WHERE id = 10"
fork g f
both g "UPDATE TBL SET val = 'g' WHERE id IN (2, 11); DELETE FROM TBL WHERE id = 3; INSERT INTO TBL VALUES (7, 'g7')"
both f "UPDATE TBL SET val = 'f-late' WHERE id = 4; INSERT INTO TBL VALUES (102, 'f102'); DELETE FROM TBL WHERE id = 12"
fork h g
both h "UPDATE TBL SET val = 'h' WHERE id = 13; DELETE FROM TBL WHERE id = 101"
both g "UPDATE TBL SET val = 'g-late' WHERE id IN (5, 14)"
fork i h
both i "UPDATE TBL SET val = 'i' WHERE id = 15; INSERT INTO TBL VALUES (8, 'i8')"
both h "UPDATE TBL SET val = 'h-late' WHERE id = 16; DELETE FROM TBL WHERE id = 17"
fork j i
both j "DELETE FROM TBL WHERE id = 7; UPDATE TBL SET val = 'j' WHERE id = 1"
fork k j
both k "INSERT INTO TBL VALUES (3, 'k3'); UPDATE TBL SET val = 'k' WHERE id = 18"
both j "UPDATE TBL SET val = 'j-late' WHERE id = 19"
both i "UPDATE TBL SET val = 'i-late' WHERE id = 20"

for b in main f g h i j k; do
  check "rows on $b as on a plain table holding them" "$(rows $b)" "$(plain $b)"
done

q -c "GRANT SELECT ON items TO rb_deep_reader" >/dev/null
for b in h k; do
  check "rows on $b read by a role that is not the owner" \
    "$(q -c "SET ROLE rb_deep_reader" -c "SET rowbranch.branch = '$b'" -c "$ROWS items")" "$(plain $b)"
done

q -c "SELECT rowbranch.create_branch('x', 'h')" >/dev/null
check "a generic plan made on x, a branch of h, run again after another session made x again from k" \
  "$(q <<SQL | tr '\n' '|'
SET plan_cache_mode = force_generic_plan;
SET rowbranch.branch = 'x';
PREPARE all_rows AS $ROWS items;
CREATE FUNCTION pg_temp.all_rows() RETURNS text LANGUAGE plpgsql AS \$\$ DECLARE r text; BEGIN $ROWS items INTO r; RETURN r; END \$\$;
EXECUTE all_rows;
SELECT pg_temp.all_rows();
\! psql -X -q -c "SELECT rowbranch.drop_branch('x')" -c "SELECT rowbranch.create_branch('x', 'k')" > /dev/null
EXECUTE all_rows;
SELECT pg_temp.all_rows();
SQL
)" "$(plain h)|$(plain h)|$(plain k)|$(plain k)|"
exit $status
