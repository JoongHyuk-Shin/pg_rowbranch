#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_virtual_writes" -c "CREATE DATABASE rb_virtual_writes"
export PGDATABASE=rb_virtual_writes
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
said() { local branch=$1; shift; psql -X -q -At -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$branch'" -c "$1" 2>&1 | tr '\n' ' '; }
same() {
  local branch=$1 plain=$2 statement=$3
  check "$branch: $statement" "$(said "$branch" "${statement//@/shop}")" "$(said main "${statement//@/$plain}")"
}

kids() {
  local branch=$1 plain=$2 statement=$3
  check "$branch: $statement" "$(said "$branch" "${statement//@/}")" "$(said main "${statement//@/$plain}")"
}

setup="(id int PRIMARY KEY, qty int, note text);"
psql -X -q -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE shop $setup" -c "CREATE TABLE twin $setup" -c "CREATE TABLE fork $setup" \
  -c "INSERT INTO shop SELECT k, k % 4, 'n' FROM generate_series(1, 60) k" \
  -c "INSERT INTO twin SELECT * FROM shop" -c "INSERT INTO fork SELECT * FROM shop" >/dev/null
for p in "" plain_ fork_; do
  psql -X -q -c "CREATE TABLE ${p}par (id int PRIMARY KEY, qty int)" \
    -c "CREATE TABLE ${p}kid (id int PRIMARY KEY, pid int REFERENCES ${p}par ON DELETE CASCADE ON UPDATE CASCADE, w int, bad int GENERATED ALWAYS AS (1 / w) VIRTUAL)" \
    -c "INSERT INTO ${p}par SELECT k, k % 3 FROM generate_series(1, 9) k" \
    -c "INSERT INTO ${p}kid SELECT k, k, k % 2 FROM generate_series(1, 9) k" >/dev/null
done
for p in "" plain_ fork_; do
  psql -X -q -c "CREATE TABLE ${p}chk (id int PRIMARY KEY, qty int, per int GENERATED ALWAYS AS (100 / qty) VIRTUAL CHECK (per < 50))" \
    -c "INSERT INTO ${p}chk VALUES (1, 4), (2, 5)" >/dev/null
done
psql -X -q -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'par', 'kid', 'chk']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" >/dev/null
check "four enabled tables" "$(said main "SELECT count(*) FROM rowbranch.enabled")" "4 "
for branch in main f; do
  plain=$([ $branch = main ] && echo plain_ || echo fork_)
  kids $branch $plain "INSERT INTO @chk VALUES (3, 1)"
  kids $branch $plain "INSERT INTO @chk VALUES (4, 0)"
  kids $branch $plain "INSERT INTO @chk VALUES (5, 3) RETURNING per"
  kids $branch $plain "INSERT INTO @chk VALUES (2, 1) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty"
  kids $branch $plain "INSERT INTO @chk VALUES (6, 1) ON CONFLICT (id) DO NOTHING"
  kids $branch $plain "INSERT INTO @chk VALUES (1, 10) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING per"
  kids $branch $plain "UPDATE @chk SET qty = 2 WHERE id = 5"
  kids $branch $plain "SELECT id, qty, per FROM @chk ORDER BY id"
done
said f "UPDATE shop SET note = note WHERE id > 40" >/dev/null
said f "UPDATE kid SET w = w WHERE id > 6" >/dev/null
for branch in main f; do
  plain=$([ $branch = main ] && echo plain_ || echo fork_)
  kids $branch $plain "DELETE FROM @par WHERE id = 2 RETURNING id"
  kids $branch $plain "UPDATE @par SET id = 104 WHERE id = 4 RETURNING id"
  kids $branch $plain "UPDATE @kid SET w = 5 WHERE id = 6 RETURNING id, bad"
  kids $branch $plain "SELECT id, pid, w FROM @kid ORDER BY id"
done
kids main plain_ "UPDATE @kid SET w = 3 WHERE id = 3 RETURNING bad"
kids f fork_ "SELECT id, w, bad FROM @kid WHERE id IN (3, 5) ORDER BY id"
for t in shop twin fork; do
  check "ADD COLUMN on $t" "$(said main "ALTER TABLE $t ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL")" ""
done

statements=(
  "UPDATE @ SET note = 'u' WHERE id = 28 RETURNING id, qty"
  "UPDATE @ SET note = 'w' WHERE id = 44"
  "DELETE FROM @ WHERE id = 32 RETURNING id"
  "INSERT INTO @ (id, qty, note) VALUES (104, 0, 'i') RETURNING id"
  "INSERT INTO @ (id, qty, note) VALUES (105, 4, 'i') RETURNING id, per, @"
  "INSERT INTO @ (id, qty, note) VALUES (106, 0, 'i') RETURNING per"
  "INSERT INTO @ (id, qty, note) VALUES (56, 0, 'dup') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note"
  "INSERT INTO @ (id, qty, note) VALUES (57, 5, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id, note, per"
  "INSERT INTO @ (id, qty, note) VALUES (58, 0, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id"
  "INSERT INTO @ (id, qty, note) VALUES (59, 0, 'e') ON CONFLICT (id) DO UPDATE SET note = 'x' WHERE excluded.qty = 0 RETURNING id, old.per, new.qty"
  "INSERT INTO @ (id, qty, note) VALUES (2, 4, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id, note"
  "INSERT INTO @ (id, qty, note) VALUES (6, 5, 'e') ON CONFLICT (id) DO UPDATE SET note = to_jsonb(excluded)::text RETURNING id, note"
  "UPDATE @ SET qty = 10 WHERE id = 51 RETURNING old.per, new.per"
  "UPDATE @ SET id = 1016 WHERE id = 16 RETURNING id, qty"
  "WITH w AS (UPDATE @ SET note = 'cte' WHERE id = 20 RETURNING id) SELECT * FROM w"
  "WITH w AS (INSERT INTO @ (id, qty, note) VALUES (500, 0, 'w') RETURNING id) SELECT * FROM w"
  "COPY @ (id, qty, note) FROM PROGRAM 'echo 400,0,c' WITH (FORMAT csv)"
  "MERGE INTO @ t USING (VALUES (12), (300)) v(id) ON t.id = v.id WHEN MATCHED THEN UPDATE SET note = 'm' WHEN NOT MATCHED THEN INSERT (id, qty, note) VALUES (v.id, 0, 'mi')"
  "MERGE INTO @ t USING (VALUES (8)) v(id) ON t.id = v.id WHEN MATCHED THEN DELETE"
  "UPDATE @ SET qty = 0 WHERE id = 9 RETURNING id"
  "UPDATE @ SET note = 'x' WHERE id = 24 RETURNING per"
  "SELECT id, qty, note FROM @ WHERE qty = 0 ORDER BY id"
  "SELECT id, per FROM @ WHERE qty <> 0 AND id > 50 ORDER BY id"
)
for statement in "${statements[@]}"; do
  same main twin "$statement"
done
for statement in "${statements[@]}"; do
  same f fork "$statement"
done

same main twin "UPDATE @ SET note = 'm' WHERE id IN (3, 5, 7) RETURNING id"
base=$(said main "SELECT base_rel FROM rowbranch.enabled WHERE user_rel = 'shop'::regclass" | tr -d ' ')
check "rows f reads from $base" "$(said main "SELECT count(*) FROM $base WHERE id IN (3, 5, 7, 28)")" "4 "
ddl() {
  local statement=$1
  check "$statement" "$(said main "${statement//@/shop}")" "$(said main "${statement//@/twin}")"
  said main "${statement//@/fork}" >/dev/null
}
ddl "ALTER TABLE @ ADD COLUMN per2 int GENERATED ALWAYS AS (200 / qty) VIRTUAL"
same main twin "SELECT id, per2 FROM @ WHERE id IN (3, 5, 7) ORDER BY id"
same f fork "SELECT id, per2 FROM @ WHERE id IN (3, 5, 7) ORDER BY id"
same f fork "SELECT id, per2 FROM @ WHERE id = 28"
ddl "ALTER TABLE @ ALTER COLUMN per SET EXPRESSION AS (1000 / qty)"
same f fork "SELECT id, per FROM @ WHERE id IN (3, 5, 7, 51) ORDER BY id"
same main twin "UPDATE @ SET note = 'after' WHERE id IN (36, 40) RETURNING id, note"
ddl "ALTER TABLE @ ALTER COLUMN per TYPE bigint"
same f fork "SELECT id, per, pg_typeof(per) FROM @ WHERE id IN (3, 51) ORDER BY id"
for t in shop twin; do
  said main "ALTER TABLE $t DROP COLUMN qty CASCADE" >/dev/null
done
same main twin "SELECT * FROM @ WHERE id IN (3, 4, 104) ORDER BY id"

exit $status
