#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_index_code" -c "DROP ROLE IF EXISTS rb_ic_alice" \
  -c "CREATE DATABASE rb_index_code" -c "CREATE ROLE rb_ic_alice LOGIN"
export PGDATABASE=rb_index_code
q() { psql -X -q -At "$@" 2>&1; }
ran_as() { grep -o 'shift ran as <[a-z_]*>' | sort | uniq -c | sed 's/^ *//' | tr '\n' ' '; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "GRANT CREATE ON SCHEMA public TO rb_ic_alice" \
  -c "GRANT USAGE ON SCHEMA rowbranch TO rb_ic_alice" \
  -c "GRANT EXECUTE ON FUNCTION rowbranch.diff(text), rowbranch.conflicts(text) TO rb_ic_alice" \
  -c "SET SESSION AUTHORIZATION rb_ic_alice" \
  -c "CREATE FUNCTION shift(base int) RETURNS int LANGUAGE plpgsql IMMUTABLE AS \$\$ BEGIN RAISE NOTICE 'shift ran as <%>', current_user; RETURN base; END \$\$" \
  -c "CREATE TABLE hers (id int PRIMARY KEY, n int)" -c "CREATE INDEX hers_shifted ON hers ((n + shift(100)))" \
  -c "INSERT INTO hers VALUES (1, 1)" -c "RESET SESSION AUTHORIZATION" \
  -c "SELECT rowbranch.enable('hers')" -c "SELECT rowbranch.create_branch('f')"

check "diff and conflicts by the owner, each in a new session, run her index function as her" \
  "$( (q -c "SET SESSION AUTHORIZATION rb_ic_alice" -c "SELECT count(*) FROM rowbranch.diff('f')"
       q -c "SET SESSION AUTHORIZATION rb_ic_alice" -c "SELECT count(*) FROM rowbranch.conflicts('f')") | ran_as)" \
  "4 shift ran as <rb_ic_alice> "
exit $status
