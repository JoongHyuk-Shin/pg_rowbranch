#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_plan_depth" -c "CREATE DATABASE rb_plan_depth"
export PGDATABASE=rb_plan_depth
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1; }
codes() { sed 's/^.*ERROR: *//' | tr '\n' '|'; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
arms() {
  local plan
  plan=$(q -c "SET rowbranch.branch = '$1'" -c "EXPLAIN (VERBOSE, COSTS OFF) SELECT val FROM items WHERE id = 2")
  echo "parent's layer: $(grep -q 'layer_at(1)' <<<"$plan" && echo yes || echo no)," \
       "layers above it: $(grep -q 'chain_layers(2, true)' <<<"$plan" && echo yes || echo no)," \
       "depth guard: $(grep -q 'branch_id_within' <<<"$plan" && echo yes || echo no)"
}

q -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL)" \
  -c "INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 6) g" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.create_branch('f')" \
  -c "SET rowbranch.branch = 'f'" -c "UPDATE items SET val = 'F3' WHERE id = 3" \
  -c "SELECT rowbranch.create_branch('g', 'f')" -c "SET rowbranch.branch = 'g'" -c "UPDATE items SET val = 'G2' WHERE id = 2" \
  -c "SELECT rowbranch.create_branch('x')" \
  -c "CREATE FUNCTION seen(k int) RETURNS text LANGUAGE plpgsql AS \$\$ DECLARE v text; BEGIN SELECT val INTO v FROM items WHERE id = k; RETURN coalesce(v, 'no row'); END \$\$" \
  -c "CREATE FUNCTION seen_on_main(k int) RETURNS text LANGUAGE plpgsql SET rowbranch.branch = 'main' AS \$\$ BEGIN RETURN seen(k); END \$\$" >/dev/null

check "on main a read is planned with the session's own layer alone" "$(arms main)" "parent's layer: no, layers above it: no, depth guard: yes"
check "on a branch made from main with the parent's layer too" "$(arms f)" "parent's layer: yes, layers above it: no, depth guard: yes"
check "on a branch of a branch with every arm" "$(arms g)" "parent's layer: yes, layers above it: yes, depth guard: no"

check "a plan made inside a function with SET rowbranch.branch = 'main' is not used on f after it returns" \
  "$(q -c "SET plan_cache_mode = force_generic_plan" -c "SET rowbranch.branch = 'f'" -c "SELECT seen_on_main(2), seen(2), seen(3)" | codes)" "v2|v2|F3|"

q -c "ALTER TABLE rowbranch.branch_names DISABLE TRIGGER rowbranch_chain_changed" >/dev/null
check "a plan run on a chain deeper than it was planned for raises 40001, and the next run reads the deeper chain" \
  "$(q <<'SQL' | codes
SET plan_cache_mode = force_generic_plan;
SET rowbranch.branch = 'x';
PREPARE by_key(int) AS SELECT val FROM items WHERE id = $1;
EXECUTE by_key(2);
\! psql -X -q -At -c "SELECT rowbranch.drop_branch('x')" -c "SELECT rowbranch.create_branch('x', 'g')" > /dev/null
EXECUTE by_key(2);
EXECUTE by_key(2);
EXECUTE by_key(3);
SQL
)" "v2|40001|G2|F3|"
q -c "ALTER TABLE rowbranch.branch_names ENABLE TRIGGER rowbranch_chain_changed" >/dev/null
exit $status
