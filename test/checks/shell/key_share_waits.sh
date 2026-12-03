#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_key_share_waits" -c "CREATE DATABASE rb_key_share_waits" >/dev/null
export PGDATABASE=rb_key_share_waits
q() { psql -X -q -At -F' ' -v VERBOSITY=sqlstate "$@" 2>&1; }
status=0
check() {
  if [ -n "$3" ] && [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi
}

q -c "CREATE EXTENSION pg_rowbranch" >/dev/null
for t in shop twin; do
  q -c "CREATE TABLE $t (id int PRIMARY KEY, qty int, note text)" -c "INSERT INTO $t SELECT k, 5, 'n' FROM generate_series(1, 900) k" >/dev/null
done
q -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.create_branch('f')" \
  -c "SET rowbranch.branch = 'f'" -c "UPDATE shop SET qty = qty WHERE id > 600" >/dev/null
check "shop is enabled and f has rows of its own" "$(q -c "SELECT count(*) FROM rowbranch.enabled" -c "SET rowbranch.branch = 'f'" \
  -c "SELECT count(*) FROM shop WHERE id > 600" | tr '\n' ' ')" "1 300 "

parked() {
  local tag=$1 n
  for n in $(seq 200); do
    [ "$(q -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = '$tag' AND query LIKE 'SELECT pg_sleep%'")" = 1 ] && return
  done
}

still_open() {
  echo "SELECT CASE WHEN count(*) > 0 THEN 'early' ELSE 'late' END FROM pg_stat_activity WHERE application_name = '$1' AND xact_start IS NOT NULL"
}

race() {
  local branch=$1 first=$2 second=$3 key=$4 t=$5 out
  q -c "SET application_name = 'rb_first'" -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "${first//\{t\}/$t}" \
    -c "SELECT pg_sleep(1.5)" -c "COMMIT" >/dev/null &
  parked rb_first
  out=$(q -c "SET rowbranch.branch = '$branch'" -c "SET lock_timeout = '10s'" -c "${second//\{t\}/$t}" -c "$(still_open rb_first)" | tr '\n' ' ')
  wait
  echo "$out| $(q -c "SET rowbranch.branch = '$branch'" -c "SELECT id || ' ' || qty || note FROM $t WHERE id = $key")"
}

carried() {
  local branch=$1 key=$2 t=$3 middle out
  q -c "SET application_name = 'rb_keeper'" -c "SET rowbranch.branch = '$branch'" -c "BEGIN" \
    -c "SELECT id FROM $t WHERE id = $key FOR KEY SHARE" -c "SELECT pg_sleep(3)" -c "COMMIT" >/dev/null &
  parked rb_keeper
  middle=$(q -c "SET rowbranch.branch = '$branch'" -c "UPDATE $t SET qty = qty + 1 WHERE id = $key RETURNING qty" -c "$(still_open rb_keeper)" | tr '\n' ' ')
  out=$(q -c "SET rowbranch.branch = '$branch'" -c "SET lock_timeout = '10s'" -c "DELETE FROM $t WHERE id = $key RETURNING id" \
    -c "$(still_open rb_keeper)" | tr '\n' ' ')
  wait
  echo "$middle| $out"
}

key=0
compare() {
  local first=$1 second=$2 skip=${3:-} base branch kind k
  key=$((key + 1))
  for group in "main 0 a row of main" "f 300 a row f inherits" "f 600 a row f wrote"; do
    read -r branch base kind <<<"$group"
    [ "$kind" = "$skip" ] && continue
    k=$((base + key))
    check "$kind: first ${first//\{k\}/$k}, then ${second//\{k\}/$k}" \
      "$(race "$branch" "${first//\{k\}/$k}" "${second//\{k\}/$k}" "$k" shop)" "$(race main "${first//\{k\}/$k}" "${second//\{k\}/$k}" "$k" twin)"
  done
}

update="UPDATE {t} SET qty = qty + 2 WHERE id = {k}"
for second in "FOR KEY SHARE" "FOR KEY SHARE SKIP LOCKED" "FOR KEY SHARE NOWAIT" "FOR SHARE NOWAIT" "FOR NO KEY UPDATE NOWAIT" "FOR UPDATE"; do
  compare "$update" "SELECT id, qty FROM {t} WHERE id = {k} $second"
done
for first in "DELETE FROM {t} WHERE id = {k}" "UPDATE {t} SET id = id + 5000 WHERE id = {k}"; do
  for second in "FOR KEY SHARE" "FOR KEY SHARE SKIP LOCKED" "FOR KEY SHARE NOWAIT" "FOR SHARE"; do
    compare "$first" "SELECT id, qty FROM {t} WHERE id = {k} $second"
  done
done
for first in "FOR KEY SHARE" "FOR SHARE" "FOR NO KEY UPDATE" "FOR UPDATE"; do
  for second in "FOR KEY SHARE" "FOR SHARE" "FOR NO KEY UPDATE" "FOR UPDATE"; do
    skip=
    [ "$first $second" = "FOR SHARE FOR SHARE" ] && skip="a row f inherits"
    compare "SELECT id FROM {t} WHERE id = {k} $first" "SELECT id, qty FROM {t} WHERE id = {k} $second NOWAIT" "$skip"
  done
  for second in "UPDATE {t} SET qty = qty + 1 WHERE id = {k} RETURNING qty" "DELETE FROM {t} WHERE id = {k} RETURNING id" \
                "UPDATE {t} SET id = id + 5000 WHERE id = {k} RETURNING id"; do
    compare "SELECT id FROM {t} WHERE id = {k} $first" "$second"
  done
done
keeper="SELECT id FROM {t} WHERE id = {k} FOR KEY SHARE"
compare "$keeper" "WITH d AS (DELETE FROM {t} WHERE id = {k} RETURNING id) SELECT id FROM d"
compare "$keeper" "WITH d AS (UPDATE {t} SET id = id + 7000 WHERE id = {k} RETURNING id) SELECT id FROM d"
compare "$keeper" "WITH d AS (UPDATE {t} SET qty = qty + 1 WHERE id = {k} RETURNING qty) SELECT qty FROM d"
compare "$keeper" "DELETE FROM {t} WHERE id = {k} RETURNING WITH (OLD AS o) o.id"
compare "$keeper" "MERGE INTO {t} USING (SELECT {k} AS id) s ON {t}.id = s.id WHEN MATCHED THEN DELETE"
compare "$keeper" "MERGE INTO {t} USING (SELECT {k} AS id) s ON {t}.id = s.id WHEN MATCHED AND false THEN UPDATE SET qty = 0 WHEN MATCHED THEN DELETE"

for group in "main 290 a row of main" "f 590 a row f inherits" "f 890 a row f wrote"; do
  read -r branch k kind <<<"$group"
  check "$kind: FOR KEY SHARE, another session's update commits, a third session's DELETE" "$(carried "$branch" "$k" shop)" "$(carried main "$k" twin)"
done
exit $status
