#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_layer_estimates" -c "CREATE DATABASE rb_layer_estimates"
export PGDATABASE=rb_layer_estimates
q() { psql -X -q -At -v VERBOSITY=sqlstate -v ON_ERROR_STOP=1 "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ] && [ -n "$3" ] && [[ "$3" != *ERROR* ]]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
estimate() { q -c "SET rowbranch.branch = '$1'" -c "SELECT estimated(\$q\$$2\$q\$)"; }

q -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL) WITH (autovacuum_enabled = false)" \
  -c "INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 1000) g" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.create_branch('f')" \
  -c "SET rowbranch.branch = 'f'" -c "UPDATE items SET val = 'F' WHERE id <= 300" \
  -c "CREATE FUNCTION estimated(query text) RETURNS bigint LANGUAGE plpgsql AS \$\$ DECLARE plan json; BEGIN EXECUTE 'EXPLAIN (FORMAT JSON) ' || query INTO plan; RETURN (plan->0->'Plan'->>'Plan Rows')::bigint; END \$\$" >/dev/null || { echo "FAIL setup"; exit 1; }
data=$(q -c "SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'items'::regclass")

check "with no statistics, the branch's layer does not narrow the estimate of main's rows" \
  "$(estimate main "SELECT * FROM items")" "$(estimate main "SELECT * FROM $data WHERE NOT rb_dead")"

q -c "ANALYZE items" \
  -c "CREATE TABLE copy WITH (autovacuum_enabled = false) AS SELECT * FROM $data" -c "ANALYZE copy" >/dev/null || { echo "FAIL ANALYZE"; exit 1; }
check "after ANALYZE, main's rows are estimated from the gathered statistics, as for a plain copy of the storage table" \
  "$(estimate main "SELECT * FROM items")" "$(estimate main "SELECT * FROM copy WHERE rb_branch = (SELECT 1) AND NOT rb_dead")"
exit $status
