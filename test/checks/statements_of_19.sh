#!/bin/bash
set -euo pipefail
db=rowbranch_statements_of_19
w=$(mktemp -d /tmp/rowbranch-statements.XXXXXX)
trap 'rm -rf "$w"' EXIT
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }

if [ "$(psql -X -At -d postgres -c "show server_version_num")" -lt 190000 ]; then
  echo "statements_of_19: PASS, the server has none of them"
  exit 0
fi
dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
made="(id int primary key, a int, b int generated always as (a + 1) virtual constraint low check (b > 0))"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table held $made;
create table plain $made;
create table read_first $made;
insert into held values (1, 5), (2, 50);
insert into plain values (1, 50), (2, 6);
insert into read_first values (1, 50), (2, 6);
select rowbranch.enable('held'), rowbranch.enable('read_first');
select rowbranch.create_branch('b');
update held set a = 7 where id = 2;
set rowbranch.branch = 'b';
update held set a = 50 where id = 1;
update held set a = 6 where id = 2;
SQL

wrong=0
compared=0
answer() {
  local table=$1 statement=$2 input=$3
  printf "$input" | q -v VERBOSITY=terse -c "${statement//TABLE/$table}" 2>&1 | sed -e "s/$table/TABLE/g" -e 's/^ERROR:  check constraint .* violated by some row$/broken by a row/' || true
}
beside() {
  compared=$((compared + 1))
  answer plain "$1" "${2:-}" > "$w/plain"
  PGOPTIONS="${as:--c rowbranch.branch=b}" answer held "$1" "${2:-}" > "$w/held"
  if ! cmp -s "$w/plain" "$w/held"; then
    echo "statements_of_19: '$1' answered '$(tr '\n' ' ' < "$w/held")' and '$(tr '\n' ' ' < "$w/plain")' on a plain table"
    wrong=$((wrong + 1))
  fi
}
as=" " beside "alter table TABLE alter column b set expression as (20 - a)"
as=" " beside "alter table TABLE alter column b set expression as (20 - a), add column n int"
as=" " beside "alter table TABLE alter column b set expression as (a * 2)"
beside "select * from TABLE where not b > 0 or b > 90 order by id"
beside "copy TABLE (id, a) from stdin with (on_error set_null)" '3\tx\n4\t8\n5\ty\n'
beside "copy TABLE (id, a) from stdin with (on_error ignore)" '6\tx\n7\t8\n'
beside "copy TABLE (id, a) from stdin where tableoid is null" '8\t8\n'
beside "copy TABLE (id, a) from stdin where ctid is null" '9\t8\n'
beside "select * from TABLE order by id"
q -v VERBOSITY=terse -c "alter table read_first alter column b set expression as (20 - a)" > "$w/inherited" 2>&1 || true
grep -q "violated by some row" "$w/inherited" || { echo "statements_of_19: a row that main and the branch share let the expression in: '$(cat "$w/inherited")'"; wrong=$((wrong + 1)); }
dropdb "$db"
echo "statements_of_19: statements beside a plain table: compared=$compared wrong=$wrong"
if [ "$wrong" = 0 ]; then echo "statements_of_19: PASS"; else echo "statements_of_19: FAIL"; exit 1; fi
