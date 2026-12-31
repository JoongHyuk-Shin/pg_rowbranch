#!/bin/bash
set -euo pipefail
rows=${ROWS:-1000000}
reps=${REPS:-3}
single=${SINGLE:-200}
db=rowbranch_bench
reader=rowbranch_bench_reader
w=$(mktemp -d)
export PGUSER=${PGUSER:-postgres}
q() { psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" "$@"; }
median() { printf '%s\n' "$@" | sort -g | sed -n "$(( ($# + 1) / 2 ))p"; }
options() { echo "-c rowbranch.branch=$1 $([ "$role" = owner ] || echo "-c role=$reader")"; }
ms() { PGOPTIONS="$(options "$1")" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c '\timing on' -c "$2" 2>&1 | awk '/^Time:/ {print $2}' | tail -1; }
on() { PGOPTIONS="$(options "$1")" psql -X -q -v ON_ERROR_STOP=1 -At -d "$db" -c "$2"; }

declare -A statements
shown_too="and owner = '$reader'"
given="'x', 'New ' || g, '$reader' from generate_series"
statements[update_read]="update TBL set v = v + 1 where id % 100 in (SET, SET + 1) $shown_too"
statements[update_unread]="update TBL set v = v + 1 where id % 100 in (SET, SET + 1) and random() >= 0 $shown_too"
statements[delete]="delete from TBL where id % 100 in (SET, SET + 1) $shown_too"
statements[upsert_shown]="insert into TBL select g, 1, $given(1, $rows) g where g % 100 = SET on conflict (id) do update set v = TBL.v + excluded.v"
statements[upsert_new]="insert into TBL select g, 1, $given($rows + SET * $rows + 1, $rows + SET * $rows + $((rows / 100))) g on conflict (id) do update set v = TBL.v + excluded.v"
statements[skip_hidden]="insert into TBL select g, 1, $given(1, $rows) g where g % 100 = SET + 1 on conflict (id) do nothing"
bulk="update_read update_unread delete upsert_shown upsert_new skip_hidden"
declare -A told=(
  [update_read]="update of $((rows / 100)) rows, a condition that is read ahead"
  [update_unread]="update of $((rows / 100)) rows, a volatile function in the condition"
  [delete]="delete of $((rows / 100)) rows"
  [upsert_shown]="upsert of $((rows / 100)) keys of rows the policy shows, one statement, DO UPDATE"
  [upsert_new]="upsert of $((rows / 100)) new keys, one statement, DO UPDATE"
  [skip_hidden]="insert of $((rows / 100)) keys of rows the policy hides, one statement, DO NOTHING"
  [one_shown]="upsert of one key of a row the policy shows, DO UPDATE"
  [one_hidden]="upsert of one key of a row the policy hides, DO UPDATE"
  [one_new]="upsert of one new key, DO UPDATE"
  [one_skipped]="insert of one key of a row the policy hides, DO NOTHING"
  [one_shown_by_value]="upsert of one value of the expression that a row the policy shows has, DO UPDATE"
  [one_hidden_by_value]="upsert of one value of the expression that a row the policy hides has, DO UPDATE"
)

one_statements() {
  local cell=$1 tbl=$2 first=$3
  awk -v cell="$cell" -v tbl="$tbl" -v first="$first" -v many="$single" -v rows="$rows" -v reader="$reader" 'BEGIN {
    print "\\timing on"
    for (n = 1; n <= many; n++) {
      place = 100 * ((first + n) % int(rows / 100))
      target = "id"; action = "do update set v = " tbl ".v + excluded.v"; mail = "One " cell " " first + n; id = rows * 200 + first + n
      if (cell == "one_shown") id = place + 60
      if (cell == "one_hidden") id = place + 61
      if (cell == "one_skipped") { id = place + 61; action = "do nothing" }
      if (cell == "one_shown_by_value") { target = "lower(mail)"; mail = "User " place + 62; id += rows * 50 }
      if (cell == "one_hidden_by_value") { target = "lower(mail)"; mail = "User " place + 63; id += rows * 50 }
      printf "insert into %s values (%d, 1, \047x\047, \047%s\047, \047%s\047) on conflict (%s) %s;\n", tbl, id, mail, reader, target, action
    }
  }'
}
one() {
  local cell=$1 tbl=$2 branch=$3 first=$4
  one_statements "$cell" "$tbl" "$first" > "$w/one.sql"
  PGOPTIONS="$(options "$branch")" psql -X -q -At -v VERBOSITY=sqlstate -d "$db" -f "$w/one.sql" > "$w/said" 2>&1
  [ "$(grep -c '^Time:' "$w/said")" -eq "$single" ] || { cat "$w/said" >&2; exit 1; }
  printf '%s=%s\n' "$cell $tbl" "$(grep -o 'ERROR: .*' "$w/said" | sort | uniq -c | awk '{printf "%s%s times", $3, " " $1}')" >> "$w/answers"
  median $(awk '/^Time:/ {print $2}' "$w/said")
}

fill() {
  dropdb --if-exists "$db" 2>/dev/null
  psql -X -q -d postgres -c "drop role if exists $reader" -c "create role $reader" 2>/dev/null
  createdb "$db"
  q > /dev/null <<SQL
create extension pg_rowbranch;
create table p (id bigint primary key, v int not null, pad text not null, mail text not null, owner text not null);
insert into p select g, 0, repeat('x', 60), 'User ' || g, case g % 2 when 0 then '$reader' else 'another' end from generate_series(1, $rows) g;
create table t (like p including all);
insert into t select * from p;
$([ "$shape" = plain ] || echo "create unique index on p (lower(mail)); create unique index on t (lower(mail));")
alter table p enable row level security;
alter table t enable row level security;
create policy own_rows on p using (owner = current_user);
create policy own_rows on t using (owner = current_user);
grant all on p, t to $reader;
select rowbranch.enable('t');
vacuum analyze;
select rowbranch.create_branch('single');
SQL
}

cells() {
  local ones="one_shown one_hidden one_new one_skipped" cell place set nth statement value
  declare -A values=()
  : > "$w/answers"
  [ "$shape" = plain ] || ones="$ones one_shown_by_value one_hidden_by_value"
  for cell in $bulk; do
    for nth in $(seq "$reps"); do
      q -c "select rowbranch.create_branch('${cell}_$nth')" > /dev/null
      statement=${statements[$cell]//TBL/t}
      value=$(ms "${cell}_$nth" "${statement//SET/2}")
      values[$cell branch]+="$value "
    done
  done
  for cell in $ones; do
    for nth in $(seq "$reps"); do values[$cell branch]+="$(one "$cell" t single $((nth * single))) "; done
  done
  tell_checks
  for place in plain main; do
    set=4
    for cell in $bulk; do
      for nth in $(seq "$reps"); do
        statement=${statements[$cell]//TBL/$([ "$place" = plain ] && echo p || echo t)}
        value=$(ms main "${statement//SET/$set}")
        values[$cell $place]+="$value "
        set=$((set + 2))
      done
    done
    for cell in $ones; do
      for nth in $(seq "$reps"); do values[$cell $place]+="$(one "$cell" "$([ "$place" = plain ] && echo p || echo t)" main $((nth * single))) "; done
    done
  done
  for cell in $bulk $ones; do
    printf '%s, ms:' "${told[$cell]}"
    for place in plain main branch; do printf ' %s=%smedian=%s;' "$place" "${values[$cell $place]}" "$(median ${values[$cell $place]})"; done
    printf '\n'
  done
  echo "errors of the single statements, by table: $(sort "$w/answers" | uniq | tr '\n' ' ')"
}
tell_checks() {
  local expected=$((rows / 100)) layer
  layer=$(q -c "select layer from rowbranch.enabled where relid = 't'::regclass")
  echo "bulk check, rows on the last branch of each: update read ahead=$(on "update_read_$reps" "select sum(v) from t") volatile=$(on "update_unread_$reps" "select sum(v) from t") upsert=$(on "upsert_shown_$reps" "select sum(v) from t") new=$(on "upsert_new_$reps" "select sum(v) from t") expected=$expected; delete=$(on "delete_$reps" "select count(*) from t where owner = '$reader'") expected=$((rows / 2 - expected)); rows kept for the $((reps * 6)) branches=$(q -c "select count(*) from $layer")"
}

[ $((reps * 12 + 4)) -le 60 ] || { echo "REPS is at most 4" >&2; exit 2; }
[ $((rows / 100)) -gt $((single * (reps + 1))) ] || { echo "ROWS is at least $((100 * single * (reps + 1) + 100))" >&2; exit 2; }
for shape in plain expression; do
  for role in reader owner; do
    fill
    echo "bench policies rows=$rows half of them hidden, reps=$reps, statements of one row=$single, median of each run, unique index on an expression=$([ "$shape" = plain ] && echo no || echo yes), role=$([ "$role" = reader ] && echo "one that the policy applies to" || echo "a superuser, to whom no policy applies") server=$(q -c 'show server_version')"
    cells
  done
done
dropdb "$db"
psql -X -q -d postgres -c "drop role $reader"
rm -rf "$w"
