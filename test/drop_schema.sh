#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_ds" -c "DROP ROLE IF EXISTS rb_ds_carol" -c "DROP ROLE IF EXISTS rb_ds_keeper" \
  -c "DROP ROLE IF EXISTS rb_ds_dave" -c "CREATE DATABASE rb_ds" -c "CREATE ROLE rb_ds_carol LOGIN" -c "CREATE ROLE rb_ds_keeper LOGIN" \
  -c "CREATE ROLE rb_ds_dave LOGIN"
export PGDATABASE=rb_ds
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
left_behind() {
  q -c "SELECT (SELECT count(*) FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relname ~ '^(data|base)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE c.oid IN (e.data_rel, e.base_rel)))
             + (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'rowbranch'::regnamespace
                  AND p.proname ~ '^(apply|book|checks|fkeys|push|push_into|put)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE substring(p.proname FROM '[0-9]+$') = substr(e.data_rel::text, 16)))
             + (SELECT count(*) FROM rowbranch.enabled e WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = e.user_rel))
             + (SELECT count(*) FROM rowbranch.foreign_keys k
                 WHERE NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.parent))
             + (SELECT count(*) FROM pg_trigger t WHERE t.tgfoid = 'rowbranch.check_plain_child()'::regprocedure
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.child = t.tgrelid))"
}

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE SCHEMA s" -c "CREATE SCHEMA c AUTHORIZATION rb_ds_carol" \
  -c "CREATE SCHEMA k AUTHORIZATION rb_ds_keeper" -c "CREATE SCHEMA m AUTHORIZATION rb_ds_keeper" -c "CREATE TYPE pair AS (a text, b int)" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL)" -c "INSERT INTO items VALUES (1, 'a')" \
  -c "CREATE TABLE s.things (id int PRIMARY KEY)" -c "CREATE TABLE s.a (id int PRIMARY KEY)" \
  -c "CREATE TABLE s.b (id int PRIMARY KEY, a int REFERENCES s.a (id))" -c "CREATE TABLE s.inside (id int PRIMARY KEY, t int REFERENCES s.things (id))" \
  -c "CREATE TABLE out_child (id int PRIMARY KEY, t int REFERENCES s.things (id))" \
  -c "CREATE TABLE out_plain (id int PRIMARY KEY, t int REFERENCES s.things (id))" \
  -c "INSERT INTO s.things VALUES (1)" -c "INSERT INTO s.a VALUES (1)" -c "INSERT INTO s.b VALUES (1, 1)" -c "INSERT INTO s.inside VALUES (1, 1)" \
  -c "INSERT INTO out_child VALUES (1, 1)" -c "INSERT INTO out_plain VALUES (1, 1)" \
  -c "CREATE TABLE c.own (id int PRIMARY KEY)" -c "ALTER TABLE c.own OWNER TO rb_ds_carol" -c "INSERT INTO c.own VALUES (1)" \
  -c "CREATE TABLE carols (id int PRIMARY KEY)" -c "ALTER TABLE carols OWNER TO rb_ds_carol" \
  -c "CREATE TABLE k.t (id int PRIMARY KEY)" -c "ALTER TABLE k.t OWNER TO rb_ds_dave" -c "INSERT INTO k.t VALUES (1)" \
  -c "CREATE TABLE m.t (id int PRIMARY KEY)" -c "ALTER TABLE m.t OWNER TO rb_ds_dave" \
  -c "CREATE TABLE shapes (id int PRIMARY KEY, c pair)" -c "INSERT INTO shapes VALUES (1, ROW('x', 1))" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 's.things', 's.a', 's.b', 'out_child', 'c.own', 'carols', 'k.t', 'm.t', 'shapes']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')"
setup -c "SET rowbranch.branch = 'f'" -c "UPDATE items SET val = 'f' WHERE id = 1" -c "INSERT INTO s.things VALUES (2)" \
  -c "INSERT INTO s.b VALUES (2, 1)" -c "INSERT INTO c.own VALUES (2)" -c "INSERT INTO k.t VALUES (2)"

setup -c "CREATE FUNCTION refuse_drop() RETURNS event_trigger LANGUAGE plpgsql AS
  \$\$ BEGIN IF current_setting('rb_ds.refuse', true) = 'on' THEN RAISE EXCEPTION 'refused'; END IF; END \$\$" \
  -c "CREATE EVENT TRIGGER refuse_drop ON sql_drop EXECUTE FUNCTION refuse_drop()"
check "DROP SCHEMA ... CASCADE failing after its drops, rolled back to a savepoint, then another statement" \
  "$(q -c "BEGIN" -c "SAVEPOINT a" -c "SET LOCAL rb_ds.refuse = 'on'" -c "DROP SCHEMA s CASCADE" -c "ROLLBACK TO a" -c "CREATE TABLE after_rollback ()" \
       -c "COMMIT" | grep '^ERROR'; on f -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM s.things")" "ERROR:  refused
1,2"
check "DROP SCHEMA ... CASCADE: notices for the keys from tables outside it" \
  "$(q -c "DROP SCHEMA s CASCADE" | grep '^NOTICE:  drop cascades to constraint')" "NOTICE:  drop cascades to constraint out_child_t_fkey on table out_child
NOTICE:  drop cascades to constraint out_plain_t_fkey on table out_plain"
check "nothing left behind after DROP SCHEMA ... CASCADE" "$(left_behind)" "0"
check "the enabled and the plain table outside take any value afterwards, on f" \
  "$(on f -c "INSERT INTO out_child VALUES (2, 99)" -c "INSERT INTO out_plain VALUES (2, 99)" -c "SELECT count(*) FROM out_child, out_plain")" "4"
check "DROP OWNED BY ... CASCADE takes the role's tables in its schema and in another" \
  "$(q -c "DROP OWNED BY rb_ds_carol CASCADE" | grep '^ERROR'; q -c "SELECT to_regclass('c.own'), to_regclass('carols')")" "|"
check "nothing left behind after DROP OWNED BY ... CASCADE" "$(left_behind)" "0"
check "the owner of a schema drops it with a table owned by another role" \
  "$(q -U rb_ds_keeper -c "DROP SCHEMA k CASCADE" | grep '^ERROR'; q -c "SELECT to_regclass('k.t')")" ""
check "nothing left behind after the schema owner's drop" "$(left_behind)" "0"
check "DROP OWNED BY the owner of a schema that holds another role's table" \
  "$(q -c "DROP OWNED BY rb_ds_keeper CASCADE" | grep '^ERROR'; q -c "SELECT to_regclass('m.t')")" ""
check "nothing left behind after that DROP OWNED" "$(left_behind)" "0"
check "diff of f afterwards" "$(q -c "SELECT string_agg(concat_ws(' ', tbl, pk, op), ' | ' ORDER BY tbl::text, pk::text) FROM rowbranch.diff('f')")" \
  'items {"id": 1} update | out_child {"id": 2} insert'
check "merge of f afterwards" "$(q -c "SELECT rowbranch.merge('f')")" "2"
setup -c "SET rowbranch.branch = 'f'" -c "INSERT INTO shapes VALUES (2, ROW('y', 2))" \
  -c "CREATE FUNCTION rows_in(rel regclass) RETURNS bigint LANGUAGE plpgsql AS
        \$\$ DECLARE n bigint; BEGIN EXECUTE format('SELECT count(*) FROM %s', rel) INTO n; RETURN n; END \$\$"
check "DROP TYPE ... CASCADE of a column's type takes the view and keeps the rows of every branch" \
  "$(q -c "DROP TYPE pair CASCADE" | grep '^ERROR'
     q -c "SELECT rows_in(e.data_rel) FROM rowbranch.enabled e WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = e.user_rel)")" "2"
check "DROP EXTENSION ... CASCADE" "$(q -c "DROP EXTENSION pg_rowbranch CASCADE" | grep -c '^ERROR')" "0"

psql -X -q -d postgres -c "DROP DATABASE rb_ds" -c "DROP ROLE rb_ds_carol" -c "DROP ROLE rb_ds_keeper" -c "DROP ROLE rb_ds_dave"
exit $status
