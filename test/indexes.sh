#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_index" -c "DROP ROLE IF EXISTS rb_index_maker" -c "DROP ROLE IF EXISTS rb_index_keeper" \
  -c "DROP ROLE IF EXISTS rb_index_other" -c "CREATE DATABASE rb_index" -c "CREATE ROLE rb_index_maker LOGIN" \
  -c "CREATE ROLE rb_index_keeper LOGIN" -c "CREATE ROLE rb_index_other LOGIN"
export PGDATABASE=rb_index
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
indexes() { q -c "SELECT coalesce(string_agg(c.relname, ',' ORDER BY c.relname), '') FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
                   JOIN rowbranch.enabled e ON e.data_rel = i.indrelid WHERE e.user_rel = '$1'::regclass"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE SCHEMA kept AUTHORIZATION rb_index_keeper" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, code text)" \
  -c "INSERT INTO items SELECT g, 'v' || g, 'c' || g FROM generate_series(1, 50) g" \
  -c "CREATE TABLE kept.t (id int PRIMARY KEY, code text)" -c "INSERT INTO kept.t VALUES (1, 'a'), (2, 'b')" \
  -c "ALTER TABLE kept.t OWNER TO rb_index_maker" -c "GRANT USAGE ON SCHEMA kept TO rb_index_maker, rb_index_other" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.enable('kept.t')"
setup -c "CREATE TYPE ci AS (v text)" \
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
  -c "CREATE OPERATOR CLASS ci_ops DEFAULT FOR TYPE ci USING btree AS OPERATOR 1 <, OPERATOR 2 <=, OPERATOR 3 =, OPERATOR 4 >=, OPERATOR 5 >, FUNCTION 1 ci_cmp(ci, ci)" \
  -c "CREATE TABLE cival (id int PRIMARY KEY, c ci)" -c "INSERT INTO cival VALUES (1, ROW('A')), (2, ROW('B'))" \
  -c "SELECT rowbranch.enable('cival')" -c "SELECT rowbranch.create_branch('f')" -c "SELECT rowbranch.create_branch('h')"
setup -c "SET rowbranch.branch = 'f'" -c "UPDATE items SET val = 'on-f', code = 'cf' WHERE id = 5" -c "UPDATE kept.t SET code = 'fa' WHERE id = 1"

check "CREATE UNIQUE INDEX CONCURRENTLY refuses a value f inherits, and DROP INDEX removes it" \
  "$(q -c "CREATE UNIQUE INDEX CONCURRENTLY items_c ON items (val)" && code f -c "INSERT INTO items VALUES (900, 'v7', 'c900')")|$(q -c "DROP INDEX items_c" && indexes items)" \
  "23505|items_pkey"
check "a column the table does not show" "$(code main -c "CREATE INDEX items_s ON items (rb_seq)")" "42703"
check "a unique index on an expression that coerces to a domain refuses a value f inherits, and DROP INDEX removes it" \
  "$(q -c "CREATE DOMAIN lowtext AS text CHECK (VALUE = lower(VALUE))" -c "CREATE UNIQUE INDEX items_e ON items ((lower(val)::lowtext))" &&
     code f -c "INSERT INTO items VALUES (901, 'V7', 'c901')")|$(q -c "DROP INDEX items_e" && indexes items)" \
  "23505|items_pkey"

check "CREATE INDEX CONCURRENTLY by the owner without CREATE on the table's schema" \
  "$(code main -U rb_index_maker -c "CREATE INDEX CONCURRENTLY t_c ON kept.t (code)")" "42501"
check "CREATE UNIQUE INDEX, CREATE INDEX and ADD CONSTRAINT ... UNIQUE by that owner, and what they leave" \
  "$(code main -U rb_index_maker -c "CREATE UNIQUE INDEX t_u ON kept.t (code)")|$(code main -U rb_index_maker -c "CREATE INDEX t_i ON kept.t (code)")|$(code main -U rb_index_maker -c "ALTER TABLE kept.t ADD CONSTRAINT t_code_key UNIQUE (code)")|$(indexes kept.t)" \
  "42501|42501|42501|t_pkey"
check "CREATE INDEX CONCURRENTLY by the owner without USAGE on schema rowbranch, used on f" \
  "$(q -c "GRANT CREATE ON SCHEMA kept TO rb_index_maker" && q -U rb_index_maker -c "CREATE INDEX CONCURRENTLY t_c ON kept.t (code)" &&
     on f -c "SET enable_seqscan = off" -c "EXPLAIN (COSTS OFF) SELECT id FROM kept.t WHERE code = 'fa'" | grep -q "Index.* using t_c" && echo used)" "used"
check "DROP INDEX CONCURRENTLY by that owner" \
  "$(q -U rb_index_maker -c "DROP INDEX CONCURRENTLY kept.t_c" && q -c "REVOKE CREATE ON SCHEMA kept FROM rb_index_maker" && indexes kept.t)" "t_pkey"
check "a concurrent build that fails after its first commit" "$(code main -c "CREATE INDEX CONCURRENTLY branch_list ON items ((1 / (id - 5)))")" "22012"
check "it leaves an invalid index that DROP INDEX finds by the name given" "$(q -c "DROP INDEX branch_list" && indexes items)" "items_pkey"

check "a partial index and an expression index, used on f" \
  "$(q -c "CREATE INDEX items_p ON items (val) WHERE code IS NOT NULL" -c "CREATE INDEX items_e ON items (upper(val))" &&
     on f -c "SET enable_seqscan = off" -c "SELECT id FROM items WHERE val = 'on-f' AND code IS NOT NULL" -c "SELECT id FROM items WHERE upper(val) = 'ON-F'")" "5
5"
check "names chosen for indexes without one" \
  "$(q -c "CREATE INDEX ON items (val, code)" -c "CREATE UNIQUE INDEX ON items (code)" && indexes items)" \
  "items_code_key,items_e,items_p,items_pkey,items_val_code_idx"
check "the unique index without a name holds on f" "$(code f -c "INSERT INTO items VALUES (100, 'x', 'c7')")" "23505"
check "DROP INDEX of the names chosen" "$(q -c "DROP INDEX items_val_code_idx, items_code_key" && indexes items)" "items_e,items_p,items_pkey"

check "a unique index with INCLUDE refuses an inherited value on f" \
  "$(q -c "CREATE UNIQUE INDEX items_inc ON items (code) INCLUDE (val)" && code f -c "INSERT INTO items VALUES (100, 'x', 'c7')")" "23505"
check "a rolled back DROP INDEX keeps the index enforced on f" \
  "$(q -c "BEGIN" -c "DROP INDEX items_inc" -c "ROLLBACK" && code f -c "INSERT INTO items VALUES (100, 'x', 'c8')")" "23505"
check "a statement prepared before DROP INDEX takes the value after it" \
  "$(on f -c "PREPARE put(text) AS UPDATE items SET code = \$1 WHERE id = 9" -c "EXECUTE put('c9b')" -c "DROP INDEX items_inc" \
       -c "EXECUTE put('c1')" -c "SELECT code FROM items WHERE id = 9")" "c1"
check "a statement prepared before CREATE UNIQUE INDEX is refused after it" \
  "$(on f -v VERBOSITY=sqlstate -c "PREPARE put(text) AS UPDATE items SET code = \$1 WHERE id = 10" -c "EXECUTE put('c10b')" \
       -c "UPDATE items SET code = 'c9' WHERE id = 9" -c "CREATE UNIQUE INDEX items_code_u ON items (code)" -c "EXECUTE put('c2')" |
     grep -o 'ERROR: *[0-9A-Z]\{5\}')" "ERROR:  23505"

check "a value held twice across the layers of f refuses CREATE UNIQUE INDEX" \
  "$(q -c "DROP INDEX items_code_u" && on f -c "UPDATE items SET code = 'c2' WHERE id = 1" &&
     q -v VERBOSITY=default -c "CREATE UNIQUE INDEX items_code_u ON items (code)" | grep -v CONTEXT | head -2)" \
  "ERROR:  could not create unique index \"items_code_u\"
DETAIL:  Key (code)=(c2) is duplicated on branch 'f'."
check "a value held twice by rows of f's own refuses CREATE UNIQUE INDEX" \
  "$(on f -c "UPDATE items SET code = 'c1' WHERE id = 1" -c "UPDATE items SET code = 'same' WHERE id IN (11, 12)" &&
     q -v VERBOSITY=default -c "CREATE UNIQUE INDEX items_code_u ON items (code)" | grep -v CONTEXT | head -2)" \
  "ERROR:  could not create unique index \"items_code_u\"
DETAIL:  Key (code)=(same) is duplicated on branch 'f'."
check "indexes after the refused CREATE UNIQUE INDEX" "$(indexes items)" "items_e,items_p,items_pkey"

setup -c "SET rowbranch.branch = 'f'" -c "UPDATE items SET code = 'c12' WHERE id = 12"
setup -c "CREATE UNIQUE INDEX items_code_u ON items (code)"
check "ON CONFLICT on the new unique index updates the inherited row on f" \
  "$(on f -c "INSERT INTO items VALUES (200, 'x', 'c20') ON CONFLICT (code) DO UPDATE SET val = 'hit'" -c "SELECT id, val FROM items WHERE code = 'c20'")" "20|hit"
check "ON CONFLICT DO NOTHING without a target skips a value f inherits" \
  "$(on f -c "INSERT INTO items VALUES (201, 'x', 'c21') ON CONFLICT DO NOTHING" -c "SELECT count(*) FROM items WHERE id = 201")" "0"
check "a merge whose result breaks the new unique index on main" \
  "$(on f -c "UPDATE items SET code = 'm1' WHERE id = 30" && q -c "UPDATE items SET code = 'm1' WHERE id = 31" && code main -c "SELECT rowbranch.merge('f')")" "23505"
check "main after the refused merge" "$(q -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM items WHERE code = 'm1'")" "31"

check "another role creates an index" "$(code main -U rb_index_other -c "CREATE INDEX t_code ON kept.t (code)")" "42501"
check "the owner, not a superuser, creates a unique index" \
  "$(q -c "GRANT CREATE ON SCHEMA kept TO rb_index_maker" && q -U rb_index_maker -c "CREATE UNIQUE INDEX t_code ON kept.t (code)" &&
     q -c "REVOKE CREATE ON SCHEMA kept FROM rb_index_maker" && code f -U rb_index_maker -c "INSERT INTO kept.t VALUES (3, 'b')")" "23505"
check "the owner's index belongs to the owner" "$(q -c "SELECT relowner::regrole FROM pg_class WHERE relname = 't_code'")" "rb_index_maker"
check "another role drops it" "$(code main -U rb_index_other -c "DROP INDEX kept.t_code")" "42501"
check "an unqualified name outside the search path" "$(code main -U rb_index_maker -c "DROP INDEX t_code")" "42704"
check "the owner of the schema drops an index it does not own" \
  "$(q -U rb_index_keeper -c "DROP INDEX kept.t_code" && on f -c "INSERT INTO kept.t VALUES (3, 'b')" -c "SELECT count(*) FROM kept.t WHERE code = 'b'")" "2"
check "the owner, not a superuser, drops an index made before enable()" \
  "$(q -c "ALTER TABLE items OWNER TO rb_index_maker" && q -U rb_index_maker -c "DROP INDEX items_p, items_e" && indexes items)" "items_code_u,items_pkey"
check "a value equal under a type's own = in another schema, held across the layers of h, refuses CREATE UNIQUE INDEX" \
  "$(on h -c "UPDATE cival SET c = ROW('a')::ci WHERE id = 2" && code main -c "CREATE UNIQUE INDEX cival_c ON cival (c)")" "23505"
check "the same index once h holds the value once, written with search_path pg_catalog" \
  "$(on h -c "UPDATE cival SET c = ROW('b')::ci WHERE id = 2" && q -c "CREATE UNIQUE INDEX cival_c ON cival (c)" &&
     code h -c "SET search_path = pg_catalog" -c "INSERT INTO public.cival VALUES (3, ROW('a'))")" "23505"

check "DROP INDEX of an index of the extension's own tables" "$(code main -c "DROP INDEX branch_list_pkey")" "42704"
check "DROP INDEX CONCURRENTLY of a unique index frees its value on f" \
  "$(q -c "DROP INDEX CONCURRENTLY items_code_u" && on f -c "INSERT INTO items VALUES (300, 'x', 'c7')" -c "SELECT count(*) FROM items WHERE code = 'c7'")" "2"

setup -c "SET rowbranch.branch = 'f'" -c "DELETE FROM kept.t WHERE id = 3"
setup -c "UPDATE kept.t SET code = 'a' WHERE id = 2" -c "SELECT rowbranch.create_branch('a_dup')" -c "UPDATE kept.t SET code = 'b' WHERE id = 2"
check "a value main held twice when a branch was made, and holds once now, refuses CREATE UNIQUE INDEX" \
  "$(q -v VERBOSITY=default -c "CREATE UNIQUE INDEX t_code ON kept.t (code)" | grep -v CONTEXT | head -2)" \
  "ERROR:  could not create unique index \"t_code\"
DETAIL:  Key (code)=(a) is duplicated on branch 'a_dup'."

validity() { q -c "SELECT i.indisvalid FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid JOIN rowbranch.enabled e ON e.data_rel = i.indrelid
                   WHERE e.user_rel = 'uc'::regclass AND c.relname = '$1'"; }
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_index_uc" -c "CREATE DATABASE rb_index_uc" 2>/dev/null
export PGDATABASE=rb_index_uc
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE uc (id int PRIMARY KEY, code text, n int)" -c "INSERT INTO uc SELECT g, 'c' || g, g FROM generate_series(1, 10) g" \
  -c "CREATE TABLE pc (id int PRIMARY KEY, code text, n int)" -c "INSERT INTO pc SELECT g, 'c' || g, g FROM generate_series(1, 10) g" \
  -c "CREATE UNIQUE INDEX uc_pre ON uc (n, id)" -c "SELECT rowbranch.enable('uc')" -c "SELECT rowbranch.create_branch('uc_f')"
setup -c "SET rowbranch.branch = 'uc_f'" -c "UPDATE uc SET code = 'c2' WHERE id = 1"
check "CREATE UNIQUE INDEX CONCURRENTLY while a branch sees a value twice" "$(code main -c "CREATE UNIQUE INDEX CONCURRENTLY uc_code ON uc (code)")" "23505"
check "it leaves an invalid index that still refuses a value the branch inherits, as a plain table's invalid index does" \
  "$(validity uc_code)|$(code uc_f -c "UPDATE uc SET code = 'c4' WHERE id = 3")" "f|23505"
check "DROP INDEX of the invalid index frees the value" \
  "$(q -c "DROP INDEX uc_code" && on uc_f -c "UPDATE uc SET code = 'c4' WHERE id = 3 RETURNING id")" "3"
setup -c "SET rowbranch.branch = 'uc_f'" -c "UPDATE uc SET code = 'c1' WHERE id = 1" -c "UPDATE uc SET code = 'c3' WHERE id = 3"
check "writes on main go through while the build waits for a transaction on uc_f, and a duplicate one writes then fails the build" \
  "$( (on uc_f -c "BEGIN" -c "UPDATE uc SET n = 100 WHERE id = 9" -c "SELECT pg_sleep(3)" -c "COMMIT" >/dev/null &)
     sleep 1
     (code main -c "CREATE UNIQUE INDEX CONCURRENTLY uc_code ON uc (code)" >/tmp/rb_uc_build &)
     sleep 1
     on main -c "SET lock_timeout = '1s'" -c "INSERT INTO uc VALUES (50, 'c50', 50) RETURNING id"
     on uc_f -c "SET lock_timeout = '1s'" -c "INSERT INTO uc VALUES (51, 'c5', 0) RETURNING id"
     sleep 4; cat /tmp/rb_uc_build)" "50
51
23505"
check "after DROP INDEX and with the duplicate gone, the build goes through and the index is valid and holds on uc_f" \
  "$(q -c "DROP INDEX uc_code" && on uc_f -c "DELETE FROM uc WHERE id = 51" && q -c "CREATE UNIQUE INDEX CONCURRENTLY uc_code ON uc (code)" &&
     validity uc_code)|$(code uc_f -c "INSERT INTO uc VALUES (52, 'c6', 0)")|$(on uc_f -c "INSERT INTO uc VALUES (53, 'c7', 0) ON CONFLICT (code) DO UPDATE SET n = -7 RETURNING id, n")" \
  "t|23505|7|-7"
check "REINDEX INDEX CONCURRENTLY keeps it valid and holding on uc_f" \
  "$(q -c "REINDEX INDEX CONCURRENTLY uc_code" && validity uc_code)|$(code uc_f -c "INSERT INTO uc VALUES (54, 'c8', 0)")" "t|23505"
twin() { echo "$(code main -c "${1//@/uc}")|$(code main -c "${1//@/pc}")"; }
setup -c "CREATE TABLE other (id int PRIMARY KEY)" -c "CREATE UNIQUE INDEX other_u ON other (id)" -c "CREATE UNIQUE INDEX pc_code ON pc (code)"
for target in pc uc; do
  setup -c "CREATE INDEX ${target}_n ON $target (n)" -c "CREATE UNIQUE INDEX ${target}_nd ON $target (n DESC)" \
    -c "CREATE UNIQUE INDEX ${target}_lower ON $target (lower(code))" -c "ALTER TABLE $target ADD CONSTRAINT ${target}_n_key UNIQUE (n)" \
    -c "CREATE TABLE ${target}_taken ()"
done
check "USING INDEX of an index that is not unique, on an expression, with DESC, of another table, already a constraint, renamed to a taken name" \
  "$(twin "ALTER TABLE @ ADD CONSTRAINT k UNIQUE USING INDEX @_n")/$(twin "ALTER TABLE @ ADD CONSTRAINT k UNIQUE USING INDEX @_lower")/$(twin "ALTER TABLE @ ADD CONSTRAINT k UNIQUE USING INDEX @_nd")/$(twin "ALTER TABLE @ ADD CONSTRAINT k UNIQUE USING INDEX other_u")/$(twin "ALTER TABLE @ ADD CONSTRAINT k UNIQUE USING INDEX @_n_key")/$(twin "ALTER TABLE @ ADD CONSTRAINT @_taken UNIQUE USING INDEX @_code")" \
  "42809|42809/42809|42809/42809|42809/55000|55000/55000|55000/42P07|42P07"
check "USING INDEX under another name: the notice, ON CONFLICT ON CONSTRAINT on uc_f, and DROP CONSTRAINT drops the index" \
  "$(q -c "ALTER TABLE uc ADD CONSTRAINT uc_code_key UNIQUE USING INDEX uc_code" | grep -o 'will rename index "uc_code" to "uc_code_key"')|$(on uc_f -c "INSERT INTO uc VALUES (55, 'c9', 0) ON CONFLICT ON CONSTRAINT uc_code_key DO UPDATE SET n = -9 RETURNING id, n")|$(code main -c "DROP INDEX uc_code_key")|$(q -c "ALTER TABLE uc DROP CONSTRAINT uc_code_key" && code main -c "DROP INDEX uc_code_key")" \
  'will rename index "uc_code" to "uc_code_key"|9|-9|2BP01|42704'
check "USING INDEX of a unique index made before enable(), used by ON CONFLICT ON CONSTRAINT on uc_f" \
  "$(q -c "ALTER TABLE uc ADD CONSTRAINT uc_pre_key UNIQUE USING INDEX uc_pre" 2>&1 | grep -c 'will rename')|$(on uc_f -c "INSERT INTO uc VALUES (2, 'x', 2) ON CONFLICT ON CONSTRAINT uc_pre_key DO UPDATE SET code = 'pre' RETURNING id, code")" \
  "1|2|pre"

exit $status
