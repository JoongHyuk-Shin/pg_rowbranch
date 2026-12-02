#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_key_type" -c "DROP ROLE IF EXISTS rb_kt_owner" \
  -c "CREATE DATABASE rb_key_type" -c "CREATE ROLE rb_kt_owner LOGIN"
export PGDATABASE=rb_key_type
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { local out; out=$(q -v ON_ERROR_STOP=1 "$@") || { echo "FAIL setup: $* $out"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE a (id int PRIMARY KEY, code text NOT NULL UNIQUE, n int)" \
  -c "INSERT INTO a VALUES (2, 'ab', 1), (8, 'x8', 1)" \
  -c "CREATE FUNCTION public.tripled(x int) RETURNS bigint LANGUAGE plpgsql AS \$\$ BEGIN IF current_user <> 'rb_kt_owner' THEN RAISE EXCEPTION 'ran as %', current_user; END IF; RETURN x * 3; END \$\$" \
  -c "ALTER TABLE a OWNER TO rb_kt_owner" \
  -c "CREATE TABLE b (id int PRIMARY KEY, code text UNIQUE)" -c "INSERT INTO b VALUES (10, 'pa'), (11, 'pb')" \
  -c "SELECT rowbranch.enable('a')" -c "SELECT rowbranch.enable('b')" \
  -c "SELECT rowbranch.create_branch('f')"
setup -c "SET rowbranch.branch = 'f'" -c "INSERT INTO a VALUES (3, 'ac', 1)"
shape() { on "$1" -c "SELECT string_agg(format('%s:%s:%s', id, code, n), ',' ORDER BY id) FROM a"; }

check "two keys that meet on a branch, each in another layer" \
  "$(code main -c "ALTER TABLE a ALTER COLUMN id TYPE int USING id / 2")" "23505"
check "two unique values that meet on a branch, each in another layer" \
  "$(code main -c "ALTER TABLE a ALTER COLUMN code TYPE varchar(1) USING left(code, 1)")" "23505"
check "a key whose versions on two branches convert to two keys" \
  "$(on f -c "UPDATE a SET n = 5 WHERE id = 2" >/dev/null; code main -c "ALTER TABLE a ALTER COLUMN id TYPE bigint USING id + n")" "0A000"
check "the refused statements changed nothing" "$(shape main; shape f)" "2:ab:1,8:x8:1
2:ab:5,3:ac:1,8:x8:1"
check "a deleted row's tombstone keeps hiding the parent's row after the key changes type" \
  "$(on f -c "DELETE FROM a WHERE id = 8" >/dev/null; q -U rb_kt_owner -c "ALTER TABLE a ALTER COLUMN id TYPE bigint USING tripled(id)" && shape main && shape f && on f -c "SELECT op, pk FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::bigint")" \
  "6:ab:1,24:x8:1
6:ab:5,9:ac:1
update|{\"id\": 6}
insert|{\"id\": 9}
delete|{\"id\": 24}"
check "a row inserted and deleted on every branch does not stop a narrower type" \
  "$(on f -c "INSERT INTO a VALUES (3000000000, 'big', 1)" -c "DELETE FROM a WHERE id = 3000000000" >/dev/null; on main -c "INSERT INTO a VALUES (3000000000, 'big', 1)" -c "DELETE FROM a WHERE id = 3000000000" >/dev/null
     q -c "SELECT rowbranch.create_branch('h')" -c "INSERT INTO a VALUES (3000000000, 'big', 1)" -c "DELETE FROM a WHERE id = 3000000000" >/dev/null
     q -c "SELECT format('SELECT count(*) FROM %s WHERE id = 3000000000', base_rel) FROM rowbranch.enabled WHERE user_rel = 'a'::regclass" | q | sed 's/^/base:/'; q -U rb_kt_owner -c "ALTER TABLE a ALTER COLUMN id TYPE int" && on f -c "SELECT pg_typeof(id) FROM a WHERE id = 6")" "base:1
integer"
check "a merge after the key changed type" \
  "$(q -c "SELECT rowbranch.merge('f')" && shape main)" "3
6:ab:5,9:ac:1"
setup -c "SELECT rowbranch.drop_branch('f')" -c "SELECT rowbranch.drop_branch('h')" \
  -c "SELECT rowbranch.create_branch('g')" -c "UPDATE b SET code = 'zz' WHERE id = 11"
setup -c "SET rowbranch.branch = 'g'" -c "UPDATE b SET code = 'qq' WHERE id = 11"
check "two unique values that meet only in a branch's base" \
  "$(on main -c "ALTER TABLE b ALTER COLUMN code TYPE varchar(1) USING left(code, 1)" | grep -o 'ERROR: .*\|DETAIL: .*')" \
  "ERROR:  could not create unique index \"b_code_key\"
DETAIL:  Key (code)=(p) is duplicated in the base of branch 'g'."

setup -c "SELECT rowbranch.drop_branch('g')" -c "CREATE TABLE p (id int PRIMARY KEY, code int NOT NULL UNIQUE)" -c "INSERT INTO p SELECT k, k * 10 FROM generate_series(1, 4) k" \
  -c "CREATE TABLE c (id int PRIMARY KEY, pid int REFERENCES p ON DELETE CASCADE, pcode int REFERENCES p (code) ON UPDATE CASCADE ON DELETE SET NULL, up int REFERENCES c)" \
  -c "INSERT INTO c VALUES (1, 1, 10, NULL), (2, 2, 20, 3), (3, 3, 30, NULL)" \
  -c "CREATE TABLE towns (id int PRIMARY KEY)" -c "INSERT INTO towns VALUES (1)" \
  -c "CREATE TABLE t (id int PRIMARY KEY, town int REFERENCES towns)" \
  -c "SELECT rowbranch.enable('p')" -c "SELECT rowbranch.enable('c')" -c "SELECT rowbranch.enable('t')" \
  -c "ALTER TABLE c OWNER TO rb_kt_owner" -c "GRANT REFERENCES ON p TO rb_kt_owner" -c "SELECT rowbranch.create_branch('k')"
kids() { on "$1" -c "SELECT string_agg(format('%s:%s:%s:%s', id, pid, pcode, up), ',' ORDER BY id) FROM c"; }

check "the referencing column of a key between enabled tables changes type, run by its owner" \
  "$(q -U rb_kt_owner -c "ALTER TABLE c ALTER COLUMN pid TYPE bigint" && on k -c "SELECT pg_typeof(pid) FROM c WHERE id = 1")" "bigint"
check "the referenced primary key changes type and takes a value beyond int on a branch" \
  "$(q -c "ALTER TABLE p ALTER COLUMN id TYPE bigint" && on k -c "INSERT INTO p VALUES (3000000000, 50)" -c "INSERT INTO c VALUES (4, 3000000000, 50, NULL) RETURNING pid")" "3000000000"
check "an orphan is refused through the retyped key" "$(code k -c "INSERT INTO c VALUES (5, 99, NULL, NULL)")" "23503"
check "an update of the retyped referenced unique column cascades" \
  "$(q -c "ALTER TABLE p ALTER COLUMN code TYPE bigint" -c "ALTER TABLE c ALTER COLUMN pcode TYPE bigint" && on k -c "UPDATE p SET code = 5000000000 WHERE id = 2" && kids k)" \
  "1:1:10:,2:2:5000000000:3,3:3:30:,4:3000000000:50:"
check "an orphan is refused through the retyped unique column" "$(code k -c "INSERT INTO c VALUES (5, NULL, 6000000000, NULL)")" "23503"
check "a delete cascades through the retyped key" "$(on main -c "DELETE FROM p WHERE id = 1" && kids main)" "2:2:20:3,3:3:30:"
check "a key to its own table changes type" \
  "$(q -c "ALTER TABLE c ALTER COLUMN up TYPE bigint"; code main -c "INSERT INTO c VALUES (6, 2, NULL, 77)"; on main -c "INSERT INTO c VALUES (6, 2, NULL, 3) RETURNING up")" "23503
3"
check "a type the key cannot be implemented with is refused and changes nothing" \
  "$(code main -c "ALTER TABLE c ALTER COLUMN pcode TYPE text"; on main -c "SELECT pg_typeof(pcode) FROM c WHERE id = 2")" "42804
bigint"
check "a type the referenced side cannot be compared with is refused" "$(code main -c "ALTER TABLE p ALTER COLUMN code TYPE text")" "42804"
check "a column of a key to a plain table made before enable() changes type and the key holds" \
  "$(q -c "ALTER TABLE t ALTER COLUMN town TYPE bigint"; code k -c "INSERT INTO t VALUES (1, 9)"; on k -c "INSERT INTO t VALUES (1, 1) RETURNING pg_typeof(town)"; code main -c "DELETE FROM towns")" "23503
bigint
23503"
check "a type or a value that breaks a key to a plain table made before enable()" \
  "$(code main -c "ALTER TABLE t ALTER COLUMN town TYPE text"; code main -c "ALTER TABLE t ALTER COLUMN town TYPE int USING town + 1"; on k -c "SELECT town, pg_typeof(town) FROM t")" "42804
23503
1|bigint"
check "a branch made after the type changes keeps the keys" \
  "$(q -c "SELECT rowbranch.create_branch('n')" >/dev/null; code n -c "INSERT INTO c VALUES (7, 98, NULL, NULL)"; on n -c "DELETE FROM p WHERE id = 2" && kids n)" "23503
3:3:30:"
check "a merge applies the converted rows" "$(q -c "SELECT rowbranch.merge('k')" >/dev/null && kids main)" \
  "2:2:5000000000:3,3:3:30:,4:3000000000:50:,6:2::3"

setup -c "SELECT rowbranch.drop_branch('k')" -c "SELECT rowbranch.drop_branch('n')" \
  -c "CREATE TABLE zones (id int PRIMARY KEY)" -c "INSERT INTO zones SELECT generate_series(1, 6)" \
  -c "CREATE TABLE m (id int PRIMARY KEY, code int NOT NULL UNIQUE, zone int)" -c "INSERT INTO m SELECT k, k * 10, k % 5 + 1 FROM generate_series(1, 8) k" \
  -c "CREATE TABLE notes (id int PRIMARY KEY, ref int REFERENCES m (code))" -c "INSERT INTO notes VALUES (1, 10), (2, 20)" \
  -c "CREATE TABLE top (id int, ref int)" -c "CREATE TABLE kid (FOREIGN KEY (ref) REFERENCES m (code)) INHERITS (top)" -c "INSERT INTO kid VALUES (1, 10)" \
  -c "CREATE TYPE ref_type AS (id int, ref int)" -c "CREATE TABLE typed OF ref_type (FOREIGN KEY (ref) REFERENCES m (code))" -c "INSERT INTO typed VALUES (1, 10)" \
  -c "CREATE SCHEMA gone" -c "CREATE TABLE gone.notes (ref int REFERENCES m (code))" \
  -c "ALTER TABLE notes OWNER TO rb_kt_owner" -c "SELECT rowbranch.enable('m')" -c "GRANT REFERENCES ON m TO rb_kt_owner" -c "DROP SCHEMA gone CASCADE" \
  -c "ALTER TABLE m ADD CONSTRAINT m_zone_fk FOREIGN KEY (zone) REFERENCES zones" -c "SELECT rowbranch.create_branch('w')"
setup -c "SET rowbranch.branch = 'w'" -c "INSERT INTO m VALUES (100, 1000, 6)"
codes() { local statement; for statement in "$@"; do code main -c "$statement"; done | paste -sd ' '; }
types() { q -c "SELECT (SELECT pg_typeof(code) || ' ' || pg_typeof(zone) FROM m LIMIT 1), (SELECT pg_typeof(ref) FROM notes LIMIT 1), (SELECT pg_typeof(id) FROM zones LIMIT 1), (SELECT pg_typeof(ref) FROM kid), (SELECT pg_typeof(ref) FROM typed)"; }

check "the column a plain table's key references changes type and the key holds on a branch" \
  "$(codes "ALTER TABLE m ALTER COLUMN code TYPE bigint" "INSERT INTO notes VALUES (3, 99)"; code w -c "DELETE FROM m WHERE id = 2"; on w -c "DELETE FROM m WHERE id = 8 RETURNING pg_typeof(code)")" "23503
23503
bigint"
check "the column of a key to a plain table made after enable() changes type and the key holds on a branch" \
  "$(codes "ALTER TABLE m ALTER COLUMN zone TYPE bigint" "DELETE FROM zones WHERE id = 6"; code w -c "INSERT INTO m VALUES (101, 1010, 99)"; on w -c "INSERT INTO m VALUES (101, 1010, 2) RETURNING pg_typeof(zone)")" "23503
23503
bigint"
check "a plain table's columns on both sides of a key change type" \
  "$(q -U rb_kt_owner -c "ALTER TABLE notes ALTER COLUMN ref TYPE bigint"; codes "ALTER TABLE zones ALTER COLUMN id TYPE bigint" "INSERT INTO notes VALUES (3, 99)" "DELETE FROM zones WHERE id = 2"; types)" "23503 23503
bigint bigint|bigint|bigint|integer|integer"
check "a type that breaks a key with a plain table is refused whichever table the statement names" \
  "$(codes "ALTER TABLE m ALTER COLUMN code TYPE text" "ALTER TABLE m ALTER COLUMN zone TYPE text" "ALTER TABLE notes ALTER COLUMN ref TYPE text" "ALTER TABLE zones ALTER COLUMN id TYPE text")" \
  "42804 42804 42804 42804"
check "so is one that reaches the plain table through its inheritance parent or its composite type" \
  "$(codes "ALTER TABLE top ALTER COLUMN ref TYPE text" "ALTER TYPE ref_type ALTER ATTRIBUTE ref TYPE text CASCADE")" "42804 42804"
check "values that break a key with a plain table are refused whichever table the statement names" \
  "$(codes "ALTER TABLE m ALTER COLUMN code TYPE numeric USING code + 1" "ALTER TABLE m ALTER COLUMN zone TYPE int USING zone + 10" "ALTER TABLE zones ALTER COLUMN id TYPE int USING id + 10" "ALTER TABLE top ALTER COLUMN ref TYPE int USING ref + 1"; q -U rb_kt_owner -v VERBOSITY=sqlstate -c "ALTER TABLE notes ALTER COLUMN ref TYPE int USING ref + 1")" \
  "23503 23503 23503 23503
ERROR:  23503"
check "so is a value that breaks it only in a row of a branch, also when the type stays" \
  "$(codes "ALTER TABLE m ALTER COLUMN zone TYPE bigint USING CASE id WHEN 100 THEN 99 ELSE zone END" "ALTER TABLE zones ALTER COLUMN id TYPE bigint USING CASE id WHEN 6 THEN 7 ELSE id END")" \
  "23503 23503"
check "the refused statements changed nothing" "$(types; on w -c "SELECT code, zone FROM m WHERE id = 100")" "bigint bigint|bigint|bigint|integer|integer
1000|6"
check "values that keep the key are accepted" \
  "$(q -U rb_kt_owner -c "ALTER TABLE notes ALTER COLUMN ref TYPE bigint USING ref + 10"; q -c "SELECT string_agg(ref::text, ',' ORDER BY id) FROM notes"; code w -c "DELETE FROM m WHERE id = 3")" "20,30
23503"
check "a cast function the check calls runs as the role that changes the type" \
  "$(q -c "CREATE TYPE word AS ENUM ('10', '11')" -c "CREATE FUNCTION word_number(w word) RETURNS bigint LANGUAGE plpgsql AS \$\$ BEGIN IF current_user <> 'rb_kt_owner' THEN RAISE EXCEPTION 'ran as %', current_user; END IF; RETURN w::text::bigint; END \$\$" \
     -c "CREATE CAST (word AS bigint) WITH FUNCTION word_number(word) AS IMPLICIT" -c "CREATE TABLE words (ref bigint REFERENCES m (code))" -c "INSERT INTO words VALUES (10)" -c "ALTER TABLE words OWNER TO rb_kt_owner"
     q -U rb_kt_owner -v VERBOSITY=sqlstate -c "ALTER TABLE words ALTER COLUMN ref TYPE word USING '11'" -c "ALTER TABLE words ALTER COLUMN ref TYPE word USING '10'" -c "SELECT ref, pg_typeof(ref) FROM words"
     q -c "DROP TABLE words")" "ERROR:  23503
10|word"
check "a key added in the same statement does not hide a broken one, and one dropped in it does not stop the type" \
  "$(codes "ALTER TABLE notes ALTER COLUMN ref TYPE text, ADD COLUMN again bigint REFERENCES m (code)"; q -U rb_kt_owner -c "ALTER TABLE notes ALTER COLUMN ref TYPE text, DROP CONSTRAINT notes_ref_fkey"; types)" "42804
bigint bigint|text|bigint|integer|integer"
check "a key that is NOT VALID keeps its type and not its rows" \
  "$(q -c "ALTER TABLE m DROP CONSTRAINT m_zone_fk" -c "UPDATE m SET zone = 77 WHERE id = 1" -c "ALTER TABLE m ADD CONSTRAINT m_zone_late FOREIGN KEY (zone) REFERENCES zones NOT VALID"
     codes "ALTER TABLE m ALTER COLUMN zone TYPE text" "ALTER TABLE m ALTER COLUMN zone TYPE int" "INSERT INTO m VALUES (9, 90, 88)"; types)" "42804 23503
bigint integer|text|bigint|integer|integer"
check "the columns of one key change type and value in one statement" \
  "$(q -c "CREATE TABLE pairs (a int, b int, PRIMARY KEY (a, b))" -c "INSERT INTO pairs VALUES (1, 2), (11, 12), (2, 2)" -c "ALTER TABLE m ADD COLUMN a int, ADD COLUMN b int" \
     -c "UPDATE m SET a = 1, b = 2 WHERE id = 1" -c "ALTER TABLE m ADD CONSTRAINT m_pair_fk FOREIGN KEY (a, b) REFERENCES pairs"
     codes "ALTER TABLE m ALTER COLUMN a TYPE bigint USING a + 10" "ALTER TABLE m ALTER COLUMN a TYPE bigint USING a + 10, ALTER COLUMN b TYPE bigint USING b + 10" \
       "ALTER TABLE m ALTER COLUMN a TYPE int USING a + 1, ALTER COLUMN b TYPE int USING b + 1"
     on main -c "SELECT a, b, pg_typeof(a), pg_typeof(b) FROM m WHERE id = 1")" "23503 23503
11|12|bigint|bigint"
check "a key of a table to itself changes the type of both sides in one statement" \
  "$(codes "ALTER TABLE c ALTER COLUMN up TYPE text" "ALTER TABLE c ALTER COLUMN id TYPE text, ALTER COLUMN up TYPE text" "INSERT INTO c VALUES ('x', NULL, NULL, 'y')"; on main -c "SELECT pg_typeof(id), pg_typeof(up) FROM c LIMIT 1")" "42804 23503
text|text"
check "a merge after the type changes" "$(q -c "SELECT rowbranch.merge('w')" -c "SELECT string_agg(format('%s:%s:%s', id, code, zone), ',' ORDER BY id) FROM m")" "3
1:10:77,2:20:3,3:30:4,4:40:5,5:50:1,6:60:2,7:70:3,100:1000:6,101:1010:2"

setup -c "SELECT rowbranch.drop_branch('w')" -c "CREATE TABLE hp (id numeric PRIMARY KEY)" -c "INSERT INTO hp VALUES (1)" -c "CREATE TABLE hc (id int PRIMARY KEY, ref numeric REFERENCES hp)" -c "INSERT INTO hc VALUES (1, 1)" \
  -c "SELECT rowbranch.enable('hp')" -c "SELECT rowbranch.enable('hc')"
locked() { q -c "SELECT rowbranch.holds_by(k, true), rowbranch.holds_by(k, false) FROM rowbranch.foreign_keys k WHERE k.name = 'hc_ref_fkey'"; }
check "both sides of a key lock the same values after either side changes type" \
  "$(q -c "ALTER TABLE hc ALTER COLUMN ref TYPE int"; locked; q -c "ALTER TABLE hp ALTER COLUMN id TYPE int"; locked)" "t|t
t|t"
exit $status
