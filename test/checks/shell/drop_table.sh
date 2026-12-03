#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_drop" -c "DROP ROLE IF EXISTS rb_drop_keeper" -c "DROP ROLE IF EXISTS rb_drop_maker" \
  -c "CREATE DATABASE rb_drop" -c "CREATE ROLE rb_drop_keeper LOGIN" -c "CREATE ROLE rb_drop_maker LOGIN"
export PGDATABASE=rb_drop
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
left_behind() {
  q -c "SELECT (SELECT count(*) FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relname ~ '^(data|base)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE c.oid IN (e.data_rel, e.base_rel)))
             + (SELECT count(*) FROM pg_proc p WHERE p.pronamespace = 'rowbranch'::regnamespace
                  AND p.proname ~ '^(apply|book|fkeys|push|push_into|put)_[0-9]+$'
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE substring(p.proname FROM '[0-9]+$') = substr(e.data_rel::text, 16)))
             + (SELECT count(*) FROM rowbranch.foreign_keys k
                 WHERE NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.parent))
             + (SELECT count(*) FROM pg_trigger t WHERE t.tgfoid = 'rowbranch.check_plain_child()'::regprocedure
                  AND NOT EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.child = t.tgrelid))"
}

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE SCHEMA kept AUTHORIZATION rb_drop_keeper" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL)" -c "INSERT INTO items VALUES (1, 'a')" \
  -c "CREATE TABLE a_parent (id int PRIMARY KEY)" -c "CREATE TABLE a_child (id int PRIMARY KEY, p int REFERENCES a_parent (id))" \
  -c "CREATE TABLE b_parent (id int PRIMARY KEY)" -c "CREATE TABLE b_child (id int PRIMARY KEY, p int REFERENCES b_parent (id))" \
  -c "CREATE TABLE c_parent (id int PRIMARY KEY)" -c "CREATE TABLE c_child (id int PRIMARY KEY, p int REFERENCES c_parent (id))" \
  -c "CREATE TABLE c_plain (id int PRIMARY KEY, c int REFERENCES c_child (id))" \
  -c "INSERT INTO a_parent VALUES (1)" -c "INSERT INTO a_child VALUES (1, 1)" -c "INSERT INTO b_parent VALUES (1)" -c "INSERT INTO b_child VALUES (1, 1)" \
  -c "INSERT INTO c_parent VALUES (1)" -c "INSERT INTO c_child VALUES (1, 1)" -c "INSERT INTO c_plain VALUES (1, 1)" \
  -c "CREATE TABLE kept.t (id int PRIMARY KEY)" -c "ALTER TABLE kept.t OWNER TO rb_drop_maker" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'a_parent', 'a_child', 'b_parent', 'c_parent', 'c_child', 'kept.t']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')"

check "DROP VIEW on an enabled table's name" "$(code main -c "DROP VIEW items")" "42809"
check "DROP VIEW IF EXISTS on an enabled table's name" "$(code main -c "DROP VIEW IF EXISTS items")" "42809"
check "an enabled parent of an enabled child" "$(code main -c "DROP TABLE a_parent")" "2BP01"
check "an enabled parent of a plain child" "$(code main -c "DROP TABLE b_parent")" "2BP01"
check "an enabled table that is a parent and a child" "$(code main -c "DROP TABLE c_child")" "2BP01"
check "nothing changed on f after the refusals" "$(on f -c "SELECT (SELECT count(*) FROM a_child) + (SELECT count(*) FROM b_parent) + (SELECT count(*) FROM c_child)")" "3"

check "CASCADE from an enabled parent: its enabled child takes any key afterwards, on f" \
  "$(q -c "DROP TABLE a_parent CASCADE" && on f -c "INSERT INTO a_child VALUES (2, 99)" -c "SELECT count(*) FROM a_child")" "NOTICE:  drop cascades to constraint a_child_p_fkey on table a_child
2"
check "CASCADE from an enabled parent: its plain child takes any key afterwards" \
  "$(q -c "DROP TABLE b_parent CASCADE" && q -c "INSERT INTO b_child VALUES (2, 99)" -c "SELECT count(*) FROM b_child")" "NOTICE:  drop cascades to constraint b_child_p_fkey on table b_child
2"
check "an enabled child and the plain table that references it, in one statement" \
  "$(q -c "DROP TABLE c_child, c_plain" && on f -c "DELETE FROM c_parent WHERE id = 1" -c "INSERT INTO c_parent VALUES (2)" -c "SELECT string_agg(id::text, ',') FROM c_parent")" "2"
check "the owner of the schema drops a table it does not own" "$(q -U rb_drop_keeper -c "DROP TABLE kept.t" && q -c "SELECT to_regclass('kept.t')")" ""
check "two enabled tables in one statement" "$(q -c "DROP TABLE items, a_child" && code f -c "SELECT * FROM a_child")" "42P01"
check "what is left enabled" "$(q -c "SELECT string_agg(user_rel::text, ',' ORDER BY user_rel::text) FROM rowbranch.enabled")" "c_parent"
check "nothing of the dropped tables left behind" "$(left_behind)" "0"
check "diff of f afterwards" "$(q -c "SELECT string_agg(concat_ws(' ', tbl, pk, op), ' | ' ORDER BY pk::text) FROM rowbranch.diff('f')")" \
  'c_parent {"id": 1} delete | c_parent {"id": 2} insert'
check "merge of f afterwards" "$(q -c "SELECT rowbranch.merge('f')" && q -c "SELECT string_agg(id::text, ',') FROM c_parent")" "2
2"

psql -X -q -d postgres -c "DROP DATABASE rb_drop" -c "DROP ROLE rb_drop_keeper" -c "DROP ROLE rb_drop_maker"
exit $status
