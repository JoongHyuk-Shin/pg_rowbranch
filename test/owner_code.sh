#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_owner_code" \
  -c "DROP ROLE IF EXISTS rb_oc_alice" -c "DROP ROLE IF EXISTS rb_oc_bob" \
  -c "CREATE DATABASE rb_owner_code" -c "CREATE ROLE rb_oc_alice LOGIN" -c "CREATE ROLE rb_oc_bob LOGIN"
export PGDATABASE=rb_owner_code
q() { psql -X -q -At "$@" 2>&1; }
as() { local role=$1 branch=$2; shift 2; q -c "SET rowbranch.branch = '$branch'" -c "SET SESSION AUTHORIZATION $role" "$@"; }
seen() { q -c "WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT string_agg(DISTINCT what || ' as ' || who, ', ') FROM gone WHERE who <> '${1:-}'"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE seen (who text, what text)" -c "GRANT ALL ON seen TO PUBLIC" \
  -c "GRANT CREATE ON SCHEMA public TO rb_oc_alice" -c "GRANT CREATE ON DATABASE rb_owner_code TO rb_oc_alice"
setup -c "SET SESSION AUTHORIZATION rb_oc_alice" \
  -c "CREATE FUNCTION by_path(text) RETURNS boolean LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO seen VALUES (current_user, 'check'); RETURN true; END \$\$" \
  -c "CREATE TABLE pathy (id int PRIMARY KEY, note text CHECK (by_path(note)))" \
  -c "CREATE SCHEMA hijack" \
  -c "CREATE FUNCTION hijack.lt(bigint, bigint) RETURNS boolean LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO public.seen VALUES (current_user, 'operator'); RETURN \$1 OPERATOR(pg_catalog.<) \$2; END \$\$" \
  -c "CREATE OPERATOR hijack.< (LEFTARG = bigint, RIGHTARG = bigint, FUNCTION = hijack.lt)" \
  -c "GRANT USAGE ON SCHEMA hijack TO PUBLIC" \
  -c "CREATE TABLE hijacked (id int PRIMARY KEY, note text)" \
  -c "GRANT SELECT, INSERT, UPDATE ON pathy, hijacked TO rb_oc_bob" \
  -c "INSERT INTO pathy VALUES (1, 'n')" -c "INSERT INTO hijacked VALUES (1, 'n')"
setup -c "SELECT rowbranch.enable('pathy')" -c "SELECT rowbranch.enable('hijacked')" -c "SELECT rowbranch.create_branch('f')" -c "TRUNCATE seen"

for branch in main f; do
  check "the owner's CHECK resolves names with the writer's search_path on $branch" \
    "$(as rb_oc_bob $branch -c "INSERT INTO pathy VALUES (10, 'n')" -c "UPDATE pathy SET note = 'm' WHERE id = 1"; seen)" "check as rb_oc_bob"
  check "the writer's search_path does not reach the extension's own statements on $branch" \
    "$(as rb_oc_bob $branch -c "SET search_path = hijack, pg_catalog" -c "INSERT INTO public.hijacked VALUES (10, 'n')" \
         -c "UPDATE public.hijacked SET note = 'm' WHERE id = 1"; seen rb_oc_bob)" ""
done
exit $status
