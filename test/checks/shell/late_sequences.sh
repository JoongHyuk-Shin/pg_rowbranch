#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_late_sequences" -c "CREATE DATABASE rb_late_sequences"
export PGDATABASE=rb_late_sequences
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
rows() { on "$1" -c "SELECT string_agg(id || ':' || n || ':' || m, ',' ORDER BY id) FROM tickets"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE tickets (id int PRIMARY KEY, n int, m int)" \
  -c "CREATE TABLE early (id serial PRIMARY KEY, val text)" -c "INSERT INTO early (val) VALUES ('a')" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['tickets', 'early']::regclass[]) t" \
  -c "CREATE SEQUENCE tickets_n OWNED BY tickets.n" \
  -c "ALTER TABLE tickets ALTER COLUMN n SET DEFAULT nextval('tickets_n')" \
  -c "CREATE SEQUENCE tickets_m" -c "ALTER TABLE tickets ALTER COLUMN m SET DEFAULT nextval('tickets_m')" \
  -c "SELECT rowbranch.create_branch('f')"
setup -c "INSERT INTO tickets (id) VALUES (1), (2)"
setup -c "SET rowbranch.branch = 'f'" -c "INSERT INTO tickets (id) VALUES (3)"

check "RESTART IDENTITY with a sequence made OWNED BY after enable() on main" "$(code main -c "TRUNCATE tickets RESTART IDENTITY")" "0A000"
check "the same on f" "$(code f -c "TRUNCATE tickets RESTART IDENTITY")" "0A000"
check "main keeps its rows" "$(rows main)" "1:1:1,2:2:2"
check "f keeps its rows" "$(rows f)" "3:3:3"
setup -c "ALTER SEQUENCE tickets_n OWNED BY NONE" -c "ALTER SEQUENCE tickets_m OWNED BY tickets.m"
check "RESTART IDENTITY with a sequence handed over by ALTER SEQUENCE ... OWNED BY on f" "$(code f -c "TRUNCATE tickets RESTART IDENTITY")" "0A000"
check "f still keeps its rows" "$(rows f)" "3:3:3"
setup -c "ALTER SEQUENCE tickets_m OWNED BY NONE"
check "RESTART IDENTITY goes through on f with no owned sequence" "$(on f -c "TRUNCATE tickets RESTART IDENTITY" && rows f)" ""
check "main keeps its rows after f's TRUNCATE" "$(rows main)" "1:1:1,2:2:2"
check "CONTINUE IDENTITY on main" "$(on main -c "TRUNCATE tickets CONTINUE IDENTITY" && rows main)" ""
check "no statement restarted either sequence" "$(on main -c "INSERT INTO tickets (id) VALUES (4)" && rows main)" "4:4:4"
check "a serial column made before enable() keeps its refusal" "$(code main -c "TRUNCATE early RESTART IDENTITY")" "0A000"
check "the serial table keeps its row" "$(on main -c "SELECT string_agg(id || val, ',') FROM early")" "1a"
check "the serial sequence keeps its schema and name" "$(on f -c "SELECT pg_get_serial_sequence('early', 'id'), nextval('early_id_seq')")" "public.early_id_seq|2"
setup -c "ALTER SEQUENCE tickets_n OWNED BY tickets.n"
check "DROP COLUMN of another column keeps an owned sequence" "$(on main -c "ALTER TABLE tickets DROP COLUMN m" -c "SELECT pg_get_serial_sequence('tickets', 'n')")" "public.tickets_n"
check "the sequence still fills its column" "$(on main -c "INSERT INTO tickets (id) VALUES (5) RETURNING n")" "5"
setup -c "SELECT rowbranch.drop_branch('f')" -c "SELECT rowbranch.disable(t) FROM unnest(ARRAY['tickets', 'early']::regclass[]) t"
check "disable() keeps a serial sequence" "$(on main -c "SELECT pg_get_serial_sequence('early', 'id')" -c "INSERT INTO early (val) VALUES ('b') RETURNING id")" "public.early_id_seq
3"
check "disable() keeps a sequence made OWNED BY after enable()" "$(on main -c "SELECT pg_get_serial_sequence('tickets', 'n')")" "public.tickets_n"

exit $status
