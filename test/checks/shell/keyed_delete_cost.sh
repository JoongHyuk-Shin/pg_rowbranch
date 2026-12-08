#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=tmp/keyed_delete_cost_$$
trap 'status=$?; pg_ctl -D $D -m immediate stop >/dev/null 2>&1; [ $status -eq 0 ] || cat $D.log; rm -rf $D $D.*' EXIT
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
q() { $P -v VERBOSITY=sqlstate "$@" 2>&1 </dev/null; }
failures=0
check() {
  if [ "$2" == "$3" ]; then
    echo "ok   $1"
  else
    failures=$((failures + 1))
    echo "FAIL $1: expected [$(echo "$3" | tr '\n' ' ')], got [$(echo "$2" | tr '\n' ' ')]"
  fi
}
finish() {
  exec 3>&- 2>/dev/null
  pg_ctl -D $D -m immediate stop >/dev/null 2>&1
  echo "$failures failures"
  [ $failures -eq 0 ]
  exit
}

twins="CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO {t} SELECT k, 'v' || k, k FROM generate_series(1, 200) k;
CREATE FUNCTION del_{t}(k int) RETURNS int LANGUAGE plpgsql AS \$f\$
DECLARE c int; BEGIN DELETE FROM {t} WHERE id = k; GET DIAGNOSTICS c = ROW_COUNT; RETURN c; END \$f\$;
GRANT SELECT, INSERT, UPDATE, DELETE ON {t} TO rb_kd_clerk;"
setup=$(q -v ON_ERROR_STOP=1 -c "CREATE EXTENSION pg_rowbranch" -c "CREATE ROLE rb_kd_clerk" \
  -c "${twins//\{t\}/shop}" -c "${twins//\{t\}/shop_main}" -c "${twins//\{t\}/shop_f}" \
  -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.create_branch('f')" -c "SELECT count(*) FROM rowbranch.enabled")
if [ "$(echo "$setup" | tail -n 1)" != "1" ]; then
  echo "FAIL setup: $setup"
  failures=1
  finish
fi

mkfifo $D.in
$P -v VERBOSITY=sqlstate -c "SET application_name = 'keyed_delete_long'" -f - < $D.in > $D.out 2> $D.err &
exec 3> $D.in
echo 0 > $D.mark
long() {
  local tries=0 mark
  mark=$(($(cat $D.mark) + 1))
  echo $mark > $D.mark
  printf '%s\n\\echo @@%s\n' "$1" "$mark" >&3
  until grep -q "^@@$mark\$" $D.out || [ $tries -ge 600 ]; do
    tries=$((tries + 1))
    sleep 0.05
  done
  sed -n "/^@@$((mark - 1))\$/,/^@@$mark\$/p" $D.out | grep -v '^@@'
}
statement() { printf '%s;\n\\echo :ROW_COUNT :SQLSTATE' "$1"; }
change() {
  local label=$1 said=""
  shift
  for t in shop shop_main shop_f; do
    local args=()
    for sql in "$@"; do args+=(-c "${sql//\{t\}/$t}"); done
    said+=$(q "${args[@]}")
  done
  check "another session $label" "$said" ""
}
both() {
  local branch=$1 sql=$2 twin=shop_main
  [ "$branch" == "f" ] && twin=shop_f
  local enabled plain
  enabled=$(long "SET rowbranch.branch = '$branch';
$(statement "${sql//\{t\}/shop}")")
  plain=$(long "$(statement "${sql//\{t\}/$twin}")")
  check "$sql on $branch" "$enabled" "$plain"
  if [ $# -gt 2 ]; then
    check "$sql on $branch answers [$3] on the plain table" "$(echo $plain)" "$3"
  fi
}
rows() {
  local branch=$1 columns=$2 twin=shop_main
  [ "$branch" == "f" ] && twin=shop_f
  check "rows on $branch ($3)" "$(long "SET rowbranch.branch = '$branch';
SELECT string_agg(concat_ws(':', $columns), ' ' ORDER BY id) FROM shop;")" \
    "$(long "SELECT string_agg(concat_ws(':', $columns), ' ' ORDER BY id) FROM $twin;")"
}

long "SET ROLE rb_kd_clerk;
PREPARE d_shop(int) AS DELETE FROM shop WHERE id = \$1;
PREPARE d_shop_main(int) AS DELETE FROM shop_main WHERE id = \$1;
PREPARE d_shop_f(int) AS DELETE FROM shop_f WHERE id = \$1;" >/dev/null

both f "SELECT count(*) FROM {t} WHERE id > 100" "100 1 00000"
both f "UPDATE {t} SET val = 'f' || n WHERE id = 3" "1 00000"
both main "INSERT INTO {t} VALUES (201, 'new', 201)" "1 00000"
both f "DELETE FROM {t} WHERE id = 4" "1 00000"
for k in 5 6 7; do both main "DELETE FROM {t} WHERE id = $k" "1 00000"; done
both main "EXECUTE d_{t}(8)" "1 00000"
both main "SELECT del_{t}(9)" "1 1 00000"
both f "EXECUTE d_{t}(10)" "1 00000"
both f "SELECT del_{t}(11)" "1 1 00000"
both f "DELETE FROM {t} WHERE id = 12" "1 00000"
both f "DELETE FROM {t} WHERE id = 5" "1 00000"
both main "EXECUTE d_{t}(13)" "1 00000"
both main "SELECT del_{t}(14)" "1 1 00000"
both main "DELETE FROM {t} WHERE id = 3" "1 00000"
both main "DELETE FROM {t} WHERE id = 999" "0 00000"
both main "WITH d AS (DELETE FROM {t} WHERE id = 15 RETURNING id) DELETE FROM {t} WHERE id = 16" "1 00000"
both main "WITH a AS (INSERT INTO {t} VALUES (17, 'u', 0) ON CONFLICT (id) DO UPDATE SET n = {t}.n + 1 RETURNING id)
  INSERT INTO {t} VALUES (18, 'u', 0) ON CONFLICT (id) DO UPDATE SET n = {t}.n + 1" "1 00000"
rows main "id, val, n" "before another session changed anything"
rows f "id, val, n" "before another session changed anything"

change "adds a column" "ALTER TABLE {t} ADD COLUMN extra int DEFAULT 7"
both main "EXECUTE d_{t}(20)" "1 00000"
both main "SELECT del_{t}(21)" "1 1 00000"
both f "EXECUTE d_{t}(22)" "1 00000"
both f "SELECT del_{t}(23)" "1 1 00000"
both main "DELETE FROM {t} WHERE id = 24" "1 00000"
rows main "id, val, n, extra" "after another session added a column"
rows f "id, val, n, extra" "after another session added a column"

change "adds a referencing table" "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t})" "INSERT INTO {t}_kids VALUES (1, 100)"
both main "DELETE FROM {t} WHERE id = 100" "0 23503"
both main "EXECUTE d_{t}(100)" "0 23503"
both f "EXECUTE d_{t}(100)" "0 23503"
both f "SELECT del_{t}(100)" "0 23503"
both main "DELETE FROM {t} WHERE id = 101" "1 00000"
change "drops the referencing table" "DROP TABLE {t}_kids"
both main "EXECUTE d_{t}(100)" "1 00000"
both f "SELECT del_{t}(102)" "1 1 00000"

change "revokes DELETE" "REVOKE DELETE ON {t} FROM rb_kd_clerk"
both main "DELETE FROM {t} WHERE id = 30" "0 42501"
both main "EXECUTE d_{t}(31)" "0 42501"
both f "SELECT del_{t}(32)" "0 42501"
change "grants DELETE again" "GRANT DELETE ON {t} TO rb_kd_clerk"
both main "EXECUTE d_{t}(31)" "1 00000"
both f "SELECT del_{t}(32)" "1 1 00000"

change "adds a policy" "ALTER TABLE {t} ENABLE ROW LEVEL SECURITY" "CREATE POLICY low ON {t} USING (id < 150)"
both main "DELETE FROM {t} WHERE id = 160" "0 00000"
both main "EXECUTE d_{t}(161)" "0 00000"
both f "EXECUTE d_{t}(162)" "0 00000"
both f "SELECT del_{t}(163)" "0 1 00000"
both main "DELETE FROM {t} WHERE id = 140" "1 00000"
change "drops the policy" "DROP POLICY low ON {t}" "ALTER TABLE {t} DISABLE ROW LEVEL SECURITY"
both main "EXECUTE d_{t}(161)" "1 00000"
both f "SELECT del_{t}(163)" "1 1 00000"
rows main "id, val, n, extra" "after the definition, constraint, grant and policy changes"
rows f "id, val, n, extra" "after the definition, constraint, grant and policy changes"

waited() {
  local on_main=$1 on_f=$2 key=$3 pid tries=0 waiting=no
  long "SET rowbranch.branch = 'main';
EXECUTE d_$on_main($((key - 1)));
SET rowbranch.branch = 'f';
BEGIN;
$(statement "EXECUTE d_$on_f($key)")" >/dev/null
  PGOPTIONS="-c rowbranch.branch=f" PGAPPNAME=keyed_delete_reader \
    $P -c "SELECT id FROM $on_f WHERE id = $key FOR KEY SHARE" > $D.reader 2>&1 &
  pid=$!
  until [ "$waiting" == "yes" ] || ! kill -0 $pid 2>/dev/null || [ $tries -ge 200 ]; do
    [ "$(q -c "SELECT count(*) FROM pg_stat_activity WHERE application_name = 'keyed_delete_reader' AND wait_event_type = 'Lock'")" == "1" ] \
      && waiting=yes
    tries=$((tries + 1))
    sleep 0.05
  done
  long "COMMIT;" >/dev/null
  wait $pid
  echo "waited [$waiting] returned [$(tr '\n' ' ' < $D.reader)]"
}
plain_wait=$(waited shop_main shop_f 171)
check "a reader's FOR KEY SHARE waits for an uncommitted DELETE on the plain table" "$plain_wait" "waited [yes] returned []"
check "a prepared DELETE run on main and then on f holds the row on f for a reader's FOR KEY SHARE" \
  "$(waited shop shop 171)" "$plain_wait"
rows main "id, val, n, extra" "at the end"
rows f "id, val, n, extra" "at the end"
finish
