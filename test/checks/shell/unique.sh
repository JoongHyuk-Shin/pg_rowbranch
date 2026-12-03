#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_unique" -c "CREATE DATABASE rb_unique"
export PGDATABASE=rb_unique
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

q -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE DOMAIN lowtext AS text CHECK (VALUE = lower(VALUE))" \
  -c "CREATE TABLE coerced (id int PRIMARY KEY, v text)" -c "CREATE UNIQUE INDEX ON coerced ((lower(v)::lowtext))" >/dev/null
check "enable takes a unique index that coerces to a domain" "$(q -c "SELECT rowbranch.enable('coerced')" >/dev/null && q -c "SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 'coerced'::regclass")" "1"

q -c "CREATE TYPE ci AS (v text)" \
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
  -c "CREATE OPERATOR CLASS ci_ops DEFAULT FOR TYPE ci USING btree AS OPERATOR 1 <, OPERATOR 2 <=, OPERATOR 3 =, OPERATOR 4 >=, OPERATOR 5 >, FUNCTION 1 ci_cmp(ci, ci)" >/dev/null
q -c "CREATE TABLE pairs (id int PRIMARY KEY, a int, b text, UNIQUE (a, b))" \
  -c "INSERT INTO pairs VALUES (1, 1, 'x'), (2, 1, NULL)" \
  -c "CREATE TABLE nnd (id int PRIMARY KEY, v text UNIQUE NULLS NOT DISTINCT)" \
  -c "INSERT INTO nnd VALUES (1, NULL), (2, 'v')" \
  -c "CREATE TABLE idx (id int PRIMARY KEY, v text, w int)" \
  -c "CREATE UNIQUE INDEX idx_v ON idx (v COLLATE \"C\") INCLUDE (w)" \
  -c "INSERT INTO idx VALUES (1, 'a', 0), (2, 'b', 0)" \
  -c "CREATE TABLE cival (id int PRIMARY KEY, c ci UNIQUE)" -c "INSERT INTO cival VALUES (1, ROW('A'))" \
  -c "CREATE TABLE slots (id int PRIMARY KEY, v text UNIQUE)" -c "INSERT INTO slots SELECT k, 'v' || k FROM generate_series(1, 4) k" \
  -c "CREATE TABLE stamped (id int PRIMARY KEY, code int UNIQUE, pos int, a int, b int, note text, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE, UNIQUE (pos) DEFERRABLE)" \
  -c "CREATE UNIQUE INDEX stamped_b ON stamped ((b % 100)) WHERE b > 0" \
  -c "INSERT INTO stamped (id, code, pos, a, b) SELECT k, k * 10, k, k, k FROM generate_series(1, 6) k" \
  -c "CREATE FUNCTION stamp() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN IF NEW.note LIKE 'code %' THEN NEW.code := substr(NEW.note, 6); ELSIF NEW.note LIKE 'pos %' THEN NEW.pos := substr(NEW.note, 5); ELSIF NEW.note LIKE 'a %' THEN NEW.a := substr(NEW.note, 3); ELSIF NEW.note LIKE 'b %' THEN NEW.b := substr(NEW.note, 3); END IF; RETURN NEW; END \$\$" \
  -c "CREATE TRIGGER stamp BEFORE INSERT OR UPDATE ON stamped FOR EACH ROW EXECUTE FUNCTION stamp()" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['pairs', 'nnd', 'idx', 'cival', 'slots', 'stamped']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" -c "SELECT rowbranch.create_branch('h')" >/dev/null
check "enabled tables" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "7"

check "unique index keeps its collation" "$(q -c "SELECT pg_get_indexdef('rowbranch.idx_v'::regclass)" | grep -o 'COLLATE "C"')" 'COLLATE "C"'
check "two columns: an inherited pair is taken" "$(code f -c "INSERT INTO pairs VALUES (3, 1, 'x')")" "23505"
check "two columns: a pair with a null is free" "$(on f -c "INSERT INTO pairs VALUES (3, 1, NULL)" -c "SELECT count(*) FROM pairs WHERE b IS NULL")" "2"
check "nulls not distinct: an inherited null is taken" "$(code h -c "INSERT INTO nnd VALUES (3, NULL)")" "23505"
check "nulls not distinct: a deleted null is free" "$(on h -c "DELETE FROM nnd WHERE id = 1" -c "INSERT INTO nnd VALUES (3, NULL)" -c "SELECT id FROM nnd WHERE v IS NULL")" "3"
check "nulls not distinct: main keeps its null" "$(code main -c "INSERT INTO nnd VALUES (4, NULL)")" "23505"
check "a value equal under the column's own = is taken" "$(code f -c "SET search_path = pg_catalog" -c "INSERT INTO public.cival VALUES (2, ROW('a'))")" "23505"
check "unique index without a constraint: inherited value taken" "$(code f -c "UPDATE idx SET w = 1 WHERE id = 1" -c "INSERT INTO idx VALUES (3, 'b', 0)")" "23505"

q -c "UPDATE idx SET v = 'b2' WHERE id = 2" >/dev/null
check "f keeps a row main rewrote after the fork" "$(on f -c "SELECT string_agg(id || v, ' ' ORDER BY id) FROM idx")" "1a 2b"
check "the value of that row stays taken on f" "$(code f -c "INSERT INTO idx VALUES (4, 'b', 0)")" "23505"
check "main reuses the value it moved away from" "$(q -c "INSERT INTO idx VALUES (9, 'b', 0)" -c "SELECT id FROM idx WHERE v = 'b'")" "9"

on f -c "UPDATE idx SET v = 'z' WHERE id = 1" >/dev/null
q -c "SELECT rowbranch.create_branch('g', 'f')" >/dev/null
check "grandchild: a value its parent replaced is free" "$(on g -c "INSERT INTO idx VALUES (5, 'a', 0)" -c "SELECT id FROM idx WHERE v = 'a'")" "5"
check "grandchild: its parent's value is taken" "$(code g -c "INSERT INTO idx VALUES (6, 'z', 0)")" "23505"
check "grandchild: a value pushed down into its parent is taken" "$(code g -c "UPDATE idx SET v = 'b' WHERE id = 5")" "23505"
check "key-changing update keeps the value taken" "$(code g -c "UPDATE idx SET id = 20 WHERE id = 2" -c "INSERT INTO idx VALUES (7, 'b', 0)")" "23505"
check "rows of g" "$(on g -c "SELECT string_agg(id || v, ' ' ORDER BY id) FROM idx")" "1z 5a 20b"

check "merge of a branch with a child" "$(q -c "SELECT rowbranch.merge('f')")" "2"
check "main after the merge" "$(q -c "SELECT string_agg(id || v, ' ' ORDER BY id) FROM idx")" "1z 2b2 9b"
check "g after its parent merged" "$(on g -c "SELECT string_agg(id || v, ' ' ORDER BY id) FROM idx")" "1z 5a 20b"
check "f after the merge: main's value is taken" "$(code f -c "INSERT INTO idx VALUES (8, 'b', 0)")" "23505"
check "g after its parent merged: its own value is still taken" "$(code g -c "INSERT INTO idx VALUES (8, 'a', 0)")" "23505"

check "a trigger's value that an inherited row holds" "$(code h -c "UPDATE stamped SET note = 'code 20' WHERE id = 3")" "23505"
check "the same for the source of a generated column" "$(code h -c "UPDATE stamped SET note = 'a 2' WHERE id = 3")" "23505"
check "the same for a partial index on an expression" "$(code h -c "UPDATE stamped SET note = 'b 102' WHERE id = 3")" "23505"
check "the same for a deferrable constraint" "$(code h -c "UPDATE stamped SET note = 'pos 2' WHERE id = 3")" "23505"
check "the same for a deferrable constraint on main" "$(code main -c "UPDATE stamped SET note = 'pos 2' WHERE id = 3")" "23505"
check "deferred to COMMIT, on a branch" "$(on h -c "BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE stamped SET note = 'pos 2' WHERE id = 3; SELECT pos FROM stamped WHERE id = 3" -c "COMMIT" | grep -o '^2$\|Key (pos)=(2)')" $'2\nKey (pos)=(2)'
check "deferred to COMMIT, on main" "$(on main -c "BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE stamped SET note = 'pos 2' WHERE id = 3; SELECT pos FROM stamped WHERE id = 3" -c "COMMIT" | grep -o '^2$\|Key (pos)=(2)')" $'2\nKey (pos)=(2)'
check "a row of the branch's own, after a free value" "$(code h -c "UPDATE stamped SET note = 'code 30' WHERE id = 3" -c "UPDATE stamped SET note = 'code 300' WHERE id = 3" -c "UPDATE stamped SET note = 'code 20' WHERE id = 3")" "23505"
check "one row of two in a statement" "$(code h -c "UPDATE stamped SET note = CASE id WHEN 5 THEN 'code 20' ELSE 'x' END WHERE id > 3")" "23505"
check "a value in place of a null" "$(code h -c "BEGIN" -c "UPDATE stamped SET pos = NULL WHERE id = 6" -c "UPDATE stamped SET note = 'pos 1' WHERE id = 6")" "23505"
check "a value an inherited row gave up" "$(on h -c "UPDATE stamped SET note = 'code 200', pos = 200 WHERE id = 2" -c "UPDATE stamped SET note = 'code 20' WHERE id = 4" -c "UPDATE stamped SET note = 'pos 2' WHERE id = 5" -c "SELECT string_agg(id || ':' || code || ':' || pos, ' ' ORDER BY id) FROM stamped")" \
  "1:10:1 2:200:200 3:300:3 4:20:4 5:50:2 6:60:6"
check "values a trigger swaps under a deferrable constraint on main" "$(q -c "UPDATE stamped SET note = 'pos ' || 7 - id WHERE id IN (3, 4)" -c "SELECT string_agg(id || ':' || pos, ' ' ORDER BY id) FROM stamped")" "1:1 2:2 3:4 4:3 5:5 6:6"

q -c "SELECT rowbranch.create_branch('p')" >/dev/null
on p -c "UPDATE slots SET v = v WHERE id IN (1, 2)" >/dev/null
q -c "SELECT rowbranch.create_branch('q', 'p')" >/dev/null
on q -c "UPDATE slots SET v = 'tmp' WHERE id = 1" -c "UPDATE slots SET v = 'v1' WHERE id = 2" -c "UPDATE slots SET v = 'v2' WHERE id = 1" >/dev/null
check "merge into a branch: two values of rows its parent wrote swapped" "$(q -c "SELECT rowbranch.merge('q')")" "2"
check "rows of p after the swap" "$(on p -c "SELECT string_agg(id || v, ' ' ORDER BY id) FROM slots")" "1v2 2v1 3v3 4v4"
q -c "SELECT rowbranch.create_branch('r', 'p')" -c "INSERT INTO slots VALUES (20, 'v9')" -c "SELECT rowbranch.merge('p')" >/dev/null
on r -c "INSERT INTO slots VALUES (30, 'v9')" >/dev/null
check "merge into a branch: a value the branch inherits from main" "$(q -c "SELECT rowbranch.merge('r')" | grep -o 'Key (v)=(v9) already exists')" \
  "Key (v)=(v9) already exists"
check "conflicts of the refused merge" "$(q -c "SELECT count(*) FROM rowbranch.conflicts('r')")" "0"
check "p after the refused merge" "$(on p -c "SELECT string_agg(id || v, ' ' ORDER BY id) FROM slots")" "1v2 2v1 3v3 4v4 20v9"
check "diff of r after the refused merge" "$(q -c "SELECT count(*) FROM rowbranch.diff('r')")" "1"
check "merge once r takes another value" "$(on r -c "UPDATE slots SET v = 'v8' WHERE id = 30" -c "RESET rowbranch.branch" -c "SELECT rowbranch.merge('r')")" "1"
check "p at the end" "$(on p -c "SELECT string_agg(id || v, ' ' ORDER BY id) FROM slots")" "1v2 2v1 3v3 4v4 20v9 30v8"
exit $status
