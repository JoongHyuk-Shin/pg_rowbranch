#!/bin/bash
set -euo pipefail
rows=${ROWS:-50000}
reps=${REPS:-3}
parents=${PARENTS:-1000}
db=rowbranch_bench
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
on() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c "$2"; }
ms() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c '\timing on' -c "$2" 2>&1 | awk '/^Time:/ {print $2}' | tail -1; }
median() { printf '%s\n' "$@" | sort -g | sed -n "$(( ($# + 1) / 2 ))p"; }
say() { echo "$1: $2 median=$(median $2)"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table plain_parent (id bigint primary key, note text not null);
create table plain_child (id bigint primary key, pid bigint not null references plain_parent);
create table plain_keyless (id bigint primary key, pid bigint not null);
create table parent (id bigint primary key, note text not null);
create table child (id bigint primary key, pid bigint not null references parent);
create table keyless (id bigint primary key, pid bigint not null);
insert into plain_parent select g, repeat('x', 60) from generate_series(1, $parents) g;
insert into parent select * from plain_parent;
select rowbranch.enable('parent'), rowbranch.enable('child'), rowbranch.enable('keyless');
SQL
for i in $(seq "$reps"); do
  q -c "select rowbranch.create_branch('inherits$i'), rowbranch.create_branch('holds$i')" > /dev/null
  on "holds$i" "update parent set note = 'of the branch'"
done
q -c "vacuum analyze"
echo "bench key_checks rows=$rows parents=$parents reps=$reps server=$(q -c 'show server_version')"

plain=() main=() inherits=() holds=() plain_keyless=() main_keyless=() branch_keyless=()
for i in $(seq "$reps"); do
  given="select $i * $rows + g, g % $parents + 1 from generate_series(1, $rows) g"
  plain+=("$(ms main "insert into plain_child $given")")
  main+=("$(ms main "insert into child $given")")
  inherits+=("$(ms "inherits$i" "insert into child $given")")
  holds+=("$(ms "holds$i" "insert into child $given")")
  plain_keyless+=("$(ms main "insert into plain_keyless $given")")
  main_keyless+=("$(ms main "insert into keyless $given")")
  branch_keyless+=("$(ms "holds$i" "insert into keyless $given")")
done
echo "insert of $rows children in one statement, ms"
say "plain table" "${plain[*]}"
say "main" "${main[*]}"
say "branch, parents inherited" "${inherits[*]}"
say "branch, parents on the branch" "${holds[*]}"
echo "the same rows in a table without a foreign key, ms"
say "plain table" "${plain_keyless[*]}"
say "main" "${main_keyless[*]}"
say "branch" "${branch_keyless[*]}"
echo "check: children on inherits1=$(on inherits1 'select count(*) from child') on holds1=$(on holds1 'select count(*) from child') expected=$rows both"
dropdb "$db"
