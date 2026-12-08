#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=tmp/unique_move_cost_$$
trap 'status=$?; pg_ctl -D $D -m immediate stop >/dev/null 2>&1; [ $status -eq 0 ] || cat $D.log; rm -rf $D $D.*' EXIT
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
out=$($P 2>&1 <<'SQL'
CREATE EXTENSION pg_rowbranch;
CREATE TABLE s (id int PRIMARY KEY, code int NOT NULL UNIQUE, val text NOT NULL);
INSERT INTO s SELECT k, k, 'v' || k FROM generate_series(1, 3000) k;
SELECT rowbranch.enable('s');
CREATE TABLE pm (id int PRIMARY KEY, code int NOT NULL UNIQUE, val text NOT NULL);
INSERT INTO pm SELECT k, k, 'v' || k FROM generate_series(1, 3000) k;
CREATE FUNCTION run(stmt text, OUT n bigint, OUT state text) LANGUAGE plpgsql AS $$
BEGIN
  state := 'ok';
  EXECUTE stmt;
  GET DIAGNOSTICS n = ROW_COUNT;
EXCEPTION WHEN OTHERS THEN
  state := SQLSTATE;
  n := -1;
END $$;
CREATE FUNCTION t(label text, stmt text, plain text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  a record;
  p record;
  ra text;
  rp text;
BEGIN
  a := run(format(stmt, 's'));
  p := run(format(stmt, plain));
  SELECT md5(string_agg(format('%s:%s:%s', id, code, val), ' ' ORDER BY id)) INTO ra FROM s;
  EXECUTE format($q$SELECT md5(string_agg(format('%%s:%%s:%%s', id, code, val), ' ' ORDER BY id)) FROM %I$q$, plain) INTO rp;
  RETURN CASE WHEN a.n = p.n AND a.state = p.state AND ra = rp THEN format('ok %s (%s)', label, a.state)
              ELSE format('FAIL %s: %s rows, %s against %s rows, %s; same rows %s', label, a.n, a.state, p.n, p.state, ra = rp) END;
END $$;
CREATE FUNCTION copy_plain(source text, target text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE format('CREATE TABLE %I (LIKE %I INCLUDING ALL)', target, source);
  EXECUTE format('INSERT INTO %I SELECT * FROM %I', target, source);
END $$;
CREATE FUNCTION plan_of(stmt text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  line text;
  lines text := '';
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || stmt LOOP
    lines := lines || line || E'\n';
  END LOOP;
  RETURN lines;
END $$;
SELECT 'plan on main: ' || string_agg(p, ' | ') FROM regexp_split_to_table(plan_of('UPDATE s SET code = code + 1 WHERE id <= 10'), E'\n') p
 WHERE p ~ '^(Update|Insert) on';
SELECT t('main, a few rows to free values', 'UPDATE %I SET code = code + 10000 WHERE id <= 5', 'pm');
SELECT t('main, a value another row holds', 'UPDATE %I SET code = 6 WHERE id = 7', 'pm');
SELECT t('main, many rows to values other rows hold', 'UPDATE %I SET code = code + 1500 WHERE id BETWEEN 6 AND 1300', 'pm');
SELECT rowbranch.create_branch('f');
SELECT copy_plain('pm', 'pf');
SET rowbranch.branch = 'f';
SELECT t('f, first write moves every value', 'UPDATE %I SET code = code + 100000', 'pf');
SELECT 'plan on f: ' || count(*) FILTER (WHERE p ~ 'CTE rowbranch_own') || ' own-row CTE'
  FROM regexp_split_to_table(plan_of('UPDATE s SET code = code + 1'), E'\n') p;
SELECT t('f, second write moves every value', 'UPDATE %I SET code = code + 100000', 'pf');
SELECT t('f, back to values only rows f hides hold', 'UPDATE %I SET code = code - 200000', 'pf');
SELECT t('f, a few rows to a value of its own rows', 'UPDATE %I SET code = 20 WHERE id = 21', 'pf');
SELECT t('f, many rows to values of its own rows', 'UPDATE %I SET code = code + 1500 WHERE id BETWEEN 6 AND 1300', 'pf');
SELECT t('f, another column', 'UPDATE %I SET val = val || ''f''', 'pf');
RESET rowbranch.branch;
SELECT rowbranch.create_branch('k');
SELECT copy_plain('pm', 'pk');
SET rowbranch.branch = 'k';
SELECT t('k, many inherited rows to values inherited rows hold', 'UPDATE %I SET code = code + 1500 WHERE id BETWEEN 6 AND 1300', 'pk');
SELECT t('k, a few inherited rows to a value an inherited row holds', 'UPDATE %I SET code = 30 WHERE id = 31', 'pk');
SELECT t('k, half the rows away', 'UPDATE %I SET code = code + 50000 WHERE id <= 1500', 'pk');
SELECT t('k, the other half into the freed values', 'UPDATE %I SET code = code - 1500 WHERE id > 1500', 'pk');
SELECT t('k, own rows into values the other half left','UPDATE %I SET code = id + 1500 WHERE id BETWEEN 1 AND 1200', 'pk');
RESET rowbranch.branch;
SELECT rowbranch.create_branch('g', 'f');
SELECT copy_plain('pf', 'pg');
SET rowbranch.branch = 'g';
SELECT t('g of f, first write moves every value', 'UPDATE %I SET code = code + 300000', 'pg');
SELECT t('g of f, second write moves every value', 'UPDATE %I SET code = code + 300000', 'pg');
SELECT t('g of f, back to the values of f and main', 'UPDATE %I SET code = code - 600000', 'pg');
SELECT t('g of f, many rows to values of its own rows', 'UPDATE %I SET code = code + 1 WHERE id BETWEEN 1 AND 1200', 'pg');
RESET rowbranch.branch;
SELECT t('main with branches beside it, every value', 'UPDATE %I SET code = code + 700000', 'pm');
SET rowbranch.branch = 'f';
SELECT t('f keeps its rows', 'UPDATE %I SET code = code WHERE false', 'pf');
SET rowbranch.branch = 'g';
SELECT t('g keeps its rows', 'UPDATE %I SET code = code WHERE false', 'pg');
SET rowbranch.branch = 'k';
SELECT t('k keeps its rows', 'UPDATE %I SET code = code WHERE false', 'pk');
SQL
)
race() {
  local table=$1 branch=$2 first=$3 second=$4
  local started finished answer
  started=$(date +%s%N)
  answer=$( (PGOPTIONS="-c rowbranch.branch=$branch" $P -v VERBOSITY=sqlstate -c "BEGIN; $(printf "$first" "$table"); SELECT pg_sleep(1.5); COMMIT;" >/dev/null 2>&1 &
             sleep 0.5
             PGOPTIONS="-c rowbranch.branch=$branch" $P -v VERBOSITY=sqlstate -c "$(printf "$second" "$table")" 2>&1
             wait) )
  finished=$(date +%s%N)
  echo "$( [ $(( (finished - started) / 1000000 )) -ge 1400 ] && echo waited || echo at-once) ${answer:-ok}"
}
races=""
for pair in "UPDATE %s SET code = 900001 WHERE id = 1|UPDATE %s SET code = 900001 WHERE id = 2" \
            "UPDATE %s SET code = code + 2000000 WHERE id <= 1500|UPDATE %s SET code = code + 2000000 WHERE id > 1500" \
            "UPDATE %s SET code = id + 3000000 WHERE id <= 1500|UPDATE %s SET code = id + 3000000 - 1500 WHERE id > 1500"; do
  first=${pair%%|*}
  second=${pair#*|}
  enabled=$(race s f "$first" "$second")
  plain=$(race pf f "$first" "$second")
  if [ "$enabled" = "$plain" ]; then
    races="$races
ok race on f: $second ($enabled)"
  else
    races="$races
FAIL race on f: $second: $enabled against $plain"
  fi
done
after=$($P -c "SET rowbranch.branch = 'f'; SELECT md5(string_agg(format('%s:%s:%s', id, code, val), ' ' ORDER BY id)) FROM s;
               SELECT md5(string_agg(format('%s:%s:%s', id, code, val), ' ' ORDER BY id)) FROM pf;" 2>&1)
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
echo "$out"
echo "$races"
fails=$( (echo "$out"; echo "$races") | grep -c -E '^FAIL|^ERROR|^psql')
oks=$( (echo "$out"; echo "$races") | grep -c '^ok ')
echo "$oks ok, $fails failed (expected 25 ok)"
[ "$oks" -eq 25 ] || fails=$((fails + 1))
echo "$out" | grep -q '^plan on main: Update on data_' || { echo "FAIL: the update on main does not update the storage table directly"; fails=$((fails + 1)); }
echo "$out" | grep -q '^plan on f: 1 own-row CTE' || { echo "FAIL: the update on f has no own-row CTE"; fails=$((fails + 1)); }
[ "$(echo "$after" | sed -n 1p)" = "$(echo "$after" | sed -n 2p)" ] || { echo "FAIL: f and its plain twin differ after the races"; fails=$((fails + 1)); }
echo "failures: $fails"
[ "$fails" -eq 0 ]
