#!/bin/bash
set -uo pipefail
tree=$(cd "$(dirname "$0")/.." && pwd)
released=${RELEASED:-origin/main}
pg_config=${PG_CONFIG:-pg_config}
bin=$("$pg_config" --bindir)
share=$("$pg_config" --sharedir)
lib=$("$pg_config" --pkglibdir)
pg_regress=$(dirname "$("$pg_config" --pgxs)")/../test/regress/pg_regress
keep=${KEEP:-}
run=$(mktemp -d /tmp/rowbranch-released.XXXXXX)
stop() {
  "$bin/pg_ctl" -D "$run/data" -m immediate stop > /dev/null 2>&1 || true
  rm -rf "$run"
}
trap stop EXIT

mkdir "$run/released"
git -C "$tree" archive "$released" test | tar -x -C "$run/released" || { echo "no tests at $released, nothing was run"; exit 1; }
suite=$run/released/test
cp -r "$tree" "$run/src"
find "$run/src" -name '*.o' -delete -o -name '*.so' -delete -o -name '*.bc' -delete
make -s -C "$run/src" install DESTDIR="$run/ext" PG_CONFIG="$pg_config" 2>&1 | grep -E ': (warning|error): ' || true
test -e "$run/ext$lib/pg_rowbranch.so" || { echo "build failed, nothing was run"; exit 1; }
"$bin/initdb" -D "$run/data" -E UTF8 --no-locale -A trust --no-sync > /dev/null
cat >> "$run/data/postgresql.conf" <<CONF
extension_control_path = '$run/ext$share:\$system'
dynamic_library_path = '$run/ext$lib:\$libdir'
shared_preload_libraries = 'pg_rowbranch'
max_prepared_transactions = 4
autovacuum_naptime = 2147483
fsync = off
listen_addresses = ''
unix_socket_directories = '$run'
CONF
"$bin/pg_ctl" -D "$run/data" -l "$run/server.log" -w start > /dev/null
echo "server=$("$bin/psql" -h "$run" -d postgres -Atc 'show server_version') assertions=$("$bin/psql" -h "$run" -d postgres -Atc 'show debug_assertions') host=$(hostname) tests_from=$released"

if [ $# -gt 0 ]; then
  names=("$@")
else
  mapfile -t names < <(while read -r name; do test -e "$suite/sql/$name.sql" && echo "$name"; done < "$suite/suite")
fi
[ -n "$keep" ] && mkdir -p "$keep"
ok=0
not_ok=0
stopped=0
one_level=0
one_level_ok=0
for name in "${names[@]}"; do
  if grep -qiE "rowbranch\.(merge|diff|conflicts|merge_from)\(|create_branch\('[^']*', *'" "$suite/sql/$name.sql"; then
    group="merge, diff or a branch of a branch"
  else
    group="one level"
    one_level=$((one_level + 1))
  fi
  rm -rf "$run/o"
  mkdir -p "$run/o"
  traps_before=$(grep -c 'TRAP' "$run/server.log" || true)
  (cd "$suite/.." && timeout 180 "$pg_regress" --host="$run" --dbname="$name" --inputdir=test \
    --expecteddir="$suite" --outputdir="$run/o" --bindir="$bin" --encoding=UTF8 --no-locale "$name" > "$run/o/regress.txt" 2>&1)
  traps_after=$(grep -c 'TRAP' "$run/server.log" || true)
  note=""
  if [ "$traps_after" != "$traps_before" ]; then
    stopped=$((stopped + 1))
    note=" SERVER STOPPED: $(grep 'TRAP' "$run/server.log" | tail -1 | cut -c1-200)"
    for _ in $(seq 30); do "$bin/pg_isready" -q -h "$run" && break; sleep 1; done
  fi
  if grep -q "^ok " "$run/o/regress.txt"; then
    ok=$((ok + 1))
    [ "$group" = "one level" ] && one_level_ok=$((one_level_ok + 1))
    echo "ok $name ($group)$note"
  else
    not_ok=$((not_ok + 1))
    first=$(grep -m1 '^+[^+]' "$run/o/regression.diffs" 2>/dev/null | cut -c1-120)
    changed=$(grep -c '^[+-][^+-]' "$run/o/regression.diffs" 2>/dev/null || true)
    echo "not ok $name ($group) changed_lines=$changed first_new_line=[$first]$note"
    [ -n "$keep" ] && cp "$run/o/regression.diffs" "$keep/$name.diffs" 2>/dev/null
  fi
  "$bin/dropdb" -h "$run" --if-exists "$name" > /dev/null 2>&1
done
echo "released SQL tests: run=${#names[@]} ok=$ok not_ok=$not_ok tests_that_stopped_the_server=$stopped; of them one level without merge and diff: run=$one_level ok=$one_level_ok"
