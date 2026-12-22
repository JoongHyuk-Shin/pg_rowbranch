#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
reps=${REPS:-6}
db=rowbranch_bench
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
on() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c "$2"; }
ms() { PGOPTIONS="-c rowbranch.branch=$1" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c '\timing on' -c "$2" 2>&1 | awk '/^Time:/ {print $2}' | tail -1; }
state() {
  q -c "select format('  %s reltuples=%s relpages=%s live=%s dead=%s mod_since_analyze=%s autoanalyze=%s autovacuum=%s', c.relname, c.reltuples, c.relpages, s.n_live_tup, s.n_dead_tup, s.n_mod_since_analyze, s.autoanalyze_count, s.autovacuum_count) from pg_class c join pg_stat_all_tables s on s.relid = c.oid where c.relname = 't' or (c.relnamespace = 'rowbranch'::regnamespace and (c.relname like 'hist\_%' or c.relname like 'layer\_%') and c.relkind = 'r') order by c.relname"
}
plan() {
  psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" <<SQL
select rowbranch.changes_sql('t'::regclass, b, false) as changes from rowbranch.branch_list b where b.name = 'work' \gset
explain (analyze, costs on, timing on, buffers on) select count(*) from (:changes) x;
SQL
}

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table t (id bigint primary key, k int not null, v int not null, pad text not null);
insert into t select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create index on t (k);
select rowbranch.enable('t');
vacuum analyze;
SQL
for branch in work other idle; do q -c "select rowbranch.create_branch('$branch')" > /dev/null; done
echo "probe rows=$rows reps=$reps server=$(q -c 'show server_version') autovacuum=$(q -c 'show autovacuum') naptime=$(q -c 'show autovacuum_naptime')"
for i in $(seq "$reps"); do
  update_ms=$(ms work "update t set v = v + 1 where id % 100 = $i")
  echo "== rep $i: update of 10000 rows on the branch ms=$update_ms"
  state
  echo "  -- plan of the read of the changes (what diff and merge read), before the merge"
  plan | sed 's/^/  /'
  echo "  merge ms=$(ms main "select rowbranch.merge('work')")"
done
on work "update t set v = v + 1 where id > 500000 and id <= 500010" > /dev/null
echo "== 10 rows changed on the branch after $reps merges"
state
plan | sed 's/^/  /'
echo "  merge ms=$(ms main "select rowbranch.merge('work')")"
q -c "analyze" > /dev/null
on work "update t set v = v + 1 where id > 600000 and id <= 600010" > /dev/null
echo "== 10 rows changed on the branch after ANALYZE of the database"
state
plan | sed 's/^/  /'
echo "  merge ms=$(ms main "select rowbranch.merge('work')")"
dropdb "$db"
