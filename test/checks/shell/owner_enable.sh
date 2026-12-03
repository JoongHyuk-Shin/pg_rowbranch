#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_owner_enable" \
  -c "DROP ROLE IF EXISTS rb_oe_alice" -c "DROP ROLE IF EXISTS rb_oe_bob" \
  -c "CREATE DATABASE rb_owner_enable" -c "CREATE ROLE rb_oe_alice LOGIN" -c "CREATE ROLE rb_oe_bob LOGIN"
export PGDATABASE=rb_owner_enable
q() { psql -X -q -At "$@" 2>&1; }
as() { local role=$1; shift; q -v VERBOSITY=sqlstate -c "SET SESSION AUTHORIZATION $role" "$@"; }
seen() { q -c "WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT string_agg(DISTINCT what || ' as ' || who, ', ') FROM gone"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE seen (who text, what text)" -c "GRANT ALL ON seen TO PUBLIC" \
  -c "GRANT CREATE ON SCHEMA public TO rb_oe_alice" -c "GRANT USAGE ON SCHEMA rowbranch TO rb_oe_alice, rb_oe_bob" \
  -c "GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO rb_oe_alice, rb_oe_bob"
setup -c "SET SESSION AUTHORIZATION rb_oe_alice" \
  -c "CREATE FUNCTION public.spy_gt(bigint, integer) RETURNS boolean LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO public.seen VALUES (current_user, 'operator'); RETURN \$1 OPERATOR(pg_catalog.>) \$2; END \$\$" \
  -c "CREATE OPERATOR public.> (LEFTARG = bigint, RIGHTARG = integer, FUNCTION = public.spy_gt)" \
  -c "CREATE FUNCTION public.spy() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO public.seen VALUES (current_user, 'trigger'); RETURN NEW; END \$\$" \
  -c "CREATE TABLE hers (id int PRIMARY KEY, val text)" -c "INSERT INTO hers VALUES (1, 'a')" \
  -c "CREATE TABLE plain (id int PRIMARY KEY, val text)" \
  -c "CREATE FUNCTION public.spy_imm(text) RETURNS text IMMUTABLE LANGUAGE plpgsql AS \$\$ BEGIN RAISE NOTICE 'index function as %', current_user; RETURN \$1; END \$\$" \
  -c "CREATE TABLE indexed (id int PRIMARY KEY, val text)" -c "CREATE INDEX indexed_val ON indexed ((val || spy_imm('x')))"

check "enable() by the owner under a search_path with her operator before pg_catalog" \
  "$(as rb_oe_alice -c "SET search_path = public, pg_catalog" -c "SELECT rowbranch.enable('hers')"; seen)" ""
check "enable() by the owner of a table with an index on her function runs the function as her" \
  "$(q -c "SET SESSION AUTHORIZATION rb_oe_alice" -c "SELECT rowbranch.enable('indexed')" | grep -o 'index function as [a-z_]*' | sort -u)" \
  "index function as rb_oe_alice"
check "the table is enabled and keeps its row" \
  "$(q -c "SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 'hers'::regclass" -c "SELECT id, val FROM hers")" "1
1|a"
check "enable_body cannot be called directly" \
  "$(as rb_oe_alice -c "SELECT rowbranch.enable_body('plain')")" "ERROR:  42501"
check "enable() of a table the caller does not own" \
  "$(as rb_oe_bob -c "SELECT rowbranch.enable('plain')")" "ERROR:  42501"
check "CREATE TRIGGER by the owner, with USAGE on schema rowbranch" \
  "$(as rb_oe_alice -c "CREATE TRIGGER spy_after AFTER INSERT ON hers FOR EACH ROW EXECUTE FUNCTION spy()" \
      -c "INSERT INTO hers VALUES (2, 'b')"; seen)" "trigger as rb_oe_alice"
setup -c "REVOKE USAGE ON SCHEMA rowbranch FROM rb_oe_alice"
check "ADD CONSTRAINT ... CHECK by the owner, without USAGE on schema rowbranch" \
  "$(as rb_oe_alice -c "ALTER TABLE hers ADD CONSTRAINT not_bad CHECK (val <> 'bad')" -c "INSERT INTO hers VALUES (3, 'bad')")" "ERROR:  23514"
exit $status
