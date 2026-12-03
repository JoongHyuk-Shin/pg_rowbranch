#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_generated" -c "CREATE DATABASE rb_generated" -c "DROP ROLE IF EXISTS gen_writer"
export PGDATABASE=rb_generated
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

q -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE calc (id int PRIMARY KEY, a int NOT NULL, twice int GENERATED ALWAYS AS (a * 2) STORED, next int GENERATED ALWAYS AS (a + 1) VIRTUAL)" \
  -c "INSERT INTO calc (id, a) VALUES (1, 10), (2, 20), (3, 30)" \
  -c "CREATE TABLE gap (id int PRIMARY KEY, junk int, name text, shout text GENERATED ALWAYS AS (upper(name)) STORED, len int GENERATED ALWAYS AS (length(name)))" \
  -c "ALTER TABLE gap DROP COLUMN junk" -c "INSERT INTO gap (id, name) VALUES (1, 'one')" \
  -c "CREATE TABLE tickets (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, body text NOT NULL)" \
  -c "INSERT INTO tickets (body) VALUES ('first'), ('second')" \
  -c "CREATE VIEW low AS SELECT id, a, twice AS doubled, next FROM calc WHERE id < 1000" \
  -c "CREATE TABLE marks (id int PRIMARY KEY, a int NOT NULL, b int NOT NULL, c int NOT NULL, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE, t int GENERATED ALWAYS AS (b + 1) STORED, u int GENERATED ALWAYS AS (c % 10) STORED, CONSTRAINT marks_t_key UNIQUE (t) DEFERRABLE)" \
  -c "CREATE UNIQUE INDEX marks_u ON marks ((u + 0)) WHERE u > 0" \
  -c "INSERT INTO marks (id, a, b, c) SELECT k, k, k * 10, k FROM generate_series(1, 4) k" \
  -c "CREATE TABLE keyed (id int GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, a int NOT NULL, note text)" \
  -c "INSERT INTO keyed (a, note) SELECT k, 'n' || k FROM generate_series(1, 3) k" \
  -c "CREATE TABLE lots (id int PRIMARY KEY, a int, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE)" \
  -c "INSERT INTO lots (id, a) SELECT k, k FROM generate_series(1, 9) k" \
  -c "CREATE TABLE picks (id int PRIMARY KEY, b int, r int GENERATED ALWAYS AS (b / 10) STORED)" \
  -c "INSERT INTO picks (id, b) VALUES (1, 20), (2, 40), (3, 990)" \
  -c "ALTER TABLE picks ADD FOREIGN KEY (r) REFERENCES lots (s) NOT VALID" \
  -c "CREATE TABLE moves (id int PRIMARY KEY, r int REFERENCES lots (s) ON UPDATE CASCADE)" -c "INSERT INTO moves VALUES (1, 12)" \
  -c "CREATE TABLE plain_picks (id int PRIMARY KEY, r int REFERENCES lots (s))" -c "INSERT INTO plain_picks VALUES (1, 14)" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['calc', 'gap', 'tickets', 'marks', 'keyed', 'lots', 'picks', 'moves']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" -c "SELECT rowbranch.create_branch('f2')" >/dev/null

check "a dropped column before the generated ones" "$(on f -c "INSERT INTO gap (id, name) VALUES (2, 'two') RETURNING shout, len")" "TWO|3"
check "update of that table" "$(on f -c "UPDATE gap SET name = 'uno' WHERE id = 1 RETURNING shout, len")" "UNO|3"

on f -c "UPDATE calc SET a = 15 WHERE id = 1" >/dev/null
q -c "UPDATE calc SET a = 11 WHERE id = 1" -c "UPDATE calc SET a = 21 WHERE id = 2" >/dev/null
check "main's old row saved for a child that has its own row" \
  "$(q -c "SELECT old_row ->> 'twice', old_row ->> 'next' FROM rowbranch.diff('f') WHERE tbl = 'calc'::regclass AND pk ->> 'id' = '1'")" "20|11"
check "the parent row in the conflict report" \
  "$(q -c "SELECT parent_row ->> 'twice', parent_row ->> 'next' FROM rowbranch.conflicts('f') WHERE tbl = 'calc'::regclass")" "22|12"
check "a child still reads the row main pushed down" "$(on f2 -c "SELECT a, twice, next FROM calc WHERE id = 2")" "20|40|21"
on f2 -c "UPDATE calc SET a = 25 WHERE id = 2" >/dev/null
check "base of a pushed-down row the child overwrote" \
  "$(q -c "SELECT old_row ->> 'twice', old_row ->> 'next', new_row ->> 'twice', new_row ->> 'next' FROM rowbranch.diff('f2') WHERE tbl = 'calc'::regclass")" "40|21|50|26"

check "key change on a branch" "$(on f2 -c "UPDATE calc SET id = 30 WHERE id = 3 RETURNING id, twice, next" -c "SELECT string_agg(id || ':' || twice || ':' || next, ' ' ORDER BY id) FROM calc")" \
  "30|60|31
1:20:11 2:50:26 30:60:31"
check "several rows in one statement" "$(on f2 -c "UPDATE calc SET a = a + 1 RETURNING twice" | sort -n | tr '\n' ' ')" "22 52 62 "
check "upsert on a branch" "$(on f2 -c "INSERT INTO calc (id, a) VALUES (1, 50), (7, 70) ON CONFLICT (id) DO UPDATE SET a = EXCLUDED.a RETURNING id, twice, next" | sort | tr '\n' ' ')" \
  "1|100|51 7|140|71 "
check "COPY with a column list on a branch" "$(printf '8\t80\n' | on f2 -c "COPY calc (id, a) FROM STDIN" -c "SELECT twice, next FROM calc WHERE id = 8")" "160|81"
check "COPY without a column list skips generated columns" "$(printf '9\t90\n' | on f2 -c "COPY calc FROM STDIN" -c "SELECT twice, next FROM calc WHERE id = 9")" "180|91"
check "COPY naming a generated column" "$(printf '10\t1\t2\n' | code f2 -c "COPY calc (id, a, twice) FROM STDIN")" "42P10"
q -c "SELECT rowbranch.create_branch('g', 'f2')" >/dev/null
on g -c "UPDATE calc SET a = 9 WHERE id = 8" >/dev/null
check "merge of a grandchild into its parent" "$(q -c "SELECT rowbranch.merge('g')" && on f2 -c "SELECT twice, next FROM calc WHERE id = 8")" "1
18|10"
check "main unchanged by all of it" "$(q -c "SELECT string_agg(id || ':' || twice || ':' || next, ' ' ORDER BY id) FROM calc")" "1:22:12 2:42:22 3:60:31"

q -c "PREPARE put (int, int) AS INSERT INTO calc (id, a) VALUES (\$1, \$2) RETURNING twice" -c "EXECUTE put(40, 4)" \
  -c "SET rowbranch.branch = 'f'" -c "EXECUTE put(41, 5)" -c "EXECUTE put(42, 6)" >/dev/null
check "a prepared insert on main and twice on f" "$(on f -c "SELECT string_agg(id || ':' || twice, ' ' ORDER BY id) FROM calc WHERE id >= 40")" "41:10 42:12"

q -c "CREATE ROLE gen_writer" -c "GRANT SELECT, INSERT, UPDATE ON calc, tickets TO gen_writer" >/dev/null
check "a role with only table privileges" "$(on f -c "SET ROLE gen_writer" -c "INSERT INTO calc (id, a) VALUES (50, 5) RETURNING twice, next" -c "INSERT INTO tickets (body) VALUES ('role') RETURNING body")" "10|6
role"

on f -c "UPDATE tickets SET body = 'f-first' WHERE id = 1" >/dev/null
q -c "UPDATE tickets SET body = 'main-second' WHERE id = 2" >/dev/null
check "f keeps the identity-keyed row main rewrote" "$(on f -c "SELECT string_agg(id || body, ' ' ORDER BY id) FROM tickets WHERE id <= 2")" "1f-first 2second"
q -c "SELECT rowbranch.create_branch('h')" >/dev/null
check "key change of an identity key to DEFAULT on a branch" "$(on h -c "UPDATE tickets SET id = DEFAULT WHERE id = 2 RETURNING id > 3")" "t"
on h -c "INSERT INTO tickets (body) VALUES ('on-h')" >/dev/null
check "merge of an identity-keyed table" "$(q -c "SELECT rowbranch.merge('h')" -c "SELECT string_agg(body, ' ' ORDER BY body), count(DISTINCT id) FROM tickets")" "3
first main-second on-h|3"

check "explicit value into a stored generated column" "$(code f -c "INSERT INTO calc (id, a, twice) VALUES (90, 1, 2)")" "428C9"
check "explicit NULL into a virtual generated column" "$(code f -c "INSERT INTO calc (id, a, next) VALUES (90, 1, NULL)")" "428C9"
check "DEFAULT in every row of a VALUES list" "$(on f -c "INSERT INTO calc (id, a, twice) VALUES (90, 1, DEFAULT), (91, 2, DEFAULT) RETURNING twice")" "2
4"
check "one explicit value in a VALUES list" "$(code f -c "INSERT INTO calc (id, a, twice) VALUES (92, 1, DEFAULT), (93, 2, 4)")" "428C9"
check "INSERT ... SELECT into a generated column" "$(code f -c "INSERT INTO calc (id, a, twice) SELECT 92, 1, 2")" "428C9"
check "UPDATE of a generated column" "$(code f -c "UPDATE calc SET next = 1 WHERE id = 90")" "428C9"
check "UPDATE of a generated column to DEFAULT" "$(on f -c "UPDATE calc SET twice = DEFAULT, a = 5 WHERE id = 90 RETURNING twice")" "10"
check "ON CONFLICT DO UPDATE of a generated column" "$(code f -c "INSERT INTO calc (id, a) VALUES (90, 1) ON CONFLICT (id) DO UPDATE SET twice = 1")" "428C9"
check "MERGE of a generated column" "$(code f -c "MERGE INTO calc c USING (SELECT 90 AS id) s ON c.id = s.id WHEN MATCHED THEN UPDATE SET twice = 1")" "428C9"
check "a generated column inside WITH" "$(code f -c "WITH w AS (INSERT INTO calc (id, a, twice) VALUES (94, 1, 2) RETURNING id) SELECT * FROM w")" "428C9"
check "a generated column under EXPLAIN" "$(code f -c "EXPLAIN INSERT INTO calc (id, a, twice) VALUES (94, 1, 2)")" "428C9"
q -c "CREATE FUNCTION put_twice() RETURNS void LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO calc (id, a, twice) VALUES (95, 1, 2); END \$\$" >/dev/null
check "a generated column in PL/pgSQL" "$(code f -c "SELECT put_twice()")" "428C9"
check "a view made before enable() computes generated values" "$(on f -c "INSERT INTO low (id, a) VALUES (96, 6) RETURNING doubled, next")" "12|7"
check "a view made before enable() refuses an explicit value" "$(on f -v VERBOSITY=default -c "UPDATE low SET doubled = 1 WHERE id = 96" | grep -o 'column "twice" can only be updated to DEFAULT')" \
  'column "twice" can only be updated to DEFAULT'
check "explicit key into an ALWAYS identity" "$(code f -c "INSERT INTO tickets (id, body) VALUES (500, 'x')")" "428C9"
check "OVERRIDING SYSTEM VALUE" "$(on f -c "INSERT INTO tickets (id, body) OVERRIDING SYSTEM VALUE VALUES (500, 'sys') RETURNING id")" "500"
check "OVERRIDING USER VALUE with a DEFAULT in the list" "$(on f -c "INSERT INTO tickets (id, body) OVERRIDING USER VALUE VALUES (501, 'u1'), (DEFAULT, 'u2') RETURNING id < 500")" "t
t"
check "OVERRIDING USER VALUE from a SELECT" "$(on f -c "INSERT INTO tickets (id, body) OVERRIDING USER VALUE SELECT 502, 'u3' RETURNING id < 500")" "t"
check "UPDATE of an ALWAYS identity key" "$(code f -c "UPDATE tickets SET id = 600 WHERE id = 1")" "428C9"

q -c "SELECT rowbranch.create_branch('u')" >/dev/null
check "a unique generated column on a branch" "$(code u -c "UPDATE marks SET a = 2 WHERE id = 3")" "23505"
check "a deferrable one on a branch, at once" "$(code u -c "UPDATE marks SET b = 20 WHERE id = 3")" "23505"
check "a deferrable one on a branch, at COMMIT" \
  "$(code u -c "BEGIN" -c "SET CONSTRAINTS marks_t_key DEFERRED" -c "UPDATE marks SET b = 20 WHERE id = 3" -c "COMMIT")" "23505"
check "a deferrable one on main, at once" "$(code main -c "UPDATE marks SET b = 20 WHERE id = 3")" "23505"
check "two rows swap their values before COMMIT" \
  "$(on u -c "BEGIN" -c "SET CONSTRAINTS marks_t_key DEFERRED" -c "UPDATE marks SET b = 20 WHERE id = 1" -c "UPDATE marks SET b = 10 WHERE id = 2" -c "COMMIT" \
        -c "SELECT string_agg(id || ':' || t, ' ' ORDER BY id) FROM marks")" "1:21 2:11 3:31 4:41"
check "a partial unique index on an expression of one" "$(code u -c "UPDATE marks SET c = 14 WHERE id = 3")" "23505"
check "a value no row has" "$(on u -c "UPDATE marks SET a = 50 WHERE id = 1 RETURNING s")" "100"
q -c "SELECT rowbranch.create_branch('uu', 'u')" >/dev/null
check "a value written on the parent branch" "$(code uu -c "UPDATE marks SET a = 50 WHERE id = 2")" "23505"
check "the value the parent branch's row gave up" "$(on uu -c "UPDATE marks SET a = 1 WHERE id = 2 RETURNING s")" "2"
check "a generated primary key on a branch" "$(code u -c "UPDATE keyed SET a = 2 WHERE id = 6")" "23505"
check "a generated primary key on main" "$(code main -c "UPDATE keyed SET a = 2 WHERE id = 6")" "23505"
check "a generated primary key moves its row" \
  "$(on u -c "UPDATE keyed SET a = 7 WHERE id = 6 RETURNING id" -c "SELECT string_agg(id || note, ' ' ORDER BY id) FROM keyed")" "14
2n1 4n2 14n3"

q -c "SELECT rowbranch.create_branch('k')" >/dev/null
check "a referenced generated column on main" "$(code main -c "UPDATE lots SET a = 50 WHERE id = 1")" "23503"
check "a referenced generated column of an inherited row" "$(code k -c "UPDATE lots SET a = 50 WHERE id = 1")" "23503"
check "a referencing generated column on main" "$(code main -c "UPDATE picks SET b = 30 WHERE id = 1")" "23503"
check "a referencing generated column on a branch" "$(code k -c "UPDATE picks SET b = 30 WHERE id = 1")" "23503"
check "a broken reference under NOT VALID that keeps its value" "$(on k -c "UPDATE picks SET b = 991 WHERE id = 3 RETURNING r")" "99"
check "a plain table's reference on a branch" "$(code k -c "UPDATE lots SET a = 50 WHERE id = 7")" "23503"
check "ON UPDATE CASCADE from a generated column" "$(on k -c "UPDATE lots SET a = 56 WHERE id = 6" -c "SELECT r FROM moves")" "112"
q -c "DELETE FROM picks WHERE id = 2" -c "UPDATE lots SET a = 100 WHERE id = 2" >/dev/null
check "a row main changed after the branch was made" "$(code k -c "UPDATE lots SET a = 50 WHERE id = 2")" "23503"
check "the references of the row move on a branch" "$(on k -c "UPDATE picks SET b = 60 WHERE id = 1" -c "UPDATE lots SET a = 51 WHERE id = 1 RETURNING s" -c "UPDATE picks SET b = 1020 WHERE id = 1 RETURNING r")" "102
102"
on k -c "DELETE FROM lots WHERE id = 8" -c "UPDATE lots SET a = 8 WHERE id = 9" -c "INSERT INTO moves VALUES (2, 16)" >/dev/null
q -c "SELECT rowbranch.create_branch('kk', 'k')" >/dev/null
check "a value the parent branch's row got" "$(code kk -c "UPDATE lots SET a = 52 WHERE id = 1")" "23503"
check "a row the parent branch deleted has no old value" \
  "$(on kk -c "INSERT INTO lots (id, a) VALUES (8, 80) ON CONFLICT (id) DO UPDATE SET a = excluded.a" -c "SELECT r FROM moves WHERE id = 2")" "16"
raced() {
  on k -c "BEGIN" -c "$1" -c "SELECT pg_sleep(1.5)" -c "COMMIT" >/dev/null &
  sleep 0.5
  on k -c "$1 RETURNING $2"
  wait
}
check "two sessions update one referenced row" "$(raced "UPDATE lots SET a = a + 30 WHERE id = 4" a)" "64"
check "two sessions update one referencing row" "$(raced "UPDATE picks SET b = b + 1 WHERE id = 1" b)" "1022"

psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_generated_copy" -c "CREATE DATABASE rb_generated_copy"
pg_dump 2>/dev/null | q -d rb_generated_copy -f - >/dev/null
check "a restored copy computes generated values" "$(PGDATABASE=rb_generated_copy on f -c "INSERT INTO calc (id, a) VALUES (99, 9) RETURNING twice, next")" "18|10"
check "a restored copy checks a referenced generated column" "$(PGDATABASE=rb_generated_copy code k -c "UPDATE lots SET a = 50 WHERE id = 2")" "23503"
check "a restored copy refuses an explicit identity key" "$(PGDATABASE=rb_generated_copy code f -c "INSERT INTO tickets (id, body) VALUES (700, 'x')")" "428C9"

psql -X -q -d postgres -c "DROP DATABASE rb_generated" -c "DROP DATABASE rb_generated_copy" -c "DROP ROLE gen_writer"
exit $status
