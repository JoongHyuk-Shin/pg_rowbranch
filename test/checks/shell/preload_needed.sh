#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/preload_needed_$$
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || exit 1
trap 'pg_ctl -D $D -m fast stop >/dev/null' EXIT
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
SETTING=shared_preload_libraries

$P -v ON_ERROR_STOP=1 >/dev/null <<'SQL' || exit 1
CREATE EXTENSION pg_rowbranch;
CREATE ROLE alice;
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop VALUES (1, 'a'), (2, 'b');
CREATE TABLE pol (id int PRIMARY KEY, owner_name text);
INSERT INTO pol VALUES (1, 'alice'), (2, 'bob');
ALTER TABLE pol ENABLE ROW LEVEL SECURITY;
CREATE POLICY mine ON pol USING (owner_name = current_user);
GRANT SELECT, UPDATE ON pol TO alice;
CREATE TABLE empty_t (id int PRIMARY KEY, note text);
CREATE TABLE later (id int PRIMARY KEY);
CREATE TABLE plain (id int PRIMARY KEY, note text);
INSERT INTO plain VALUES (1, 'p');
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('pol');
SELECT rowbranch.enable('empty_t');
SELECT rowbranch.create_branch('f');
CREATE VIEW shop_view AS SELECT id, note FROM shop;
CREATE FUNCTION shop_notes() RETURNS SETOF text LANGUAGE sql STABLE AS $$ SELECT note FROM shop ORDER BY id $$;
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'on f' WHERE id = 1;
INSERT INTO pol VALUES (3, 'alice');
SQL
$P -c "CREATE DATABASE other_$$" || exit 1

STATE="SELECT 'shop', id, note FROM shop UNION ALL SELECT 'pol', id, owner_name FROM pol UNION ALL SELECT 'empty_t', id, note FROM empty_t ORDER BY 1, 2;
SET rowbranch.branch = 'f';
SELECT 'f shop', id, note FROM shop UNION ALL SELECT 'f pol', id, owner_name FROM pol UNION ALL SELECT 'f empty_t', id, note FROM empty_t ORDER BY 1, 2;
SELECT * FROM rowbranch.branches() ORDER BY 1;
SELECT tbl::text FROM rowbranch.enabled ORDER BY 1;"
before=$($P -c "$STATE" 2>&1)

restart() {
  echo "$SETTING = $1" >> $D/postgresql.conf
  pg_ctl -D $D -l $D.log -m fast -w restart >/dev/null || { echo "FAIL restart with $SETTING = $1"; exit 1; }
}

restart "''"
[ "$($P -c "SELECT current_setting('$SETTING') = ''")" = t ] || { echo "FAIL the server did not restart without $SETTING"; exit 1; }

checks=0
failed=0

refused() {
  local label=$1 sql=$2 input=${3:-}
  local out
  checks=$((checks + 1))
  if [ -n "$input" ]; then
    out=$(printf '%s\n' "$input" | $P -v ON_ERROR_STOP=1 -c "$sql" 2>&1)
  else
    out=$($P -v ON_ERROR_STOP=1 -c "$sql" 2>&1)
  fi
  local code=$?
  if [ $code -eq 0 ]; then
    failed=$((failed + 1)); echo "FAIL $label: succeeded and returned $(echo "$out" | tr '\n' ' ' | cut -c1-200)"
  elif ! grep -q "$SETTING" <<<"$out"; then
    failed=$((failed + 1)); echo "FAIL $label: failed without naming $SETTING: $(echo "$out" | tr '\n' ' ' | cut -c1-200)"
  fi
}

refused "read of a table with a policy, as a role the policy filters" "SET ROLE alice; SELECT id, owner_name FROM pol;"
refused "update of a table with a policy, as a role the policy filters" "SET ROLE alice; UPDATE pol SET owner_name = 'alice' WHERE id = 1;"
refused "read of a table with a policy on branch f, as its owner" "SET rowbranch.branch = 'f'; SELECT id, owner_name FROM pol;"
refused "prepared read" "PREPARE r AS SELECT id, note FROM shop WHERE id = \$1; EXECUTE r(1);"
refused "prepared update on f" "SET rowbranch.branch = 'f'; PREPARE w(int) AS UPDATE shop SET note = 'late' WHERE id = \$1; EXECUTE w(2);"
refused "prepared insert" "PREPARE i(int) AS INSERT INTO shop VALUES (\$1, 'late'); EXECUTE i(7);"
refused "COPY out of a query on the table" "COPY (SELECT id, note FROM shop) TO STDOUT;"
refused "COPY into the table" "COPY shop FROM STDIN;" $'8\tcopied\n\\.'
refused "COPY into the table on f" "SET rowbranch.branch = 'f'; COPY shop (id, note) FROM STDIN;" $'9\tcopied\n\\.'
refused "read of an enabled table with no rows" "SELECT count(*) FROM empty_t;"
refused "insert into an enabled table with no rows" "INSERT INTO empty_t VALUES (1, 'x');"
refused "read with LIMIT 0" "SELECT id FROM shop LIMIT 0;"
refused "update that matches no row" "UPDATE shop SET note = 'none' WHERE id = 100;"
refused "delete of every row on f" "SET rowbranch.branch = 'f'; DELETE FROM shop;"
refused "MERGE" "MERGE INTO shop t USING (VALUES (1, 'm'), (5, 'm')) v(id, note) ON t.id = v.id WHEN MATCHED THEN UPDATE SET note = v.note WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.note);"
refused "upsert without a conflict target" "INSERT INTO shop VALUES (1, 'u') ON CONFLICT DO NOTHING;"
refused "upsert whose rows come from the table" "INSERT INTO shop SELECT id, 'u' FROM shop ON CONFLICT (id) DO UPDATE SET note = excluded.note;"
core_refusal() {
  local label=$1 code=$2 sql=$3
  local out
  checks=$((checks + 1))
  out=$($P -v ON_ERROR_STOP=1 -v VERBOSITY=sqlstate -c "$sql" 2>&1)
  [ "$out" = "ERROR:  $code" ] || { failed=$((failed + 1)); echo "FAIL $label: expected PostgreSQL's own $code, got $(echo "$out" | tr '\n' ' ')"; }
}

core_refusal "upsert of given rows with a conflict target" 42P10 "INSERT INTO shop VALUES (1, 'u') ON CONFLICT (id) DO UPDATE SET note = excluded.note;"
core_refusal "TRUNCATE" 42809 "TRUNCATE shop;"
core_refusal "COPY out of the table" 42809 "COPY shop TO STDOUT;"
checks=$((checks + 1))
proven_empty=$($P -v ON_ERROR_STOP=1 -c "SELECT id FROM shop WHERE false;" 2>&1)
[ -z "$proven_empty" ] || { failed=$((failed + 1)); echo "FAIL a read the planner proves empty: expected no rows and no error, got $(echo "$proven_empty" | tr '\n' ' ')"; }
refused "locking read" "SELECT id FROM shop WHERE id = 1 FOR UPDATE;"
refused "read through a view on the table" "SELECT id, note FROM shop_view;"
refused "update through a view on the table" "UPDATE shop_view SET note = 'v' WHERE id = 2;"
refused "read in a SQL function" "SELECT shop_notes();"
refused "read inside a transaction on f" "BEGIN; SET LOCAL rowbranch.branch = 'f'; SELECT id, note FROM shop; COMMIT;"
refused "rowbranch.create_branch" "SELECT rowbranch.create_branch('g');"
refused "rowbranch.drop_branch" "SELECT rowbranch.drop_branch('f');"
refused "rowbranch.diff" "SELECT * FROM rowbranch.diff('f');"
refused "rowbranch.conflicts" "SELECT * FROM rowbranch.conflicts('f');"
refused "rowbranch.merge" "SELECT rowbranch.merge('f');"
refused "rowbranch.enable" "SELECT rowbranch.enable('later');"
refused "rowbranch.disable" "SELECT rowbranch.disable('shop');"
refused "LOAD of the library" "LOAD 'pg_rowbranch';"
P="$P -d other_$$" refused "CREATE EXTENSION in another database" "CREATE EXTENSION pg_rowbranch;"

checks=$((checks + 1))
plain=$($P -v ON_ERROR_STOP=1 -c "UPDATE plain SET note = 'q' WHERE id = 1; SELECT id, note FROM plain;" 2>&1)
[ "$plain" = "1|q" ] || { failed=$((failed + 1)); echo "FAIL a plain table is not usable without $SETTING: $plain"; }

checks=$((checks + 1))
created=$($P -c "SELECT count(*) FROM pg_extension WHERE extname = 'pg_rowbranch'" -d other_$$ 2>&1)
[ "$created" = 0 ] || { failed=$((failed + 1)); echo "FAIL CREATE EXTENSION left the extension in database other_$$: $created"; }

restart "'pg_rowbranch'"
checks=$((checks + 1))
after=$($P -c "$STATE" 2>&1)
[ "$after" = "$before" ] || { failed=$((failed + 1)); echo "FAIL rows, branches or enabled tables changed: expected $(echo "$before" | tr '\n' ' '), got $(echo "$after" | tr '\n' ' ')"; }

checks=$((checks + 1))
written=$($P -v ON_ERROR_STOP=1 -c "SET rowbranch.branch = 'f'; UPDATE shop SET note = 'back' WHERE id = 2; SELECT id, note FROM shop ORDER BY id;
  RESET rowbranch.branch; SELECT id, note FROM shop ORDER BY id;" 2>&1)
[ "$written" = $'1|on f\n2|back\n1|a\n2|b' ] || { failed=$((failed + 1)); echo "FAIL a write on f once preloaded again: $(echo "$written" | tr '\n' ' ')"; }

checks=$((checks + 1))
made=$($P -v ON_ERROR_STOP=1 -c "CREATE EXTENSION pg_rowbranch; SELECT extversion FROM pg_extension WHERE extname = 'pg_rowbranch';" -d other_$$ 2>&1)
[ "$made" = 0.1 ] || { failed=$((failed + 1)); echo "FAIL CREATE EXTENSION once preloaded again: $made"; }

echo "$((checks - failed))/$checks checks passed"
[ $failed -eq 0 ]
