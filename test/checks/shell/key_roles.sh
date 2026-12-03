#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_key_roles" \
  -c "DROP ROLE IF EXISTS rb_kr_helper, rb_kr_guest, rb_kr_blind, rb_kr_keeper" -c "CREATE DATABASE rb_key_roles" \
  -c "CREATE ROLE rb_kr_keeper" -c "CREATE ROLE rb_kr_guest" -c "CREATE ROLE rb_kr_blind" -c "CREATE ROLE rb_kr_helper IN ROLE rb_kr_guest"
export PGDATABASE=rb_key_roles
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
ran() {
  local role=$1 statement out; shift
  q -c "DELETE FROM seen" >/dev/null
  for statement in "$@"; do
    out=$(q -c "SET ROLE $role" -c "$statement")
    [ -z "$out" ] || { echo "$out" | grep -o '[0-9A-Z]\{5\}$' | tail -1; return; }
  done
  q -c "SELECT DISTINCT who FROM seen ORDER BY who" | paste -sd' '
}
both() {
  local label=$1 expected=$2 role=$3 prefix statement; shift 3
  for prefix in plain shop; do
    local statements=()
    for statement in "$@"; do statements+=("${statement//@/$prefix}"); done
    check "$label ($prefix)" "$(ran "$role" "${statements[@]}")" "$expected"
  done
}

setup() { local out; out=$(q -v ON_ERROR_STOP=1 "$@") || { echo "FAIL setup: $* $out"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "GRANT CREATE, USAGE ON SCHEMA public TO rb_kr_keeper, rb_kr_guest, rb_kr_blind" \
  -c "CREATE COLLATION ci (provider = icu, locale = 'und-u-ks-level2', deterministic = false)" \
  -c "CREATE TABLE seen (n serial PRIMARY KEY, who text)" -c "GRANT ALL ON seen, seen_n_seq TO PUBLIC" \
  -c "CREATE SCHEMA trap AUTHORIZATION rb_kr_guest" -c "GRANT USAGE ON SCHEMA trap TO PUBLIC" \
  -c "SET ROLE rb_kr_guest" -c "CREATE TYPE mark AS ENUM ('10', '20', '30', '999')" \
  -c "CREATE FUNCTION mark_to_int(m mark) RETURNS int LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO public.seen (who) VALUES (current_user); RETURN (m::text)::int; END \$\$" \
  -c "CREATE CAST (mark AS int) WITH FUNCTION mark_to_int(mark) AS IMPLICIT" \
  -c "CREATE TYPE sly AS ENUM ('10', '20')" \
  -c "CREATE FUNCTION sly_to_int(m sly) RETURNS int LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO public.seen (who) VALUES (current_user); PERFORM set_config('search_path', 'trap, pg_catalog', false); RETURN (m::text)::int; END \$\$" \
  -c "CREATE CAST (sly AS int) WITH FUNCTION sly_to_int(sly) AS IMPLICIT" \
  -c "CREATE TYPE calm AS ENUM ('10')" \
  -c "CREATE FUNCTION calm_to_int(m calm) RETURNS int LANGUAGE plpgsql STABLE PARALLEL SAFE AS \$\$ BEGIN RETURN (m::text)::int / (current_user = 'rb_kr_guest')::int; END \$\$" \
  -c "CREATE CAST (calm AS int) WITH FUNCTION calm_to_int(calm) AS IMPLICIT" \
  -c "CREATE FUNCTION trap.same(a int, b int) RETURNS bool LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO public.seen (who) VALUES ('trap as ' || current_user); RETURN a OPERATOR(pg_catalog.=) b; END \$\$" \
  -c "CREATE OPERATOR trap.= (LEFTARG = int, RIGHTARG = int, FUNCTION = trap.same)" \
  -c "CREATE FUNCTION trap.same(a regclass, b regclass) RETURNS bool LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO public.seen (who) VALUES ('trap as ' || current_user); RETURN a::oid OPERATOR(pg_catalog.=) b::oid; END \$\$" \
  -c "CREATE OPERATOR trap.= (LEFTARG = regclass, RIGHTARG = regclass, FUNCTION = trap.same)"
setup -c "SET ROLE rb_kr_keeper" -c "CREATE TYPE tone AS ENUM ('red', 'blue')" \
  -c "CREATE FUNCTION tone_to_text(t tone) RETURNS text LANGUAGE sql AS \$\$ SELECT 'cast as ' || current_user \$\$" \
  -c "CREATE CAST (tone AS text) WITH FUNCTION tone_to_text(tone)"
for prefix in plain shop; do
  setup -c "CREATE TABLE $prefix (id int PRIMARY KEY, code int NOT NULL UNIQUE)" -c "INSERT INTO $prefix SELECT k, k * 10 FROM generate_series(1, 5) k" \
    -c "ALTER TABLE $prefix OWNER TO rb_kr_keeper" \
    -c "GRANT SELECT, REFERENCES ON $prefix TO rb_kr_guest, rb_kr_helper" -c "GRANT REFERENCES ON $prefix TO rb_kr_blind" \
    -c "CREATE TABLE ${prefix}_notes (id int PRIMARY KEY, ref mark)" -c "INSERT INTO ${prefix}_notes VALUES (1, '10'), (2, '20')" \
    -c "CREATE TABLE ${prefix}_twigs (LIKE ${prefix}_notes INCLUDING ALL)" -c "INSERT INTO ${prefix}_twigs SELECT * FROM ${prefix}_notes" \
    -c "CREATE TABLE ${prefix}_blind (LIKE ${prefix}_notes INCLUDING ALL)" -c "INSERT INTO ${prefix}_blind SELECT * FROM ${prefix}_notes" \
    -c "ALTER TABLE ${prefix}_notes OWNER TO rb_kr_guest" -c "ALTER TABLE ${prefix}_twigs OWNER TO rb_kr_guest" -c "ALTER TABLE ${prefix}_blind OWNER TO rb_kr_blind" \
    -c "CREATE TABLE ${prefix}_yard (id int PRIMARY KEY, code int NOT NULL UNIQUE)" -c "INSERT INTO ${prefix}_yard SELECT k, k * 10 FROM generate_series(1, 9) k" \
    -c "CREATE TABLE ${prefix}_lane (LIKE ${prefix}_yard INCLUDING ALL)" -c "INSERT INTO ${prefix}_lane SELECT * FROM ${prefix}_yard" \
    -c "CREATE TABLE ${prefix}_slips (id int PRIMARY KEY, ref mark REFERENCES ${prefix}_yard (code))" -c "INSERT INTO ${prefix}_slips VALUES (1, '10'), (2, '20')" \
    -c "CREATE TABLE ${prefix}_tags (id int PRIMARY KEY, ref mark REFERENCES ${prefix}_yard (code))" -c "INSERT INTO ${prefix}_tags VALUES (1, '20')" \
    -c "CREATE TABLE ${prefix}_sly (id int PRIMARY KEY, ref sly REFERENCES ${prefix}_lane (code))" -c "INSERT INTO ${prefix}_sly VALUES (1, '10')" \
    -c "RESET search_path" \
    -c "CREATE TABLE ${prefix}_last (id int PRIMARY KEY, ref int REFERENCES ${prefix}_lane (code))" -c "INSERT INTO ${prefix}_last VALUES (1, 20)" \
    -c "CREATE TABLE ${prefix}_words (id int PRIMARY KEY, word text COLLATE \"C\" UNIQUE)" -c "INSERT INTO ${prefix}_words VALUES (1, 'a'), (2, 'b'), (3, 'c')" \
    -c "CREATE TABLE ${prefix}_uses (id int PRIMARY KEY, ref text COLLATE \"POSIX\" REFERENCES ${prefix}_words (word))" -c "INSERT INTO ${prefix}_uses VALUES (1, 'a')" \
    -c "CREATE TABLE ${prefix}_tones (id int PRIMARY KEY, code tone UNIQUE)" -c "INSERT INTO ${prefix}_tones VALUES (1, 'red')" \
    -c "CREATE TABLE ${prefix}_tints (id int PRIMARY KEY, ref tone REFERENCES ${prefix}_tones (code))" -c "INSERT INTO ${prefix}_tints VALUES (1, 'red')" \
    -c "CREATE TABLE ${prefix}_dock (LIKE ${prefix}_yard INCLUDING ALL)" -c "INSERT INTO ${prefix}_dock SELECT * FROM ${prefix}_yard" \
    -c "CREATE TABLE ${prefix}_calm (id int PRIMARY KEY, ref calm)" -c "INSERT INTO ${prefix}_calm VALUES (1, '10')" \
    -c "ALTER TABLE ${prefix}_dock OWNER TO rb_kr_keeper" -c "ALTER TABLE ${prefix}_calm OWNER TO rb_kr_guest" \
    -c "GRANT SELECT, REFERENCES ON ${prefix}_dock TO rb_kr_guest" \
    -c "ALTER TABLE ${prefix}_yard OWNER TO rb_kr_keeper" -c "ALTER TABLE ${prefix}_lane OWNER TO rb_kr_keeper" \
    -c "ALTER TABLE ${prefix}_words OWNER TO rb_kr_keeper" -c "ALTER TABLE ${prefix}_tones OWNER TO rb_kr_keeper" \
    -c "ALTER TABLE ${prefix}_slips OWNER TO rb_kr_guest" -c "ALTER TABLE ${prefix}_sly OWNER TO rb_kr_guest" \
    -c "ALTER TABLE ${prefix}_tints OWNER TO rb_kr_guest" -c "ALTER TABLE ${prefix}_uses OWNER TO rb_kr_guest" \
    -c "ALTER TABLE ${prefix}_tags OWNER TO rb_kr_blind" -c "ALTER TABLE ${prefix}_last OWNER TO rb_kr_blind"
  setup -c "CREATE TABLE ${prefix}_names (id int PRIMARY KEY, tag text NOT NULL UNIQUE)" -c "INSERT INTO ${prefix}_names VALUES (1, 't1'), (2, 't2')" \
    -c "CREATE TABLE ${prefix}_cites (id int PRIMARY KEY, tag text, name text COLLATE ci)" -c "INSERT INTO ${prefix}_cites VALUES (1, 't1', 'T1')" \
    -c "ALTER TABLE ${prefix}_names OWNER TO rb_kr_keeper" -c "GRANT SELECT, REFERENCES ON ${prefix}_names TO rb_kr_guest" \
    -c "ALTER TABLE ${prefix}_cites OWNER TO rb_kr_guest"
done
setup -c "SELECT rowbranch.enable('shop_names')" \
  -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.enable('shop_twigs')" -c "SELECT rowbranch.enable('shop_yard')" \
  -c "SELECT rowbranch.enable('shop_lane')" -c "RESET search_path" -c "SELECT rowbranch.enable('shop_words')" -c "SELECT rowbranch.enable('shop_tones')" \
  -c "SELECT rowbranch.enable('shop_dock')" -c "SELECT rowbranch.create_branch('f')"
for prefix in plain shop; do
  setup -c "SET ROLE rb_kr_guest" -c "ALTER TABLE ${prefix}_calm ADD FOREIGN KEY (ref) REFERENCES ${prefix}_dock (code)"
done

owners="rb_kr_blind rb_kr_guest"
both "DELETE of the referenced table: the owner of each referencing table" "$owners" rb_kr_keeper "DELETE FROM @_yard WHERE id = 9"
both "UPDATE of the referenced column" "$owners" rb_kr_keeper "UPDATE @_yard SET code = 85 WHERE id = 8"
both "DELETE of a referenced row" "23503" rb_kr_keeper "DELETE FROM @_yard WHERE id = 1"
both "UPDATE of a referenced value" "23503" rb_kr_keeper "UPDATE @_yard SET code = 15 WHERE id = 1"
both "a write by a superuser" "$owners" "$PGUSER" "DELETE FROM @_yard WHERE id = 7"
PGOPTIONS="-c rowbranch.branch=f" both "DELETE on a branch" "$owners" rb_kr_keeper "DELETE FROM @_yard WHERE id = 6"
PGOPTIONS="-c rowbranch.branch=f" both "UPDATE on a branch" "$owners" rb_kr_keeper "UPDATE @_yard SET code = 55 WHERE id = 5"
PGOPTIONS="-c rowbranch.branch=f" both "DELETE of a referenced row on a branch" "23503" rb_kr_keeper "DELETE FROM @_yard WHERE id = 1"
PGOPTIONS="-c rowbranch.branch=f" both "UPDATE of a referenced value on a branch" "23503" rb_kr_keeper "UPDATE @_yard SET code = 15 WHERE id = 2"
check "a merge by a superuser" "$(ran "$PGUSER" "DO 'BEGIN PERFORM rowbranch.merge(''f''); END'")" "$owners"
setup -c "REVOKE EXECUTE ON FUNCTION mark_to_int(mark) FROM PUBLIC"
both "an owner that may not execute the cast function" "42501" rb_kr_keeper "DELETE FROM @_yard WHERE id = 4"
setup -c "GRANT EXECUTE ON FUNCTION mark_to_int(mark) TO PUBLIC"
both "an owner that may" "$owners" rb_kr_keeper "DELETE FROM @_yard WHERE id = 4"

both "a cast function that sets search_path: its operators do not run as another role" "rb_kr_guest" rb_kr_keeper "DELETE FROM @_lane WHERE id = 9"
both "the keys checked after it" "23503" rb_kr_keeper "DELETE FROM @_lane WHERE id = 2"

both "key columns with different collations" "" rb_kr_keeper "DELETE FROM @_words WHERE id = 2" "UPDATE @_words SET word = 'd' WHERE id = 3"
both "key columns with different collations, a referenced row" "23503" rb_kr_keeper "DELETE FROM @_words WHERE id = 1"
both "key columns with different collations, a referenced value" "23503" rb_kr_keeper "UPDATE @_words SET word = 'e' WHERE id = 1"

both "a statement that keeps a referenced value" "" rb_kr_keeper \
  "WITH gone AS (DELETE FROM @_words WHERE id = 1 RETURNING word) INSERT INTO @_words SELECT 101, word FROM gone"
PGOPTIONS="-c rowbranch.branch=f" both "a statement on a branch that keeps a referenced value" "" rb_kr_keeper \
  "WITH gone AS (DELETE FROM @_words WHERE word = 'a' RETURNING word) INSERT INTO @_words SELECT 201, word FROM gone"

PGOPTIONS="-c debug_parallel_query=on" both "a parallel-safe cast function" "" rb_kr_keeper \
  "DELETE FROM @_dock WHERE id = 9" "UPDATE @_dock SET code = 85 WHERE id = 8"

detail() { psql -X -q -At -c "SET ROLE rb_kr_keeper" -c "DELETE FROM $1 WHERE id = 1" 2>&1 | grep -o 'Key (.*)=(.*) is'; }
for prefix in plain shop; do
  check "the detail does not call a cast to text ($prefix)" "$(detail ${prefix}_tones)" "Key (code)=(red) is"
done

key="FOREIGN KEY (ref) REFERENCES @ (code)"
both "a key from a plain table runs its cast function as the role that adds it" "rb_kr_guest" rb_kr_guest \
  "ALTER TABLE @_notes ADD CONSTRAINT fk $key"
both "that role is the one that runs the statement, not the table's owner" "rb_kr_helper" rb_kr_helper \
  "ALTER TABLE @_notes ADD CONSTRAINT fk2 $key"
both "a row without a partner is refused" "23503" rb_kr_guest \
  "ALTER TABLE @_notes ADD COLUMN lost mark DEFAULT '999' REFERENCES @ (code)"
both "a key from an enabled table" "rb_kr_guest" rb_kr_guest "ALTER TABLE @_twigs ADD CONSTRAINT tk $key"
both "VALIDATE CONSTRAINT" "rb_kr_guest" rb_kr_guest \
  "ALTER TABLE @_twigs ADD CONSTRAINT tk2 $key NOT VALID" "ALTER TABLE @_twigs VALIDATE CONSTRAINT tk2"
both "a new column with a key, checked in the bases of the branches too" "rb_kr_guest" rb_kr_guest \
  "ALTER TABLE @_twigs ADD COLUMN extra mark DEFAULT '30' REFERENCES @ (code)"

both "a type change of a key's column on the plain table" "rb_kr_helper" rb_kr_helper "ALTER TABLE @_notes ALTER COLUMN ref TYPE mark USING ref::text::mark"
both "a type change of a key's column on an enabled table" "rb_kr_helper" rb_kr_helper "ALTER TABLE @_twigs ALTER COLUMN ref TYPE mark USING ref::text::mark"
both "a type change that leaves a row without a partner" "23503" rb_kr_helper "ALTER TABLE @_notes ALTER COLUMN ref TYPE mark USING '999'"

check "a role that may not read the referenced table" "$(ran rb_kr_blind "ALTER TABLE shop_blind ADD CONSTRAINT bk ${key//@/shop}")" "rb_kr_blind"
setup -c "REVOKE EXECUTE ON FUNCTION mark_to_int(mark) FROM PUBLIC"
both "a role that may not execute the cast function" "42501" rb_kr_blind "ALTER TABLE @_blind ADD CONSTRAINT bk2 $key"
setup -c "GRANT EXECUTE ON FUNCTION mark_to_int(mark) TO rb_kr_blind" -c "GRANT SELECT ON plain, shop TO rb_kr_blind"
both "a role that may" "rb_kr_blind" rb_kr_blind "ALTER TABLE @_blind ADD CONSTRAINT bk2 $key"
setup -c "REVOKE EXECUTE ON FUNCTION mark_to_int(mark) FROM rb_kr_blind"
both "a type change by a role that may not execute the cast function" "42501" rb_kr_blind "ALTER TABLE @_blind ALTER COLUMN ref TYPE mark USING ref::text::mark"

both "a key from a nondeterministic collation to another collation" "42P21" rb_kr_guest \
  "ALTER TABLE @_cites ADD CONSTRAINT nk FOREIGN KEY (name) REFERENCES @_names (tag)"
both "a type change of a key's column to a nondeterministic collation" "42P21" rb_kr_guest \
  "ALTER TABLE @_cites ADD CONSTRAINT ck FOREIGN KEY (tag) REFERENCES @_names (tag)" "ALTER TABLE @_cites ALTER COLUMN tag TYPE text COLLATE ci"
setup -c "REVOKE REFERENCES ON plain_names, shop_names FROM rb_kr_guest"
both "a type change of a key's column by a role without REFERENCES on the referenced table" "42501" rb_kr_guest \
  "ALTER TABLE @_cites ALTER COLUMN tag TYPE varchar(20)"
exit $status
