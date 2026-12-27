#!/bin/bash
set -euo pipefail
export PGUSER=${PGUSER:-postgres}
run=$(mktemp -d /tmp/rowbranch-single.XXXXXX)
control_path=$(psql -X -At -d postgres -c 'SHOW extension_control_path')
library_path=$(psql -X -At -d postgres -c 'SHOW dynamic_library_path')
trap 'pg_ctl -D "$run/data" -m immediate stop > /dev/null 2>&1 || true; rm -rf "$run"' EXIT
export PGHOST=$run
initdb -D "$run/data" -U "$PGUSER" -E UTF8 --no-locale -A trust --no-sync > /dev/null
cat >> "$run/data/postgresql.conf" <<CONF
extension_control_path = '$control_path'
dynamic_library_path = '$library_path'
shared_preload_libraries = 'pg_rowbranch'
fsync = off
listen_addresses = ''
unix_socket_directories = '$run'
CONF
start() { pg_ctl -D "$run/data" -l "$run/log" -w start > /dev/null; }

start
psql -X -q -v ON_ERROR_STOP=1 -d postgres > /dev/null <<'SQL'
create extension pg_rowbranch;
create table t (id integer primary key, v integer);
insert into t values (1, 1);
select rowbranch.enable('t'), rowbranch.create_branch('b');
SQL
pg_ctl -D "$run/data" -m fast -w stop > /dev/null
printf 'create unique index t_v on t (v)\nalter table t set unlogged\n' | postgres --single -D "$run/data" postgres > "$run/single" 2>&1
refused=$(grep -c 'enabled for branching, cannot be rewritten while a branch exists' "$run/single") || true
start
written=$(psql -X -q -At -v VERBOSITY=sqlstate -d postgres -c "set rowbranch.branch = 'b'" -c 'insert into t values (2, 77)' -c 'insert into t values (3, 77)' -c 'select count(*) from t' 2>&1 | paste -sd ' ')
echo "single_user: DDL in single-user mode, where no event trigger fires: refused=$refused written_on_a_branch='$written'"
if [ "$refused" = 1 ] && [ "$written" = 'ERROR:  23505 2' ]; then echo "single_user: PASS"; else cat "$run/single"; echo "single_user: FAIL"; exit 1; fi
