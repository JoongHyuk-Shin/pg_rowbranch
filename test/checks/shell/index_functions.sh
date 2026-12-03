#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_index_functions" \
  -c "DROP ROLE IF EXISTS rb_if_alice" -c "DROP ROLE IF EXISTS rb_if_bob" -c "DROP ROLE IF EXISTS rb_if_carol" -c "DROP ROLE IF EXISTS rb_if_dan" \
  -c "CREATE DATABASE rb_index_functions" -c "CREATE ROLE rb_if_alice LOGIN" -c "CREATE ROLE rb_if_bob LOGIN" \
  -c "CREATE ROLE rb_if_carol LOGIN SUPERUSER" -c "CREATE ROLE rb_if_dan LOGIN"
export PGDATABASE=rb_index_functions
q() { psql -X -q -At "$@" 2>&1; }
as() { local role=$1 branch=$2; shift 2; q -c "SET rowbranch.branch = '$branch'" -c "SET SESSION AUTHORIZATION $role" -v VERBOSITY=verbose "$@"; }
ran() { grep -o '[a-z]* as rb_if_[a-z]*\|[a-z]* as postgres\|ERROR: *[0-9A-Z]\{5\}' | sed 's/ERROR: */ERROR /' | sort -u | paste -sd ' '; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "GRANT CREATE ON SCHEMA public TO rb_if_alice"
setup -c "SET SESSION AUTHORIZATION rb_if_alice" \
  -c "CREATE FUNCTION norm(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS \$\$ BEGIN RAISE NOTICE 'norm as %', current_user; RETURN lower(v); END \$\$" \
  -c "CREATE FUNCTION inner_low(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS \$\$ BEGIN RAISE NOTICE 'inner as %', current_user; RETURN lower(v); END \$\$" \
  -c "CREATE FUNCTION owned(v text) RETURNS text LANGUAGE plpgsql IMMUTABLE SECURITY DEFINER AS \$\$ BEGIN RETURN public.inner_low(v); END \$\$" \
  -c "REVOKE EXECUTE ON FUNCTION norm(text) FROM PUBLIC" -c "GRANT EXECUTE ON FUNCTION norm(text) TO rb_if_bob, rb_if_carol"
for t in items twin; do
  setup -c "SET SESSION AUTHORIZATION rb_if_alice" -c "CREATE TABLE $t (id int PRIMARY KEY, email text, code text)" \
    -c "CREATE UNIQUE INDEX ${t}_email ON $t (norm(email))" -c "CREATE UNIQUE INDEX ${t}_code ON $t (owned(code))" \
    -c "INSERT INTO $t VALUES (1, 'a@x', 'c1'), (2, 'b@x', 'c2')" -c "GRANT SELECT, INSERT, UPDATE, DELETE ON $t TO rb_if_bob, rb_if_dan"
done
setup -c "SET SESSION AUTHORIZATION rb_if_alice" \
  -c "CREATE FUNCTION lowered(v text) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS \$\$ BEGIN RAISE NOTICE 'lowered as %', current_user; RETURN v = lower(v); END \$\$" \
  -c "CREATE FUNCTION costly(b boolean) RETURNS boolean LANGUAGE plpgsql IMMUTABLE COST 10000 AS \$\$ BEGIN RETURN NOT b; END \$\$" \
  -c "CREATE DOMAIN lowmail AS text CHECK (lowered(VALUE))" -c "CREATE DOMAIN posnum AS int CHECK (VALUE > 0)"
for t in mails mails_twin; do
  setup -c "SET SESSION AUTHORIZATION rb_if_alice" -c "CREATE TABLE $t (id int PRIMARY KEY, email text, gone boolean, slot int)" \
    -c "CREATE UNIQUE INDEX ${t}_email ON $t ((lower(email)::lowmail))" -c "CREATE UNIQUE INDEX ${t}_slot ON $t ((slot::posnum)) WHERE costly(gone)" \
    -c "INSERT INTO $t VALUES (1, 'a@x', false, 1), (2, 'b@x', true, -2), (3, 'c@x', true, 0)" -c "GRANT SELECT, INSERT, UPDATE ON $t TO rb_if_bob"
done
setup -c "SET SESSION AUTHORIZATION rb_if_alice" \
  -c "CREATE TABLE stays (id int PRIMARY KEY, guest text, CONSTRAINT stays_guest EXCLUDE (norm(guest) WITH =) DEFERRABLE INITIALLY DEFERRED)" \
  -c "INSERT INTO stays VALUES (1, 'a'), (2, 'b')" -c "GRANT SELECT, INSERT, UPDATE ON stays TO rb_if_bob"
setup -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.enable('mails')" -c "SELECT rowbranch.enable('stays')" -c "SELECT rowbranch.create_branch('f')"

check "a value main holds is refused on f, the functions run as the writer and a SECURITY DEFINER one's inner call as its owner" \
  "$(as rb_if_bob f -c "INSERT INTO items VALUES (11, 'A@X', 'c11')" | ran)" "ERROR 23505 inner as rb_if_alice norm as rb_if_bob"
check "an UPDATE on f of a row it inherits, to a value main holds, runs the functions as the writer" \
  "$(as rb_if_bob f -c "UPDATE items SET email = 'B@X' WHERE id = 1" | ran)" "ERROR 23505 inner as rb_if_alice norm as rb_if_bob"
setup -c "SELECT rowbranch.create_branch('k', 'f')" -c "SET rowbranch.branch = 'k'" -c "SET SESSION AUTHORIZATION rb_if_bob" \
  -c "INSERT INTO items VALUES (20, 'z@x', 'c20')"
check "merge into a branch runs the index's functions as its caller" \
  "$(as rb_if_carol main -c "SELECT rowbranch.merge('k')" | ran)" "inner as rb_if_alice norm as rb_if_carol"
check "CREATE UNIQUE INDEX runs the functions as the table's owner" \
  "$(as rb_if_alice main -c "CREATE UNIQUE INDEX items_lower_code ON items (norm(code))" | ran)" "norm as rb_if_alice"
check "a role without EXECUTE on the index's function, on main, on f and on a plain table" \
  "$(for t in "main items" "f items" "main twin"; do set -- $t; as rb_if_dan $1 -c "INSERT INTO $2 VALUES (30, 'd@x', 'c30')" | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]*$'; done | paste -sd ' ')" \
  "42501 42501 42501"

setup -c "SELECT rowbranch.create_branch('m')"
pair() { local sql=$1; for t in "m mails" "main mails_twin"; do set -- $t; as rb_if_bob $1 -c "${sql//\{t\}/$2}" | grep -o '^[0-9|]*$\|ERROR: *[0-9A-Z]\{5\}' | sed 's/ERROR: */ERROR /' | paste -sd ' '; done | paste -sd '/'; }

check "unique indexes that coerce to a domain, made before enable(): a value main holds is refused on m, the domain's function runs as the writer" \
  "$(as rb_if_bob m -c "INSERT INTO mails VALUES (11, 'A@X', false, 5)" | ran)" "ERROR 23505 lowered as rb_if_bob"
check "the domain's CHECK refuses a row the partial index covers and not a row outside its WHERE, on m and on a plain table" \
  "$(pair "INSERT INTO {t} VALUES (12, 'q@x', false, 0) RETURNING id"; pair "INSERT INTO {t} VALUES (13, 'r@x', true, -1) RETURNING id")" \
  "ERROR 23514/ERROR 23514
13/13"
check "main's rows outside a costly WHERE whose keys break the domain do not fail a write on m read by sequential scans" \
  "$(as rb_if_bob m -c "SET enable_indexscan = off" -c "SET enable_bitmapscan = off" -c "INSERT INTO mails VALUES (14, 'd@x', false, 3) RETURNING id" | ran)|$(as rb_if_bob m -c "SELECT id FROM mails WHERE id = 14")" \
  "lowered as rb_if_bob|14"
check "ON CONFLICT on such an expression updates a row m inherits, and a proposed row outside the WHERE is not checked, as on a plain table" \
  "$(pair "INSERT INTO {t} VALUES (15, 'B@X', true, 7) ON CONFLICT ((lower(email)::lowmail)) DO UPDATE SET slot = 70 RETURNING id, slot"
     pair "INSERT INTO {t} VALUES (16, 'e@x', true, 0) ON CONFLICT ((slot::posnum)) WHERE costly(gone) DO NOTHING RETURNING id")" \
  "2|70/2|70
16/16"
check "CREATE UNIQUE INDEX after enable() is refused with 23514 for a row only m holds, and made when its WHERE leaves such keys out" \
  "$(as rb_if_bob m -c "INSERT INTO mails VALUES (17, 'Mix@x', true, NULL)" >/dev/null &&
     as rb_if_alice main -c "CREATE UNIQUE INDEX mails_low ON mails ((email::lowmail))" | grep -o 'ERROR: *[0-9A-Z]\{5\}')|$(as rb_if_alice main -c "CREATE UNIQUE INDEX mails_pair ON mails ((slot::posnum), id) WHERE costly(gone)" | ran)" \
  "ERROR:  23514|"
check "merge of m, whose rows outside the WHERE break the domain, into main read by sequential scans" \
  "$(as rb_if_carol main -c "SET enable_indexscan = off" -c "SET enable_bitmapscan = off" -c "SELECT rowbranch.merge('m')" | ran)|$(q -c "SELECT string_agg(id || ':' || coalesce(slot, 0), ' ' ORDER BY id) FROM mails")" \
  "lowered as rb_if_carol|1:1 2:70 3:0 13:-1 14:3 16:0 17:0"
for branch in main f; do
  check "a deferrable exclusion constraint's check at COMMIT on $branch runs the function as the writer" \
    "$(as rb_if_bob $branch -c "SET client_min_messages = error" -c "BEGIN" -c "INSERT INTO stays VALUES (10, 'A')" -c "SET client_min_messages = notice" -c "COMMIT" | ran)" \
    "ERROR 23P01 norm as rb_if_bob"
done
check "and so does the check at SET CONSTRAINTS of a conflict that is gone" \
  "$(as rb_if_bob f -c "SET client_min_messages = error" -c "BEGIN" -c "INSERT INTO stays VALUES (10, 'A')" -c "UPDATE stays SET guest = 'c' WHERE id = 1" -c "SET client_min_messages = notice" -c "SET CONSTRAINTS ALL IMMEDIATE" | ran)" \
  "norm as rb_if_bob"
setup -c "SET rowbranch.branch = 'f'" -c "SET SESSION AUTHORIZATION rb_if_bob" -c "INSERT INTO stays VALUES (12, 'd')"
check "ADD EXCLUDE runs the function as the table's owner, also for a branch's rows" \
  "$(as rb_if_alice main -c "ALTER TABLE stays ADD CONSTRAINT stays_more EXCLUDE (norm(guest || id) WITH =) DEFERRABLE" | ran)" "norm as rb_if_alice"
exit $status
