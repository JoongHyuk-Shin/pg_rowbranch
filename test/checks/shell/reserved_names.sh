#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_reserved" -c "CREATE DATABASE rb_reserved"
export PGDATABASE=rb_reserved
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text)" -c "INSERT INTO items VALUES (1, 'a'), (2, 'b')" \
  -c "CREATE TABLE keyed (id int PRIMARY KEY, rb_key int, val text)" -c "INSERT INTO keyed VALUES (1, 10, 'a'), (2, 20, 'b')"

names="rb_branch rb_seq rb_dead rb_until rb_old rb_new rb_was rb_parent"
check "the names enable() refuses" "$(q -c "SELECT array_to_string(rowbranch.reserved_columns(), ' ')")" "$names"
for name in $names; do
  setup -c "CREATE TABLE t_$name (id int PRIMARY KEY, $name int, val text)" -c "INSERT INTO t_$name VALUES (1, 5, 'a')"
  check "enable() of a table with a column named $name" "$(code main -c "SELECT rowbranch.enable('t_$name')")" "RB400"
  check "the message names the column $name" "$(q -c "SELECT rowbranch.enable('t_$name')" | grep -o 'has a column named [a-z_]*')" \
    "has a column named $name"
  check "t_$name stays a plain table with its rows" \
    "$(q -c "SELECT relkind FROM pg_class WHERE oid = 't_$name'::regclass" -c "SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 't_$name'::regclass" -c "SELECT id, $name, val FROM t_$name")" \
    "r
0
1|5|a"
done

setup -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'keyed']::regclass[]) t" -c "SELECT rowbranch.create_branch('f')"
for name in $names; do
  check "ADD COLUMN $name on an enabled table" "$(code main -c "ALTER TABLE items ADD COLUMN $name int")" "42701"
  check "ADD COLUMN IF NOT EXISTS $name on an enabled table" "$(code main -c "ALTER TABLE items ADD COLUMN IF NOT EXISTS $name int")" "42701"
  check "ADD COLUMN $name beside another ADD COLUMN" "$(code main -c "ALTER TABLE items ADD COLUMN extra int, ADD COLUMN $name int")" "42701"
  check "RENAME COLUMN val TO $name on an enabled table" "$(code main -c "ALTER TABLE items RENAME COLUMN val TO $name")" "42701"
done
check "the message of a refused ADD COLUMN" "$(q -c "ALTER TABLE items ADD COLUMN rb_old int" | grep -o 'ERROR: .*')" \
  "ERROR:  column name \"rb_old\" conflicts with a column name that branches use"
check "items after the refused statements" "$(q -c "SELECT string_agg(attname, ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'items'::regclass AND attnum > 0")" \
  "id,val"

check "a table with a column named rb_key on f" "$(on f -c "INSERT INTO keyed VALUES (3, 30, 'f') RETURNING rb_key" -c "UPDATE keyed SET rb_key = rb_key + 1 WHERE id = 1 RETURNING rb_key")" \
  "30
11"
check "ADD COLUMN and RENAME COLUMN to another rb_ name" "$(code main -c "ALTER TABLE items ADD COLUMN rb_note text" -c "ALTER TABLE items RENAME COLUMN val TO rb_val")" ""
check "diff of f" "$(q -c "SELECT tbl, pk, op FROM rowbranch.diff('f') ORDER BY 1, pk::text")" \
  "keyed|{\"id\": 1}|update
keyed|{\"id\": 3}|insert"
check "merge of f" "$(q -c "SELECT rowbranch.merge('f')" -c "SELECT id, rb_key, val FROM keyed ORDER BY id")" \
  "2
1|11|a
2|20|b
3|30|f"

answer() { local branch=$1; shift; on "$branch" -v VERBOSITY=sqlstate "$@"; }
same() { check "on $1: $2" "$(answer "$1" -c "${2//TBL/shop}")" "$(answer main -c "${2//TBL/twin}")"; }
enable() { for table in "$@"; do setup -c "SELECT rowbranch.enable('$table')"; done; }
database() {
  psql -X -q -d postgres -c "DROP DATABASE IF EXISTS $1" -c "CREATE DATABASE $1"
  export PGDATABASE=$1
  setup -c "CREATE EXTENSION pg_rowbranch"
}

database rb_reserved_words
setup -c "CREATE TABLE sample (id int PRIMARY KEY, code int UNIQUE, late int UNIQUE DEFERRABLE, part int, g int GENERATED ALWAYS AS (part + 1) STORED UNIQUE,
            v int GENERATED ALWAYS AS (part + 2) VIRTUAL, EXCLUDE USING btree (part WITH =))" \
  -c "CREATE UNIQUE INDEX ON sample ((code + 1)) WHERE part > 0" \
  -c "CREATE TABLE sample_kids (id int PRIMARY KEY, pid int REFERENCES sample ON DELETE CASCADE ON UPDATE CASCADE,
        g int REFERENCES sample (g), late int REFERENCES sample DEFERRABLE INITIALLY DEFERRED)" \
  -c "CREATE TABLE sample_plain (id int PRIMARY KEY, code int REFERENCES sample (code))"
enable sample sample_kids
columns=$(q -c "SELECT string_agg(format('%I int DEFAULT -1', word), ', ' ORDER BY word)
                  FROM (SELECT DISTINCT m.found[1] AS word FROM pg_proc p CROSS JOIN LATERAL regexp_matches(p.prosrc, '[a-z_][a-z0-9_]*', 'g') m(found)
                         WHERE p.pronamespace = 'rowbranch'::regnamespace AND p.proname ~ '^(apply|book|checks|fkeys)_[0-9]+\$') w
                 WHERE word <> ALL (rowbranch.reserved_columns()) AND length(word) < 60 AND word NOT IN ('id', 'code', 'part', 'turn', 'pid', 'pcode')
                   AND word NOT IN ('xmin', 'xmax', 'cmin', 'cmax', 'ctid', 'tableoid')")
functions=$(q -c "SELECT string_agg(DISTINCT regexp_replace(p.proname, '_[0-9]+\$', ''), ' ') FROM pg_proc p
                   WHERE p.pronamespace = 'rowbranch'::regnamespace AND p.proname ~ '^(apply|book|checks|fkeys)_[0-9]+\$'")
check "the generated functions whose words become columns" "$functions" "apply book checks fkeys"
for word in v_seq v_branch v_last_fork v_written v_fork v_rel v_dup v_bad v_late v_gone vars e f tg_relid tg_op found; do
  grep -qiw "$word int DEFAULT" <<<"${columns//\"/}" || columns="$columns, $word int DEFAULT -1"
done
check "there are many such columns" "$([ "$(grep -o 'DEFAULT' <<<"$columns" | wc -l)" -gt 100 ] && echo yes)" "yes"
for t in shop twin; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, code int UNIQUE, part int, turn int, $columns, EXCLUDE USING btree (part WITH =),
              EXCLUDE USING btree (turn WITH =) DEFERRABLE INITIALLY DEFERRED)" \
    -c "INSERT INTO $t (id, code, part, turn) SELECT k, k * 10, k, k FROM generate_series(1, 12) k" \
    -c "CREATE TABLE ${t}_kids (id int PRIMARY KEY, pid int REFERENCES $t ON DELETE CASCADE ON UPDATE CASCADE, pcode int REFERENCES $t (code), $columns)" \
    -c "INSERT INTO ${t}_kids (id, pid, pcode) SELECT k * 10, k, NULL FROM generate_series(1, 8) k UNION ALL VALUES (99, 9, 100)" \
    -c "CREATE TABLE ${t}_plain (id int PRIMARY KEY, code int REFERENCES $t (code))" \
    -c "INSERT INTO ${t}_plain VALUES (1, 110)"
done
enable shop shop_kids
setup -c "SELECT rowbranch.create_branch('f')"
for side in "main 1 2 3 4" "f 5 6 7 8"; do
  read -r branch a b c d <<<"$side"
  same "$branch" "INSERT INTO TBL (id, code, part, v_seq) VALUES (1$a, 1${a}0, 1$a, 4) ON CONFLICT (id) DO UPDATE SET v_seq = excluded.v_seq RETURNING id, v_seq, v_branch"
  same "$branch" "INSERT INTO TBL (id, code, part) VALUES (2$a, 2${a}0, 2$a) RETURNING *"
  same "$branch" "INSERT INTO TBL (id, code, part) VALUES (3$a, 120, 3$a)"
  same "$branch" "INSERT INTO TBL (id, code, part) VALUES (3$a, 3${a}0, 12)"
  same "$branch" "INSERT INTO TBL (id, code, turn) VALUES (3$a, 3${a}0, 12)"
  same "$branch" "UPDATE TBL SET code = code + 5 WHERE id = 2$a RETURNING code"
  same "$branch" "UPDATE TBL SET code = 120 WHERE id = 2$a"
  same "$branch" "UPDATE TBL SET v_seq = v_seq + 3, v_branch = v_seq + v_branch, found = 9 WHERE id = $b RETURNING v_seq, v_branch, found"
  same "$branch" "UPDATE TBL SET id = id + 100 WHERE id = $c RETURNING id, v_seq, v_last_fork"
  same "$branch" "WITH moved AS (UPDATE TBL SET id = id + 100, part = part + 100 WHERE id IN ($a, $b) RETURNING id, part) SELECT * FROM moved ORDER BY id"
  same "$branch" "DELETE FROM TBL WHERE id = $d RETURNING id, v_written"
  same "$branch" "DELETE FROM TBL WHERE id = 11"
  same "$branch" "UPDATE TBL SET code = 5 WHERE id = 11"
  same "$branch" "INSERT INTO TBL (id, code, v_seq) VALUES (4$a, 2${a}5, 6) ON CONFLICT (code) DO UPDATE SET v_seq = excluded.v_seq + TBL.v_seq RETURNING id, v_seq"
  same "$branch" "MERGE INTO TBL t USING (VALUES (2$a), (5$a)) k(n) ON t.id = k.n WHEN MATCHED THEN UPDATE SET e = t.e + k.n WHEN NOT MATCHED THEN INSERT (id, code) VALUES (k.n, -k.n) RETURNING t.id, t.e"
  same "$branch" "INSERT INTO TBL_kids (id, pid) VALUES (9$a, 999)"
  same "$branch" "INSERT INTO TBL_kids (id, pid) VALUES (9$a, 2$a) RETURNING *"
  same "$branch" "UPDATE TBL_kids SET pid = 999, v_rel = v_rel + 1 WHERE id = 9$a"
  same "$branch" "UPDATE TBL_kids SET v_rel = v_rel + 1 WHERE id = 9$a RETURNING v_rel"
done
same f "UPDATE TBL SET v_seq = 3 WHERE id = 10 RETURNING id, v_seq"
same f "WITH gone AS (DELETE FROM TBL WHERE id IN (9, 10) RETURNING id) SELECT * FROM gone ORDER BY id"
check "f keeps its base of a row that main updated" "$(on f -c "SELECT id, code, v_seq, v_branch, found FROM shop WHERE id = 2")" "2|20|-1|-1|-1"
check "f keeps its base of a row that main moved and of one that main deleted" "$(on f -c "SELECT id, v_seq FROM shop WHERE id IN (3, 4) ORDER BY id")" "3|-1
4|-1"
check "merge of f into main" "$(answer main -c "SELECT rowbranch.merge('f') > 0")" "t"
same main "SELECT * FROM TBL ORDER BY id"
same main "SELECT * FROM TBL_kids ORDER BY id"

for word in v_seq v_branch v_last_fork v_written v_rel v_bad e found vars; do
  database rb_reserved_key
  for t in shop twin; do
    setup -c "CREATE TABLE $t ($word int PRIMARY KEY, code int UNIQUE, n int, g int GENERATED ALWAYS AS (n + 1) STORED UNIQUE, v int GENERATED ALWAYS AS ($word + n) VIRTUAL)" \
      -c "INSERT INTO $t SELECT k, k * 10, k FROM generate_series(1, 9) k" \
      -c "CREATE TABLE ${t}_kids (id int PRIMARY KEY, $word int REFERENCES $t ON DELETE CASCADE ON UPDATE CASCADE, n int)" \
      -c "INSERT INTO ${t}_kids SELECT k, k, k FROM generate_series(1, 6) k" \
      -c "CREATE TABLE ${t}_plain (id int PRIMARY KEY, g int REFERENCES $t (g))" -c "INSERT INTO ${t}_plain VALUES (1, 10)"
  done
  enable shop shop_kids
  setup -c "SELECT rowbranch.create_branch('f')"
  for side in "main 1 2 3" "f 4 5 6"; do
    read -r branch a b c <<<"$side"
    same "$branch" "INSERT INTO TBL ($word, code, n) VALUES (1$a, 1${a}0, 2$a) RETURNING $word, g, v"
    same "$branch" "INSERT INTO TBL ($word, code, n) VALUES ($a, 1, 8$a) ON CONFLICT ($word) DO UPDATE SET n = excluded.n RETURNING $word, n, v"
    same "$branch" "UPDATE TBL SET $word = 8 WHERE $word = $a"
    same "$branch" "UPDATE TBL SET $word = $word + 100 WHERE $word = $b RETURNING $word, v"
    same "$branch" "UPDATE TBL SET n = n + 50 WHERE $word = 1$a RETURNING $word, g, v"
    same "$branch" "UPDATE TBL SET n = n + 50 WHERE $word = 9"
    same "$branch" "DELETE FROM TBL WHERE $word = $c RETURNING $word, v"
    same "$branch" "INSERT INTO TBL_kids VALUES (3$a, 999, 1)"
    same "$branch" "UPDATE TBL_kids SET $word = 1$a WHERE id = $a RETURNING $word"
  done
  check "f keeps its base of the rows main changed, key $word" "$(on f -c "SELECT $word, code, n, g, v FROM shop WHERE $word IN (1, 2, 3) ORDER BY 1")" "1|10|1|2|2
2|20|2|3|4
3|30|3|4|6"
  check "merge of f into main, key $word" "$(answer main -c "SELECT rowbranch.merge('f') > 0")" "t"
  same main "SELECT * FROM TBL ORDER BY $word"
  same main "SELECT * FROM TBL_kids ORDER BY id"
done

database rb_reserved_odd
number=0
for name in '$b$' '$1' 'chain_of(v_branch,' 'a%1$s%L' "it's" 'back\slash' 'two
lines'; do
  number=$((number + 1))
  for t in shop twin; do
    setup -c "CREATE TABLE $t$number (id int PRIMARY KEY, \"$name\" int UNIQUE, g int GENERATED ALWAYS AS (\"$name\" + 1) STORED UNIQUE)" \
      -c "INSERT INTO $t$number SELECT k, k * 10 FROM generate_series(1, 6) k" \
      -c "CREATE TABLE $t${number}_kids (id int PRIMARY KEY, \"$name\" int REFERENCES $t$number (\"$name\"))" -c "INSERT INTO $t${number}_kids VALUES (1, 50)" \
      -c "CREATE TABLE $t${number}_plain (id int PRIMARY KEY, g int REFERENCES $t$number (g))" -c "INSERT INTO $t${number}_plain VALUES (1, 61)"
  done
  enable "shop$number" "shop${number}_kids"
done
setup -c "SELECT rowbranch.create_branch('f')"
for ((n = 1; n <= number; n++)); do
  for side in "main 1 2" "f 3 4"; do
    read -r branch a b <<<"$side"
    same "$branch" "INSERT INTO TBL$n VALUES (1$a, 1${a}0) RETURNING *"
    same "$branch" "INSERT INTO TBL$n VALUES (2$a, 50)"
    same "$branch" "DELETE FROM TBL$n WHERE id = $b RETURNING *"
    same "$branch" "DELETE FROM TBL$n WHERE id = 5"
    same "$branch" "DELETE FROM TBL$n WHERE id = 6"
    same "$branch" "UPDATE TBL$n SET id = id + 100 WHERE id = $a RETURNING *"
    same "$branch" "INSERT INTO TBL${n}_kids VALUES (9$a, 999)"
    same "$branch" "INSERT INTO TBL${n}_kids VALUES (9$a, 1${a}0) RETURNING *"
  done
done
check "merge of f, odd names" "$(answer main -c "SELECT rowbranch.merge('f') > 0")" "t"
for ((n = 1; n <= number; n++)); do
  same main "SELECT * FROM TBL$n ORDER BY id"
done

database rb_reserved_role
psql -X -q -d postgres -c "DROP ROLE IF EXISTS rb_reserved_owner" -c "CREATE ROLE rb_reserved_owner" 2>/dev/null
setup -c "CREATE SCHEMA own AUTHORIZATION rb_reserved_owner" -c "GRANT USAGE ON SCHEMA rowbranch TO rb_reserved_owner" \
  -c "GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO rb_reserved_owner"
name='$b$;ALTER ROLE rb_reserved_owner CREATEROLE;SELECT $b$'
q -c "SET ROLE rb_reserved_owner" -c "SET check_function_bodies = off" -c "CREATE TABLE own.shop (id int PRIMARY KEY, \"$name\" int)" \
  -c "SELECT rowbranch.enable('own.shop')" -c "ALTER TABLE own.shop ADD COLUMN other int" >/dev/null
check "a column name runs nothing as the role that made the extension" \
  "$(q -c "SELECT r.rolcreaterole, (SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 'own.shop'::regclass) FROM pg_roles r WHERE rolname = 'rb_reserved_owner'")" "f|1"
setup -c "DROP TABLE own.shop" -c "DROP SCHEMA own" -c "REVOKE ALL ON SCHEMA rowbranch FROM rb_reserved_owner" \
  -c "REVOKE ALL ON FUNCTION rowbranch.enable(regclass) FROM rb_reserved_owner" -c "DROP ROLE rb_reserved_owner"

database rb_reserved_keyed
for t in shop twin; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, seq int, layer int)" -c "INSERT INTO $t SELECT k, k, k FROM generate_series(1, 4) k"
  for name in seq layer; do
    setup -c "CREATE TABLE ${t}_$name ($name int PRIMARY KEY, n int)" -c "INSERT INTO ${t}_$name SELECT k, k FROM generate_series(1, 4) k"
  done
  setup -c "CREATE TABLE ${t}_order (id int PRIMARY KEY, code int UNIQUE, rowbranch_order int DEFAULT 7)" -c "INSERT INTO ${t}_order SELECT k, k FROM generate_series(1, 4) k"
done
enable shop shop_seq shop_layer shop_order
setup -c "SELECT rowbranch.create_branch('f')"
for side in "main 1 2" "f 3 4"; do
  read -r branch a b <<<"$side"
  same "$branch" "UPDATE TBL SET seq = seq + 10, layer = layer + seq WHERE id = $a"
  for name in seq layer; do
    same "$branch" "UPDATE TBL_$name SET n = $name + 10 WHERE $name = $a"
    same "$branch" "DELETE FROM TBL_$name WHERE $name = $b"
  done
  same "$branch" "INSERT INTO TBL_order (id, code) VALUES (1$a, 1), (1$a, 1$a), (2$a, 2$a) ON CONFLICT DO NOTHING RETURNING *"
  same "$branch" "INSERT INTO TBL_order VALUES (1$a, 5, 1), (3$a, 1$a, 2) ON CONFLICT (code) DO UPDATE SET rowbranch_order = excluded.rowbranch_order + 1 WHERE TBL_order.id > 0"
  same "$branch" "INSERT INTO TBL_order VALUES (3$a, 1$a, 2), (4$a, 2$a, 3) ON CONFLICT (code) DO UPDATE SET rowbranch_order = excluded.rowbranch_order + 1 WHERE TBL_order.id > 0"
done
check "merge of f, columns named seq, layer and rowbranch_order" "$(answer main -c "SELECT rowbranch.merge('f')")" "7"
same main "SELECT * FROM TBL ORDER BY id"
same main "SELECT * FROM TBL_order ORDER BY id"
same main "SELECT * FROM TBL_seq ORDER BY seq"
same main "SELECT * FROM TBL_layer ORDER BY layer"
check "a statement cannot name the number of its write" "$(answer main -c "UPDATE shop_seq SET n = rb_seq WHERE seq = 1" -c "UPDATE shop_seq SET n = layer WHERE seq = 1")" \
  "ERROR:  42703
ERROR:  42703"

database rb_reserved_drawn
setup -c "CREATE TABLE drawn (id int PRIMARY KEY, val text)" -c "INSERT INTO drawn SELECT k, 'v' || k FROM generate_series(1, 5) k"
enable drawn
setup -c "SELECT rowbranch.create_branch('f')" -c "UPDATE drawn SET val = 'm' WHERE id = 1" -c "SET rowbranch.branch = 'f'" -c "UPDATE drawn SET val = 'f' WHERE id = 2"
for name in src rid rs img from_src from_rid c1; do
  check "ADD COLUMN $name with a drawn default" \
    "$(answer main -c "ALTER TABLE drawn ADD COLUMN $name int GENERATED BY DEFAULT AS IDENTITY" -c "SELECT count(*), count($name), count(DISTINCT $name) FROM drawn")" "5|5|5"
  check "f reads the $name that main drew for the rows both have" \
    "$(on f -c "SELECT count($name), string_agg($name::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn")" \
    "$(on main -c "SELECT count($name), string_agg($name::text, ',' ORDER BY id) FILTER (WHERE id > 2) FROM drawn")"
done
exit $status
