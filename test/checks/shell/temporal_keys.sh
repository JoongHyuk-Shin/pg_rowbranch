#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null || exit 1
D=.burn/temporal_keys_$$
initdb -D $D -A trust -U postgres --no-sync >/dev/null || exit 1
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || { tail -3 $D.log; exit 1; }
P="psql -X -q -A -t -v VERBOSITY=sqlstate -h 127.0.0.1 -p $PGPORT -U postgres"
failures=0
check() {
  if [ "$2" == "$3" ]; then echo "ok   $1"; else failures=$((failures + 1)); echo "FAIL $1: expected [$3], got [$2]"; fi
}
run() { $P -d "$1" -c "SET rowbranch.branch = '$2'" -c "$3" 2>&1; }
compare() {
  local db=$1 branch=$2 sql=$3 plain enabled twin=twin
  if [ "$branch" == f ]; then twin=fork; fi
  plain=$(run "$db" main "${sql//\{t\}/$twin}"; echo "rows: $(run "$db" main "SELECT count(*) FROM $twin;")")
  enabled=$(run "$db" "$branch" "${sql//\{t\}/shop}"; echo "rows: $(run "$db" "$branch" "SELECT count(*) FROM shop;")")
  if [[ "$plain" != *"rows: "[0-9]* ]]; then
    failures=$((failures + 1)); echo "FAIL $db on $branch: $sql: the plain table gave [$plain]"; return
  fi
  check "$db on $branch: $sql" "$enabled" "$plain"
}
catalog="SELECT c.relkind, n.nspname, (SELECT string_agg(a.attname || ' ' || a.attnotnull, ', ' ORDER BY a.attnum) FROM pg_attribute a
   WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped),
  (SELECT string_agg(k.contype || ' ' || replace(k.conname, '{t}', 'T') || ' ' || pg_get_constraintdef(k.oid), '; ' ORDER BY k.conname)
     FROM pg_constraint k WHERE k.conrelid = c.oid)
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.oid = '{t}'::regclass;"
statements=(
  "INSERT INTO {t} VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x');"
  "INSERT INTO {t} VALUES (4, '[1,2)', '[2026-02-01,2026-03-01)', 'c');"
  "UPDATE {t} SET during = '[2026-01-10,2026-02-10)' WHERE who = 'b';"
  "UPDATE {t} SET during = '[2026-01-20,2026-02-20)' WHERE who = 'a';"
  "INSERT INTO {t} VALUES (5, '[1,2)', '[2026-02-10,2026-03-05)', 'e') ON CONFLICT DO NOTHING;"
  "INSERT INTO {t} VALUES (7, '[1,2)', 'empty', 'm');"
  "INSERT INTO {t} VALUES (8, '[3,4)', NULL, 'n');"
  "UPDATE {t} SET room = '[2,3)' WHERE who = 'a';"
  "SELECT id, room, during, who FROM {t} ORDER BY id;"
)

multi_rows="INSERT INTO {t} VALUES (1, '[1,2)', '{[2026-01-01,2026-02-01)}', 'a'), (2, '[2,3)', '{[2026-01-01,2026-02-01)}', 'b');"
rows="INSERT INTO {t} VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-01,2026-02-01)', 'b');"
shapes=(
  "CREATE TABLE {t} (id int, room int4range, during daterange, who text, PRIMARY KEY (room, during WITHOUT OVERLAPS)); $rows"
  "CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during daterange, who text, UNIQUE (room, during WITHOUT OVERLAPS)); $rows"
  "CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during datemultirange, who text, CONSTRAINT {t}_k UNIQUE (room, during WITHOUT OVERLAPS) DEFERRABLE); $multi_rows"
)
for i in "${!shapes[@]}"; do
  db=shape$i
  setup=${shapes[$i]}
  $P -d postgres -c "CREATE DATABASE $db" >/dev/null
  $P -d $db -v ON_ERROR_STOP=1 -c "CREATE EXTENSION pg_rowbranch" -c "${setup//\{t\}/shop}" -c "${setup//\{t\}/twin}" >/dev/null || exit 1
  before=$(run $db main "${catalog//\{t\}/shop}")
  check "$db: enable() of a table with a key WITHOUT OVERLAPS" "$(run $db main "SELECT rowbranch.enable('shop');")" "ERROR:  RB400"
  check "$db: the refused table is as it was" "$(run $db main "${catalog//\{t\}/shop}")" "$before"
  check "$db: the refused table is as its twin" "$(run $db main "${catalog//\{t\}/shop}")" "$(run $db main "${catalog//\{t\}/twin}")"
  check "$db: nothing is enabled" "$(run $db main "SELECT count(*) FROM rowbranch.enabled;")" "0"
  for statement in "${statements[@]}"; do
    if [[ "$setup" == *datemultirange* ]]; then statement=$(echo "$statement" | sed -E "s/'(\[2026[^']*)'/'{\1}'/g; s/'empty'/'{}'/"); fi
    compare $db main "$statement"
  done
done

if [ "$($P -d postgres -c "SELECT count(*) FROM pg_available_extensions WHERE name = 'btree_gist';")" == 1 ]; then
  $P -d postgres -c "CREATE DATABASE scalar" >/dev/null
  $P -d scalar -v ON_ERROR_STOP=1 -c "CREATE EXTENSION pg_rowbranch" -c "CREATE EXTENSION btree_gist" \
    -c "CREATE TABLE shop (id int, during daterange, who text, PRIMARY KEY (id, during WITHOUT OVERLAPS))" \
    -c "CREATE TABLE twin (id int, during daterange, who text, PRIMARY KEY (id, during WITHOUT OVERLAPS))" \
    -c "CREATE TABLE plainkey (id int PRIMARY KEY, during daterange, who text)" -c "SELECT rowbranch.enable('plainkey')" >/dev/null || exit 1
  check "scalar: enable() of a table with a primary key WITHOUT OVERLAPS on an int column" "$(run scalar main "SELECT rowbranch.enable('shop');")" "ERROR:  RB400"
  check "scalar: ADD CONSTRAINT UNIQUE (id, during WITHOUT OVERLAPS) on an enabled table" \
    "$(run scalar main "ALTER TABLE plainkey ADD CONSTRAINT plainkey_k UNIQUE (id, during WITHOUT OVERLAPS);")" "ERROR:  0A000"
  compare scalar main "INSERT INTO {t} VALUES (1, '[2026-01-01,2026-02-01)', 'a'), (1, '[2026-01-15,2026-03-01)', 'b');"
else
  echo "skip btree_gist is not installed: a key WITHOUT OVERLAPS with an int column was not run"
fi

$P -d postgres -c "CREATE DATABASE later" >/dev/null
setup="CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during daterange, who text); $rows"
$P -d later -v ON_ERROR_STOP=1 -c "CREATE EXTENSION pg_rowbranch" -c "${setup//\{t\}/shop}" -c "${setup//\{t\}/twin}" -c "${setup//\{t\}/fork}" \
  -c "CREATE TABLE period (id int, room int4range, during daterange, PRIMARY KEY (room, during WITHOUT OVERLAPS))" \
  -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.create_branch('f')" >/dev/null || exit 1
data=$(run later main "SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'shop'::regclass;")
check "later: shop is enabled" "$(run later main "SELECT count(*) FROM rowbranch.enabled;")" "1"
for branch in main f; do
  check "later on $branch: ADD CONSTRAINT UNIQUE WITHOUT OVERLAPS" \
    "$(run later $branch "ALTER TABLE shop ADD CONSTRAINT shop_k UNIQUE (room, during WITHOUT OVERLAPS);")" "ERROR:  0A000"
  check "later on $branch: ADD PRIMARY KEY WITHOUT OVERLAPS" \
    "$(run later $branch "ALTER TABLE shop ADD PRIMARY KEY (room, during WITHOUT OVERLAPS);")" "ERROR:  0A000"
  check "later on $branch: ADD COLUMN and ADD CONSTRAINT UNIQUE WITHOUT OVERLAPS in one statement" \
    "$(run later $branch "ALTER TABLE shop ADD COLUMN z int, ADD CONSTRAINT shop_k UNIQUE (room, during WITHOUT OVERLAPS);")" "ERROR:  0A000"
  check "later on $branch: ADD CONSTRAINT UNIQUE WITHOUT OVERLAPS DEFERRABLE" \
    "$(run later $branch "ALTER TABLE shop ADD CONSTRAINT shop_k UNIQUE (room, during WITHOUT OVERLAPS) DEFERRABLE;")" "ERROR:  0A000"
done
check "later: ADD CONSTRAINT WITHOUT OVERLAPS on the storage table" \
  "$(run later main "ALTER TABLE $data ADD CONSTRAINT data_k UNIQUE (room, during WITHOUT OVERLAPS);")" "ERROR:  0A000"
check "later: ADD CONSTRAINT WITHOUT OVERLAPS on the storage table from a DO block" \
  "$(run later main "DO \$\$ BEGIN EXECUTE 'ALTER TABLE $data ADD CONSTRAINT data_k UNIQUE (room, during WITHOUT OVERLAPS)'; END \$\$;")" "ERROR:  0A000"
check "later: no key WITHOUT OVERLAPS on the storage table" \
  "$(run later main "SELECT count(*) FROM pg_constraint WHERE conperiod AND conrelid IN ('$data'::regclass, 'shop'::regclass);")" "0"
for branch in main f; do
  compare later $branch "INSERT INTO {t} VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x');"
  compare later $branch "SELECT id, room, during, who FROM {t} ORDER BY id;"
done
run later main "SELECT rowbranch.drop_branch('f');" >/dev/null
check "later: enable() of the plain table with a primary key WITHOUT OVERLAPS beside an enabled table" \
  "$(run later main "SELECT rowbranch.enable('period');")" "ERROR:  RB400"

$P -d postgres -c "CREATE DATABASE copy1" -c "CREATE DATABASE copy2" >/dev/null
pg_dump -h 127.0.0.1 -p $PGPORT -U postgres -d later > $D.dump 2>$D.dump.err || { cat $D.dump.err; exit 1; }
restored=$($P -d copy1 -v ON_ERROR_STOP=1 -f $D.dump 2>&1 >/dev/null)
check "pg_dump of the enabled table and the plain table with a key WITHOUT OVERLAPS restores" "$restored" ""
check "copy1: shop is enabled and period is plain" \
  "$(run copy1 main "SELECT (SELECT string_agg(user_rel::text, ',') FROM rowbranch.enabled), (SELECT relkind FROM pg_class WHERE oid = 'period'::regclass);")" "shop|r"
check "copy1: the key WITHOUT OVERLAPS of period holds" \
  "$(run copy1 main "INSERT INTO period VALUES (1, '[1,2)', '[2026-01-01,2026-03-01)'), (2, '[1,2)', '[2026-02-01,2026-04-01)');")" "ERROR:  23P01"
printf 'ALTER TABLE ONLY %s ADD CONSTRAINT data_k UNIQUE (room, during WITHOUT OVERLAPS);\n' "$data" > $D.extra
restored=$(cat $D.dump $D.extra | $P -d copy2 -v ON_ERROR_STOP=1 -f - 2>&1 >/dev/null)
check "a dump that adds a key WITHOUT OVERLAPS to the storage table of an enabled table" "${restored##*ERROR:  }" "0A000"
check "copy2: no key WITHOUT OVERLAPS on the storage table" \
  "$(run copy2 main "SELECT count(*) FROM pg_constraint WHERE conperiod AND conrelid = '$data'::regclass;")" "0"

pg_ctl -D $D -m immediate stop >/dev/null
echo "$failures failures"
[ $failures -eq 0 ]
