#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_column_kinds" -c "DROP ROLE IF EXISTS rb_column_kinds_other" \
  -c "CREATE DATABASE rb_column_kinds" -c "CREATE ROLE rb_column_kinds_other LOGIN"
export PGDATABASE=rb_column_kinds
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE lg (id int PRIMARY KEY)" -c "INSERT INTO lg VALUES (1), (2)" \
  -c "CREATE TABLE it (id int PRIMARY KEY, n int)" -c "INSERT INTO it VALUES (1, 1), (2, 2), (3, 3)" \
  -c "CREATE TABLE plain_p (id int PRIMARY KEY)" \
  -c "CREATE TABLE lp (id int PRIMARY KEY)" -c "INSERT INTO lp VALUES (1), (2), (3)" \
  -c "CREATE TABLE pc (id int PRIMARY KEY)" -c "INSERT INTO pc VALUES (1), (2)" \
  -c "CREATE TABLE gx (id int PRIMARY KEY, n int, s int GENERATED ALWAYS AS (n * 2) STORED)" -c "INSERT INTO gx (id, n) VALUES (1, 1), (2, 2), (3, 3)" \
  -c "SELECT rowbranch.enable('lg')" -c "SELECT rowbranch.enable('it')" -c "SELECT rowbranch.enable('lp')" -c "SELECT rowbranch.enable('gx')"
check "tables enabled before the first branch" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "4"
setup -c "SELECT rowbranch.create_branch('f')" -c "SELECT rowbranch.create_branch('g')"
setup -c "SET rowbranch.branch = 'f'" -c "DELETE FROM it WHERE id IN (1, 3)" -c "UPDATE it SET n = 20 WHERE id = 2" -c "DELETE FROM lp WHERE id = 3"
setup -c "DELETE FROM it WHERE id IN (2, 3)" -c "INSERT INTO lg VALUES (3)" -c "INSERT INTO lp VALUES (4)"

check "a default the base of f holds twice, while main and f each see one row" "$(code main -c "ALTER TABLE it ADD COLUMN d int DEFAULT 7 UNIQUE")" "23505"
check "two NULLs in the base of f under NULLS NOT DISTINCT" "$(code main -c "ALTER TABLE it ADD COLUMN d int UNIQUE NULLS NOT DISTINCT")" "23505"
check "a default the base of f cannot resolve, while main and f can" "$(code main -c "ALTER TABLE it ADD COLUMN r int DEFAULT 3 REFERENCES lg")" "23503"
check "the refused statements left no column" "$(q -c "SELECT string_agg(attname, ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'it'::regclass AND attnum > 0")" "id,n"
check "NULLs in every base, without NULLS NOT DISTINCT" "$(q -c "ALTER TABLE it ADD COLUMN d int UNIQUE" && on f -c "SELECT id, d IS NULL FROM it")" "2|t"
check "a default every branch and base resolves" "$(q -c "ALTER TABLE it ADD COLUMN r int DEFAULT 2 REFERENCES lg" && on f -c "SELECT id, r FROM it")" "2|2"
check "the names PostgreSQL gives" "$(q -c "SELECT conname FROM pg_constraint WHERE conrelid = 'it'::regclass AND conname <> 'it_pkey'" -c "SELECT name FROM rowbranch.foreign_keys")" "it_d_key
it_r_fkey"
check "IF NOT EXISTS on a column that exists skips its UNIQUE and REFERENCES" \
  "$(q -c "SET client_min_messages = warning" -c "ALTER TABLE it ADD COLUMN IF NOT EXISTS d int UNIQUE" -c "ALTER TABLE it ADD COLUMN IF NOT EXISTS r int DEFAULT 9 REFERENCES lg" -c "SELECT count(*) FROM pg_constraint WHERE conrelid = 'it'::regclass AND conname <> 'it_pkey'" -c "SELECT count(*) FROM rowbranch.foreign_keys")" "1
1"

check "UNIQUE DEFERRABLE, and DROP COLUMN of it" \
  "$(on main -c "ALTER TABLE it ADD COLUMN c int UNIQUE DEFERRABLE" -c "SELECT deferral FROM rowbranch.index_names WHERE user_name = 'it_c_key'" -c "SELECT count(*) FROM pg_constraint WHERE conname = 'it_c_key'" -c "ALTER TABLE it DROP COLUMN c" -c "SELECT count(*) FROM pg_constraint WHERE conname = 'it_c_key'")" "i
1
0"
check "UNIQUE NOT ENFORCED is a syntax error, as on a table" "$(code main -c "ALTER TABLE it ADD COLUMN c int UNIQUE NOT ENFORCED")" "42601"
check "REFERENCES ... NOT ENFORCED" "$(code main -c "ALTER TABLE it ADD COLUMN c int REFERENCES lg NOT ENFORCED")" "0A000"
check "REFERENCES ... ON UPDATE SET NULL of a new column acts on the branch" \
  "$(on f -c "BEGIN" -c "ALTER TABLE it ADD COLUMN c int REFERENCES lg ON UPDATE SET NULL" -c "UPDATE it SET c = 1 WHERE id = 2" -c "UPDATE lg SET id = 10 WHERE id = 1" -c "SELECT id, c IS NULL FROM it" -c "ROLLBACK")" \
  "2|t"
check "ON UPDATE SET NULL on a key with a generated column" "$(code main -c "ALTER TABLE gx ADD FOREIGN KEY (s) REFERENCES lg ON UPDATE SET NULL")" "42601"
check "REFERENCES a plain table refuses a default the plain table lacks, and the key holds for later writes" \
  "$(code main -c "ALTER TABLE it ADD COLUMN c int DEFAULT 5 REFERENCES plain_p"; code f -c "BEGIN" -c "ALTER TABLE it ADD COLUMN c int REFERENCES plain_p" -c "INSERT INTO it (id, n, c) VALUES (99, 9, 7)" -c "ROLLBACK")" \
  "23503
23503"
check "a role that does not own the table" "$(code main -U rb_column_kinds_other -c "ALTER TABLE it ADD COLUMN c int UNIQUE")" "42501"
check "a role that does not own the table, generated" "$(code main -U rb_column_kinds_other -c "ALTER TABLE it ADD COLUMN c int GENERATED ALWAYS AS (n) STORED")" "42501"

check "three kinds in one statement" \
  "$(q -c "ALTER TABLE it ADD COLUMN a int REFERENCES lg, ADD COLUMN b text UNIQUE, ADD COLUMN g int GENERATED ALWAYS AS (n + 1) STORED" && on f -c "INSERT INTO it (id, n, a, b) VALUES (5, 5, 1, 'x') RETURNING id, g")" "5|6"
check "the new key holds on f" "$(code f -c "INSERT INTO it (id, n, a) VALUES (6, 6, 9)")" "23503"
check "the new unique column holds on f" "$(code f -c "INSERT INTO it (id, n, b) VALUES (6, 6, 'x')")" "23505"
check "the value is free on main" "$(q -c "INSERT INTO it (id, n, b) VALUES (6, 6, 'x') RETURNING b")" "x"
check "an explicit value for the new generated column" "$(code f -c "UPDATE it SET g = 1 WHERE id = 5")" "428C9"
check "diff of f lists only f's own writes" "$(q -c "SELECT string_agg((pk ->> 'id') || ':' || op, ',' ORDER BY pk ->> 'id') FROM rowbranch.diff('f') WHERE tbl = 'it'::regclass")" \
  "1:delete,2:update,3:delete,5:insert"
check "the base row of f's update holds the computed value" "$(q -c "SELECT old_row ->> 'g', new_row ->> 'g' FROM rowbranch.diff('f') WHERE pk ->> 'id' = '2'")" "3|21"

checks_of() { q -c "SELECT string_agg(conname, ' ' ORDER BY conname) FROM pg_constraint WHERE conrelid = '$1'::regclass AND contype = 'c'"; }
check "CHECK names of new columns: a name given before, two columns, none" \
  "$(q -c "ALTER TABLE it ADD COLUMN m int CONSTRAINT it_m_check CHECK (m > 0) CHECK (m < 10), ADD COLUMN w int CHECK (w > n), ADD COLUMN z int CHECK (true)" && q -c "SELECT string_agg(c.conname, ' ' ORDER BY c.conname) FROM pg_constraint c JOIN rowbranch.enabled e ON c.conrelid = e.data_rel WHERE e.user_rel = 'it'::regclass AND c.contype = 'c'")" \
  "it_check it_check1 it_m_check it_m_check1"
check "a name given after an unnamed CHECK of the same name" "$(code main -c "ALTER TABLE it ADD COLUMN u int CHECK (u > 0) CONSTRAINT it_u_check CHECK (u < 10)")" "42710"
check "DROP CONSTRAINT by the second name, on f" "$(code f -c "INSERT INTO it (id, n, m) VALUES (7, 7, 0)"; on f -c "ALTER TABLE it DROP CONSTRAINT it_m_check1" -c "INSERT INTO it (id, n, m) VALUES (7, 7, 50) RETURNING m")" "23514
50"
check "LIKE copies the names" "$(q -c "CREATE TABLE it_copy (LIKE it INCLUDING CONSTRAINTS)" && checks_of it_copy)" "it_check it_check1 it_m_check"

check "a plain table's new column whose default f does not see" "$(code main -c "ALTER TABLE pc ADD COLUMN p int DEFAULT 3 REFERENCES lp")" "23503"
check "a plain table's new column with a deferrable key" "$(code main -c "ALTER TABLE pc ADD COLUMN p int REFERENCES lp DEFERRABLE")" "0A000"
check "a plain table's new column with ON DELETE CASCADE" "$(code main -c "ALTER TABLE pc ADD COLUMN p int REFERENCES lp ON DELETE CASCADE")" "0A000"
check "the refused statements left no column on the plain table" "$(q -c "SELECT string_agg(attname, ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'pc'::regclass AND attnum > 0")" "id"
check "the names of a plain table's new keys" \
  "$(q -c "ALTER TABLE pc ADD COLUMN p int DEFAULT 1 REFERENCES lp, ADD COLUMN p2 int REFERENCES lp (id)" -c "SELECT string_agg(name, ' ' ORDER BY name) FROM rowbranch.foreign_keys WHERE child = 'pc'::regclass")" \
  "pc_p2_fkey pc_p_fkey"
check "the plain table's key holds on f" "$(code f -c "DELETE FROM lp WHERE id = 1")" "23503"
check "a row main sees and f does not" "$(code main -c "UPDATE pc SET p2 = 4 WHERE id = 1"; q -c "UPDATE pc SET p2 = 2 WHERE id = 1 RETURNING p2")" "23503
2"
check "IF NOT EXISTS on a plain table's column that exists" \
  "$(q -c "SET client_min_messages = warning" -c "ALTER TABLE pc ADD COLUMN IF NOT EXISTS p int REFERENCES lp" -c "SELECT count(*) FROM rowbranch.foreign_keys WHERE child = 'pc'::regclass")" "2"
check "DROP CONSTRAINT ends the plain table's key" "$(q -c "ALTER TABLE pc DROP CONSTRAINT pc_p_fkey" && on f -c "DELETE FROM lp WHERE id = 1 RETURNING id")" "1"

gx_diff() { q -c "SELECT string_agg((pk ->> 'id') || ':' || op || ':' || coalesce(old_row ->> 'v', '-') || '/' || coalesce(old_row ->> 's', '-') || '>' || coalesce(new_row ->> 'v', '-') || '/' || coalesce(new_row ->> 's', '-'), ',' ORDER BY pk ->> 'id') FROM rowbranch.diff('g') WHERE tbl = 'gx'::regclass"; }
setup -c "SET rowbranch.branch = 'g'" -c "UPDATE gx SET n = 20 WHERE id = 2"
check "ADD COLUMN ... VIRTUAL, without the word too, on every branch" \
  "$(q -c "ALTER TABLE gx ADD COLUMN v int GENERATED ALWAYS AS (n * 3) VIRTUAL, ADD COLUMN w int GENERATED ALWAYS AS (n + 1)" && on g -c "SELECT string_agg(id || ':' || v || ':' || w, ' ' ORDER BY id) FROM gx")" "1:3:2 2:60:21 3:9:4"
setup -c "UPDATE gx SET n = 10 WHERE id = 1"
check "diff of g after the virtual columns: g's own update, the base row computed" "$(gx_diff)" "2:update:6/4>60/40"
check "an explicit value for a virtual column, DEFAULT accepted" "$(code g -c "UPDATE gx SET v = 1 WHERE id = 3"; on g -c "INSERT INTO gx (id, n, v) VALUES (4, 4, DEFAULT) RETURNING v, w")" "428C9
12|5"
check "SET EXPRESSION of a virtual and of a stored column, read on g" \
  "$(q -c "ALTER TABLE gx ALTER COLUMN v SET EXPRESSION AS (n * 4)" -c "ALTER TABLE gx ALTER COLUMN s SET EXPRESSION AS (n + 1000)" && on g -c "SELECT string_agg(id || ':' || v || ':' || s, ' ' ORDER BY id) FROM gx")" "1:4:1001 2:80:1020 3:12:1003 4:16:1004"
check "main after SET EXPRESSION" "$(q -c "SELECT string_agg(id || ':' || v || ':' || s, ' ' ORDER BY id) FROM gx")" "1:40:1010 2:8:1002 3:12:1003"
check "diff of g after SET EXPRESSION: the saved base rows recomputed" "$(gx_diff)" "2:update:8/1002>80/1020,4:insert:-/->16/1004"
check "SET EXPRESSION with ADD COLUMN and a CHECK in one statement, rolled back" \
  "$(q -c "BEGIN" -c "ALTER TABLE gx ADD CONSTRAINT gx_v CHECK (v < 100), ALTER COLUMN v SET EXPRESSION AS (n + y), ADD COLUMN y int DEFAULT 1" -c "SELECT string_agg(id || ':' || v, ' ' ORDER BY id) FROM gx" -c "ROLLBACK")" "1:11 2:3 3:4"
check "DROP EXPRESSION of a virtual column" "$(code main -c "ALTER TABLE gx ALTER COLUMN v DROP EXPRESSION")" "0A000"
check "SET EXPRESSION of a column that is not generated" "$(code main -c "ALTER TABLE gx ALTER COLUMN n SET EXPRESSION AS (1)")" "55000"
check "a role that does not own the table" "$(code main -U rb_column_kinds_other -c "ALTER TABLE gx ALTER COLUMN s DROP EXPRESSION")" "42501"
check "DROP EXPRESSION of a stored column: values kept, writable on g" \
  "$(q -c "ALTER TABLE gx ALTER COLUMN s DROP EXPRESSION" && on g -c "UPDATE gx SET s = 7 WHERE id = 3 RETURNING s" -c "INSERT INTO gx (id, n) VALUES (5, 5) RETURNING s IS NULL")" "7
t"
check "merge of g carries the plain column" \
  "$(q -c "SELECT rowbranch.merge('g')" >/dev/null && q -c "SELECT string_agg(id || ':' || n || ':' || coalesce(s::text, '-') || ':' || v, ' ' ORDER BY id) FROM gx")" \
  "1:10:1010:40 2:20:1020:80 3:3:7:12 4:4:1004:16 5:5:-:20"
exit $status
