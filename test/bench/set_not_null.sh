#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
changed=${CHANGED:-10000}
reps=${REPS:-3}
export PGUSER=${PGUSER:-postgres}

set_not_null() {
  local db=$1 column=$2 rep out=""
  for rep in $(seq "$reps"); do
    out="$out $(psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" <<SQL
select clock_timestamp() as began \gset
alter table held alter column $column set not null;
select round((extract(epoch from clock_timestamp() - :'began'::timestamptz) * 1000)::numeric, 1);
alter table held alter column $column drop not null;
SQL
)"
  done
  echo "ms per SET NOT NULL, each of $reps runs:$out"
}
filled() {
  local db=$1
  psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" > /dev/null <<SQL
create table held (id integer primary key, never_null integer, backfilled integer);
insert into held select n, n, case when n <= $changed then null else 0 end from generate_series(1, $rows) n;
SQL
}
backfilled() {
  local db=$1
  psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" > /dev/null <<SQL
update held set backfilled = 0 where backfilled is null;
vacuum analyze;
SQL
}
with_branches() {
  local db=$1 wanted=$2
  psql -X -q -At -v ON_ERROR_STOP=1 -d "$db" > /dev/null <<SQL
select rowbranch.create_branch(format('held_%s', n))
  from generate_series(1, $wanted) n
 where not exists (select 1 from rowbranch.branch_list where name = format('held_%s', n));
SQL
  echo "branches=$(psql -X -q -At -d "$db" -c 'select count(*) from rowbranch.branch_list')"
}
both_columns() {
  local db=$1 label=$2
  echo "$label, a column that never held NULL: $(set_not_null "$db" never_null)"
  echo "$label, a column NULL in $changed rows of the history and in none today: $(set_not_null "$db" backfilled)"
}

for db in rowbranch_nn_plain rowbranch_nn; do dropdb --if-exists "$db" 2>/dev/null; createdb "$db"; done
psql -X -q -At -d rowbranch_nn -c 'create extension pg_rowbranch'
filled rowbranch_nn_plain
filled rowbranch_nn
psql -X -q -At -v ON_ERROR_STOP=1 -d rowbranch_nn -c "select rowbranch.enable('held')" > /dev/null
backfilled rowbranch_nn_plain
backfilled rowbranch_nn
echo "bench set_not_null rows=$rows changed=$changed reps=$reps statement='ALTER TABLE held ALTER COLUMN <column> SET NOT NULL' server=$(psql -X -q -At -d rowbranch_nn -c 'show server_version') jit=$(psql -X -q -At -d rowbranch_nn -c 'show jit')"
echo "rows of the table=$(psql -X -q -At -d rowbranch_nn -c 'select count(*) from held') rows of the history=$(psql -X -q -At -d rowbranch_nn -c "select format('select count(*) from %s', history) from rowbranch.enabled where relid = 'held'::regclass" | psql -X -q -At -d rowbranch_nn -f -) of them NULL in the backfilled column=$(psql -X -q -At -d rowbranch_nn -c "select format('select count(*) from %s where backfilled is null', history) from rowbranch.enabled where relid = 'held'::regclass" | psql -X -q -At -d rowbranch_nn -f -)"
both_columns rowbranch_nn_plain "database without the extension"
both_columns rowbranch_nn "extension, branches=0"
both_columns rowbranch_nn "extension, $(with_branches rowbranch_nn 1)"
echo "the search one branch costs, as the gate runs it for the backfilled column:"
psql -X -q -At -v ON_ERROR_STOP=1 -d rowbranch_nn <<SQL
select format('explain (analyze, costs off, timing off) select exists (select 1 from (%s) at_the_pin where at_the_pin.backfilled is null)',
              rowbranch.as_of_sql('held', (select pin from rowbranch.branch_list order by name limit 1)))
\gexec
SQL
both_columns rowbranch_nn "extension, $(with_branches rowbranch_nn 10)"
both_columns rowbranch_nn "extension, $(with_branches rowbranch_nn 100)"
both_columns rowbranch_nn_plain "database without the extension, again"
dropdb rowbranch_nn
dropdb rowbranch_nn_plain
