#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/keyed_rows_$$
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
rows="SELECT string_agg(format('%s:%s:%s', id, val, n), ' ' ORDER BY id) FROM"
same="SELECT ($rows a) IS NOT DISTINCT FROM ($rows b)"
out=$($P 2>&1 <<SQL
CREATE EXTENSION pg_rowbranch;
CREATE TABLE a (id int PRIMARY KEY, val text NOT NULL, n int);
CREATE TABLE b (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO a SELECT k, 'v' || k, k FROM generate_series(1, 40) k;
INSERT INTO b SELECT k, 'v' || k, k FROM generate_series(1, 40) k;
SELECT rowbranch.enable('a');
SELECT rowbranch.enable('b');
UPDATE a SET n = n + 100 WHERE id = 1;
UPDATE b SET n = n + 100 WHERE id = 1 AND true;
SELECT rowbranch.create_branch('g');
UPDATE a SET n = n + 1000 WHERE id = 2;
UPDATE b SET n = n + 1000 WHERE id = 2 AND true;
DELETE FROM a WHERE id = 3;
DELETE FROM b WHERE id = 3 AND true;
SET rowbranch.branch = 'g';
UPDATE a SET val = 'g' WHERE id = 4;
UPDATE b SET val = 'g' WHERE id = 4 AND true;
DELETE FROM a WHERE id = 5;
DELETE FROM b WHERE id = 5 AND true;
SELECT rowbranch.create_branch('h', 'g');
UPDATE a SET val = 'g2' WHERE id = 4;
UPDATE b SET val = 'g2' WHERE id = 4 AND true;
UPDATE a SET n = -6 WHERE id = 6;
UPDATE b SET n = -6 WHERE id = 6 AND true;
SET rowbranch.branch = 'h';
UPDATE a SET n = n + 1 WHERE id = 1;
UPDATE b SET n = n + 1 WHERE id = 1 AND true;
UPDATE a SET n = n + 1 WHERE a.id = 2;
UPDATE b SET n = n + 1 WHERE b.id = 2 AND true;
UPDATE a SET n = n + 1 WHERE 3 = id;
UPDATE b SET n = n + 1 WHERE 3 = id AND true;
UPDATE a SET val = val || '+h' WHERE id = 4;
UPDATE b SET val = val || '+h' WHERE id = 4 AND true;
UPDATE a SET n = n + 1 WHERE id = 5;
UPDATE b SET n = n + 1 WHERE id = 5 AND true;
UPDATE a SET n = n + 1 WHERE id = 6;
UPDATE b SET n = n + 1 WHERE id = 6 AND true;
DELETE FROM a WHERE id = 7;
DELETE FROM b WHERE id = 7 AND true;
DELETE FROM a WHERE id = 7;
DELETE FROM b WHERE id = 7 AND true;
UPDATE a SET n = 0 WHERE id = 7;
UPDATE b SET n = 0 WHERE id = 7 AND true;
UPDATE a SET n = n + 1 WHERE id = '8';
UPDATE b SET n = n + 1 WHERE id = '8' AND true;
UPDATE a SET n = n + 1 WHERE id = 99;
UPDATE b SET n = n + 1 WHERE id = 99 AND true;
SELECT 'rows on h', ($same);
SELECT 'h reads', ($rows a WHERE id <= 8);
EXPLAIN (COSTS OFF) UPDATE a SET n = n + 1 WHERE id = 1;
EXPLAIN (COSTS OFF) UPDATE b SET n = n + 1 WHERE id = 1 AND true;
SET rowbranch.branch = 'g';
SELECT 'rows on g', ($same);
RESET rowbranch.branch;
SELECT 'rows on main', ($same);
SQL
)
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
echo "$out"
expected="rows on h|t
h reads|1:v1:102 2:v2:3 3:v3:4 4:g+h:4 6:v6:7 8:v8:9
rows on g|t
rows on main|t"
differences=$(diff <(echo "$out" | grep -E '^(rows on|h reads)') <(echo "$expected") | grep -c '^[<>]')
keyed=$(echo "$out" | grep -c 'Function Scan on keyed_row')
echo "plans reading through keyed_row: $keyed of 2 (expected 1)"
[ "$keyed" -eq 1 ] || differences=$((differences + 1))
echo "differences: $differences"
[ "$differences" -eq 0 ]
