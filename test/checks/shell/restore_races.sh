#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres} PGOPTIONS="-c client_min_messages=warning"
work=$(mktemp -d)
q() { psql -X -q -At -v ON_ERROR_STOP=1 "$@"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
q -d postgres -c "DROP DATABASE IF EXISTS rb_restore_source" -c "CREATE DATABASE rb_restore_source"
q -d rb_restore_source -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE owners (id int PRIMARY KEY)" \
  -c "CREATE TABLE seats (id int PRIMARY KEY, a int, b int, c int, r int4range, owner int, CONSTRAINT seats_a_key UNIQUE (a) DEFERRABLE, CONSTRAINT seats_b_key UNIQUE (b), CONSTRAINT seats_c_key UNIQUE (c) DEFERRABLE INITIALLY DEFERRED, CONSTRAINT seats_r EXCLUDE USING gist (r WITH &&) DEFERRABLE, CONSTRAINT seats_owner FOREIGN KEY (owner) REFERENCES owners DEFERRABLE)" \
  -c "COMMENT ON CONSTRAINT seats_r ON seats IS 'apart'" -c "COMMENT ON CONSTRAINT seats_a_key ON seats IS 'a'" -c "COMMENT ON CONSTRAINT seats_owner ON seats IS 'owner'" \
  -c "INSERT INTO owners VALUES (1)" -c "INSERT INTO seats VALUES (1, 1, 1, 1, '[0,5)', 1)" -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['owners', 'seats']::regclass[]) t" \
  -c "CREATE INDEX seats_bc ON seats (b, c)" -c "SELECT rowbranch.create_branch('f')" >/dev/null || exit 1
pg_dump -Fc -d rb_restore_source -f "$work/dump" 2>/dev/null
pg_restore -l "$work/dump" | grep -v '^;' > "$work/list"
state() {
  q -d "$1" -c "SELECT string_agg(concat_ws(' ', c.conname, c.contype, c.condeferrable::int, c.condeferred::int, obj_description(c.oid, 'pg_constraint')), ', ' ORDER BY c.conname)
                  FROM pg_constraint c WHERE c.conrelid = 'seats'::regclass" -c "SELECT count(*) FROM rowbranch.enabled" -c "SELECT count(*) FROM pg_index WHERE indexrelid::regclass::text ~ 'seats'"
}
expected=$(state rb_restore_source)

declare -A item=(
  [trigger]=' TRIGGER public seats rowbranch_apply '
  [index]=' INDEX rowbranch seats_a_key '
  [other_index]=' INDEX rowbranch seats_c_key '
  [plain_index]=' INDEX rowbranch seats_bc '
  [unique_index]=' INDEX rowbranch seats_b_key '
  [constraint]=' CONSTRAINT rowbranch data_[0-9]+ seats_r '
  [primary_key]=' CONSTRAINT rowbranch data_[0-9]+ seats_pkey '
  [comment]=' COMMENT rowbranch CONSTRAINT seats_r '
  [enabled]=' TABLE DATA rowbranch enabled '
  [index_names]=' TABLE DATA rowbranch index_names '
  [foreign_keys]=' TABLE DATA rowbranch foreign_keys '
)
for name in "${!item[@]}"; do
  grep -E "${item[$name]}" "$work/list" > "$work/$name.list"
  if [ "$(wc -l < "$work/$name.list")" != 1 ]; then echo "FAIL the dump has $(wc -l < "$work/$name.list") entries for $name"; exit 1; fi
  pg_restore -L "$work/$name.list" -f "$work/$name.sql" "$work/dump"
done

race() {
  local first=$1 second=$2 database=$3 level=$4 held="${item[$1]}|${item[$2]}" after=""
  if [[ " $first $second " == *" constraint "* && " $first $second " != *" comment "* ]]; then
    held="$held|${item[comment]}"
    after=comment
  fi
  grep -v -E "$held" "$work/list" > "$work/$database.list"
  q -d postgres -c "DROP DATABASE IF EXISTS $database" -c "CREATE DATABASE $database"
  pg_restore --exit-on-error -L "$work/$database.list" -d "$database" "$work/dump" || return
  export PGOPTIONS="$PGOPTIONS -c default_transaction_isolation=${level/ /\\ }"
  q -d "$database" -c BEGIN -f "$work/$first.sql" -c "SELECT pg_sleep(1.5)" -c COMMIT > "$work/$database.first" 2>&1 &
  local holder=$!
  sleep 0.4
  q -d "$database" -f "$work/$second.sql" 2>&1 | grep -E 'ERROR|FATAL'
  wait $holder
  grep -E 'ERROR|FATAL' "$work/$database.first"
  if [ -n "$after" ]; then q -d "$database" -f "$work/$after.sql" > /dev/null; fi
  state "$database"
}

number=0
pairs=()
parallel=$(($(q -d postgres -c "SHOW max_connections") / 3))
for level in "read committed" "repeatable read"; do
  for first in "${!item[@]}"; do
    for second in "${!item[@]}"; do
      if [ "$first" = "$second" ] || [[ "$first $second" == "constraint comment" || "$first $second" == "comment constraint" ]]; then continue; fi
      number=$((number + 1))
      pairs+=("$level: $first in an open transaction while $second is restored")
      race "$first" "$second" "rb_restore_race_$number" "$level" > "$work/race_$number" 2>&1 &
      while [ "$(jobs -rp | wc -l)" -ge "$parallel" ]; do wait -n; done
    done
  done
done
wait
for index in "${!pairs[@]}"; do
  check "${pairs[$index]}" "$(cat "$work/race_$((index + 1))")" "$expected"
  q -d postgres -c "DROP DATABASE IF EXISTS rb_restore_race_$((index + 1))"
done

q -d postgres -c "DROP DATABASE IF EXISTS rb_restore_race" -c "CREATE DATABASE rb_restore_race"
grep -v -E "${item[plain_index]}|${item[index]}" "$work/list" > "$work/kept.list"
pg_restore --exit-on-error -L "$work/kept.list" -d rb_restore_race "$work/dump"
data=$(q -d rb_restore_race -c "SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'seats'::regclass")
q -d rb_restore_race -c BEGIN -f "$work/plain_index.sql" -c "SELECT pg_sleep(1.5)" -c "ALTER TABLE $data CLUSTER ON seats_bc" -c COMMIT > "$work/cluster" 2>&1 &
sleep 0.4
started=$(date +%s%N)
q -d rb_restore_race -f "$work/index.sql" 2>&1 | grep -E 'ERROR|FATAL'
finished=$(date +%s%N)
wait
if [ $(((finished - started) / 1000000)) -lt 700 ]; then waited="at once"; else waited="waited"; fi
check "an index is restored beside another index of its table without a wait" "$waited" "at once"
check "an index that becomes the one to cluster on while another index is restored" "$(grep -E 'ERROR|FATAL' "$work/cluster"; state rb_restore_race)" "$expected"

q -d rb_restore_race -c "DROP INDEX rowbranch.seats_bc" -c "DROP INDEX rowbranch.seats_a_key"
q -d rb_restore_race -c BEGIN -c "SELECT count(*) FROM seats" -c "SELECT pg_sleep(1.5)" -c COMMIT > /dev/null &
sleep 0.4
for name in plain_index index; do q -d rb_restore_race -f "$work/$name.sql" > "$work/at_once_$name" 2>&1 & done
wait
check "two indexes whose transactions end at once, after a wait for a reader of the table" "$(grep -h -E 'ERROR|FATAL' "$work/at_once_index" "$work/at_once_plain_index"; state rb_restore_race)" "$expected"

q -d postgres -c "DROP DATABASE IF EXISTS rb_restore_rows" -c "CREATE DATABASE rb_restore_rows"
for pair in "enabled index_names" "index_names enabled" "enabled foreign_keys" "foreign_keys enabled"; do
  read -r first second <<< "$pair"
  q -d postgres -c "DROP DATABASE rb_restore_rows" -c "CREATE DATABASE rb_restore_rows"
  grep -v -E "${item[$first]}|${item[$second]}" "$work/list" > "$work/rows.list"
  pg_restore --exit-on-error -L "$work/rows.list" -d rb_restore_rows "$work/dump"
  q -d rb_restore_rows -c BEGIN -c "LOCK TABLE rowbranch.deferred_checks IN ROW EXCLUSIVE MODE" -c "SELECT pg_sleep(1.5)" -c COMMIT > /dev/null &
  sleep 0.4
  q -d rb_restore_rows -f "$work/$first.sql" > "$work/rows_first" 2>&1 &
  sleep 0.4
  q -d rb_restore_rows -f "$work/$second.sql" > "$work/rows_second" 2>&1 &
  wait
  check "the rows of $second restored while the session that restored the rows of $first waits before its COMMIT" "$(grep -h -E 'ERROR|FATAL' "$work/rows_first" "$work/rows_second"; state rb_restore_rows)" "$expected"
done

apply=$(q -d rb_restore_race -c "SELECT tgfoid::regproc FROM pg_trigger WHERE tgrelid = 'seats'::regclass AND tgname = 'rowbranch_apply'")
stranger() {
  local started finished
  q -d rb_restore_race -c BEGIN -c "SELECT count(*) FROM seats" -c "SELECT pg_sleep(1.5)" -c COMMIT > /dev/null &
  sleep 0.4
  started=$(date +%s%N)
  q -d rb_restore_race -c "BEGIN ISOLATION LEVEL $1" -c "SET ROLE rb_restorer" -c "CREATE TRIGGER rowbranch_apply AFTER INSERT ON own.t FOR EACH STATEMENT EXECUTE FUNCTION $apply()" -c COMMIT 2>&1 | grep -E 'ERROR|FATAL'
  finished=$(date +%s%N)
  wait
  if [ $(((finished - started) / 1000000)) -lt 700 ]; then echo "at once"; else echo waited; fi
  q -d rb_restore_race -c "DROP TRIGGER rowbranch_apply ON own.t"
}
q -d rb_restore_race -c "DROP ROLE IF EXISTS rb_restorer" -c "CREATE ROLE rb_restorer" -c "GRANT USAGE ON SCHEMA rowbranch TO rb_restorer" -c "CREATE SCHEMA own AUTHORIZATION rb_restorer" -c "SET ROLE rb_restorer" -c "CREATE TABLE own.t (id int)"
for level in "READ COMMITTED" "REPEATABLE READ"; do
  check "a trigger of that name on another role's own table takes no lock on the enabled table ($level)" "$(stranger "$level")" "at once"
done
check "a role without rights on the table cannot run the trigger function" \
  "$(q -d rb_restore_race -v VERBOSITY=sqlstate -c "SET ROLE rb_restorer" -c "CREATE TRIGGER t AFTER INSERT ON own.t FOR EACH STATEMENT EXECUTE FUNCTION rowbranch.configuration_loaded()" 2>&1 | grep -o '[0-9A-Z]\{5\}$')" "42501"
q -d rb_restore_race -c "DROP OWNED BY rb_restorer CASCADE" -c "DROP ROLE rb_restorer" 2>/dev/null
check "enable() inside COPY (SELECT ...) TO" "$(q -d rb_restore_race -c "SELECT rowbranch.drop_branch('f') IS NULL" -c "CREATE TABLE late (id int PRIMARY KEY)" -c "COPY (SELECT rowbranch.enable('late') IS NULL) TO STDOUT" -c "SELECT conname FROM pg_constraint WHERE conrelid = 'late'::regclass" 2>&1)" $'f\nf\nlate_pkey'
exit $status
