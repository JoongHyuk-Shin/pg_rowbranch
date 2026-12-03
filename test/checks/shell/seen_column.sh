#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
root=$(dirname "$0")/../../..
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_seen" -c "DROP ROLE IF EXISTS rb_seen_bob" -c "CREATE DATABASE rb_seen" -c "CREATE ROLE rb_seen_bob"
export PGDATABASE=rb_seen
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$branch'" "$@"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
rolled_back() {
  local branch=$1 table=$2 statement=${3//TBL/$2}
  on "$branch" -c "SET search_path = public" -c "BEGIN" -c "$statement" -c "SELECT 'row', id, code, amount, low FROM \"$table\" ORDER BY id" -c "ROLLBACK" | sort
}
same() { check "on $1: ${3//TBL/$2}" "$(rolled_back "$1" "$2" "$3")" "$(rolled_back main "${2}_twin" "$3" | sed "s/${2}_twin/$2/g")"; }
on_both() { same main "$@"; same f "$@"; }

names=$(grep -oh '"rowbranch_[a-z0-9_]*' "$root"/*.c "$root"/*.h | tr -d '"' | sort -u | grep -vx 'rowbranch_')
names="$names $(grep -oh 'INTERNAL_NAME(target, "[a-z]*"' "$root"/upsert.c | sed 's/.*"\(.*\)"/rowbranch_\1/')"
names="$names rowbranch_1 rowbranch_2 rowbranch_key_1 rowbranch_excluded_1 rowbranch_excluded_2 c1 c2 rowbranch_lock rowbranch_candidate rowbranch_locked match_mark view_source excluded old new"
names=$(tr ' ' '\n' <<<"$names" | grep -vx rowbranch_order | sort -u)
check "there are many names in the C files" "$([ "$(wc -l <<<"$names")" -gt 50 ] && echo yes)" "yes"
check "rowbranch_seen and rowbranch_earlier are two of them" "$(grep -cx 'rowbranch_seen\|rowbranch_earlier' <<<"$names")" "2"

setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TYPE pair AS (id int, code int)" -c "CREATE TABLE source (k int, x int)" \
  -c "INSERT INTO source SELECT k, k * 100 FROM generate_series(1, 30) k" -c "CREATE TABLE marks (rowbranch_paired int)" -c "INSERT INTO marks VALUES (1)"
shop() {
  for table in "$1" "${1}_twin"; do
    setup -c "CREATE TABLE \"$table\" (id int PRIMARY KEY, code int UNIQUE, amount int, low text$2)" \
      -c "INSERT INTO \"$table\" (id, code, amount, low) SELECT k, k * 10, k, 'l' || k FROM generate_series(1, 12) k" \
      -c "CREATE UNIQUE INDEX ON \"$table\" (lower(low)) WHERE amount > 0"
  done
  setup -c "SELECT rowbranch.enable('\"$1\"')"
}
noise() { while read -r name; do printf ', "%s" %s' "$name" "$1"; done <<<"$names"; }
shop seen ", rowbranch_seen int DEFAULT 7"
shop ints "$(noise "int DEFAULT 7")"
shop pairs "$(noise "pair DEFAULT ROW(1, 10)::pair")"
shop bools "$(noise "boolean DEFAULT false")"
shop excluded ""
shop alias ""

for t in hidden hidden_twin; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, code int, amount int, low text)" -c "INSERT INTO $t VALUES (1, 10, 1, 'apple'), (2, 20, 2, 'pear')" \
    -c "GRANT SELECT (id, code, amount), INSERT (id, amount), UPDATE (id, amount), DELETE ON $t TO rb_seen_bob"
  setup -c "CREATE TABLE blind_$t (id int PRIMARY KEY, code int, amount int, low text)" -c "INSERT INTO blind_$t VALUES (1, 10, 1, 'apple'), (2, 20, 2, 'pear')" \
    -c "GRANT SELECT (amount), UPDATE (amount), DELETE ON blind_$t TO rb_seen_bob"
  setup -c "CREATE TABLE made_$t (id text PRIMARY KEY, code int, amount int, low text, rowbranch_inherited int GENERATED ALWAYS AS (amount + 1) STORED)" \
    -c "INSERT INTO made_$t VALUES ('1000', 10, 1, 'a'), ('2', 20, 2, 'b')" -c "GRANT SELECT, INSERT, UPDATE ON made_$t TO rb_seen_bob"
  setup -c "CREATE TABLE maden_$t (id int PRIMARY KEY, code int, amount int, low text, rowbranch_inherited int GENERATED ALWAYS AS (amount + 1) STORED)" \
    -c "INSERT INTO maden_$t VALUES (1000, 10, 1, 'a'), (2, 20, 2, 'b')" -c "GRANT SELECT, INSERT, UPDATE ON maden_$t TO rb_seen_bob"
done
setup -c "GRANT SELECT ON marks, source TO rb_seen_bob" \
  -c "SELECT rowbranch.enable(t) FROM unnest('{hidden,blind_hidden,made_hidden,maden_hidden}'::regclass[]) t" -c "SELECT rowbranch.create_branch('f')"
for t in made_hidden made_hidden_twin maden_hidden maden_hidden_twin; do
  setup -c "ALTER TABLE $t ENABLE ROW LEVEL SECURITY" -c "CREATE POLICY p ON $t USING (true) WITH CHECK (rowbranch_inherited < 100)"
done

for table in seen ints pairs bools; do
  for target in "(id)" "(code)" "(lower(low)) WHERE amount > 0"; do
    case $target in
      "(id)") rows="(3, 777, 5, 'zz'), (302, 302, 6, 'zx')" ;;
      "(code)") rows="(301, 30, 5, 'zy'), (302, 302, 6, 'zx')" ;;
      *) rows="(301, 3010, 5, 'L3'), (302, 302, 6, 'zx')" ;;
    esac
    on_both $table "INSERT INTO TBL AS t (id, code, amount, low) VALUES $rows ON CONFLICT $target DO UPDATE SET amount = excluded.amount + t.amount, rowbranch_seen = t.rowbranch_seen RETURNING *"
    on_both $table "INSERT INTO TBL (id, code, amount, low) VALUES $rows ON CONFLICT $target DO UPDATE SET low = excluded.low || 'x' WHERE TBL.amount < 5 RETURNING id, low, rowbranch_seen"
    on_both $table "INSERT INTO TBL (id, code, amount, low) VALUES $rows ON CONFLICT $target DO NOTHING RETURNING *"
  done
  on_both $table "INSERT INTO TBL (id, code, amount, low) SELECT k + 10, k * 10, x, 'n' || k FROM source WHERE k IN (2, 15, 20) ON CONFLICT DO NOTHING RETURNING *"
  on_both $table "INSERT INTO TBL (id, code, amount, low) OVERRIDING USER VALUE VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *"
  on_both $table "WITH w AS (INSERT INTO TBL (id, code, amount, low) VALUES (301, 30, 5, 'zy'), (302, 302, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING *) SELECT * FROM w"
  on_both $table "UPDATE TBL t SET amount = s.x FROM source s WHERE s.k = t.id AND s.k < 4 RETURNING t.*, old.amount, s.x"
  on_both $table "UPDATE TBL t SET id = t.id + 500 WHERE id < 4 RETURNING *"
  on_both $table "DELETE FROM TBL t USING source s WHERE s.k = t.id AND s.k > 9 RETURNING t.*, s.*"
  on_both $table "SELECT * FROM TBL WHERE id < 4 ORDER BY id FOR UPDATE"
  on_both $table "MERGE INTO TBL t USING source s ON t.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = s.x RETURNING t.*"
done
for table in ints pairs bools; do
  check "f has its own write of $table" "$(on f -c "INSERT INTO $table (id, code, amount, low) VALUES (601, 30, 5, 'zy'), (602, 602, 6, 'zx') ON CONFLICT (code) DO UPDATE SET amount = 8 RETURNING id, amount" | sort)" "3|8
602|6"
done
check "diff and conflicts" "$(q -c "SELECT tbl, pk, op FROM rowbranch.diff('f') ORDER BY 1, 2::text" -c "SELECT count(*) FROM rowbranch.conflicts('f')")" \
  "$(for table in ints pairs bools; do printf '%s|{"id": 3}|update\n%s|{"id": 602}|insert\n' $table $table; done)
0"

bob() { local branch=$1 table=$2; on "$branch" -c "SET ROLE rb_seen_bob" -c "BEGIN" -c "${3//TBL/$table}" -c "ROLLBACK" | sort; }
as_bob() {
  for branch in main f; do
    check "as bob on $branch: ${2//TBL/$1}" "$(bob $branch "$1" "$2")" "$(bob main "${1}_twin" "$2")"
  done
}
refused() {
  as_bob "$1" "$2"
  check "refused on a table without the extension: ${2//TBL/$1}" "$(bob main "${1}_twin" "$2")" "ERROR:  42501"
}
for word in apple nothing; do
  guess="EXISTS (SELECT m.* FROM marks m, TBL s WHERE s.low = '$word')"
  refused hidden "UPDATE TBL SET amount = 11 WHERE id = 1 AND $guess RETURNING id"
  refused hidden "UPDATE TBL SET amount = (SELECT m.* FROM marks m, TBL s WHERE s.low = '$word') WHERE id = 1 RETURNING id"
  refused hidden "UPDATE TBL t SET amount = 11 FROM source s WHERE s.k = t.id AND $guess RETURNING t.id"
  refused hidden "UPDATE TBL SET id = 100 WHERE id = 1 AND $guess RETURNING id"
  refused hidden "DELETE FROM TBL WHERE id = 1 AND $guess RETURNING id"
  refused hidden "WITH w AS (UPDATE TBL SET amount = 11 WHERE id = 1 AND $guess RETURNING id) SELECT * FROM w"
  refused hidden "MERGE INTO TBL t USING source s ON t.id = s.k AND $guess WHEN MATCHED THEN UPDATE SET amount = 11"
  refused hidden "INSERT INTO TBL (id, amount) VALUES (1, 4) ON CONFLICT (id) DO UPDATE SET amount = 77 WHERE $guess RETURNING id"
done
as_bob hidden "UPDATE TBL SET amount = 11 WHERE id = 1 AND EXISTS (SELECT m.* FROM marks m, TBL s WHERE s.code = 10) RETURNING id, amount"
as_bob blind_hidden "UPDATE TBL t SET amount = s.x FROM source s WHERE s.k = t.amount RETURNING t.amount, s.x"
as_bob blind_hidden "DELETE FROM TBL t USING source s WHERE s.k = t.amount AND s.k = 2 RETURNING t.amount, s.x"
as_bob made_hidden "INSERT INTO TBL VALUES ('1000', 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount RETURNING *"
as_bob made_hidden "INSERT INTO TBL VALUES ('2', 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = 500 RETURNING *"
as_bob maden_hidden "INSERT INTO TBL VALUES (1000, 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = excluded.amount RETURNING *"
as_bob maden_hidden "INSERT INTO TBL VALUES (2, 1, 4, 'x') ON CONFLICT (id) DO UPDATE SET amount = 500 RETURNING *"

on_both alias "UPDATE TBL AS excluded SET amount = excluded.amount + 1 WHERE excluded.id < 4 RETURNING excluded.*, old.amount"
on_both alias "UPDATE TBL AS excluded SET amount = 9 WHERE excluded.id = 3"
on_both alias "UPDATE TBL AS excluded SET id = excluded.id + 100 WHERE excluded.id < 4 RETURNING excluded.id"
on_both alias "UPDATE TBL AS excluded SET amount = s.x FROM source s WHERE s.k = excluded.id AND s.k < 4 RETURNING excluded.id, s.x"
on_both alias "DELETE FROM TBL AS excluded WHERE excluded.id > 9 RETURNING excluded.id"
on_both alias "MERGE INTO TBL AS excluded USING source s ON excluded.id = s.k AND s.k < 3 WHEN MATCHED THEN UPDATE SET amount = excluded.amount + s.x RETURNING excluded.id, s.k"
on_both alias "UPDATE TBL t SET amount = excluded.x FROM source excluded WHERE excluded.k = t.id AND excluded.k < 4 RETURNING t.id, excluded.x"
on_both alias "UPDATE TBL t SET amount = a.x FROM source a JOIN source b USING (k) AS rowbranch_key WHERE a.k = t.id AND a.k < 4 RETURNING t.id, a.x"
on_both alias "DELETE FROM TBL t USING source a JOIN source b USING (k) AS rowbranch_key WHERE a.k = t.id AND a.k < 4 RETURNING t.id, b.x"
on_both alias "UPDATE TBL t SET amount = x FROM (SELECT k, x FROM source) WHERE k = t.id AND k < 4 RETURNING *"
on_both alias "UPDATE TBL unnamed_subquery SET amount = x FROM (VALUES (1, 7), (2, 8)) AS v (k, x) WHERE v.k = unnamed_subquery.id RETURNING *"
on_both alias "DELETE FROM TBL t USING (SELECT k, x FROM source), (VALUES (1), (2)) WHERE k = t.id AND column1 = k RETURNING *"
for statement in "UPDATE excluded SET amount = excluded.amount + 1 WHERE id < 4 RETURNING *" "DELETE FROM excluded WHERE excluded.id < 4 RETURNING id" \
  "UPDATE excluded SET id = id + 100 WHERE id < 4 RETURNING id" "INSERT INTO excluded AS t (id, code) VALUES (3, 777), (301, 301) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING id"; do
  for branch in main f; do
    check "on $branch: $statement" "$(rolled_back $branch excluded "$statement")" \
      "$(q -v VERBOSITY=sqlstate -c "BEGIN" -c "ALTER TABLE excluded RENAME TO kept" -c "ALTER TABLE excluded_twin RENAME TO excluded" -c "$statement" \
        -c "SELECT 'row', id, code, amount, low FROM excluded ORDER BY id" -c "ROLLBACK" | sort)"
  done
done

check "merge of f" "$(on main -c "SELECT rowbranch.merge('f')" -c "SELECT id, amount FROM ints WHERE id IN (3, 602) ORDER BY id")" "6
3|8
602|6"
exit $status
