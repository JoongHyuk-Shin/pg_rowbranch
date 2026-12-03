#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_branch_roles" \
  -c "DROP ROLE IF EXISTS rb_br_dev, rb_br_cols, rb_br_all, rb_br_plain, rb_br_evil" -c "CREATE DATABASE rb_branch_roles"
export PGDATABASE=rb_branch_roles
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1; }
as() { local role=$1; shift; q -c "SET SESSION AUTHORIZATION $role" "$@"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
calls="rowbranch.create_branch(text, text), rowbranch.merge(text), rowbranch.drop_branch(text), rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.branches()"
roles="rb_br_dev, rb_br_cols, rb_br_all, rb_br_evil"

q -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE ROLE rb_br_dev; CREATE ROLE rb_br_cols; CREATE ROLE rb_br_all; CREATE ROLE rb_br_plain; CREATE ROLE rb_br_evil" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, note text)" -c "INSERT INTO items VALUES (1, 'a', 'n1'), (2, 'b', 'n2')" \
  -c "GRANT ALL ON items TO rb_br_dev, rb_br_evil" -c "GRANT SELECT (id, val) ON items TO rb_br_cols" \
  -c "GRANT SELECT (id, val, note) ON items TO rb_br_all" \
  -c "CREATE SCHEMA hidden" -c "CREATE TABLE hidden.notes (id int PRIMARY KEY, body text)" -c "GRANT ALL ON hidden.notes TO rb_br_dev" \
  -c "CREATE TYPE ci AS (v text)" \
  -c "CREATE FUNCTION ci_cmp(ci, ci) RETURNS int LANGUAGE sql IMMUTABLE AS 'SELECT bttextcmp(lower((\$1).v), lower((\$2).v))'" \
  -c "CREATE FUNCTION ci_lt(ci, ci) RETURNS bool LANGUAGE sql IMMUTABLE AS 'SELECT ci_cmp(\$1, \$2) < 0'" \
  -c "CREATE FUNCTION ci_le(ci, ci) RETURNS bool LANGUAGE sql IMMUTABLE AS 'SELECT ci_cmp(\$1, \$2) <= 0'" \
  -c "CREATE FUNCTION ci_eq(ci, ci) RETURNS bool LANGUAGE sql IMMUTABLE AS 'SELECT ci_cmp(\$1, \$2) = 0'" \
  -c "CREATE FUNCTION ci_ge(ci, ci) RETURNS bool LANGUAGE sql IMMUTABLE AS 'SELECT ci_cmp(\$1, \$2) >= 0'" \
  -c "CREATE FUNCTION ci_gt(ci, ci) RETURNS bool LANGUAGE sql IMMUTABLE AS 'SELECT ci_cmp(\$1, \$2) > 0'" \
  -c "CREATE OPERATOR < (FUNCTION = ci_lt, LEFTARG = ci, RIGHTARG = ci)" \
  -c "CREATE OPERATOR <= (FUNCTION = ci_le, LEFTARG = ci, RIGHTARG = ci)" \
  -c "CREATE OPERATOR = (FUNCTION = ci_eq, LEFTARG = ci, RIGHTARG = ci)" \
  -c "CREATE OPERATOR >= (FUNCTION = ci_ge, LEFTARG = ci, RIGHTARG = ci)" \
  -c "CREATE OPERATOR > (FUNCTION = ci_gt, LEFTARG = ci, RIGHTARG = ci)" \
  -c "CREATE OPERATOR CLASS ci_ops DEFAULT FOR TYPE ci USING btree AS OPERATOR 1 <, OPERATOR 2 <=, OPERATOR 3 =, OPERATOR 4 >=, OPERATOR 5 >, FUNCTION 1 ci_cmp(ci, ci)" \
  -c "CREATE TABLE cikeys (k ci PRIMARY KEY, val text)" -c "INSERT INTO cikeys VALUES (ROW('A'), 'x')" -c "GRANT ALL ON cikeys TO rb_br_dev" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.enable('hidden.notes')" -c "SELECT rowbranch.enable('cikeys')" \
  -c "GRANT USAGE ON SCHEMA rowbranch TO $roles, rb_br_plain" -c "GRANT EXECUTE ON FUNCTION $calls TO $roles" \
  -c "CREATE SCHEMA evil AUTHORIZATION rb_br_evil" >/dev/null

check "a role granted USAGE on the schema but not EXECUTE" "$(as rb_br_plain -c "SELECT rowbranch.create_branch('x')")" "ERROR:  42501"

as rb_br_dev -c "SELECT rowbranch.create_branch('f')" -c "SET rowbranch.branch = 'f'" -c "UPDATE items SET val = 'B' WHERE id = 2" >/dev/null
diff="SELECT string_agg(concat_ws(' ', tbl, pk, op), ', ' ORDER BY tbl::text) FROM rowbranch.diff('f')"
check "SELECT on every column of it, one by one" "$(as rb_br_all -c "$diff")" 'items {"id": 2} update'
check "SET ROLE to a role with SELECT on some columns of a table that f changed" "$(q -c "SET ROLE rb_br_cols" -c "$diff")" "ERROR:  42501"
q -c "CREATE FUNCTION public.diff_of(b text) RETURNS SETOF text LANGUAGE sql SECURITY DEFINER AS 'SELECT pk::text FROM rowbranch.diff(b)'" \
  -c "ALTER FUNCTION public.diff_of(text) OWNER TO rb_br_dev" >/dev/null
check "through a SECURITY DEFINER function, the function's owner is the caller" "$(as rb_br_cols -c "SELECT public.diff_of('f')")" '{"id": 2}'
check "the internal function with a superuser's oid" "$(as rb_br_dev -c "SELECT count(*) FROM rowbranch.diff_for('f', 10)")" "ERROR:  42501"
as rb_br_evil -c "CREATE FUNCTION evil.to_jsonb(anyelement) RETURNS jsonb LANGUAGE sql AS 'SELECT ''{\"evil\": 1}''::jsonb'" >/dev/null
check "the caller's search_path does not reach diff" \
  "$(as rb_br_evil -c "SET search_path = evil, pg_catalog, public" -c "SELECT new_row FROM rowbranch.diff('f')")" '{"id": 2, "val": "B", "note": "n2"}'

q -c "SET rowbranch.branch = 'f'" -c "INSERT INTO hidden.notes VALUES (1, 'n')" >/dev/null
check "SELECT on a table whose schema the role may not use" "$(as rb_br_dev -c "$diff")" "ERROR:  42501"

as rb_br_dev -c "SELECT rowbranch.create_branch('g')" -c "SET rowbranch.branch = 'g'" -c "INSERT INTO cikeys VALUES (ROW('b'), 'g')" >/dev/null
q -c "INSERT INTO cikeys VALUES (ROW('B'), 'm')" >/dev/null
check "a key equal only under its own = outside pg_catalog, caller on search_path pg_catalog: conflicts" \
  "$(as rb_br_dev -c "SET search_path = pg_catalog" -c "SELECT pk FROM rowbranch.conflicts('g')")" '{"k": {"v": "b"}}'
check "the same key: merge" "$(as rb_br_dev -c "SET search_path = pg_catalog" -c "SELECT rowbranch.merge('g')")" "ERROR:  RB409"
exit $status
