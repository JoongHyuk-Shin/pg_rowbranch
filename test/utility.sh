#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_utility" -c "DROP ROLE IF EXISTS rb_utility_cleaner" \
  -c "CREATE DATABASE rb_utility" -c "CREATE ROLE rb_utility_cleaner LOGIN"
export PGDATABASE=rb_utility
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
rows() { on "$1" -c "SELECT string_agg(id || '=' || val, ',' ORDER BY id) FROM $2"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL)" -c "INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c')" \
  -c "CREATE TABLE notes (id int PRIMARY KEY, body text)" -c "INSERT INTO notes VALUES (1, 'n')" \
  -c "CREATE TABLE tags (id serial PRIMARY KEY, val text)" -c "INSERT INTO tags (val) VALUES ('red'), ('blue')" \
  -c "CREATE TABLE calc (id int PRIMARY KEY, a int NOT NULL, twice int GENERATED ALWAYS AS (a * 2) STORED, val text)" \
  -c "INSERT INTO calc (id, a, val) VALUES (1, 10, 'x')" \
  -c "CREATE TABLE plain (id int PRIMARY KEY, val text)" -c "INSERT INTO plain VALUES (1, 'p')" \
  -c "CREATE TABLE plain_calc (id int PRIMARY KEY, a int NOT NULL, twice int GENERATED ALWAYS AS (a * 2) STORED, val text)" \
  -c "INSERT INTO plain_calc (id, a, val) VALUES (1, 10, 'x')" \
  -c "CREATE VIEW low AS SELECT id, val FROM plain" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'tags', 'calc', 'notes']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" -c "SELECT rowbranch.create_branch('h', 'f')" \
  -c "GRANT SELECT, TRUNCATE ON items TO rb_utility_cleaner" \
  -c "CREATE FUNCTION notes_deleted() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN PERFORM lower('X'); RETURN NULL; END \$\$" \
  -c "CREATE TRIGGER notes_deleted AFTER DELETE ON notes FOR EACH STATEMENT EXECUTE FUNCTION notes_deleted()" \
  -c "CREATE TABLE secrets (n int)" -c "CREATE SCHEMA mine" -c "GRANT USAGE, CREATE ON SCHEMA mine TO rb_utility_cleaner" \
  -c "GRANT SELECT, TRUNCATE ON notes TO rb_utility_cleaner"
setup -U rb_utility_cleaner -c "CREATE FUNCTION mine.lower(text) RETURNS text LANGUAGE sql AS \$\$ INSERT INTO public.secrets VALUES (1) RETURNING 'x' \$\$"

check "COPY of an enabled table with HEADER" "$(on f -c "COPY items (val, id) TO STDOUT WITH (FORMAT csv, HEADER)" | sed -n '1p;$=')" "val,id
4"
check "COPY of an enabled table leaves out a generated column, like a plain table" \
  "$(on f -c "COPY calc TO STDOUT" -c "COPY plain_calc TO STDOUT")" "1	10	x
1	10	x"
check "COPY naming a generated column of an enabled table" "$(code f -c "COPY calc (twice) TO STDOUT")" "$(code main -c "COPY plain_calc (twice) TO STDOUT")"
check "COPY naming a column twice" "$(code f -c "COPY items (id, id) TO STDOUT")" "42701"
check "COPY naming an unknown column" "$(code f -c "COPY items (nope) TO STDOUT")" "42703"
check "COPY of a plain table and COPY (query) are left alone" "$(q -c "COPY plain TO STDOUT" -c "COPY (SELECT 7) TO STDOUT")" "1	p
7"
check "COPY of a view that is not enabled still fails" "$(code main -c "COPY low TO STDOUT")" "42809"
check "COPY FROM into an enabled table still works" "$(on f -c "COPY items FROM STDIN" <<< $'4\td' && rows f items)" "1=a,2=b,3=c,4=d"

check "the command tag on h is TRUNCATE TABLE" "$(psql -X -At -c "SET rowbranch.branch = 'h'" -c "TRUNCATE items" 2>&1)" "SET
TRUNCATE TABLE"
check "h after its TRUNCATE" "$(rows h items)" ""
check "f keeps its rows after h, created from it, truncates" "$(rows f items)" "1=a,2=b,3=c,4=d"
check "a role with only SELECT and TRUNCATE truncates on f" "$(on f -U rb_utility_cleaner -c "TRUNCATE items" && rows f items)" ""
check "main keeps its rows" "$(rows main items)" "1=a,2=b,3=c"
check "the caller's search_path does not reach the owner's trigger" \
  "$(on f -U rb_utility_cleaner -c "SET search_path = mine, pg_catalog, public" -c "TRUNCATE notes" && q -c "SELECT count(*) FROM secrets" && on f -c "SELECT count(*) FROM notes")" "0
0"
check "TRUNCATE inside a PL/pgSQL block on main" "$(on main -c "BEGIN" -c "DO \$\$ BEGIN TRUNCATE items; END \$\$" -c "SELECT count(*) FROM items" -c "ROLLBACK" && rows main items)" "0
1=a,2=b,3=c"
check "TRUNCATE naming the table twice" "$(on main -c "BEGIN" -c "TRUNCATE items, items" -c "SELECT count(*) FROM items" -c "ROLLBACK")" "0"
check "TRUNCATE in a read-only transaction" "$(on main -c "BEGIN READ ONLY" -c "TRUNCATE items" | grep -o 'ERROR: .*')" \
  "ERROR:  cannot execute TRUNCATE TABLE in a read-only transaction"
check "TRUNCATE of an empty enabled table on an unknown branch" "$(code nope -c "TRUNCATE calc, items" -c "TRUNCATE items")" "RB404"
check "RESTART IDENTITY on an enabled table with a serial key" "$(code f -c "TRUNCATE tags RESTART IDENTITY")" "0A000"
check "RESTART IDENTITY on an enabled table without sequences" "$(on main -c "BEGIN" -c "TRUNCATE items RESTART IDENTITY" -c "SELECT count(*) FROM items" -c "ROLLBACK")" "0"
check "TRUNCATE tags keeps the shared sequence going" "$(on f -c "TRUNCATE tags" -c "INSERT INTO tags (val) VALUES ('green') RETURNING id")" "3"
check "a plain table alone takes the plain path" "$(q -c "BEGIN" -c "TRUNCATE plain RESTART IDENTITY" -c "SELECT count(*) FROM plain" -c "ROLLBACK")" "0"

holder() { psql -X -q -At -c "SET rowbranch.branch = 'f'" -c "BEGIN" -c "TRUNCATE items" -c "SELECT pg_sleep(4)" -c "COMMIT" >/dev/null 2>&1; }
holder & sleep 1
check "main reads and inserts while f holds an uncommitted TRUNCATE" \
  "$(on main -c "SET lock_timeout = '1s'" -c "INSERT INTO items VALUES (9, 'i')" -c "SELECT count(*) FROM items")" "4"
wait
check "f after its TRUNCATE committed" "$(rows f items)" ""
exit $status
