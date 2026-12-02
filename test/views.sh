#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_views" -c "CREATE DATABASE rb_views"
export PGDATABASE=rb_views
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

q -c "CREATE EXTENSION pg_rowbranch" -c "SET client_min_messages = warning" -c "DROP ROLE IF EXISTS rb_views_reader" \
  -c "DROP ROLE IF EXISTS rb_views_owner" -c "CREATE ROLE rb_views_reader" -c "CREATE ROLE rb_views_owner" \
  -c "CREATE TABLE a (id int PRIMARY KEY, val text NOT NULL)" -c "CREATE TABLE b (id int PRIMARY KEY, a_id int, note text)" \
  -c "INSERT INTO a VALUES (1, 'x'), (2, 'y')" -c "INSERT INTO b VALUES (10, 1, 'n1'), (11, 2, 'n2')" \
  -c "CREATE VIEW guarded WITH (security_barrier = true) AS SELECT id, val FROM a WHERE id > 0 WITH LOCAL CHECK OPTION" \
  -c "COMMENT ON VIEW guarded IS 'kept'" -c "GRANT SELECT (id) ON guarded TO rb_views_reader" \
  -c "ALTER VIEW guarded ALTER COLUMN val SET DEFAULT 'dflt'" \
  -c "CREATE VIEW joined AS SELECT a.id, a.val, b.note FROM a JOIN b ON b.a_id = a.id" \
  -c "GRANT SELECT ON a, b TO rb_views_owner" -c "ALTER VIEW joined OWNER TO rb_views_owner" \
  -c "SELECT rowbranch.enable('a')" -c "SELECT rowbranch.enable('b')" -c "SELECT rowbranch.create_branch('f')" >/dev/null

check "options of a view made before enable()" "$(q -c "SELECT reloptions FROM pg_class WHERE oid = 'guarded'::regclass")" \
  "{security_barrier=true,check_option=local}"
check "comment, column grant and owner of views made before enable()" \
  "$(q -c "SELECT obj_description('guarded'::regclass, 'pg_class') || ' ' || (SELECT attacl FROM pg_attribute WHERE attrelid = 'guarded'::regclass AND attname = 'id')::text || ' ' || (SELECT relowner::regrole FROM pg_class WHERE oid = 'joined'::regclass)")" \
  "kept {rb_views_reader=r/postgres} rb_views_owner"
on f -c "UPDATE a SET val = 'X' WHERE id = 1" -c "DELETE FROM b WHERE id = 11" -c "INSERT INTO guarded (id) VALUES (3)" >/dev/null
check "check option of a view made before enable() on f" "$(code f -c "INSERT INTO guarded VALUES (-1, 'neg')")" "44000"
check "f through a view with options and a column default" "$(on f -c "SELECT string_agg(id || val, ' ' ORDER BY id) FROM guarded")" "1X 2y 3dflt"
check "f through a view over two tables enabled one after the other" \
  "$(on f -c "SELECT string_agg(id || val || note, ' ' ORDER BY id) FROM joined")" "1Xn1"
check "main through that view" "$(q -c "SELECT string_agg(id || val || note, ' ' ORDER BY id) FROM joined")" "1xn1 2yn2"

q -c "SELECT rowbranch.drop_branch('f')" -c "CREATE TABLE w (id int PRIMARY KEY, val text)" -c "CREATE TABLE other (id int)" >/dev/null
refused() {
  check "enable refuses a table with $1" "$(code main -c "$2" -c "SELECT rowbranch.enable('w')")" "RB400"
  q -c "$3" >/dev/null
}
refused "a view of a system column" "CREATE VIEW sys AS SELECT ctid, id FROM w" "DROP VIEW sys"
refused "a materialized view" "CREATE MATERIALIZED VIEW mv AS SELECT * FROM w" "DROP MATERIALIZED VIEW mv"
refused "a rule on another table" "CREATE RULE r AS ON INSERT TO other DO ALSO INSERT INTO w VALUES (NEW.id, 'rule')" "DROP RULE r ON other"
refused "a rule of its own" "CREATE RULE own AS ON INSERT TO w DO ALSO NOTIFY w" "DROP RULE own ON w"
refused "a function with a SQL-standard body" "CREATE FUNCTION wcount() RETURNS bigint LANGUAGE sql BEGIN ATOMIC SELECT count(*) FROM w; END" \
  "DROP FUNCTION wcount()"
refused "a policy on another table" "CREATE POLICY p ON other USING (id IN (SELECT id FROM w))" "DROP POLICY p ON other"
check "the refused table is untouched" "$(q -c "SELECT relnamespace::regnamespace || ' ' || relkind::text FROM pg_class WHERE relname = 'w'")" "public r"
q -c "SELECT rowbranch.enable('w')" >/dev/null
check "the table is enabled once nothing refers to it" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "3"

q -c "CREATE TABLE wr (id int PRIMARY KEY, val text)" -c "INSERT INTO wr VALUES (1, 'a')" -c "CREATE VIEW whole AS SELECT wr FROM wr" \
  -c "SELECT rowbranch.enable('wr')" -c "SELECT rowbranch.create_branch('g')" >/dev/null
check "a view of the table's whole row made before enable() keeps its column type and reads the branch" \
  "$(on g -c "INSERT INTO wr VALUES (2, 'b')" -c "SELECT format_type(atttypid, NULL) FROM pg_attribute WHERE attrelid = 'whole'::regclass AND attnum = 1" \
       -c "SELECT string_agg(wr::text, ' ' ORDER BY (wr).id) FROM whole" | paste -sd ' ')" "wr (1,a) (2,b)"
q -c "SELECT rowbranch.drop_branch('g')" >/dev/null

q -c "CREATE TABLE t (id int PRIMARY KEY)" -c "INSERT INTO t VALUES (1)" >/dev/null
check "f and main through a temporary view made before enable() in the same session" \
  "$(q -c "CREATE TEMP VIEW tv AS SELECT id FROM t" -c "SELECT rowbranch.enable('t')" -c "SELECT rowbranch.create_branch('f')" \
       -c "SET rowbranch.branch = 'f'" -c "INSERT INTO t VALUES (2)" -c "SELECT count(*) FROM tv" -c "RESET rowbranch.branch" \
       -c "SELECT count(*) FROM tv" | tail -2 | paste -sd ' ')" "2 1"
exit $status
