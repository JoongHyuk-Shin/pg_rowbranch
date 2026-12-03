#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_constraints" -c "DROP ROLE IF EXISTS rb_co_owner" -c "DROP ROLE IF EXISTS rb_co_other" \
  -c "CREATE DATABASE rb_constraints" -c "CREATE ROLE rb_co_owner LOGIN" -c "CREATE ROLE rb_co_other LOGIN"
export PGDATABASE=rb_constraints
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "GRANT CREATE ON SCHEMA public TO rb_co_owner" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int, code text CONSTRAINT items_code_key UNIQUE, CONSTRAINT early CHECK (n <> 13))" \
  -c "INSERT INTO items VALUES (1, 'a', -1, 'c1'), (2, 'b', 2, 'c2')" \
  -c "CREATE FUNCTION is_small(int) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT \$1 < 100'" \
  -c "CREATE FUNCTION small_lt(int, int) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT \$1 < \$2'" \
  -c "CREATE OPERATOR <<< (LEFTARG = int, RIGHTARG = int, FUNCTION = small_lt)" \
  -c "CREATE DOMAIN small AS int CHECK (VALUE < 100)" \
  -c "SET ROLE rb_co_owner" -c "CREATE TABLE owned (id int PRIMARY KEY, n int, t text)" -c "INSERT INTO owned VALUES (1, 1, 'a'), (2, 2, 'b')" -c "RESET ROLE" \
  -c "CREATE TABLE holed (id int PRIMARY KEY, gone text, n int)" -c "ALTER TABLE holed DROP COLUMN gone" -c "INSERT INTO holed VALUES (1, -1)" \
  -c "CREATE TABLE pending (id int PRIMARY KEY, n int, s text)" -c "INSERT INTO pending VALUES (1, -1, 'a'), (2, 2, 'b'), (3, -3, 'c')" \
  -c "CREATE TABLE nn (id int PRIMARY KEY, a text, b int NOT NULL, c int)" -c "INSERT INTO nn VALUES (1, NULL, 1, 1), (2, 'b', 2, 2), (3, 'c', 3, NULL)" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'owned', 'holed', 'pending', 'nn']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')"

on f -c "UPDATE items SET n = 5 WHERE id = 1" >/dev/null
on main -c "UPDATE items SET n = 7 WHERE id = 1" >/dev/null
check "rows of f and main after both changed row 1" "$(on f -c "SELECT n FROM items WHERE id = 1")|$(on main -c "SELECT n FROM items WHERE id = 1")" "5|7"
check "ADD CHECK while only f's saved base row breaks it" "$(code main -c "ALTER TABLE items ADD CONSTRAINT n_positive CHECK (n > 0)")" "23514"
check "f's diff still lists row 1" "$(on main -c "SELECT op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass")" "update"

on f -c "UPDATE holed SET n = 5 WHERE id = 1" >/dev/null
on main -c "UPDATE holed SET n = 7 WHERE id = 1" >/dev/null
check "ADD CHECK on a table with a dropped column while only f's saved base row breaks it" "$(code main -c "ALTER TABLE holed ADD CHECK (n > 0)")" "23514"
check "a CHECK on a table with a dropped column holds on f" "$(on main -c "ALTER TABLE holed ADD CHECK (n > -10)"; code f -c "INSERT INTO holed VALUES (2, -20)")" "23514"
check "a CHECK that names the table's columns with the table's name" "$(on main -c "ALTER TABLE items ADD CONSTRAINT qualified CHECK (items.n > -50)"; code f -c "UPDATE items SET n = -60 WHERE id = 2")" "23514"
check "a CHECK on rb_dead" "$(code main -c "ALTER TABLE items ADD CHECK (NOT rb_dead)")" "42703"
check "a CHECK on the whole row" "$(code main -c "ALTER TABLE items ADD CHECK (items IS NOT NULL)")" "0A000"
check "two unnamed CHECKs get PostgreSQL's names" \
  "$(on main -c "ALTER TABLE items ADD CHECK (n < 1000)" -c "ALTER TABLE items ADD CHECK (n < 2000)" -c "SELECT conname FROM pg_constraint WHERE contype = 'c' AND conrelid = (SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'items'::regclass) ORDER BY 1" | tr '\n' ' ')" \
  "early items_n_check items_n_check1 qualified "
check "a CHECK made before enable() can be dropped" "$(on main -c "ALTER TABLE items DROP CONSTRAINT early" -c "SET rowbranch.branch = 'f'" -c "INSERT INTO items VALUES (13, 'x', 13) RETURNING n")" "13"
check "a rolled back ADD CONSTRAINT leaves nothing" \
  "$(on main -c "BEGIN" -c "ALTER TABLE items ADD CONSTRAINT gone CHECK (n < 50)" -c "ROLLBACK" -c "SET rowbranch.branch = 'f'" -c "UPDATE items SET n = 60 WHERE id = 2 RETURNING n")" "60"

check "a unique constraint made before enable() is refused on f for a value f inherits" "$(code f -c "INSERT INTO items VALUES (20, 'y', 1, 'c2')")" "23505"
check "DROP INDEX of a unique constraint's index" "$(code main -c "DROP INDEX items_code_key")" "2BP01"
check "DROP CONSTRAINT of a unique constraint made before enable()" "$(on main -c "ALTER TABLE items DROP CONSTRAINT items_code_key" -c "SET rowbranch.branch = 'f'" -c "INSERT INTO items VALUES (20, 'y', 1, 'c2') RETURNING id")" "20"
check "ADD UNIQUE with the name of a CHECK" "$(code main -c "ALTER TABLE items ADD CONSTRAINT items_n_check UNIQUE (val)")" "42710"
check "ADD CHECK with the name of a unique constraint" "$(code main -c "ALTER TABLE items ADD CONSTRAINT items_val_key UNIQUE (val)" -c "ALTER TABLE items ADD CONSTRAINT items_val_key CHECK (n > -10)")" "42710"
check "ON CONFLICT ON CONSTRAINT of a unique constraint made after enable()" \
  "$(on f -c "INSERT INTO items VALUES (21, 'a', 1) ON CONFLICT ON CONSTRAINT items_val_key DO UPDATE SET n = 100 RETURNING id, n")" "1|100"
check "ON CONFLICT ON CONSTRAINT of the primary key" "$(on f -c "INSERT INTO items VALUES (2, 'q', 1) ON CONFLICT ON CONSTRAINT items_pkey DO NOTHING RETURNING id")" ""
check "ON CONFLICT ON CONSTRAINT of a dropped unique constraint" \
  "$(code f -c "INSERT INTO items VALUES (22, 'z', 1) ON CONFLICT ON CONSTRAINT items_code_key DO NOTHING")" "42704"

refused() { check "$1" "$(code main -c "$2")" "0A000"; }
check "a CHECK NOT ENFORCED checks nothing on f" "$(on main -c "ALTER TABLE items ADD CONSTRAINT ne CHECK (n > 5000) NOT ENFORCED"; on f -c "UPDATE items SET n = 4 WHERE id = 2 RETURNING n")" "4"
refused "ADD PRIMARY KEY" "ALTER TABLE items ADD PRIMARY KEY (val)"
refused "an EXCLUDE USING brin, as on a table" "ALTER TABLE items ADD CONSTRAINT ex EXCLUDE USING brin (val WITH =)"
check "UNIQUE USING INDEX, and DROP CONSTRAINT by its name" \
  "$(on main -c "CREATE UNIQUE INDEX loose ON items (val, id)" -c "ALTER TABLE items ADD CONSTRAINT loose UNIQUE USING INDEX loose" -c "ALTER TABLE items DROP CONSTRAINT loose" -c "SELECT 'dropped'")|$(code main -c "DROP INDEX loose")" \
  "dropped|42704"
refused "a deferrable UNIQUE USING INDEX" "ALTER TABLE items ADD CONSTRAINT d UNIQUE USING INDEX items_val_key DEFERRABLE"
check "ALTER CONSTRAINT ... DEFERRABLE of a unique constraint, as on a table" "$(code main -c "ALTER TABLE items ALTER CONSTRAINT items_val_key DEFERRABLE")" "42809"
check "RENAME CONSTRAINT of a NOT NULL constraint and back, which still refuses NULL on f" \
  "$(on main -c "ALTER TABLE items RENAME CONSTRAINT items_val_not_null TO renamed" -c "ALTER TABLE items RENAME CONSTRAINT renamed TO items_val_not_null" -c "SELECT 'done'")|$(code f -c "INSERT INTO items VALUES (31, NULL, 1)")" \
  "done|23502"
check "a write on f refused by a renamed CHECK names the new name" \
  "$(on f -c "INSERT INTO items VALUES (29, 'r29', 1)" -c "ALTER TABLE items RENAME CONSTRAINT items_n_check TO n_small" -c "INSERT INTO items VALUES (30, 'r30', 1500)" | grep -o 'constraint "[^"]*"')" 'constraint "n_small"'
check "RENAME CONSTRAINT to the name of the primary key and from a name that is gone" \
  "$(code main -c "ALTER TABLE items RENAME CONSTRAINT n_small TO items_pkey")|$(code main -c "ALTER TABLE items RENAME CONSTRAINT items_n_check TO other")" "42710|42704"
check "RENAME CONSTRAINT of a unique constraint to the name of a table, and of the primary key to the name of a CHECK" \
  "$(code main -c "ALTER TABLE items RENAME CONSTRAINT items_val_key TO owned")|$(code main -c "ALTER TABLE items RENAME CONSTRAINT items_pkey TO n_small")" "42P07|42710"
check "a CHECK made after enable() and renamed leaves its old name free" \
  "$(on main -c "ALTER TABLE items ADD CONSTRAINT items_n_check CHECK (n < 3000)" -c "ALTER TABLE items DROP CONSTRAINT items_n_check" -c "SELECT 'done'")" "done"
check "NOT NULL NOT VALID over a NULL, then VALIDATE while only the version f reads holds NULL" \
  "$(on main -c "ALTER TABLE nn ADD CONSTRAINT nn_a NOT NULL a NOT VALID" -c "UPDATE nn SET a = 'a' WHERE id = 1" -c "SELECT 'done'")|$(code main -c "ALTER TABLE nn VALIDATE CONSTRAINT nn_a")" "done|23502"
check "ADD NOT NULL while only the version f reads holds NULL" "$(on main -c "UPDATE nn SET c = 3 WHERE id = 3" >/dev/null; code main -c "ALTER TABLE nn ADD CONSTRAINT nn_c NOT NULL c")" "23502"
check "an unnamed NOT NULL gets the table's name, also in a statement with ADD COLUMN" \
  "$(on main -c "ALTER TABLE nn ADD COLUMN e int DEFAULT 0" -c "ALTER TABLE nn ADD NOT NULL e" -c "ALTER TABLE nn ADD COLUMN d int DEFAULT 1, ADD NOT NULL d" -c "SELECT string_agg(conname, ' ' ORDER BY conname) FROM pg_constraint WHERE conrelid = (SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'nn'::regclass) AND conname ~ '_[de]_'")" "nn_d_not_null nn_e_not_null"
check "DROP CONSTRAINT of a NOT NULL made before enable() lets main overwrite a NULL that a branch made later reads" \
  "$(on main -c "ALTER TABLE nn DROP CONSTRAINT nn_b_not_null" -c "UPDATE nn SET b = NULL WHERE id = 2" -c "SELECT rowbranch.create_branch('g')" >/dev/null; on main -c "UPDATE nn SET b = 5 WHERE id = 2 RETURNING b")" "5"
on main -c "SELECT rowbranch.drop_branch('g')" >/dev/null
refused "DROP CONSTRAINT of the primary key" "ALTER TABLE items DROP CONSTRAINT items_pkey"
refused "a constraint action with an action outside the list in one statement" "ALTER TABLE items ADD CHECK (n > -10), ENABLE ROW LEVEL SECURITY"
check "a CHECK that calls a function of its own while a row only f sees breaks it" "$(code main -c "ALTER TABLE items ADD CHECK (is_small(n))")" "23514"
on f -c "UPDATE items SET n = 99 WHERE id = 1" >/dev/null
check "CHECKs that call a function of pg_catalog, a function and an operator of their own, and a domain, and a write on f that breaks one" \
  "$(on main -c "ALTER TABLE items ADD CHECK (length(val) < 10)" -c "ALTER TABLE items ADD CHECK (is_small(n))" -c "ALTER TABLE items ADD CHECK (n <<< 100)" \
       -c "ALTER TABLE items ADD CHECK (n::small IS NOT NULL)" -c "SELECT 'done'")|$(code f -c "INSERT INTO items VALUES (31, 'r31', 150)")" "done|23514"
check "a CHECK with a cast and pg_catalog operators" "$(on main -c "ALTER TABLE items ADD CONSTRAINT cast_ok CHECK (n::bigint < 5000 AND val <> '')" -c "SELECT 'done'")" "done"
setup -c "ALTER TABLE items ADD CONSTRAINT a_not_77 CHECK (n <> 77)" -c "REVOKE EXECUTE ON FUNCTION is_small(int) FROM PUBLIC" -c "GRANT INSERT ON items TO rb_co_other" \
  -c "CREATE TABLE plain_items (id int PRIMARY KEY, val text NOT NULL, n int, CONSTRAINT a_not_77 CHECK (n <> 77), CHECK (is_small(n)))" -c "GRANT INSERT ON plain_items TO rb_co_other"
check "INSERT of a row the first CHECK refuses, by a role that may not execute a later CHECK's function, on main and on f, and on a plain table" \
  "$(code main -U rb_co_other -c "INSERT INTO items VALUES (40, 'r40', 77)")|$(code f -U rb_co_other -c "INSERT INTO items VALUES (40, 'r40', 77)")|$(code main -U rb_co_other -c "INSERT INTO plain_items VALUES (40, 'r40', 77)")" \
  "42501|42501|42501"

check "ADD CHECK by a role that does not own the table" "$(code main -U rb_co_other -c "ALTER TABLE owned ADD CHECK (n > 0)")" "42501"
check "DROP CONSTRAINT by a role that does not own the table" "$(code main -U rb_co_other -c "ALTER TABLE items DROP CONSTRAINT cast_ok")" "42501"
check "NOT VALID by a role that does not own the table" "$(code main -U rb_co_other -c "ALTER TABLE owned ADD CHECK (n > 0) NOT VALID")" "42501"
check "RENAME CONSTRAINT by a role that does not own the table" "$(code main -U rb_co_other -c "ALTER TABLE owned RENAME CONSTRAINT owned_pkey TO x")" "42501"
check "ADD UNIQUE and DROP CONSTRAINT by an owner who is not a superuser" \
  "$(on main -U rb_co_owner -c "ALTER TABLE owned ADD CONSTRAINT owned_t_key UNIQUE (t)" -c "SET rowbranch.branch = 'f'" -c "INSERT INTO owned VALUES (3, 3, 'a')" -v VERBOSITY=sqlstate 2>&1 | grep -o '[0-9A-Z]\{5\}$'; on main -U rb_co_owner -c "ALTER TABLE owned DROP CONSTRAINT owned_t_key" -c "SET rowbranch.branch = 'f'" -c "INSERT INTO owned VALUES (3, 3, 'a') RETURNING id")" \
  "23505
3"
check "ADD EXCLUDE and DROP CONSTRAINT by an owner who is not a superuser" \
  "$(on main -U rb_co_owner -c "ALTER TABLE owned ADD CONSTRAINT owned_n_excl EXCLUDE (n WITH =)" -c "SET rowbranch.branch = 'f'" -c "INSERT INTO owned VALUES (5, 1, 'e')" -v VERBOSITY=sqlstate 2>&1 | grep -o '[0-9A-Z]\{5\}$'; on main -U rb_co_owner -c "ALTER TABLE owned DROP CONSTRAINT owned_n_excl" -c "SET rowbranch.branch = 'f'" -c "INSERT INTO owned VALUES (5, 1, 'e') RETURNING id")" \
  "23P01
5"
check "a CHECK added by a superuser to the owner's table is the owner's to drop" \
  "$(on main -c "ALTER TABLE owned ADD CONSTRAINT owned_n CHECK (n > 0)"; on main -U rb_co_owner -c "ALTER TABLE owned DROP CONSTRAINT owned_n" -c "SET rowbranch.branch = 'f'" -c "INSERT INTO owned VALUES (4, -4, 'd') RETURNING n")" "-4"

check "NOT VALID over rows that break it" "$(on main -c "ALTER TABLE pending ADD CONSTRAINT pending_pos CHECK (n >= 0) NOT VALID" -c "SELECT 'done'")" "done"
check "DELETE of a row that breaks a NOT VALID CHECK on main, and of an inherited one on f" \
  "$(on main -c "DELETE FROM pending WHERE id = 1 RETURNING id")|$(on f -c "DELETE FROM pending WHERE id = 3 RETURNING id")" "1|3"
check "UPDATE on main of a row that breaks it while f reads the old version" "$(on main -c "UPDATE pending SET n = 3 WHERE id = 3 RETURNING id")" "3"
on f -c "DELETE FROM pending WHERE id = 1" >/dev/null
check "VALIDATE while only the versions f reads break it" "$(code main -c "ALTER TABLE pending VALIDATE CONSTRAINT pending_pos")" "23514"
on main -c "SELECT rowbranch.drop_branch('f')" >/dev/null
check "VALIDATE of the NOT NULL once no branch reads the NULL" "$(on main -c "ALTER TABLE nn VALIDATE CONSTRAINT nn_a" -c "SELECT convalidated FROM pg_constraint WHERE conname = 'nn_a'")" "t"
check "VALIDATE once no branch reads a row that breaks it, twice" \
  "$(on main -c "ALTER TABLE pending VALIDATE CONSTRAINT pending_pos" -c "ALTER TABLE pending VALIDATE CONSTRAINT pending_pos" -c "SELECT convalidated FROM pg_constraint WHERE conname = 'pending_pos'")" "t"
check "locks of VALIDATE on the table, its storage and its base" \
  "$(on main -c "ALTER TABLE pending ADD CONSTRAINT pending_small CHECK (n < 100) NOT VALID" -c "BEGIN" -c "ALTER TABLE pending VALIDATE CONSTRAINT pending_small" \
       -c "SELECT count(*), string_agg(DISTINCT l.mode, ',') FROM pg_locks l JOIN pg_class c ON c.oid = l.relation WHERE l.pid = pg_backend_pid() AND (c.relname = 'pending' OR (c.relnamespace = 'rowbranch'::regnamespace AND c.relkind = 'r' AND c.relname ~ '^(data|base)_[0-9]+$'))" -c "COMMIT")" \
  "3|ShareUpdateExclusiveLock"
shown() { q -c "SELECT string_agg(conname || ' ' || convalidated || ' ' || pg_get_constraintdef(oid), ', ' ORDER BY conname) FROM pg_constraint WHERE conrelid = '$1'::regclass AND contype = 'c'"; }
q -c "CREATE TABLE plain_pending (id int PRIMARY KEY, n int, s text)" -c "ALTER TABLE plain_pending ADD CONSTRAINT pending_pos CHECK (n >= 0)" \
  -c "ALTER TABLE plain_pending ADD CONSTRAINT pending_small CHECK (n < 100)" -c "CREATE TABLE pending_copy (LIKE pending INCLUDING CONSTRAINTS)" \
  -c "CREATE TABLE plain_copy (LIKE plain_pending INCLUDING CONSTRAINTS)" >/dev/null
check "CHECKs that LIKE copies after VALIDATE" "$(shown pending_copy)" "$(shown plain_copy)"
q -c "ALTER TABLE pending ADD CONSTRAINT pending_wide CHECK (n > -100 OR s = 'x') NOT VALID" -c "ALTER TABLE plain_pending ADD CONSTRAINT pending_wide CHECK (n > -100 OR s = 'x') NOT VALID" \
  -c "ALTER TABLE pending ADD CONSTRAINT pending_ne CHECK (n > 1000) NOT ENFORCED" -c "ALTER TABLE plain_pending ADD CONSTRAINT pending_ne CHECK (n > 1000) NOT ENFORCED" \
  -c "SELECT rowbranch.disable('pending')" >/dev/null
check "CHECKs, validated, NOT VALID and NOT ENFORCED, after disable()" "$(shown pending)" "$(shown plain_pending)"

exit $status
