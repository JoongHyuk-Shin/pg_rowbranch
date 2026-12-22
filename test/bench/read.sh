#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
secs=${SECS:-5}
reps=${REPS:-3}
churn=${CHURN:-125000}
db=rowbranch_bench
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
median() { printf '%s\n' "$@" | sort -g | sed -n "$(( ($# + 1) / 2 ))p"; }

dropdb --if-exists "$db" 2>/dev/null
createdb "$db"
q > /dev/null <<SQL
create extension pg_rowbranch;
create table p (id bigint primary key, k int not null, v int not null, pad text not null);
insert into p select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create index on p (k);
create table t (id bigint primary key, k int not null, v int not null, pad text not null);
insert into t select g, g % 100000, 0, repeat('x', 60) from generate_series(1, $rows) g;
create index on t (k);
select rowbranch.enable('t');
select rowbranch.create_branch('b1');
SQL
layer=$(q -c "select layer from rowbranch.enabled where relid = 't'::regclass")
layer_id=$(q -c "select layer from rowbranch.branch_list where name = 'b1'")
q -c "insert into $layer (rb_layer, id, k, v, pad) select $layer_id, id, k, v + 1, pad from t where id % 100 = 0"
q -c "create view t_b1_text as $(q -c "select rowbranch.branch_sql('t', 'b1')")"
q -c "vacuum analyze"

printf '\\set id random(1, %d)\nSELECT v FROM :tbl WHERE id = :id;\n' "$rows" > "$w/r_point.sql"
printf '\\set id random(1, %d)\nSELECT sum(v) FROM :tbl WHERE id BETWEEN :id AND :id + 9999;\n' "$((rows - 10000))" > "$w/r_range.sql"
printf '\\set k random(0, 99999)\nSELECT count(*) FROM :tbl WHERE k = :k;\n' > "$w/r_k.sql"
printf 'SELECT sum(v) FROM :tbl;\n' > "$w/r_scan.sql"
printf '\\set id random(1, %d)\nUPDATE :tbl SET v = v + 1 WHERE id = :id;\n' "$rows" > "$w/w_point.sql"

lat() {
  local script=$1 tbl=$2 branch=$3 proto=${4:-simple} out=()
  sed "s/:tbl/$tbl/g" "$w/$script.sql" > "$w/run.sql"
  for _ in $(seq "$reps"); do
    out+=("$(PGOPTIONS="-c rowbranch.branch=$branch" pgbench -n -M "$proto" -c 1 -T "$secs" -f "$w/run.sql" "$db" 2>&1 | awk '/latency average/ {print $4}')")
  done
  median "${out[@]}"
}
reads() { echo "$1: r_point=$(lat r_point "$2" "$3") r_range=$(lat r_range "$2" "$3") r_k=$(lat r_k "$2" "$3") r_scan=$(lat r_scan "$2" "$3")"; }

echo "bench read rows=$rows secs=$secs reps=$reps server=$(q -c 'show server_version') layer_rows=$(q -c "select count(*) from $layer")"
reads "plain table" p main
reads "main" t main
reads "branch, routed" t b1
reads "branch read as a view of the same text, session on main" t_b1_text main
echo "prepared r_point: plain=$(lat r_point p main prepared) main=$(lat r_point t main prepared) branch_routed=$(lat r_point t b1 prepared) view_of_the_text=$(lat r_point t_b1_text main prepared)"
echo "w_point: plain=$(lat w_point p main) main=$(lat w_point t main) prepared: plain=$(lat w_point p main prepared) main=$(lat w_point t main prepared)"
sed "s/:tbl/t/g" "$w/w_point.sql" > "$w/churn.sql"
echo "main churn: $(pgbench -n -c 8 -j 8 -t "$churn" -f "$w/churn.sql" "$db" 2>&1 | awk '/number of transactions actually processed/ {printf "processed=%s ", $6} /^tps/ {printf "tps=%s", $3}')"
q -c "vacuum analyze"
history=$(q -c "select history from rowbranch.enabled where relid = 't'::regclass")
echo "history after churn: records=$(q -c "select count(*) from $history") keys=$(q -c "select count(distinct id) from $history") bytes=$(q -c "select pg_total_relation_size('$history')")"
reads "branch, routed, after the churn" t b1
reads "view of the text, after the churn" t_b1_text main
dropdb "$db"
