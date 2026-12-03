#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/policy_waits_$$
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\nmax_connections = 40\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
trap 'pg_ctl -D $D -m fast stop >/dev/null' EXIT
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
OUT=$D.out
mkdir -p $OUT

TABLE="CREATE TABLE %s (id int PRIMARY KEY, pid int, note text);
INSERT INTO %s SELECT k * 100 + n, 5, 'n' FROM generate_series(7, 8) k, generate_series(0, 49) n;
ALTER TABLE %s ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE, DELETE ON %s TO bob;"
setup="CREATE EXTENSION pg_rowbranch; CREATE ROLE bob; GRANT CREATE ON SCHEMA public TO bob;
CREATE TABLE grants (pid int); INSERT INTO grants VALUES (5), (7); GRANT SELECT ON grants TO bob;
CREATE TABLE grants_b (id int PRIMARY KEY, pid int); INSERT INTO grants_b VALUES (5, 5), (7, 7); GRANT SELECT ON grants_b TO bob;
SELECT rowbranch.enable('grants_b');"
for t in shop twin shop_q twin_q shop_e twin_e; do
  setup="$setup $(printf "$TABLE" $t $t $t $t)"
done
for t in shop_g twin_g; do
  setup="$setup CREATE TABLE $t (id int PRIMARY KEY, pid int, note text, twice int GENERATED ALWAYS AS (pid * 2) VIRTUAL);
    $(printf "$TABLE" $t $t $t $t | tail -n +2)
    CREATE POLICY ${t}_p ON $t USING (twice < 40) WITH CHECK (pid < 10);"
done
for t in shop_h twin_h; do
  setup="$setup CREATE TABLE $t (id int PRIMARY KEY, pid int, note text, secret int DEFAULT 5);
    $(printf "$TABLE" $t $t $t $t | tail -n +2)
    CREATE POLICY ${t}_p ON $t USING (secret < 20) WITH CHECK (pid < 10);"
done
setup="$setup
CREATE POLICY shop_p ON shop USING (pid < 20) WITH CHECK (pid < 10);
CREATE POLICY twin_p ON twin USING (pid < 20) WITH CHECK (pid < 10);
CREATE POLICY shop_q_p ON shop_q USING (EXISTS (SELECT 1 FROM grants g WHERE g.pid = shop_q.pid)) WITH CHECK (pid < 10);
CREATE POLICY twin_q_p ON twin_q USING (EXISTS (SELECT 1 FROM grants g WHERE g.pid = twin_q.pid)) WITH CHECK (pid < 10);
CREATE POLICY shop_e_p ON shop_e USING (pid IN (SELECT pid FROM grants_b)) WITH CHECK (pid < 10);
CREATE POLICY twin_e_p ON twin_e USING (pid IN (SELECT pid FROM grants_b)) WITH CHECK (pid < 10);
SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'shop_q', 'shop_e', 'shop_g', 'shop_h']::regclass[]) t;
REVOKE SELECT, UPDATE ON shop_h, twin_h FROM bob;
GRANT SELECT (id, pid, note), UPDATE (pid, note) ON shop_h, twin_h TO bob;
SELECT rowbranch.create_branch('f');
SET ROLE bob;
CREATE VIEW shop_v WITH (security_barrier) AS SELECT id, pid, note FROM shop WHERE note IS NOT NULL;
CREATE VIEW twin_v WITH (security_barrier) AS SELECT id, pid, note FROM twin WHERE note IS NOT NULL;
RESET ROLE;"
$P -c "$setup" >/dev/null || exit 1
for t in shop shop_q shop_e shop_g shop_h; do
  $P -c "SET rowbranch.branch = 'f'; INSERT INTO $t SELECT 900 + n, 5, 'n' FROM generate_series(0, 49) n;" >/dev/null || exit 1
done
for t in twin twin_q twin_e twin_g twin_h; do
  $P -c "INSERT INTO $t SELECT 900 + n, 5, 'n' FROM generate_series(0, 49) n;" >/dev/null || exit 1
done

checks=0
failed=0

race() {
  local file=$1 branch=$2 first=$3 second=$4 read=$5 name=$6
  $P -c "SET rowbranch.branch = '$branch'; BEGIN; $first;
         DO \$\$ BEGIN FOR i IN 1..60 LOOP
           PERFORM pg_stat_clear_snapshot();
           EXIT WHEN EXISTS (SELECT 1 FROM pg_stat_activity WHERE application_name = '$name' AND wait_event_type = 'Lock');
           PERFORM pg_sleep(0.05); END LOOP; END \$\$;
         SELECT pg_stat_clear_snapshot();
         SELECT 'waited=' || count(*) FROM pg_stat_activity WHERE application_name = '$name' AND wait_event_type = 'Lock';
         COMMIT;" > $file.first 2>&1 &
  local holder=$!
  sleep 0.2
  PGAPPNAME=$name $P -c "\set VERBOSITY sqlstate" -c "SET rowbranch.branch = '$branch'" -c "SET ROLE bob" -c "$second" > $file.second 2>&1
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
  local label=$1 table=$2 plain=$3 branch=$4 key=$5 first=$6 second=$7 read=$8
  local n=$checks
  local sub_t="s/{t}/$table/g; s/{k}/$key/g; s/{k1000}/$((key + 1000))/g"
  local sub_p="s/{t}/$plain/g; s/{k}/$key/g; s/{k1000}/$((key + 1000))/g"
  race $OUT/$n.p main "$(sed "$sub_p" <<< "$first")" "$(sed "$sub_p" <<< "$second")" "$(sed "$sub_p" <<< "$read")" "p$n" &
  local pp=$!
  race $OUT/$n.e $branch "$(sed "$sub_t" <<< "$first")" "$(sed "$sub_t" <<< "$second")" "$(sed "$sub_t" <<< "$read")" "e$n"
  wait $pp
  checks=$((checks + 1))
  if ! cmp -s $OUT/$n.p $OUT/$n.e; then
    failed=$((failed + 1))
    echo "FAIL $label on $branch, key $key: $(sed "$sub_t" <<< "$second")"
    echo "  plain:   $(tr '\n' ' ' < $OUT/$n.p)"
    echo "  enabled: $(tr '\n' ' ' < $OUT/$n.e)"
  elif [ "${VERBOSE:-0}" = 1 ]; then
    echo "ok $label on $branch, key $key: $(tr '\n' ' ' < $OUT/$n.e)"
  fi
}

HIDE="UPDATE {t} SET pid = 25 WHERE id = {k}"
KEEP="UPDATE {t} SET pid = 7, note = 'A' WHERE id = {k}"
GONE="DELETE FROM {t} WHERE id = {k}"
READ="SELECT id, pid, note FROM {t} WHERE id IN ({k}, {k1000}) ORDER BY id;"
CASES=(
  "delete|$HIDE|DELETE FROM {t} WHERE id = {k} RETURNING id, pid, note"
  "update|$HIDE|UPDATE {t} SET note = 'bob' WHERE id = {k} RETURNING id, pid, note"
  "update_checked|$HIDE|UPDATE {t} SET pid = 5 WHERE id = {k} RETURNING id, pid, note"
  "update_kept|$KEEP|UPDATE {t} SET note = note || 'B' WHERE id = {k} RETURNING id, pid, note"
  "update_gone|$GONE|UPDATE {t} SET note = 'bob' WHERE id = {k} RETURNING id, pid, note"
  "for_update|$HIDE|SELECT id, pid, note FROM {t} WHERE id = {k} FOR UPDATE"
  "for_share|$HIDE|SELECT id, pid, note FROM {t} WHERE id = {k} FOR SHARE"
  "for_update_kept|$KEEP|SELECT id, pid, note FROM {t} WHERE id = {k} FOR UPDATE"
  "key_update|$HIDE|UPDATE {t} SET id = id + 1000 WHERE id = {k} RETURNING id, pid, note"
  "key_update_kept|$KEEP|UPDATE {t} SET id = id + 1000 WHERE id = {k} RETURNING id, pid, note"
  "update_from|$HIDE|UPDATE {t} SET note = 'bob' FROM (VALUES ({k})) v(id) WHERE {t}.id = v.id RETURNING {t}.id, {t}.pid, {t}.note"
  "delete_using|$HIDE|DELETE FROM {t} USING (VALUES ({k})) v(id) WHERE {t}.id = v.id RETURNING {t}.id, {t}.pid"
  "merge_update|$HIDE|MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET note = 'bob'"
  "merge_delete|$HIDE|MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN DELETE"
  "merge_kept|$KEEP|MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET note = {t}.note || 'B' RETURNING {t}.id, {t}.pid, {t}.note"
  "upsert|$HIDE|INSERT INTO {t} VALUES ({k}, 5, 'up') ON CONFLICT (id) DO UPDATE SET note = 'bob' RETURNING id, pid, note"
  "upsert_kept|$KEEP|INSERT INTO {t} VALUES ({k}, 5, 'up') ON CONFLICT (id) DO UPDATE SET note = {t}.note || 'B' RETURNING id, pid, note"
)
HIDE_SECRET="UPDATE {t} SET secret = 25 WHERE id = {k}"
VIRTUAL_CASES=(
  "virtual_delete|$HIDE|DELETE FROM {t} WHERE id = {k} RETURNING id, pid, note"
  "virtual_update|$HIDE|UPDATE {t} SET note = 'bob' WHERE id = {k} RETURNING id, pid, note"
  "virtual_for_update|$HIDE|SELECT id, pid, note FROM {t} WHERE id = {k} FOR UPDATE"
  "virtual_for_update_kept|$KEEP|SELECT id, pid, note FROM {t} WHERE id = {k} FOR UPDATE"
  "virtual_merge|$HIDE|MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET note = 'bob'"
  "virtual_upsert|$HIDE|INSERT INTO {t} VALUES ({k}, 5, 'up') ON CONFLICT (id) DO UPDATE SET note = 'bob' RETURNING id, pid, note"
)
SECRET_CASES=(
  "secret_delete|$HIDE_SECRET|DELETE FROM {t} WHERE id = {k} RETURNING id, pid, note"
  "secret_update|$HIDE_SECRET|UPDATE {t} SET note = 'bob' WHERE id = {k} RETURNING id, pid, note"
  "secret_merge|$HIDE_SECRET|MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET note = 'bob'"
  "secret_upsert|$HIDE_SECRET|INSERT INTO {t} VALUES ({k}, 5, 'up') ON CONFLICT (id) DO UPDATE SET note = 'bob' RETURNING id, pid, note"
  "secret_for_update_kept|$KEEP|SELECT id, pid, note FROM {t} WHERE id = {k} FOR UPDATE"
)
SECRET_LOCKS=(
  "secret_for_update|$HIDE_SECRET|SELECT id, pid, note FROM {t} WHERE id = {k} FOR UPDATE"
)
TRIGGER_CASES=(
  "with_delete|$HIDE|WITH d AS (DELETE FROM {t} WHERE id = {k} RETURNING id, pid) SELECT * FROM d"
  "with_update|$HIDE|WITH u AS (UPDATE {t} SET note = 'bob' WHERE id = {k} RETURNING id, pid, note) SELECT * FROM u"
  "with_update_kept|$KEEP|WITH u AS (UPDATE {t} SET note = note || 'B' WHERE id = {k} RETURNING id, pid, note) SELECT * FROM u"
  "returning_old|$HIDE|UPDATE {t} SET note = 'bob' WHERE id = {k} RETURNING WITH (OLD AS o) o.id, o.pid"
  "delete_returning_old|$HIDE|DELETE FROM {t} WHERE id = {k} RETURNING WITH (OLD AS o) o.id, o.pid"
  "merge_two|$HIDE|MERGE INTO {t} USING (VALUES ({k})) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET note = 'bob' WHEN NOT MATCHED THEN INSERT VALUES (v.id, 5, 'new') RETURNING merge_action(), {t}.id, {t}.pid, {t}.note"
  "upsert_merge|$HIDE|INSERT INTO {t} VALUES ({k}, 5, 'up') ON CONFLICT (id) DO UPDATE SET (pid, note) = (SELECT 5, 'bob') RETURNING id, pid, note"
  "view_update|$HIDE|UPDATE {t}_v SET note = 'bob' WHERE id = {k} RETURNING id, pid, note"
  "view_delete|$HIDE|DELETE FROM {t}_v WHERE id = {k} RETURNING id, pid, note"
  "view_for_update|$HIDE|SELECT id, pid, note FROM {t}_v WHERE id = {k} FOR UPDATE"
  "view_update_kept|$KEEP|UPDATE {t}_v SET note = note || 'B' WHERE id = {k} RETURNING id, pid, note"
)

run_cases() {
  local table=$1 plain=$2 n=$3
  shift 3
  for item in "$@"; do
    IFS='|' read -r label first second <<< "$item"
    if ! grep -Eq "^(${ONLY:-.*})$" <<< "$label"; then
      n=$((n + 1))
      continue
    fi
    compare "$label" $table $plain main $((700 + n)) "$first" "$second" "$READ"
    compare "$label" $table $plain f $((800 + n)) "$first" "$second" "$READ"
    compare "$label" $table $plain f $((900 + n)) "$first" "$second" "$READ"
    n=$((n + 1))
  done
}

if [ "${TRIGGER_PATH:-0}" = 1 ]; then
  run_cases shop twin ${#CASES[@]} "${TRIGGER_CASES[@]}"
  run_cases shop_g twin_g ${#VIRTUAL_CASES[@]} "virtual_key_update|$HIDE|UPDATE {t} SET id = id + 1000 WHERE id = {k} RETURNING id, pid, note"
elif [ "${LOCKED_SECRET:-0}" = 1 ]; then
  run_cases shop_h twin_h ${#SECRET_CASES[@]} "${SECRET_LOCKS[@]}"
else
  run_cases shop twin 0 "${CASES[@]}"
  run_cases shop_q twin_q 0 "${CASES[@]}"
  run_cases shop_e twin_e 0 "${CASES[@]}"
  run_cases shop_g twin_g 0 "${VIRTUAL_CASES[@]}"
  run_cases shop_h twin_h 0 "${SECRET_CASES[@]}"
fi

echo "policy_waits: $((checks - failed)) of $checks checks pass"
[ $failed -eq 0 ]
