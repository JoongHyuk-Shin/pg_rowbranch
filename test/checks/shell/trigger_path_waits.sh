#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/trigger_path_waits_$$
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\nmax_connections = 40\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
trap 'pg_ctl -D $D -m fast stop >/dev/null' EXIT
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
OUT=$D.out
mkdir -p $OUT

TABLE="CREATE TABLE %s (id int PRIMARY KEY, qty int, note text);
INSERT INTO %s SELECT k, 5, 'n' FROM generate_series(100, 399) k;
CREATE VIEW %s_view AS SELECT id, qty, note FROM %s;"
$P -c "CREATE EXTENSION pg_rowbranch; $(printf "$TABLE" shop shop shop shop) $(printf "$TABLE" twin twin twin twin)
       SELECT rowbranch.enable('shop'); SELECT rowbranch.create_branch('f');" >/dev/null || exit 1
$P -c "SET rowbranch.branch = 'f'; UPDATE shop SET qty = qty WHERE id >= 300;" >/dev/null || exit 1
[ "$($P -c "SELECT count(*) FROM rowbranch.enabled")" = 1 ] || { echo "FAIL setup: shop is not enabled"; exit 1; }

checks=0
failed=0
refused=0

race() {
  local file=$1 branch=$2 first=$3 ending=$4 second=$5 read=$6 name=$7
  $P -c "SET rowbranch.branch = '$branch'; BEGIN; $first;
         DO \$\$ BEGIN FOR i IN 1..60 LOOP
           PERFORM pg_stat_clear_snapshot();
           EXIT WHEN EXISTS (SELECT 1 FROM pg_stat_activity WHERE application_name = '$name' AND wait_event_type = 'Lock');
           PERFORM pg_sleep(0.05); END LOOP; END \$\$;
         SELECT pg_stat_clear_snapshot();
         SELECT 'waited=' || count(*) FROM pg_stat_activity WHERE application_name = '$name' AND wait_event_type = 'Lock';
         $ending;" > $file.first 2>&1 &
  local holder=$!
  sleep 0.2
  PGAPPNAME=$name $P -c "\set VERBOSITY sqlstate" -c "SET rowbranch.branch = '$branch'" -c "$second" > $file.second 2>&1
  wait $holder
  {
    grep -o 'waited=[0-9]*' $file.first
    grep -o 'ERROR: *[0-9A-Z]*' $file.second | tr -s ' ' || true
    grep -v 'ERROR' $file.second | sort
    echo "after:"
    $P -c "SET rowbranch.branch = '$branch'; $read" 2>&1
  } > $file
}

compare() {
  local label=$1 branch=$2 key=$3 first=$4 ending=$5 second=$6 may_refuse=$7
  local n=$checks
  local read="SELECT id, qty, note FROM {t} WHERE id = {k};"
  local sub_t="s/{t}/shop/g; s/{k}/$key/g"
  local sub_p="s/{t}/twin/g; s/{k}/$key/g"
  race $OUT/$n.p main "$(sed "$sub_p" <<< "$first")" "$ending" "$(sed "$sub_p" <<< "$second")" "$(sed "$sub_p" <<< "$read")" "p$n" &
  local pp=$!
  race $OUT/$n.e $branch "$(sed "$sub_t" <<< "$first")" "$ending" "$(sed "$sub_t" <<< "$second")" "$(sed "$sub_t" <<< "$read")" "e$n"
  wait $pp
  checks=$((checks + 1))
  if [ ! -s $OUT/$n.p ] || grep -q 'could not connect\|FATAL' $OUT/$n.p; then
    failed=$((failed + 1))
    echo "FAIL $label on $branch, key $key: the plain table's run failed: $(tr '\n' ' ' < $OUT/$n.p)"
  elif cmp -s $OUT/$n.p $OUT/$n.e; then
    [ "${VERBOSE:-0}" = 1 ] && echo "ok $label on $branch, key $key: $(tr '\n' ' ' < $OUT/$n.e)"
  elif [ "$may_refuse" = 1 ] && [ "$(cat $OUT/$n.e)" = "$(printf 'waited=1\nERROR: 40001\nafter:\n%s|7|nA' $key)" ]; then
    refused=$((refused + 1))
    [ "${VERBOSE:-0}" = 1 ] && echo "refused $label on $branch, key $key"
  else
    failed=$((failed + 1))
    echo "FAIL $label on $branch, key $key: $(sed "$sub_t" <<< "$second")"
    echo "  plain:   $(tr '\n' ' ' < $OUT/$n.p)"
    echo "  enabled: $(tr '\n' ' ' < $OUT/$n.e)"
  fi
}

CHANGE="UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k}"
LOCK="SELECT id FROM {t} WHERE id = {k} FOR UPDATE"
NOTHING="SELECT 1"
STATEMENTS=(
  "with_update|WITH u AS (UPDATE {t} SET qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note) SELECT * FROM u"
  "with_delete|WITH d AS (DELETE FROM {t} WHERE id = {k} AND qty = 5 RETURNING id) SELECT count(*) FROM d"
  "merge_two|MERGE INTO {t} t USING (VALUES ({k}, 3)) v(id, m) ON t.id = v.id WHEN MATCHED THEN UPDATE SET qty = t.qty * v.m, note = t.note || 'B' WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.m, 'new')"
  "returning_old_new|UPDATE {t} SET qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING WITH (OLD AS o, NEW AS n) o.qty, n.qty"
  "view_update|UPDATE {t}_view SET qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty"
  "view_delete|DELETE FROM {t}_view WHERE id = {k} AND qty = 5 RETURNING id"
)
FIRSTS=(
  "changed|COMMIT|1|$CHANGE"
  "rolled_back|ROLLBACK|0|$CHANGE"
  "locked|COMMIT|0|$LOCK"
  "no_wait|COMMIT|0|$NOTHING"
)

n=0
for first_item in "${FIRSTS[@]}"; do
  IFS='|' read -r kind ending may_refuse first <<< "$first_item"
  for item in "${STATEMENTS[@]}"; do
    IFS='|' read -r label second <<< "$item"
    if grep -Eq "^(${ONLY:-.*})$" <<< "$label"; then
      compare "$label after $kind" main $((100 + n)) "$first" "$ending" "$second" "$may_refuse"
      compare "$label after $kind" f $((200 + n)) "$first" "$ending" "$second" "$may_refuse"
      compare "$label after $kind" f $((300 + n)) "$first" "$ending" "$second" "$may_refuse"
    fi
    n=$((n + 1))
  done
done

NEW_KEY="INSERT INTO {t} VALUES ({k}, 7, 'nA')"
INSERT="INSERT INTO {t} VALUES ({k}, 3, 'new') RETURNING id, qty, note"
if grep -Eq "^(${ONLY:-.*})$" <<< "insert"; then
  compare "insert after a committed insert of the key" main 1001 "$NEW_KEY" COMMIT "$INSERT" 0
  compare "insert after a committed insert of the key" f 1002 "$NEW_KEY" COMMIT "$INSERT" 0
  compare "insert after a rolled back insert of the key" main 1003 "$NEW_KEY" ROLLBACK "$INSERT" 0
  compare "insert after a rolled back insert of the key" f 1004 "$NEW_KEY" ROLLBACK "$INSERT" 0
fi

during() {
  local file=$1 branch=$2 key=$3 table=$4
  $P -c "SET rowbranch.branch = '$branch'; BEGIN; DELETE FROM $table WHERE id = $key; SELECT pg_sleep(0.6); COMMIT;" > $file.first 2>&1 &
  local holder=$!
  sleep 0.2
  $P -c "\set VERBOSITY sqlstate" -c "SET rowbranch.branch = '$branch'" \
     -c "INSERT INTO $table SELECT $key, 3, 'new' FROM pg_sleep(1.2) RETURNING id, qty, note" > $file.second 2>&1
  wait $holder
  {
    grep -o 'ERROR: *[0-9A-Z]*' $file.second | tr -s ' ' || true
    grep -v 'ERROR' $file.second | sort
    echo "after:"
    $P -c "SET rowbranch.branch = '$branch'; SELECT id, qty, note FROM $table WHERE id = $key" 2>&1
  } > $file
}

if grep -Eq "^(${ONLY:-.*})$" <<< "insert_during_delete"; then
  for item in main:150 f:250 f:350; do
    branch=${item%%:*}
    key=${item##*:}
    n=$checks
    during $OUT/$n.p main $key twin &
    pp=$!
    during $OUT/$n.e $branch $key shop
    wait $pp
    checks=$((checks + 1))
    if [ "$(cat $OUT/$n.p)" != "$(printf '%s|3|new\nafter:\n%s|3|new' $key $key)" ] || ! cmp -s $OUT/$n.p $OUT/$n.e; then
      failed=$((failed + 1))
      echo "FAIL insert of key $key on $branch while another session deletes it and commits during the statement"
      echo "  plain:   $(tr '\n' ' ' < $OUT/$n.p)"
      echo "  enabled: $(tr '\n' ' ' < $OUT/$n.e)"
    fi
  done
fi

echo "trigger_path_waits: $((checks - failed)) of $checks checks pass ($refused of them refused with 40001 where a plain table reads the row again)"
[ $failed -eq 0 ]
