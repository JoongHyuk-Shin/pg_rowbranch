#!/bin/bash
set -euo pipefail
tree=$(cd "$(dirname "$0")/.." && pwd)
pg_config=${PG_CONFIG:-pg_config}
bin=$("$pg_config" --bindir)
share=$("$pg_config" --sharedir)
lib=$("$pg_config" --pkglibdir)
pg_regress=$(dirname "$("$pg_config" --pgxs)")/../test/regress/pg_regress
read -ra tests <<< "$(sed -n 's/^REGRESS = //p' "$tree/Makefile")"
run=$(mktemp -d /tmp/rowbranch-test.XXXXXX)
stop() {
  "$bin/pg_ctl" -D "$run/data" -m immediate stop > /dev/null 2>&1 || true
  rm -rf "$run"
}
trap stop EXIT

cp -r "$tree" "$run/src"
rm -rf "$run/src/test/results"
make -s -C "$run/src" install DESTDIR="$run/ext" PG_CONFIG="$pg_config" 2>&1 | grep -E ': (warning|error): ' || true
make -s -C "$run/src/test/helper" install DESTDIR="$run/ext" PG_CONFIG="$pg_config" 2>&1 | grep -E ': (warning|error): ' || true
test -e "$run/ext$lib/pg_rowbranch.so" || { echo "build failed, nothing was checked"; echo "status=1"; exit 1; }
"$bin/initdb" -D "$run/data" -E UTF8 --no-locale -A trust --no-sync > /dev/null
cat >> "$run/data/postgresql.conf" <<CONF
extension_control_path = '\$system:$run/ext$share'
dynamic_library_path = '\$libdir:$run/ext$lib'
shared_preload_libraries = 'pg_rowbranch'
max_prepared_transactions = 4
wal_level = logical
wal_retrieve_retry_interval = 200ms
autovacuum_naptime = 2147483
lock_timeout = 60s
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
PATH="$bin:$PATH" "$pg_regress" --host="$run" --dbname=rowbranch_local --inputdir="$run/src/test" \
  --expecteddir="$run/src/test" --outputdir="$run/out" --bindir="$bin" --encoding=UTF8 --no-locale "${tests[@]}" \
  | grep -E '^(ok|not ok|#)' || true
if [ -e "$run/out/regression.diffs" ]; then
  cat "$run/out/regression.diffs"
  status=1
fi
for name in "${tests[@]}"; do
  test -e "$run/out/results/$name.out" || status=1
done
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) ROUNDS="${ROUNDS:-10}" WRITER_SECS="${WRITER_SECS:-3}" bash "$run/src/test/checks/branch_writers.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) WRITER_SECS="${WRITER_SECS:-3}" bash "$run/src/test/checks/branches_of_branches.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/foreign_keys.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/conflict_targets.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/ddl_beside_enable.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/calls_beside_drop.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/following_beside_ddl.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/rows_in_key_order.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/vacuum_beside_a_write.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/merge_sources.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/many_databases.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/subscriptions.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/walkthrough.sh" "$run/src/README.md" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/pg_upgrade.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/single_user.sh" || status=1
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/not_preloaded.sh" make_the_tables || status=1
"$bin/pg_ctl" -D "$run/data" -l "$run/server.log" -w -m fast -o "-c shared_preload_libraries=" restart > /dev/null
PATH="$bin:$PATH" PGHOST="$run" PGUSER=$(id -un) bash "$run/src/test/checks/not_preloaded.sh" || status=1
grep -E 'TRAP|PANIC' "$run/server.log" | sort | uniq -c | head -5 || true
grep -cE 'terminated by signal' "$run/server.log" | sed 's/^/backends terminated by a signal: /' || true
if grep -E 'resource was not closed' "$run/server.log" | sed 's/.*WARNING/WARNING/' | sort | uniq -c | head -5 | grep .; then status=1; fi
echo "status=$status"
exit $status
