#!/bin/bash
set -euo pipefail
export PGUSER=${PGUSER:-postgres}
bin=$(dirname "$(command -v pg_upgrade)")
run=$(mktemp -d /tmp/rowbranch-upgrade.XXXXXX)
control_path=$(psql -X -At -d postgres -c 'SHOW extension_control_path')
library_path=$(psql -X -At -d postgres -c 'SHOW dynamic_library_path')
stop() {
  for cluster in first second third; do
    pg_ctl -D "$run/$cluster" -m immediate stop > /dev/null 2>&1 || true
  done
  rm -rf "$run"
}
trap stop EXIT
export PGHOST=$run

for cluster in first second third; do
  initdb -D "$run/$cluster" -U "$PGUSER" -E UTF8 --no-locale -A trust --no-sync > /dev/null
  cat >> "$run/$cluster/postgresql.conf" <<CONF
extension_control_path = '$control_path'
dynamic_library_path = '$library_path'
shared_preload_libraries = 'pg_rowbranch'
fsync = off
listen_addresses = ''
unix_socket_directories = '$run'
CONF
done
said() {
  psql -X -q -At -v VERBOSITY=terse -d postgres "$@" 2>&1 | paste -sd ' ' || true
}
upgrade() {
  pg_ctl -D "$run/$1" -m fast -w stop > /dev/null
  (cd "$run" && pg_upgrade -b "$bin" -B "$bin" -d "$1" -D "$2" -s "$run" --no-sync > "$run/upgrade.log") || { tail -20 "$run/upgrade.log"; echo "pg_upgrade: FAIL"; exit 1; }
  pg_ctl -D "$run/$2" -l "$run/$2.log" -w start > /dev/null
}
failed=0
expect() {
  local got
  got=$(said "${@:2}")
  [ "$got" = "$1" ] || { echo "pg_upgrade: wanted=$1 got=$got"; failed=1; }
}

pg_ctl -D "$run/first" -l "$run/first.log" -w start > /dev/null
said <<'SQL' > /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE ROLE regress_reader LOGIN;
CREATE TABLE t (id integer PRIMARY KEY, v text);
CREATE TABLE u (id integer PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'main'), (2, 'main');
INSERT INTO u VALUES (1, 'main');
GRANT ALL ON t, u TO regress_reader;
SELECT rowbranch.enable('t'), rowbranch.enable('u'), rowbranch.create_branch('b'), rowbranch.create_branch('from_b', 'b'), rowbranch.create_tag('g');
SET rowbranch.branch = 'b';
UPDATE t SET v = 'branch' WHERE id = 2;
UPDATE rowbranch.branch_list SET made_in_cluster = 1;
SELECT rowbranch.merge('b');
UPDATE t SET v = 'branch again' WHERE id = 1;
RESET rowbranch.branch;
CREATE ROLE regress_former;
SELECT rowbranch.bind_role('regress_former', 'b');
ALTER ROLE regress_former RENAME TO regress_bound;
SQL
upgrade first second

expect 'regress_bound|b|f' -c 'SELECT * FROM rowbranch.bound_roles()'

left='ERROR:  branch "b" did not come through pg_upgrade'
left_table='ERROR:  the branches of table "t" did not come through pg_upgrade'
for name in b g gone; do
  expect "$left_table" -c "SET rowbranch.branch = '$name'" -c "UPDATE t SET v = 'lost' WHERE id = 1"
  expect "$left_table" -c "SET rowbranch.branch = '$name'" -c "TRUNCATE t"
  expect "$left_table" -c "SET rowbranch.branch = '$name'" -c "SELECT * FROM t"
done
expect "$left_table" -U regress_reader -c "SET rowbranch.branch = 'b'" -c "SELECT * FROM t"
expect "$left" -c "SELECT rowbranch.merge('b')"
expect "$left" -c "SELECT * FROM rowbranch.diff('b')"
expect "$left" -c "SET rowbranch.branch = 'b'" -c "SELECT rowbranch.merge_from('main')"
expect "$left" -c "SELECT rowbranch.create_branch('c', 'b')"
expect 'ERROR:  tag "g" did not come through pg_upgrade' -c "SELECT rowbranch.enable('t')"
expect ' ERROR:  branch "from_b" did not come through pg_upgrade' -c "SELECT rowbranch.drop_tag('g')" -c "SELECT rowbranch.enable('t')"
expect 'ERROR:  table u cannot be disabled while a branch exists' -c "SELECT rowbranch.disable('u')"
expect ' ' -c "SELECT rowbranch.drop_branch('from_b')" -c "SELECT rowbranch.drop_branch('b')"
expect "$left_table" -c "SET rowbranch.branch = 'b'" -c "UPDATE t SET v = 'lost' WHERE id = 1"
expect '1|main 2|branch' -c 'SELECT * FROM t ORDER BY id'
expect '  1|main 2|made anew 1|main 2|branch' -c "SELECT rowbranch.create_branch('b')" -c "SELECT rowbranch.enable('t')" \
  -c "SET rowbranch.branch = 'b'" -c "UPDATE t SET v = 'made anew' WHERE id = 2" -c 'SELECT * FROM t ORDER BY id' -c 'RESET rowbranch.branch' -c 'SELECT * FROM t ORDER BY id'
expect 'ERROR:  the branches of table "u" did not come through pg_upgrade' -U regress_reader -c "SET rowbranch.branch = 'b'" -c "SELECT * FROM u"
expect 't' -c "SELECT count(*) >= 0 FROM rowbranch.diff('b')"
expect '' -c "SET rowbranch.branch = 'b'" -c "SELECT rowbranch.enable('u')"
upgrade second third

expect "$left_table" -c "SET rowbranch.branch = 'b'" -c "UPDATE t SET v = 'lost' WHERE id = 1"
expect "$left" -c "SELECT rowbranch.merge('b')"
expect " " -c "SELECT rowbranch.drop_branch('b')" -c "SELECT rowbranch.disable('t')"
expect '1|main 2|branch 0' -c "SET rowbranch.branch = 'b'" -c 'SELECT * FROM t ORDER BY id' -c "SELECT count(*) FROM pg_tables WHERE schemaname = 'rowbranch_storage' AND tablename LIKE '%' || 't'::regclass::oid"
[ "$failed" = 0 ] || { echo "pg_upgrade: FAIL"; exit 1; }
echo "pg_upgrade: PASS"
