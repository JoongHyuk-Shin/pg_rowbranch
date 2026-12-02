#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_added_policies" \
  -c "DROP ROLE IF EXISTS rb_ap_bob" -c "CREATE DATABASE rb_added_policies" -c "CREATE ROLE rb_ap_bob"
export PGDATABASE=rb_added_policies
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1 </dev/null; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }

setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE allowed (v int)" -c "INSERT INTO allowed SELECT generate_series(4, 899)" \
  -c "GRANT SELECT ON allowed TO rb_ap_bob" -c "CREATE FUNCTION five() RETURNS int LANGUAGE plpgsql VOLATILE AS 'BEGIN RETURN 5; END'" \
  -c "CREATE TYPE colour AS ENUM ('red', 'blue')"
SHAPES=()

# make <name> <statement>...: makes and enables <name> and its plain twins <name>_main and <name>_f, then changes them.
make() {
  local name=$1 table
  SHAPES+=("$name")
  for table in $name ${name}_main ${name}_f; do
    setup -c "CREATE TABLE $table (id int PRIMARY KEY, a int, b text, c int)" \
      -c "INSERT INTO $table SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k" \
      -c "GRANT SELECT, INSERT, UPDATE, DELETE ON $table TO rb_ap_bob"
  done
  setup -c "SELECT rowbranch.enable('$name')"
  change "$@"
}
# change <name> <statement>...: every statement on all three tables, which must answer alike. {t} is the table, again is
# rowbranch.disable() and enable() of the enabled one.
change() {
  local name=$1 sql plain enabled
  shift
  for sql in "$@"; do
    if [ "$sql" = again ]; then
      setup -c "SELECT rowbranch.disable('$name')" -c "SELECT rowbranch.enable('$name')"
      continue
    fi
    enabled=$(q -c "${sql//\{t\}/$name}")
    for plain in ${name}_main ${name}_f; do
      check "$name: $sql ($plain)" "$enabled" "$(q -c "${sql//\{t\}/$plain}")"
    done
  done
}
# answers <table> <offset> <statement>...: the statements on one table, in one session of bob, each behind its own text.
answers() {
  local table=$1 offset=$2 sql number=0 commands=(-c "SET ROLE rb_ap_bob")
  shift 2
  for sql in "$@"; do
    number=$((number + 1))
    sql=${sql//\{t\}/$table}
    sql=${sql//\{n\}/$offset}
    commands+=(-c "\\echo -- $number" -c "$sql")
  done
  q "${commands[@]}"
}
# compare <table> <what> <statement>...: the statements on main and on f, each against the plain twin of that branch.
compare() {
  local table=$1 what=$2 branch number enabled plain got want rows
  shift 2
  for branch in main f; do
    number=$([ $branch = main ] && echo 1000 || echo 2000)
    enabled=$(PGOPTIONS="-c rowbranch.branch=$branch" answers "$table" $number "$@")
    plain=$(answers "${table}_$branch" $number "$@")
    number=0
    for sql in "$@"; do
      number=$((number + 1))
      got=$(sed -n "/^-- $number\$/,/^-- $((number + 1))\$/p" <<<"$enabled" | sort)
      want=$(sed -n "/^-- $number\$/,/^-- $((number + 1))\$/p" <<<"$plain" | sort)
      check "$table, $what on $branch: $sql" "$got" "$want"
    done
    rows="SELECT string_agg(r::text, ' ' ORDER BY id) FROM"
    check "$table, rows after $what on $branch" "$(PGOPTIONS="-c rowbranch.branch=$branch" q -c "$rows $table r")" "$(q -c "$rows ${table}_$branch r")"
  done
}

RLS="ALTER TABLE {t} ENABLE ROW LEVEL SECURITY"
POLICY="CREATE POLICY p ON {t} USING (zebra > 3) WITH CHECK (zebra < 900)"
ADD="ALTER TABLE {t} ADD COLUMN zebra int DEFAULT 5"

make enabled_again "$ADD" "$RLS" "$POLICY" again
make gap_enabled_again "ALTER TABLE {t} ADD COLUMN gone int" "$ADD" "ALTER TABLE {t} DROP COLUMN gone" "$RLS" "$POLICY" again
for name in added after_gap after_drop volatile with_subquery restrictive retyped renamed generated per_command bob_owned virtual altered column_grants shifted; do
  make $name
done
setup -c "SELECT rowbranch.create_branch('f')"

change enabled_again "ALTER TABLE {t} ADD COLUMN yak text DEFAULT 'y'" "CREATE POLICY r ON {t} AS RESTRICTIVE FOR UPDATE USING (yak = 'y')"
change added "$ADD" "$RLS" "$POLICY"
change after_gap "ALTER TABLE {t} ADD COLUMN gone int" "$ADD" "ALTER TABLE {t} DROP COLUMN gone" "$RLS" "$POLICY"
change after_drop "ALTER TABLE {t} DROP COLUMN a" "ALTER TABLE {t} ADD COLUMN a int DEFAULT 1" "$ADD" "$RLS" "$POLICY" \
  "CREATE POLICY r ON {t} AS RESTRICTIVE USING (b IS DISTINCT FROM 'b29' AND a IS NOT NULL AND c IS DISTINCT FROM 24)"
change volatile "ALTER TABLE {t} ADD COLUMN zebra int DEFAULT five()" "$RLS" "$POLICY"
change with_subquery "$ADD" "$RLS" \
  "CREATE POLICY p ON {t} USING (EXISTS (SELECT 1 FROM allowed WHERE v = zebra)) WITH CHECK (zebra IN (SELECT v FROM allowed))"
change restrictive "$ADD" "ALTER TABLE {t} ADD COLUMN yak text DEFAULT 'y'" "$RLS" "$POLICY" \
  "CREATE POLICY r ON {t} AS RESTRICTIVE FOR UPDATE USING (yak = 'y' AND zebra < 800) WITH CHECK (yak <> 'n')" \
  "CREATE POLICY d ON {t} AS RESTRICTIVE FOR DELETE USING (yak = 'y' AND id <> 12)"
change retyped "$ADD" "ALTER TABLE {t} ALTER COLUMN zebra TYPE bigint" "ALTER TABLE {t} ALTER COLUMN c TYPE text" "$RLS" "$POLICY" \
  "CREATE POLICY r ON {t} AS RESTRICTIVE USING (c <> 'no')"
change renamed "ALTER TABLE {t} ADD COLUMN horse int DEFAULT 5" "$RLS" "CREATE POLICY p ON {t} USING (horse > 3) WITH CHECK (horse < 900)" \
  "ALTER TABLE {t} RENAME COLUMN horse TO zebra"
change generated "$ADD" "ALTER TABLE {t} ADD COLUMN twice int GENERATED ALWAYS AS (zebra * 2) STORED" "$RLS" \
  "CREATE POLICY p ON {t} USING (twice > 6) WITH CHECK (twice < 1800)"
change per_command "$ADD" "ALTER TABLE {t} ADD COLUMN mark colour NOT NULL DEFAULT 'red'" "$RLS" \
  "CREATE POLICY s ON {t} FOR SELECT USING (zebra > 3)" "CREATE POLICY i ON {t} FOR INSERT WITH CHECK (zebra < 900 AND mark = 'red')" \
  "CREATE POLICY u ON {t} FOR UPDATE USING (mark = 'red') WITH CHECK (zebra < 900)" "CREATE POLICY d ON {t} FOR DELETE USING (id <> 12 AND mark = 'red')"
change bob_owned "ALTER TABLE {t} OWNER TO rb_ap_bob" "$ADD" "$RLS" "ALTER TABLE {t} FORCE ROW LEVEL SECURITY" "$POLICY"
change shifted "ALTER TABLE {t} DROP COLUMN a" "$ADD" "$RLS" "CREATE POLICY p ON {t} USING (c > 3) WITH CHECK (zebra < 900)"
change virtual "$ADD" "ALTER TABLE {t} ADD COLUMN twice int GENERATED ALWAYS AS (zebra * 2) VIRTUAL" "$RLS" \
  "CREATE POLICY p ON {t} USING (twice > 6) WITH CHECK (twice < 1800)"
change altered "$RLS" "CREATE POLICY p ON {t} USING (a > 3) WITH CHECK (a < 900)" "$ADD" \
  "ALTER TABLE {t} ADD COLUMN yak text DEFAULT 'y'" "CREATE POLICY r ON {t} AS RESTRICTIVE USING (yak = 'n')" \
  "ALTER POLICY p ON {t} USING (zebra > 3) WITH CHECK (zebra < 900)" "ALTER TABLE {t} DROP COLUMN yak" "ALTER TABLE {t} DROP COLUMN yak CASCADE"
change column_grants "$ADD" "ALTER TABLE {t} ADD COLUMN hidden int DEFAULT 5" "$RLS" \
  "CREATE POLICY p ON {t} USING (hidden > 3 AND zebra > 3) WITH CHECK (zebra < 900)" \
  "REVOKE SELECT, INSERT, UPDATE ON {t} FROM rb_ap_bob" \
  "GRANT SELECT (id, a, b, c, zebra), INSERT (id, a, b, c, zebra), UPDATE (id, a, b, c, zebra) ON {t} TO rb_ap_bob"

WRITES=(
  "UPDATE {t} SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra"
  "UPDATE {t} SET zebra = 2 WHERE id = 5"
  "UPDATE {t} SET zebra = 1000 WHERE id = 5"
  "UPDATE {t} SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id"
  "UPDATE {t} SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b"
  "UPDATE {t} SET c = t2.id FROM {t} t2 WHERE t2.id = {t}.id + 1 AND {t}.id = 9 AND t2.zebra > 3 RETURNING {t}.id, {t}.c, t2.zebra"
  "UPDATE {t} x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v"
  "UPDATE {t} SET id = id + {n} WHERE id = 11 RETURNING id, zebra"
  "UPDATE {t} SET b = (SELECT max(b) FROM {t} WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b"
  "UPDATE {t} SET b = 'sub' WHERE id IN (SELECT id FROM {t} WHERE zebra = 5 AND id > 28) RETURNING id"
  "DELETE FROM {t} WHERE zebra = 5 AND id = 12 RETURNING id, zebra"
  "DELETE FROM {t} WHERE id = 13"
  "DELETE FROM {t} USING allowed WHERE v = zebra AND id = 14 RETURNING id, v"
  "WITH d AS (DELETE FROM {t} WHERE id = 15 RETURNING id, zebra) SELECT * FROM d"
  "WITH u AS (UPDATE {t} SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u"
  "INSERT INTO {t} (id, zebra) VALUES ({n} + 20, 6) RETURNING id, zebra"
  "INSERT INTO {t} (id, zebra) VALUES ({n} + 21, 1000)"
  "INSERT INTO {t} (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra"
  "INSERT INTO {t} (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING"
  "INSERT INTO {t} (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000"
  "INSERT INTO {t} (id, zebra) VALUES ({n} + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = {t}.zebra + excluded.zebra RETURNING id, zebra"
  "MERGE INTO {t} x USING (VALUES (19), (20), ({n} + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra"
  "MERGE INTO {t} x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000"
  "MERGE INTO {t} x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b"
  "MERGE INTO {t} x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE"
  "SELECT id, zebra FROM {t} WHERE id = 23 FOR UPDATE"
  "SELECT id, zebra FROM {t} WHERE zebra = 5 AND id = 24 FOR SHARE"
  "SELECT id FROM {t} WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED"
  "PREPARE w AS UPDATE {t} SET c = 100 + \$1 WHERE id = \$1 RETURNING id, c"
  "EXECUTE w(27)"
  "EXECUTE w(28)"
  "SELECT count(*), sum(zebra) FROM {t}"
)
for table in "${SHAPES[@]}"; do
  compare "$table" "writes" "${WRITES[@]}"
done

for table in "${SHAPES[@]}"; do
  for plain in $table ${table}_main ${table}_f; do
    setup -c "CREATE VIEW ${plain}_v AS SELECT id, zebra AS stripes, b FROM $plain WHERE id > 0 WITH CHECK OPTION" \
      -c "CREATE VIEW ${plain}_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM $plain" \
      -c "GRANT SELECT, INSERT, UPDATE, DELETE ON ${plain}_v, ${plain}_i TO rb_ap_bob" \
      -c "CREATE FUNCTION ${plain}_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE $plain SET b = ''sql'' WHERE id = k RETURNING zebra'" \
      -c "CREATE FUNCTION ${plain}_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE $plain SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END'"
  done
  compare "$table" "writes through views and functions" \
    "UPDATE {t}_v SET b = 'v' WHERE id = 7 RETURNING id, stripes" \
    "UPDATE {t}_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes" \
    "UPDATE {t}_i SET stripes = 1000 WHERE id = 8" \
    "DELETE FROM {t}_i WHERE id = 10 AND stripes < 900 RETURNING stripes" \
    "INSERT INTO {t}_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes" \
    "SELECT {t}_sql(25)" "SELECT {t}_pl(26)" "SELECT {t}_sql(27)" "SELECT {t}_sql(5000)" \
    "UPDATE {t} SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c" \
    "UPDATE {t} SET b = 'x' FROM (SELECT id AS k FROM {t} WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE {t}.id = s.k + 1 AND s.k = 24 RETURNING {t}.id, v" \
    "DELETE FROM {t} x WHERE id = 23 AND EXISTS (SELECT 1 FROM {t} y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id" \
    "WITH u AS (UPDATE {t} SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM {t} WHERE id = 8 RETURNING zebra) SELECT * FROM u, d"
done

for table in "${SHAPES[@]}"; do
  setup -c "UPDATE $table SET zebra = 2 WHERE id BETWEEN 1 AND 4" -c "UPDATE ${table}_main SET zebra = 2 WHERE id BETWEEN 1 AND 4" \
    -c "SET rowbranch.branch = 'f'" -c "UPDATE $table SET zebra = 2 WHERE id BETWEEN 3 AND 6" -c "UPDATE ${table}_f SET zebra = 2 WHERE id BETWEEN 3 AND 6"
  compare "$table" "writes of rows the policy hides" \
    "SELECT id FROM {t} WHERE id < 8 ORDER BY id" \
    "UPDATE {t} SET b = 'taken' WHERE id < 8 RETURNING id, b" \
    "UPDATE {t} SET zebra = 8 WHERE id = 3" \
    "DELETE FROM {t} WHERE id BETWEEN 2 AND 5 RETURNING id" \
    "MERGE INTO {t} x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id" \
    "MERGE INTO {t} x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE" \
    "INSERT INTO {t} (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up'" \
    "INSERT INTO {t} (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING" \
    "SELECT id FROM {t} WHERE id < 8 ORDER BY id FOR UPDATE" \
    "UPDATE {t} SET b = b || '!' WHERE id > 25 AND zebra > 3"
done

check "the server is still up" "$(q -c "SELECT 1")" "1"
exit $status
