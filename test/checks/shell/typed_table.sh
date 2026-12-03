#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_typed" -c "CREATE DATABASE rb_typed"
export PGDATABASE=rb_typed
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TYPE shop_item AS (id int, code int, note text)" \
  -c "CREATE TABLE shop OF shop_item (PRIMARY KEY (id), code WITH OPTIONS UNIQUE)" -c "INSERT INTO shop VALUES (1, 10, 'a'), (2, 20, 'b')"

state="SELECT c.relkind, c.reloftype::regtype, (SELECT count(*) FROM rowbranch.enabled WHERE user_rel = c.oid),
                (SELECT string_agg(a.attname, ',' ORDER BY a.attnum) FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0)
           FROM pg_class c WHERE c.oid = 'shop'::regclass"
check "enable() of a typed table" "$(code main -c "SELECT rowbranch.enable('shop')")" "RB400"
check "the message names the table's type" "$(q -c "SELECT rowbranch.enable('shop')" | grep -o 'is a typed table of type [a-z_.]*')" \
  "is a typed table of type public.shop_item"
check "shop stays a typed table with its rows" "$(q -c "$state" -c "SELECT * FROM shop ORDER BY id")" "r|shop_item|0|id,code,note
1|10|a
2|20|b"

setup -c "ALTER TABLE shop NOT OF" -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.create_branch('f')"
check "after NOT OF, enable() makes it branchable" \
  "$(on f -c "INSERT INTO shop VALUES (3, 30, 'f')" -c "UPDATE shop SET note = 'F' WHERE id = 1" && q -c "SELECT rowbranch.merge('f')" -c "SELECT * FROM shop ORDER BY id")" \
  "2
1|10|F
2|20|b
3|30|f"
exit $status
