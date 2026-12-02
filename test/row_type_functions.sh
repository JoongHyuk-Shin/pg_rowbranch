#!/bin/bash
set -euo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -c "DROP DATABASE IF EXISTS rb_row_types" -c "DROP DATABASE IF EXISTS rb_row_types_copy" \
  -c "CREATE DATABASE rb_row_types" -c "CREATE DATABASE rb_row_types_copy"
q() { psql -X -q -At -v ON_ERROR_STOP=1 "$@"; }
state() {
  local found
  found=$(psql -X -q -At -d "$1" -c '\set VERBOSITY sqlstate' -c "$2" 2>&1 >/dev/null | sed -n 's/^.*ERROR:  \([0-9A-Z]\{5\}\)$/\1/p' | head -1)
  echo "${found:-ok}"
}
expect() {
  if [ "$2" != "$3" ]; then echo "FAIL $1: expected [$3], got [$2]"; exit 1; fi
  echo "PASS $1"
}

OBJECTS='CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, note text, extra int);
INSERT INTO {t} VALUES (1, 10, '"'a'"', 1), (2, 20, '"'b'"', 2);
CREATE FUNCTION {t}_all() RETURNS SETOF {t} LANGUAGE plpgsql AS $$ BEGIN RETURN QUERY SELECT * FROM {t} ORDER BY id; END $$;
CREATE FUNCTION {t}_label(r {t}) RETURNS text LANGUAGE sql AS $$ SELECT r.id::text || '"':'"' || r.note $$;
CREATE FUNCTION {t}_labels(r {t}[]) RETURNS text LANGUAGE sql AS $$ SELECT string_agg(x.note, '"','"') FROM unnest(r) x $$;
CREATE FUNCTION {t}_eq(a {t}, b {t}) RETURNS boolean LANGUAGE sql AS $$ SELECT a.id = b.id $$;
CREATE OPERATOR === (LEFTARG = {t}, RIGHTARG = {t}, FUNCTION = {t}_eq);
CREATE FUNCTION {t}_text(r {t}) RETURNS text LANGUAGE sql AS $$ SELECT '"'row '"' || r.id $$;
CREATE CAST ({t} AS text) WITH FUNCTION {t}_text({t});
CREATE FUNCTION {t}_acc(s text, r {t}) RETURNS text LANGUAGE sql AS $$ SELECT coalesce(s || '"'+'"', '"''"') || r.note $$;
CREATE AGGREGATE {t}_notes({t}) (SFUNC = {t}_acc, STYPE = text);
CREATE DOMAIN {t}_d AS {t};
CREATE FUNCTION {t}_dom(r {t}_d) RETURNS int LANGUAGE sql AS $$ SELECT (r).code $$;
CREATE TYPE {t}_pair AS (s {t}, n int);
CREATE FUNCTION {t}_pair_of(r {t}) RETURNS {t}_pair LANGUAGE sql AS $$ SELECT ROW(r, 7)::{t}_pair $$;
CREATE PROCEDURE {t}_proc(r {t}, INOUT t text) LANGUAGE plpgsql AS $$ BEGIN t := r.note; END $$;'
CALLS='SELECT {t}_label(s), {t}_labels(ARRAY[s]), s === s, s::text, {t}_dom(s::{t}_d), (({t}_pair_of(s)).s).note FROM {t} s ORDER BY id;
SELECT {t}_notes(s ORDER BY id) FROM {t} s;
SELECT id, note FROM {t}_all();
DO $$ DECLARE r {t}; t text; BEGIN SELECT * INTO r FROM {t} WHERE id = 2; CALL {t}_proc(r, t); PERFORM set_config('"'rb.proc'"', t, false); END $$;
SELECT current_setting('"'rb.proc'"');'

same() {
  local what=$1 db=$2 branch=$3 sql=$4
  expect "$what" "$(q -d "$db" -c "SET rowbranch.branch = '$branch'" -c "${sql//\{t\}/shop}" 2>&1)" "$(q -d "$db" -c "${sql//\{t\}/twin}" 2>&1)"
}

q -d rb_row_types -c "CREATE EXTENSION pg_rowbranch" -c "${OBJECTS//\{t\}/shop}" -c "${OBJECTS//\{t\}/twin}" \
  -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.create_branch('f')" >/dev/null
same "functions, an operator, a cast, an aggregate, a domain, a composite type and a procedure over the row type, on main" rb_row_types main "$CALLS"
q -d rb_row_types -c "SET rowbranch.branch = 'f'" -c "INSERT INTO shop VALUES (3, 30, 'c', 3)" >/dev/null
q -d rb_row_types -c "INSERT INTO twin VALUES (3, 30, 'c', 3)" >/dev/null
same "the same calls on branch f after an insert there" rb_row_types f "$CALLS"
q -d rb_row_types -c "SELECT rowbranch.merge('f')" >/dev/null
expect "the row type keeps the table's name and belongs to the view; the storage table has its own" \
  "$(q -d rb_row_types -c "SELECT string_agg(format('%s %s %s %s', t.oid::regtype, t.typrelid::regclass, a.typname, a.typnamespace::regnamespace), ' | ' ORDER BY t.typnamespace::regnamespace::text) FROM pg_type t JOIN pg_type a ON a.oid = t.typarray WHERE t.typrelid IN ('shop'::regclass, (SELECT e.data_rel FROM rowbranch.enabled e WHERE e.user_rel = 'shop'::regclass))" | sed 's/data_[0-9]*/data_N/g')" \
  "shop shop _shop public | rowbranch.data_N rowbranch.data_N _data_N rowbranch"

for change in "ALTER TABLE {t} ADD COLUMN later int DEFAULT 5" "ALTER TABLE {t} DROP COLUMN extra" "ALTER TABLE {t} ALTER COLUMN code TYPE bigint"; do
  q -d rb_row_types -c "${change//\{t\}/shop}" -c "${change//\{t\}/twin}" >/dev/null
  same "the calls on main after ${change//\{t\}/the table}" rb_row_types main "$CALLS"
done

pg_dump -d rb_row_types | q -d rb_row_types_copy -f - >/dev/null
same "the calls in a restored copy, on main" rb_row_types_copy main "$CALLS"
same "the calls in a restored copy, on f" rb_row_types_copy f "$CALLS"
q -d rb_row_types_copy -c "SELECT rowbranch.merge('f')" -c "SELECT rowbranch.drop_branch('f')" -c "SELECT rowbranch.disable('shop')" >/dev/null
same "the calls in the restored copy after disable()" rb_row_types_copy main "$CALLS"

q -d rb_row_types -c "SELECT rowbranch.merge('f')" -c "SELECT rowbranch.drop_branch('f')" -c "SELECT rowbranch.disable('shop')" >/dev/null
same "the calls after disable()" rb_row_types main "$CALLS"
expect "after disable() nothing of the swap is left" \
  "$(q -d rb_row_types -c "SELECT count(*) FROM pg_type WHERE typname LIKE 'rowbranch\_swap\_%' OR typname LIKE '%disabled%'")|$(q -d rb_row_types -c "SELECT typrelid::regclass FROM pg_type WHERE oid = 'shop'::regtype")" "0|shop"
q -d rb_row_types -c "SELECT rowbranch.enable('shop')" >/dev/null
same "the calls after a second enable()" rb_row_types main "$CALLS"

q -d rb_row_types -c "CREATE TABLE kept (id int PRIMARY KEY, note text)" -c "CREATE TABLE kept_arrays (k int, p kept[])" \
  -c "CREATE TABLE nested (id int PRIMARY KEY, note text)" -c "CREATE DOMAIN nested_d AS nested" -c "CREATE TYPE nested_c AS (x nested_d)" \
  -c "CREATE TABLE nested_keeper (k int, c nested_c)" >/dev/null
expect "enable() of a table whose row type is stored in an array column of another table" "$(state rb_row_types "SELECT rowbranch.enable('kept')")" "RB400"
expect "the refusal names the table and the column" \
  "$(psql -X -q -At -d rb_row_types -c "SELECT rowbranch.enable('kept')" 2>&1 | grep -o 'row type of table [a-z_.]* is stored in column [a-z_.]*' || true)" \
  "row type of table public.kept is stored in column public.kept_arrays.p"
expect "enable() of a table whose row type is stored through a domain and a composite type" "$(state rb_row_types "SELECT rowbranch.enable('nested')")" "RB400"
expect "both refused tables stay as they were" \
  "$(q -d rb_row_types -c "SELECT string_agg(relkind::text, ',' ORDER BY relname) FROM pg_class WHERE relname IN ('kept', 'nested')")|$(q -d rb_row_types -c "SELECT count(*) FROM rowbranch.enabled")" "r,r|1"

q -d rb_row_types -c "CREATE TABLE later (id int PRIMARY KEY, a int, b int)" -c "INSERT INTO later VALUES (1, 1, 1)" -c "SELECT rowbranch.enable('later')" \
  -c "CREATE TABLE later_keeper (k int, s later)" -c "INSERT INTO later_keeper SELECT id, l FROM later l" >/dev/null
expect "DROP COLUMN and disable() while a column made after enable() stores the row type" \
  "$(state rb_row_types "ALTER TABLE later DROP COLUMN b")|$(state rb_row_types "SELECT rowbranch.disable('later')")" "RB400|RB400"
q -d rb_row_types -c "DROP TABLE later_keeper" -c "ALTER TABLE later DROP COLUMN b" -c "SELECT rowbranch.disable('later')" >/dev/null
expect "both work once that column is gone" "$(q -d rb_row_types -c "SELECT l FROM later l")" "(1,1)"

psql -X -q -c "DROP DATABASE rb_row_types" -c "DROP DATABASE rb_row_types_copy"
