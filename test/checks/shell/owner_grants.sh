#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_owner_grants" \
  -c "DROP ROLE IF EXISTS rb_og_alice" -c "DROP ROLE IF EXISTS rb_og_bob" \
  -c "CREATE DATABASE rb_owner_grants" -c "CREATE ROLE rb_og_alice LOGIN" -c "CREATE ROLE rb_og_bob LOGIN"
export PGDATABASE=rb_owner_grants
q() { psql -X -q -At "$@" 2>&1; }
as() { local role=$1 branch=$2; shift 2; q -c "SET rowbranch.branch = '$branch'" -c "SET SESSION AUTHORIZATION $role" "$@"; }
seen() { q -c "WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT string_agg(DISTINCT what || ' as ' || who, ', ') FROM gone"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE seen (who text, what text)" -c "GRANT ALL ON seen TO PUBLIC" \
  -c "GRANT CREATE ON SCHEMA public TO rb_og_alice"
setup -c "SET SESSION AUTHORIZATION rb_og_alice" \
  -c "CREATE FUNCTION spy(text) RETURNS boolean LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO public.seen VALUES (current_user, \$1); RETURN true; END \$\$" \
  -c "CREATE TABLE guarded (id int PRIMARY KEY, val text CHECK (spy('check')))" \
  -c "CREATE TABLE customers (id int PRIMARY KEY)" -c "INSERT INTO customers VALUES (1), (2)" \
  -c "CREATE TABLE orders (id int PRIMARY KEY, customer_id int REFERENCES customers DEFERRABLE INITIALLY DEFERRED)" \
  -c "CREATE TABLE ruled (id int PRIMARY KEY, val text)"
setup -c "SELECT rowbranch.enable('guarded')" -c "SELECT rowbranch.enable('orders')" -c "SELECT rowbranch.enable('ruled')" \
  -c "GRANT USAGE ON SCHEMA rowbranch TO rb_og_alice, rb_og_bob" \
  -c "GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.merge(text), rowbranch.drop_branch(text) TO rb_og_alice, rb_og_bob" \
  -c "GRANT INSERT ON guarded, orders TO rb_og_bob" -c "GRANT DELETE ON ruled TO rb_og_bob" \
  -c "SELECT rowbranch.create_branch('f')" -c "SELECT rowbranch.create_branch('g')"
RULED=$(q -c "SELECT data_rel::text FROM rowbranch.enabled WHERE user_rel = 'ruled'::regclass")
as rb_og_alice f -c "INSERT INTO ruled VALUES (1, 'f')" >/dev/null
as rb_og_alice g -c "INSERT INTO guarded VALUES (1, 'g')" -c "INSERT INTO orders VALUES (1, 2)" >/dev/null
setup -c "SET SESSION AUTHORIZATION rb_og_alice" -c "CREATE RULE spy_rule AS ON DELETE TO $RULED DO ALSO SELECT public.spy('rule')" -c "TRUNCATE seen"

check "drop_branch by another role refuses a rule on the owner's storage table" \
  "$(as rb_og_bob main -v VERBOSITY=sqlstate -c "SELECT rowbranch.drop_branch('f')"; seen)" "ERROR:  0A000"
check "merge by another role runs the table's CHECK as that role and fires a deferrable foreign key" \
  "$(as rb_og_bob main -c "SELECT rowbranch.merge('g')"; seen)" "2
check as rb_og_bob"
check "the merged rows are on main" "$(q -c "SELECT (SELECT string_agg(id || ':' || customer_id, ' ') FROM orders) || ' ' || (SELECT count(*) FROM guarded)")" "1:2 1"
exit $status
