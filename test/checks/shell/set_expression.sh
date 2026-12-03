#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_set_expression" -c "DROP ROLE IF EXISTS rb_se_owner" \
  -c "CREATE DATABASE rb_set_expression" -c "CREATE ROLE rb_se_owner LOGIN"
export PGDATABASE=rb_set_expression
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
told() { q "$@" | grep -o 'ERROR: .*\|DETAIL: .*'; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { local out; out=$(q -v ON_ERROR_STOP=1 "$@") || { echo "FAIL setup: $* $out"; exit 1; }; }

setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE FUNCTION public.own(x int) RETURNS int IMMUTABLE LANGUAGE plpgsql AS \$\$ BEGIN IF current_user <> 'rb_se_owner' THEN RAISE EXCEPTION 'ran as %', current_user; END IF; RETURN x; END \$\$" \
  -c "CREATE TABLE u (id int PRIMARY KEY, a int, b int, g int GENERATED ALWAYS AS (a) STORED, CONSTRAINT u_g UNIQUE (g) DEFERRABLE)" \
  -c "INSERT INTO u (id, a, b) VALUES (1, 1, 1), (2, 2, 2)" \
  -c "CREATE TABLE x (id int PRIMARY KEY, a int, b int, k text, g int GENERATED ALWAYS AS (a) STORED)" \
  -c "CREATE UNIQUE INDEX x_abs ON x (abs(g))" -c "CREATE UNIQUE INDEX x_where ON x (k) WHERE g > 100" \
  -c "INSERT INTO x (id, a, b, k) VALUES (1, 1, 1, 'k'), (2, 2, 2, 'l')" \
  -c "CREATE TABLE r (id int PRIMARY KEY, a int, b int, g int4range GENERATED ALWAYS AS (int4range(a, a + 5)) STORED, CONSTRAINT r_g EXCLUDE USING gist (g WITH &&))" \
  -c "INSERT INTO r (id, a, b) VALUES (1, 1, 1), (2, 20, 20)" \
  -c "CREATE TABLE p (id int PRIMARY KEY, a int, b int, g int GENERATED ALWAYS AS (a) STORED, h int GENERATED ALWAYS AS (b) STORED, CONSTRAINT p_gh UNIQUE (g, h))" \
  -c "INSERT INTO p (id, a, b) VALUES (1, 1, 1), (2, 2, 1)" \
  -c "CREATE TABLE k (a int, b int, n int, v int GENERATED ALWAYS AS (a) VIRTUAL, g int GENERATED ALWAYS AS (a * 2) STORED, PRIMARY KEY (g))" \
  -c "INSERT INTO k (a, b, n) VALUES (1, 1, 0), (2, 2, 0)" -c "ALTER TABLE k OWNER TO rb_se_owner" \
  -c "CREATE TABLE d (a int, b int, g int GENERATED ALWAYS AS (a) STORED, PRIMARY KEY (g))" \
  -c "INSERT INTO d (a, b) VALUES (1, 1), (2, 2)" \
  -c "CREATE TABLE o (id int PRIMARY KEY, a text, g text GENERATED ALWAYS AS (a) STORED CONSTRAINT o_g UNIQUE)" -c "INSERT INTO o (id, a) VALUES (1, 'pa'), (2, 'pb')" \
  -c "SELECT rowbranch.enable(t) FROM unnest('{u,x,r,p,k,d,o}'::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" -c "GRANT USAGE ON SCHEMA rowbranch TO rb_se_owner" -c "UPDATE o SET a = 'zz' WHERE id = 2"
setup -c "SET rowbranch.branch = 'f'" -c "INSERT INTO u (id, a, b) VALUES (3, 3, 1)" -c "INSERT INTO x (id, a, b, k) VALUES (3, 3, -1, 'k')" \
  -c "INSERT INTO r (id, a, b) VALUES (3, 40, 3)" -c "INSERT INTO p (id, a, b) VALUES (3, 3, 2)" -c "INSERT INTO k (a, b, n) VALUES (3, 1, 0)" \
  -c "INSERT INTO d (a, b) VALUES (3, 5), (4, 5)" -c "DELETE FROM d WHERE a = 3" \
  -c "UPDATE o SET a = 'qq' WHERE id = 2"

check "a deferrable unique column that repeats on a branch" "$(told -c "ALTER TABLE u ALTER COLUMN g SET EXPRESSION AS (b)")" \
  "ERROR:  could not create unique index \"u_g\"
DETAIL:  Key (g)=(1) is duplicated on branch 'f'."
check "an index expression that reads the column" "$(told -c "ALTER TABLE x ALTER COLUMN g SET EXPRESSION AS (b)")" \
  "ERROR:  could not create unique index \"x_abs\"
DETAIL:  Key (abs(g))=(1) is duplicated on branch 'f'."
check "an index WHERE that reads the column" "$(told -c "ALTER TABLE x ALTER COLUMN g SET EXPRESSION AS (id + 200)")" \
  "ERROR:  could not create unique index \"x_where\"
DETAIL:  Key (k)=(k) is duplicated on branch 'f'."
check "an exclusion constraint" "$(told -c "ALTER TABLE r ALTER COLUMN g SET EXPRESSION AS (int4range(b, b + 5))" | head -1)" \
  "ERROR:  could not create exclusion constraint \"r_g\""
check "two values that meet only in a branch's base" "$(told -c "ALTER TABLE o ALTER COLUMN g SET EXPRESSION AS (left(a, 1))")" \
  "ERROR:  could not create unique index \"o_g\"
DETAIL:  Key (g)=(p) is duplicated in the base of branch 'f'."
check "the refused statements changed nothing" \
  "$(on f -c "SELECT string_agg(g::text, ',' ORDER BY id) FROM u" -c "SELECT string_agg(g::text, ',' ORDER BY id) FROM x" -c "SELECT string_agg(g::text, ',' ORDER BY id) FROM r")" \
  "1,2,3
1,2,3
[1,6),[20,25),[40,45)"
check "two columns of one unique constraint, checked after both" \
  "$(q -c "ALTER TABLE p ALTER COLUMN g SET EXPRESSION AS (b), ALTER COLUMN h SET EXPRESSION AS (a)"; on f -c "SELECT string_agg(format('%s:%s', g, h), ',' ORDER BY id) FROM p")" "1:1,1:2,2:3"
check "two keys that meet on a branch, each in another layer" "$(told -c "ALTER TABLE k ALTER COLUMN v SET EXPRESSION AS (a + 1), ALTER COLUMN g SET EXPRESSION AS (b)")" \
  "ERROR:  could not create unique index \"k_pkey\"
DETAIL:  Key (g)=(1) is duplicated on branch 'f'."
check "a column that is not generated" \
  "$(q -v VERBOSITY=sqlstate -c "ALTER TABLE k ALTER COLUMN a SET EXPRESSION AS (b)")" "ERROR:  55000"
check "the later of two expressions for a key counts" \
  "$(q -c "ALTER TABLE k ALTER COLUMN g SET EXPRESSION AS (b), ALTER COLUMN g SET EXPRESSION AS (a * 3)"; on f -c "SELECT string_agg(g::text, ',' ORDER BY a) FROM k")" "3,6,9"
check "a key whose versions on two branches get two values" \
  "$(on f -c "UPDATE k SET n = 5 WHERE a = 1"; told -c "ALTER TABLE k ALTER COLUMN g SET EXPRESSION AS (a * 10 + n)")" \
  "ERROR:  cannot change the expression of the primary key of table k: it gives the stored versions of key (g)=(3) different values
DETAIL:  A branch's own version of a row would no longer hide the version its parent holds."
check "the key's expression runs as the caller, and a tombstone keeps hiding the parent's row" \
  "$(on f -c "DELETE FROM k WHERE a = 2"; q -U rb_se_owner -c "ALTER TABLE k ALTER COLUMN g SET EXPRESSION AS (public.own(a) * 10)"; on f -c "SELECT string_agg(g::text, ',' ORDER BY a) FROM k" -c "SELECT op, pk FROM rowbranch.diff('f') WHERE tbl = 'k'::regclass ORDER BY (pk ->> 'g')::int")" \
  "10,30
update|{\"g\": 10}
delete|{\"g\": 20}
insert|{\"g\": 30}"
check "an expression that reads tableoid goes through unchecked" \
  "$(q -c "ALTER TABLE d ALTER COLUMN g SET EXPRESSION AS (CASE WHEN tableoid > 0 THEN a END)"; on f -c "SELECT string_agg(g::text, ',' ORDER BY a) FROM d")" "1,2,4"
check "a row deleted on every branch does not count" \
  "$(q -c "ALTER TABLE d ALTER COLUMN g SET EXPRESSION AS (b)"; on f -c "SELECT string_agg(g::text, ',' ORDER BY a) FROM d")" "1,2,5"
exit $status
