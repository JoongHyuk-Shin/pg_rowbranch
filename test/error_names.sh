#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_error_names" -c "CREATE DATABASE rb_error_names"
export PGDATABASE=rb_error_names
q() { psql -X -q -At "$@" 2>&1; }
named() { q -v VERBOSITY=verbose "$@" | grep -E '^(ERROR|SCHEMA NAME|TABLE NAME|CONSTRAINT NAME):' | sed -e 's/^ERROR: *[0-9A-Z]\{5\}: /ERROR: /' -e 's/: */: /' | paste -sd'|' -; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

q -v ON_ERROR_STOP=1 -c "CREATE EXTENSION pg_rowbranch" -c "CREATE SCHEMA a" -c "CREATE SCHEMA b" \
  -c "CREATE TABLE a.t (id int PRIMARY KEY, code text CONSTRAINT t_code_key UNIQUE)" \
  -c "CREATE TABLE b.t (id int PRIMARY KEY, code text CONSTRAINT t_code_key UNIQUE, qty int CHECK (qty >= 0))" \
  -c "CREATE TABLE b.kid (id int PRIMARY KEY, parent int REFERENCES b.t DEFERRABLE INITIALLY DEFERRED)" \
  -c "CREATE TABLE b.plain_kid (id int PRIMARY KEY, parent int REFERENCES b.t)" \
  -c "CREATE TABLE b.slot (id int PRIMARY KEY, room int4range, CONSTRAINT slot_room_excl EXCLUDE USING gist (room WITH &&))" \
  -c "INSERT INTO a.t VALUES (1, 'x')" -c "INSERT INTO b.t VALUES (1, 'x', 1), (2, 'y', 2)" -c "INSERT INTO b.slot VALUES (1, '[7,9)')" \
  -c "SELECT rowbranch.enable('a.t')" -c "SELECT rowbranch.enable('b.t')" -c "SELECT rowbranch.enable('b.kid')" \
  -c "SELECT rowbranch.enable('b.slot')" -c "SELECT rowbranch.create_branch('f')" >/dev/null || { echo "FAIL setup"; exit 1; }

check "b.t's unique index, stored as t_code_key1, is named t_code_key when it refuses a value on main" \
  "$(named -c "INSERT INTO b.t VALUES (3, 'y', 3)")" \
  'ERROR: duplicate key value violates unique constraint "t_code_key"|SCHEMA NAME: b|TABLE NAME: t|CONSTRAINT NAME: t_code_key'
check "a primary key violation on b.t names b.t's primary key" \
  "$(named -c "INSERT INTO b.t VALUES (1, 'z', 3)")" \
  'ERROR: duplicate key value violates unique constraint "t_pkey"|SCHEMA NAME: b|TABLE NAME: t|CONSTRAINT NAME: t_pkey'
check "COPY FROM that breaks a CHECK names b.t" \
  "$(printf '5\tq\t-1\n' | named -c "COPY b.t FROM STDIN")" \
  'ERROR: new row for relation "t" violates check constraint "t_qty_check"|SCHEMA NAME: b|TABLE NAME: t|CONSTRAINT NAME: t_qty_check'
check "a deferred key broken on f names b.kid at COMMIT" \
  "$(named -c "SET rowbranch.branch = 'f'" -c "BEGIN" -c "INSERT INTO b.kid VALUES (1, 99)" -c "COMMIT")" \
  'ERROR: insert or update on table "kid" violates foreign key constraint "kid_parent_fkey"|SCHEMA NAME: b|TABLE NAME: kid|CONSTRAINT NAME: kid_parent_fkey'
check "a plain table's key to b.t names the plain table" \
  "$(named -c "INSERT INTO b.plain_kid VALUES (1, 99)")" \
  'ERROR: insert or update on table "plain_kid" violates foreign key constraint "plain_kid_parent_fkey"|SCHEMA NAME: b|TABLE NAME: plain_kid|CONSTRAINT NAME: plain_kid_parent_fkey'
check "deleting a row of b.t that a plain table references names the plain table" \
  "$(q -c "INSERT INTO b.plain_kid VALUES (2, 2)" >/dev/null; named -c "DELETE FROM b.t WHERE id = 2")" \
  'ERROR: update or delete on table "t" violates foreign key constraint "plain_kid_parent_fkey" on table "plain_kid"|SCHEMA NAME: b|TABLE NAME: plain_kid|CONSTRAINT NAME: plain_kid_parent_fkey'
check "an exclusion constraint refusing an inherited value on f names b.slot" \
  "$(named -c "SET rowbranch.branch = 'f'" -c "INSERT INTO b.slot VALUES (2, '[8,10)')")" \
  'ERROR: conflicting key value violates exclusion constraint "slot_room_excl"|SCHEMA NAME: b|TABLE NAME: slot|CONSTRAINT NAME: slot_room_excl'
check "an error outside class 23 raised on the storage table keeps its fields" \
  "$(named -c "INSERT INTO b.t VALUES (6, 'w', 1 / 0)")" \
  'ERROR: division by zero'

psql -X -q -d postgres -c "DROP DATABASE rb_error_names"
exit $status
