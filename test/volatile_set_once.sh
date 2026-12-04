#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/.."
make -s install >/dev/null || exit 1
mkdir -p .burn
D=$(mktemp -d .burn/volatile_set_once_XXXXXX) || exit 1
initdb -D $D -A trust -U postgres --no-sync >/dev/null || exit 1
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || exit 1
trap 'pg_ctl -D $D -m fast stop >/dev/null' EXIT
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -d postgres"
failures=0
known=0

table="(id int PRIMARY KEY, code int, n int, arr int[])"
rows="VALUES (1, 1, 1, '{1,1}'), (2, 2, 2, '{2,2}'), (3, 3, 3, '{3,3}')"
$P -U postgres -v ON_ERROR_STOP=1 >/dev/null <<SQL
CREATE EXTENSION pg_rowbranch;
CREATE ROLE writer LOGIN;
CREATE TABLE calls (n int);
GRANT INSERT, SELECT, TRUNCATE ON calls TO writer;
CREATE FUNCTION note_call() RETURNS int LANGUAGE sql VOLATILE AS 'INSERT INTO calls VALUES (1) RETURNING 0';
CREATE SEQUENCE s;
GRANT USAGE, SELECT, UPDATE ON SEQUENCE s TO writer;
CREATE TABLE shop $table;
CREATE TABLE twin $table;
CREATE TABLE fork $table;
CREATE TABLE src (x int);
INSERT INTO src VALUES (1), (2), (3);
GRANT SELECT ON src TO writer;
INSERT INTO shop $rows;
INSERT INTO twin $rows;
INSERT INTO fork $rows;
GRANT SELECT, UPDATE, INSERT, DELETE ON shop, twin, fork TO writer;
SELECT rowbranch.enable('shop');
SELECT rowbranch.create_branch('f');
SET rowbranch.branch = 'f';
UPDATE shop SET n = n + 10 WHERE id = 1;
UPDATE fork SET n = n + 10 WHERE id = 1;
SQL
[ $? -eq 0 ] || exit 1

run() {
  local branch=$1 user=$2 table=$3 statement=$4
  $P -U "$user" 2>&1 <<SQL | sed "s/\b$table\b/T/g"
SET rowbranch.branch = '$branch';
SELECT FROM setval('s', 100, false);
TRUNCATE calls;
${statement//\{t\}/$table}
SELECT 'drawn', last_value, is_called FROM s;
SELECT 'calls', count(*) FROM calls;
SELECT 'rows', id, code, n, arr FROM $table ORDER BY id;
SQL
}

sorted() {
  run "$@" | sort
}

report() {
  local verdict=$1 what=$2 plain=$3 enabled=$4
  if [ "$plain" = "$enabled" ]; then
    echo "same: $what"
    return
  fi
  if [ "$verdict" = known ]; then
    known=$((known + 1))
    echo "KNOWN DIFFERENCE: $what"
  else
    failures=$((failures + 1))
    echo "DIFFERENCE: $what"
  fi
  diff <(echo "$plain") <(echo "$enabled") | sed 's/^/    /'
}

compare() {
  local verdict=$1 what=$2 statement=$3
  local user plain enabled
  for user in postgres writer; do
    plain=$(sorted main $user twin "$statement")
    enabled=$(sorted main $user shop "$statement")
    report "$verdict" "$what, on main as $user" "$plain" "$enabled"
    plain=$(sorted f $user fork "$statement")
    enabled=$(sorted f $user shop "$statement")
    report "$verdict" "$what, on f as $user" "$plain" "$enabled"
  done
}

compare holds "SET code = nextval() of a row by key, RETURNING" \
  "UPDATE {t} SET code = nextval('s') WHERE id = 1 RETURNING code;"
compare holds "SET n = n + a function that inserts a row, by key" \
  "UPDATE {t} SET n = n + note_call() WHERE id = 1;"
compare holds "SET n = n + a function that inserts a row, every row, RETURNING" \
  "UPDATE {t} SET n = n + note_call() RETURNING id, n;"
compare holds "SET (code, n) = (nextval(), n + 1), a row of values" \
  "UPDATE {t} SET (code, n) = (nextval('s'), n + 1) WHERE id = 1 RETURNING code, n;"
compare holds "SET arr[1] = nextval(), an array element" \
  "UPDATE {t} SET arr[1] = nextval('s') WHERE id = 1 RETURNING arr;"
compare holds "SET code = nextval() with FROM, a value that names no joined column" \
  "UPDATE {t} SET code = nextval('s') FROM src WHERE id = src.x AND src.x = 1 RETURNING code;"
compare holds "SET code = nextval() beside n = n * 2" \
  "UPDATE {t} SET code = nextval('s'), n = n * 2 WHERE id = 1 RETURNING code, n;"
compare holds "MERGE ... WHEN MATCHED THEN UPDATE SET code = nextval()" \
  "MERGE INTO {t} USING (VALUES (1)) v(x) ON id = v.x WHEN MATCHED THEN UPDATE SET code = nextval('s');"
compare holds "SET id = id + 100, code = nextval(), a key update" \
  "UPDATE {t} SET id = id + 100, code = nextval('s') WHERE id = 1 RETURNING id, code; UPDATE {t} SET id = id - 100 WHERE id = 101;"
compare holds "SET code = src.x + nextval() with FROM, a value that names a joined column" \
  "UPDATE {t} SET code = src.x + nextval('s') FROM src WHERE id = src.x AND src.x = 1 RETURNING code;"
compare holds "SET code = src.x + nextval(), n = src.x with FROM, every row" \
  "UPDATE {t} SET code = src.x + nextval('s'), n = src.x FROM src WHERE id = src.x;"

race() {
  local verdict=$1 what=$2 branch=$3 table=$4 first=$5 late=$6
  $P -U postgres >/dev/null 2>&1 <<SQL &
SET rowbranch.branch = '$branch';
BEGIN;
${first//\{t\}/$table}
SELECT pg_sleep(1.5);
COMMIT;
SQL
  local holder=$!
  sleep 0.5
  run "$branch" postgres "$table" "$late"
  wait $holder
}

contend() {
  local verdict=$1 what=$2 key=$3 first=$4
  local late="UPDATE {t} SET code = nextval('s'), n = n + 1 WHERE id = $key RETURNING code, n;"
  local plain enabled
  plain=$(race "$verdict" "$what" main twin "$first" "$late")
  enabled=$(race "$verdict" "$what" main shop "$first" "$late")
  report "$verdict" "$what, row $key on main" "$plain" "$enabled"
  plain=$(race "$verdict" "$what" f fork "$first" "$late")
  enabled=$(race "$verdict" "$what" f shop "$first" "$late")
  report "$verdict" "$what, row $key on f" "$plain" "$enabled"
}

contend holds "after waiting for another session's UPDATE (SET drawn again on the committed row)" 1 \
  "UPDATE {t} SET n = n + 1000 WHERE id = 1;"
contend holds "after waiting for another session's UPDATE of a row f inherits until then" 2 \
  "UPDATE {t} SET n = n + 1000 WHERE id = 2;"
contend holds "after waiting for another session's SELECT FOR UPDATE" 1 \
  "SELECT id FROM {t} WHERE id = 1 FOR UPDATE;"
contend holds "after waiting for another session's SELECT FOR UPDATE of a row f inherits" 3 \
  "SELECT id FROM {t} WHERE id = 3 FOR UPDATE;"

compare known "SET (code, n) = (SELECT nextval(), 7), a subquery for two columns" \
  "UPDATE {t} SET (code, n) = (SELECT nextval('s'), 7) WHERE id = 1 RETURNING code, n;"
compare known "a WHERE that calls a function that inserts a row, RETURNING" \
  "UPDATE {t} SET n = n + 1 WHERE id = 2 AND note_call() = 0 RETURNING n;"
compare known "SET arr[1] = nextval(), arr[2] = nextval(), two elements of one column" \
  "UPDATE {t} SET arr[1] = nextval('s'), arr[2] = nextval('s') WHERE id = 1 RETURNING arr;"

echo "$failures differences, $known known differences"
[ $failures -eq 0 ]
