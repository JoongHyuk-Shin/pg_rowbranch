#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_fv" >/dev/null
psql -X -q -d postgres -c "CREATE DATABASE rb_fv" >/dev/null
export PGDATABASE=rb_fv
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
outcome() {
  local out
  out=$(q -v VERBOSITY=sqlstate -c "SET client_min_messages = warning" -c "SET rowbranch.branch = '$1'" -c "$2")
  if grep -q '^ERROR' <<<"$out"; then grep '^ERROR' <<<"$out" | head -1 | grep -o '[0-9A-Z]\{5\}$'; else tr '\n' ' ' <<<"$out"; fi
}
rows() { q -c "SET rowbranch.branch = '$2'" -c "SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM $1 r"; }
compare() {
  local branch=$1 plain=$2 enabled=$3 template=$4 expected
  expected=$(outcome main "${template//@/$plain}")
  check "${template//@/$enabled} on $branch gives [$expected]" "$(outcome "$branch" "${template//@/$enabled}")" "$expected"
}

TABLE='CREATE TABLE @ (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED);
INSERT INTO @ (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k;
CREATE TABLE @_source (k int PRIMARY KEY, x int);
INSERT INTO @_source VALUES (4, 400), (5, 500), (6, 600);'

FIELDS='ZREC.id, ZREC.code, ZREC.amount, ZREC.twice, ZREC.rb_branch, ZREC.rb_seq, ZREC.rb_dead, ZREC.layer, ZREC.seq, ZREC.k, ZREC.x'

WRITES='IF op = 1 THEN UPDATE @ SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE @ t SET amount = s.x FROM @_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO @ (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO @ (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO @ (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO @ (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM @ WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO @ t USING @_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE @ SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO @ AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM @ WHERE id = (SELECT min(id) FROM @ WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO @ (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = @.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE @ SET id = id + 100 WHERE id = (SELECT min(id) FROM @ WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;'

function_of() {
  local name=$1 mode=$2 body
  body="CREATE FUNCTION @_$3(op int) RETURNS int LANGUAGE plpgsql AS \$f\$
#variable_conflict $mode
DECLARE ZREC record; v int;
BEGIN
  IF false THEN PERFORM $FIELDS; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO ZREC;
  $WRITES
  RETURN coalesce(v, -1);
END \$f\$;"
  printf '%s' "${body//ZREC/$name}"
}

TRIGGER='CREATE FUNCTION @_moved_M() RETURNS trigger LANGUAGE plpgsql AS $f$
#variable_conflict M
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL AND NEW.twice IS NOT NULL THEN
    UPDATE @ t SET amount = s.x FROM @_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE @ SET code = code || v WHERE id = 5;
    INSERT INTO @ (id, code, amount) VALUES (6, $q$c6$q$, v) ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + 1;
  END IF;
  RETURN NULL;
END $f$;'

make_tables() {
  local table=$1 sql=$2 t
  for t in "twin_$table" "fork_$table" "shop_$table"; do setup -c "${sql//@/$t}"; done
}

run_on() {
  local branch=$1 table=$2 t
  shift 2
  t=$([ "$branch" = main ] && echo "twin_$table" || echo "fork_$table")
  for statement in "$@"; do compare "$branch" "$t" "shop_$table" "$statement"; done
  check "rows of shop_$table on $branch" "$(rows "shop_$table" "$branch")" "$(rows "$t" main)"
}

RECORDS="old new excluded rowbranch_seen rowbranch_write_target rowbranch_own rowbranch_was rowbranch_given
         rowbranch_source rowbranch_before rowbranch_inherited rowbranch_moved rowbranch_checked t s"
MODES="error use_variable use_column"
CALLS=()
for mode in e v c; do for op in 1 2 3 4 5 6 7 8 9 10 11 12 13; do CALLS+=("SELECT @_$mode($op)"); done; done

setup -c "CREATE EXTENSION pg_rowbranch"
for mode in $MODES; do
  sql="$TABLE"$'\n'"${TRIGGER//_M()/_$mode()}"$'\n'"CREATE TRIGGER @_moved AFTER UPDATE ON @ FOR EACH ROW EXECUTE FUNCTION @_moved_$mode();"
  make_tables "t$mode" "${sql//conflict M/conflict $mode}"
  setup -c "SELECT rowbranch.enable('shop_t$mode')"
done
for name in $RECORDS; do
  make_tables "$name" "$TABLE"$'\n'"$(function_of "$name" error e)"$'\n'"$(function_of "$name" use_variable v)"$'\n'"$(function_of "$name" use_column c)"
  setup -c "SELECT rowbranch.enable('shop_$name')"
done
setup -c "SELECT rowbranch.create_branch('f')"
for branch in main f; do
  for mode in $MODES; do run_on "$branch" "t$mode" "UPDATE @ SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice"; done
  for name in $RECORDS; do run_on "$branch" "$name" "${CALLS[@]}"; done
done
exit $status
