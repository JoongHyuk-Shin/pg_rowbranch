#!/bin/bash
set -euo pipefail
tree=$(cd "$(dirname "$0")/.." && pwd)
pg_config=${PG_CONFIG:-pg_config}
bin=$("$pg_config" --bindir)
share=$("$pg_config" --sharedir)
lib=$("$pg_config" --pkglibdir)
pg_regress=$(dirname "$("$pg_config" --pgxs)")/../test/regress/pg_regress
part=${PART:-1/1}
[[ $part =~ ^([1-9])/([1-9])$ ]] && [ "${BASH_REMATCH[1]}" -le "${BASH_REMATCH[2]}" ] || { echo "PART is <number>/<of how many>, 1/1 to 9/9" >&2; exit 2; }
number=${part%/*} of=${part#*/}
read -ra tests <<< "$(sed -n 's/^REGRESS = //p' "$tree/Makefile")"
run=$(mktemp -d /tmp/rowbranch-test.XXXXXX)
stop() {
  "$bin/pg_ctl" -D "$run/data" -m immediate stop > /dev/null 2>&1 || true
  rm -rf "$run"
}
trap stop EXIT

cp -r "$tree" "$run/src"
rm -rf "$run/src/test/results"
find "$run/src" -name '*.o' -delete -o -name '*.so' -delete -o -name '*.bc' -delete
make -s -C "$run/src" install DESTDIR="$run/ext" PG_CONFIG="$pg_config" > "$run/build.log" 2>&1 || cat "$run/build.log"
grep -E ': warning: ' "$run/build.log" || true
make -s -C "$run/src/test/helper" install DESTDIR="$run/ext" PG_CONFIG="$pg_config" 2>&1 | grep -E ': (warning|error): ' || true
compgen -G "$run/ext$lib/pg_rowbranch.*" > /dev/null || { echo "build failed, nothing was checked"; echo "status=1"; exit 1; }
"$bin/initdb" -D "$run/data" -E UTF8 --no-locale -A trust --no-sync > /dev/null
cat >> "$run/data/postgresql.conf" <<CONF
extension_control_path = '$run/ext$share:\$system'
dynamic_library_path = '$run/ext$lib:\$libdir'
shared_preload_libraries = 'pg_rowbranch'
max_prepared_transactions = 4
wal_level = logical
wal_retrieve_retry_interval = 200ms
autovacuum_naptime = 2147483
lock_timeout = 60s
default_toast_compression = pglz
fsync = off
listen_addresses = ''
unix_socket_directories = '$run'
CONF
"$bin/pg_ctl" -D "$run/data" -l "$run/server.log" -w start > /dev/null
echo "server=$("$bin/psql" -h "$run" -d postgres -Atc 'show server_version') assertions=$("$bin/psql" -h "$run" -d postgres -Atc 'show debug_assertions') host=$(hostname)"

if [ -n "${PROBE:-}" ]; then
  "$bin/createdb" -h "$run" rowbranch_probe
  "$bin/psql" -X -a -h "$run" -d rowbranch_probe -f "$PROBE" 2>&1 || true
  grep -E 'TRAP|PANIC' "$run/server.log" | sort | uniq -c | head -5 || true
  grep -cE 'terminated by signal' "$run/server.log" | sed 's/^/backends terminated by a signal: /' || true
  exit 0
fi
status=0
export PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) ROUNDS="${ROUNDS:-10}" WRITER_SECS="${WRITER_SECS:-3}"
nth=0
is_of_this_part() {
  nth=$((nth + 1))
  [ "$number" = $((1 + (nth - 1) % of)) ]
}
scenes=()
is_picked=false
for name in "${tests[@]}"; do
  case $name in history | branch | merge_rules | columns | rewrite)
    if is_of_this_part; then is_picked=true; else is_picked=false; fi ;;
  esac
  if $is_picked; then scenes+=("$name"); fi
done
if [ ${#scenes[@]} -gt 0 ]; then
  "$pg_regress" --host="$run" --dbname=rowbranch_local --inputdir="$run/src/test" \
    --expecteddir="$run/src/test" --outputdir="$run/out" --bindir="$bin" --encoding=UTF8 --no-locale "${scenes[@]}" \
    | grep -E '^(ok|not ok|#)' || true
  if [ -e "$run/out/regression.diffs" ]; then
    cat "$run/out/regression.diffs"
    status=1
  fi
  for name in "${scenes[@]}"; do
    test -e "$run/out/results/$name.out" || status=1
  done
fi
check() {
  local started=$SECONDS
  bash "$run/src/test/checks/$1.sh" "${@:2}" || status=1
  echo "$1: took $((SECONDS - started)) s"
}
for name in branch_writers branches_of_branches foreign_keys partitions conflict_targets ddl_beside_enable calls_beside_drop following_beside_ddl \
  enabled_beside_ddl rows_in_key_order vacuum_beside_a_write vacuum_beside_a_read repack merge_sources prune many_databases subscriptions pg_upgrade single_user any_arguments statements_of_19; do
  if is_of_this_part; then check "$name"; fi
done
if is_of_this_part; then
  check restart before
  "$bin/pg_ctl" -D "$run/data" -l "$run/server.log" -w -m fast restart > /dev/null
  check restart after
fi
if is_of_this_part; then check walkthrough "$run/src/README.md" "$run/src/docs/schema-changes.md" "$run/src/docs/roles.md" "$run/src/docs/merging.md"; fi
if is_of_this_part; then
  check not_preloaded make_the_tables
  "$bin/pg_ctl" -D "$run/data" -l "$run/server.log" -w -m fast -o "-c shared_preload_libraries=" restart > /dev/null
  check not_preloaded
fi
grep -E 'TRAP|PANIC' "$run/server.log" | sort | uniq -c | head -5 || true
grep -cE 'terminated by signal ([^9]|9[0-9])' "$run/server.log" | sed 's/^/backends terminated by a signal: /' || true
if grep -E 'resource was not closed' "$run/server.log" | sed 's/.*WARNING/WARNING/' | sort | uniq -c | head -5 | grep .; then status=1; fi
echo "status=$status"
exit $status
