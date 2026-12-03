#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/write_limit_histories_$$
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
out=$($P 2>&1 <<'SQL'
CREATE EXTENSION pg_rowbranch;
CREATE TABLE a (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO a SELECT k, 'v' || k, k FROM generate_series(1, 40) k;
SELECT rowbranch.enable('a');
CREATE TABLE pm (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO pm SELECT k, 'v' || k, k FROM generate_series(1, 40) k;
CREATE FUNCTION t(label text, stmt text, plain text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  na bigint;
  np bigint;
  ra text;
  rp text;
BEGIN
  EXECUTE format(stmt, 'a');
  GET DIAGNOSTICS na = ROW_COUNT;
  EXECUTE format(stmt, plain);
  GET DIAGNOSTICS np = ROW_COUNT;
  SELECT string_agg(format('%s:%s:%s', id, val, n), ' ' ORDER BY id) INTO ra FROM a;
  EXECUTE format($q$SELECT string_agg(format('%%s:%%s:%%s', id, val, n), ' ' ORDER BY id) FROM %I$q$, plain) INTO rp;
  RETURN CASE WHEN na = np AND ra IS NOT DISTINCT FROM rp THEN 'ok ' || label
              ELSE format('FAIL %s: %s rows against %s; rows %s against %s', label, na, np, ra, rp) END;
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
CREATE FUNCTION bump(k int) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
  done bigint;
BEGIN
  UPDATE a SET n = n + 1000 WHERE id = k OR id = k + 1;
  GET DIAGNOSTICS done = ROW_COUNT;
  RETURN done;
END $$;
SELECT t('main, own rows', 'UPDATE %I SET n = n + 1 WHERE id <= 10', 'pm');
SELECT 'plan on main: ' || string_agg(p, ' | ') FROM regexp_split_to_table(plan_of('UPDATE a SET n = n + 1 WHERE id <= 10'), E'\n') p
 WHERE p ~ '^(Update|Insert) on';
SELECT rowbranch.create_branch('f');
SELECT copy_plain('pm', 'pf');
SET rowbranch.branch = 'f';
SELECT t('f, inherited rows', 'UPDATE %I SET val = val || ''f'' WHERE id <= 5', 'pf');
SELECT t('f, own and inherited rows', 'UPDATE %I SET n = n * 2 WHERE id <= 10', 'pf');
SELECT t('f, alias', 'UPDATE %I AS x SET n = x.n - 1 WHERE x.id BETWEEN 3 AND 12', 'pf');
SELECT t('f, delete', 'DELETE FROM %I WHERE id IN (7, 8, 30)', 'pf');
SELECT t('f, update beside deleted rows', 'UPDATE %I SET n = 0 WHERE id <= 9 OR id = 30', 'pf');
SELECT t('f, insert', 'INSERT INTO %I VALUES (100, ''new'', 1)', 'pf');
SELECT t('f, every row', 'UPDATE %I SET n = n + 1', 'pf');
SELECT t('f, no row', 'UPDATE %I SET n = n + 1 WHERE id > 1000', 'pf');
SELECT 'plan on f: ' || count(*) FILTER (WHERE p ~ 'CTE rowbranch_own') || ' own-row CTE, ' || count(*) FILTER (WHERE p ~ '^Insert on') || ' insert'
  FROM regexp_split_to_table(plan_of('UPDATE a SET n = n + 1 WHERE id <= 10'), E'\n') p;
SELECT 'read under the internal alias on f: ' || ((SELECT count(*) FROM a AS rowbranch_inherited) = (SELECT count(*) FROM pf));
SELECT rowbranch.create_branch('g', 'f');
SELECT copy_plain('pf', 'pg');
SET rowbranch.branch = 'g';
SELECT t('g, inherited rows', 'UPDATE %I SET val = val || ''g'' WHERE id > 30', 'pg');
SELECT rowbranch.create_branch('h', 'g');
SELECT copy_plain('pg', 'ph');
SET rowbranch.branch = 'h';
SELECT t('h, rows of three levels', 'UPDATE %I SET n = n + 5 WHERE id <= 40', 'ph');
SELECT t('h, again', 'UPDATE %I SET val = val || ''h'' WHERE id IN (1, 5, 9, 13, 30, 100)', 'ph');
SET rowbranch.branch = 'f';
SELECT t('f, own rows after g forked', 'UPDATE %I SET n = n + 10', 'pf');
SET rowbranch.branch = 'g';
SELECT t('g keeps its rows', 'UPDATE %I SET n = n WHERE false', 'pg');
SET rowbranch.branch = 'h';
SELECT t('h keeps its rows', 'UPDATE %I SET n = n WHERE false', 'ph');
RESET rowbranch.branch;
SELECT t('main, own rows with branches', 'UPDATE %I SET val = val || ''m''', 'pm');
SET rowbranch.branch = 'f';
SELECT t('f keeps its rows', 'UPDATE %I SET n = n WHERE false', 'pf');
SELECT 'diff of f: ' || count(*) FROM rowbranch.diff('f');
RESET rowbranch.branch;
SELECT 'bump on main: ' || bump(1);
UPDATE pm SET n = n + 1000 WHERE id = 1 OR id = 2;
SET rowbranch.branch = 'f';
SELECT 'bump on f: ' || bump(3);
UPDATE pf SET n = n + 1000 WHERE id = 3 OR id = 4;
SELECT t('f after a cached plan from main', 'UPDATE %I SET n = n WHERE false', 'pf');
RESET rowbranch.branch;
SELECT t('main after a cached plan from f', 'UPDATE %I SET n = n WHERE false', 'pm');
SQL
)
both=$( (PGOPTIONS='-c rowbranch.branch=f' $P -c "BEGIN; UPDATE a SET n = n + 1 WHERE id <= 2 OR id = 50; SELECT pg_sleep(1.5); COMMIT;" >/dev/null 2>&1 &
          sleep 0.5
          PGOPTIONS='-c rowbranch.branch=f' $P -c "UPDATE a SET n = n + 10 WHERE id <= 2;" 2>&1
          wait) )
$P -c "SELECT rowbranch.create_branch('k')" >/dev/null
inherited=$( (PGOPTIONS='-c rowbranch.branch=k' $P -c "BEGIN; UPDATE a SET n = n + 1 WHERE id = 20 OR id = 50; SELECT pg_sleep(1.5); COMMIT;" >/dev/null 2>&1 &
               sleep 0.5
               PGOPTIONS='-c rowbranch.branch=k' $P -c "UPDATE a SET n = n + 10 WHERE id = 20 OR id = 21;" 2>&1
               wait) )
after=$($P -c "SET rowbranch.branch = 'f'; SELECT string_agg(id || ':' || n, ' ' ORDER BY id) FROM a WHERE id <= 2;
               SET rowbranch.branch = 'k'; SELECT string_agg(id || ':' || n, ' ' ORDER BY id) FROM a WHERE id IN (20, 21);
               SELECT string_agg(id || ':' || n, ' ' ORDER BY id) FROM pf WHERE id <= 2;
               RESET rowbranch.branch; SELECT string_agg(id || ':' || n, ' ' ORDER BY id) FROM a WHERE id IN (20, 21);" 2>&1)
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
echo "$out"
echo "two sessions on own rows of f: $both"
echo "two sessions on inherited rows of k: $inherited"
echo "after: $(echo $after)"
fails=$(echo "$out" | grep -c -E '^FAIL|ERROR')
oks=$(echo "$out" | grep -c '^ok ')
echo "$oks ok, $fails failed (expected 19 ok)"
[ "$oks" -eq 19 ] || fails=$((fails + 1))
echo "$out" | grep -q '^plan on main: Update on data_' || { echo "FAIL: the update on main does not update the storage table directly"; fails=$((fails + 1)); }
echo "$out" | grep -q '^plan on f: 1 own-row CTE, 1 insert' || { echo "FAIL: the update on f has no own-row CTE"; fails=$((fails + 1)); }
echo "$out" | grep -q '^read under the internal alias on f: true$' || { echo "FAIL: a read of the table under the alias rowbranch_inherited lost rows"; fails=$((fails + 1)); }
echo "$out" | grep -q '^bump on main: 2$' || { echo "FAIL: ROW_COUNT on main"; fails=$((fails + 1)); }
echo "$out" | grep -q '^bump on f: 2$' || { echo "FAIL: ROW_COUNT on f"; fails=$((fails + 1)); }
[ "$both" = "" ] || { echo "FAIL: the waiting update on f: $both"; fails=$((fails + 1)); }
[ "$inherited" = "" ] || { echo "FAIL: the waiting update on k: $inherited"; fails=$((fails + 1)); }
expected_after="$(echo "$after" | sed -n 3p | awk '{split($1,a,":"); split($2,b,":"); printf "1:%d 2:%d", a[2]+11, b[2]+11}')"
[ "$(echo "$after" | sed -n 1p)" = "$expected_after" ] || { echo "FAIL: f rows 1 and 2 are $(echo "$after" | sed -n 1p), expected $expected_after"; fails=$((fails + 1)); }
expected_k="$(echo "$after" | sed -n 4p | awk '{split($1,a,":"); split($2,b,":"); printf "20:%d 21:%d", a[2]+11, b[2]+10}')"
[ "$(echo "$after" | sed -n 2p)" = "$expected_k" ] || { echo "FAIL: k rows 20 and 21 are $(echo "$after" | sed -n 2p), expected $expected_k"; fails=$((fails + 1)); }
echo "failures: $fails"
[ "$fails" -eq 0 ]
