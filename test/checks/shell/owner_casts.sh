#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_owner_casts" -c "DROP ROLE IF EXISTS rb_oca_texter" \
  -c "CREATE DATABASE rb_owner_casts" -c "CREATE ROLE rb_oca_texter LOGIN"
export PGDATABASE=rb_owner_casts
q() { psql -X -q -At "$@" 2>&1; }
as() { local branch=$1; shift; q -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$branch'" -c "SET SESSION AUTHORIZATION rb_oca_texter" "$@"; }
seen() { q -c "SELECT 'the cast ran' FROM cast_calls WHERE is_called"; q -c "SELECT setval('cast_calls', 1, false)" >/dev/null; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE SEQUENCE cast_calls" -c "GRANT ALL ON cast_calls TO PUBLIC" \
  -c "GRANT CREATE ON SCHEMA public TO rb_oca_texter"
setup -c "SET SESSION AUTHORIZATION rb_oca_texter" \
  -c "CREATE TYPE mark AS ENUM ('10', '20', '30', '999')" \
  -c "CREATE FUNCTION mark_text(m mark) RETURNS text LANGUAGE plpgsql AS \$\$ BEGIN PERFORM nextval('public.cast_calls'); RETURN textin(enum_out(m)); END \$\$" \
  -c "CREATE CAST (mark AS text) WITH FUNCTION mark_text(mark)" \
  -c "CREATE TABLE marked (id int PRIMARY KEY, m mark, note text)" \
  -c "CREATE TABLE unique_marks (id int PRIMARY KEY, m mark UNIQUE)" \
  -c "CREATE TABLE excluded_marks (id int PRIMARY KEY, m mark, EXCLUDE USING hash (m WITH =))" \
  -c "CREATE TABLE ref_marks (id int PRIMARY KEY, m mark REFERENCES unique_marks (m))" \
  -c "INSERT INTO marked VALUES (1, '10', 'a'), (2, '20', 'b')" -c "INSERT INTO unique_marks VALUES (1, '10')" \
  -c "INSERT INTO excluded_marks VALUES (1, '10')" \
  -c "CREATE TABLE based_marks (id int PRIMARY KEY, note text)" -c "INSERT INTO based_marks VALUES (1, 'a'), (2, 'b')" \
  -c "CREATE TABLE late_refs (id int PRIMARY KEY, m mark)" \
  -c "CREATE TABLE typed_marks (id int PRIMARY KEY, t text UNIQUE)" -c "INSERT INTO typed_marks VALUES (1, 'a')"
setup -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['marked', 'unique_marks', 'excluded_marks', 'ref_marks', 'based_marks', 'late_refs', 'typed_marks']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" -c "DELETE FROM based_marks"
setup -c "SET rowbranch.branch = 'f'" -c "DELETE FROM based_marks WHERE id = 2" -c "INSERT INTO late_refs VALUES (1, '30')" \
  -c "INSERT INTO typed_marks VALUES (2, 'b')"
check "seven tables are enabled" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "7"
check "a call of the cast is seen" "$(q -c "SELECT '10'::mark::text"; seen)" "$(printf '10\nthe cast ran')"
setup -c "SET rowbranch.branch = 'f'" -c "INSERT INTO marked VALUES (1001, '999', 'f1'), (1002, '999', 'f2')"
seen >/dev/null

check "CREATE UNIQUE INDEX over a duplicate on f raises 23505 without the cast" \
  "$(as main -c "CREATE UNIQUE INDEX marked_m ON marked (m)"; seen)" "ERROR:  23505"
check "ADD CONSTRAINT ... UNIQUE over a duplicate on f raises 23505 without the cast" \
  "$(as main -c "ALTER TABLE marked ADD CONSTRAINT marked_m_key UNIQUE (m)"; seen)" "ERROR:  23505"
check "ADD COLUMN ... UNIQUE with a default raises 23505 without the cast" \
  "$(as main -c "ALTER TABLE marked ADD COLUMN n mark DEFAULT '10' UNIQUE"; seen)" "ERROR:  23505"
check "ALTER COLUMN ... TYPE to the type with the cast, making a duplicate, raises 23505 without the cast" \
  "$(as main -c "ALTER TABLE typed_marks ALTER COLUMN t TYPE mark USING '10'::mark"; seen)" "ERROR:  23505"
check "ADD FOREIGN KEY over a reference f holds to a missing key raises 23503 without the cast" \
  "$(as main -c "ALTER TABLE late_refs ADD FOREIGN KEY (m) REFERENCES unique_marks (m)"; seen)" "ERROR:  23503"
check "ADD COLUMN ... UNIQUE with a default that the base of f holds twice raises 23505 without the cast" \
  "$(as main -c "ALTER TABLE based_marks ADD COLUMN n mark DEFAULT '10' UNIQUE"; seen)" "ERROR:  23505"
check "a duplicate INSERT on f raises 23505 without the cast" \
  "$(as f -c "INSERT INTO unique_marks VALUES (2, '10')"; seen)" "ERROR:  23505"
check "an exclusion conflict on f raises 23P01 without the cast" \
  "$(as f -c "INSERT INTO excluded_marks VALUES (2, '10')"; seen)" "ERROR:  23P01"
check "a reference to a missing key on f raises 23503 without the cast" \
  "$(as f -c "INSERT INTO ref_marks VALUES (1, '30')"; seen)" "ERROR:  23503"
check "deleting a referenced key on f raises 23503 without the cast" \
  "$(as f -c "INSERT INTO ref_marks VALUES (2, '10')" -c "DELETE FROM unique_marks WHERE id = 1"; seen)" "ERROR:  23503"
exit $status
