#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/merge_failing_virtual_$(date +%s%N)
initdb -D $D -A trust -U postgres --no-sync >/dev/null || exit 1
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || { tail -3 $D.log; exit 1; }
trap 'pg_ctl -D $D -m fast stop >/dev/null' EXIT
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres"
failures=0
check() {
  if [ "$2" == "$3" ]; then echo "ok   $1"; else failures=$((failures + 1)); echo "FAIL $1: expected [$3], got [$2]"; fi
}
fresh() { $P -d postgres -c "CREATE DATABASE $1" >/dev/null || exit 1; }
as() { local db=$1 branch=$2 role=$3; shift 3; $P -v VERBOSITY=sqlstate -d "$db" -c "SET rowbranch.branch = '$branch'" -c "SET ROLE $role" -c "$*" 2>&1 \
  | sed -E 's/^ERROR:  ([0-9A-Z]{5})$/\1/' | tr '\n' ' '; }
on() { as "$1" "$2" postgres "$3"; }

$P -d postgres -c "CREATE ROLE by_a; CREATE ROLE by_g" >/dev/null || exit 1
fresh gen
$P -d gen -c "CREATE EXTENSION pg_rowbranch;
  CREATE TABLE gen (id int PRIMARY KEY, a int, b int, g int GENERATED ALWAYS AS (a / b) VIRTUAL, t text GENERATED ALWAYS AS ('x' || a) VIRTUAL);
  INSERT INTO gen VALUES (1, 10, 2), (2, 20, 4), (3, 30, 5), (4, 40, 8), (5, 50, 5);
  SELECT rowbranch.enable('gen'); SELECT rowbranch.create_branch('f')" >/dev/null || exit 1
on gen f "UPDATE gen SET b = 0 WHERE id = 1; INSERT INTO gen VALUES (6, 5, 0); DELETE FROM gen WHERE id = 4; UPDATE gen SET a = 51 WHERE id = 5" >/dev/null
check "reading g on f, as on a plain table" "$(on gen f "SELECT g FROM gen WHERE id = 1")" "22012 "
check "diff lists the four changed rows" "$(on gen main "SELECT pk, op FROM rowbranch.diff('f') ORDER BY pk::text")" \
  '{"id": 1}|update {"id": 4}|delete {"id": 5}|update {"id": 6}|insert '
check "old_row and new_row of the row whose g f made impossible: g is left out of new_row, t is computed" \
  "$(on gen main "SELECT old_row, new_row FROM rowbranch.diff('f') WHERE pk = '{\"id\": 1}'")" \
  '{"a": 10, "b": 2, "g": 5, "t": "x10", "id": 1}|{"a": 10, "b": 0, "t": "x10", "id": 1} '
check "new_row of the row f inserted with b = 0" "$(on gen main "SELECT old_row, new_row FROM rowbranch.diff('f') WHERE pk = '{\"id\": 6}'")" \
  '|{"a": 5, "b": 0, "t": "x5", "id": 6} '
check "old_row of the row f deleted" "$(on gen main "SELECT old_row, new_row FROM rowbranch.diff('f') WHERE pk = '{\"id\": 4}'")" \
  '{"a": 40, "b": 8, "g": 5, "t": "x40", "id": 4}| '
check "new_row of a row whose g can be computed is to_jsonb of the row on f" \
  "$(on gen main "SELECT new_row FROM rowbranch.diff('f') WHERE pk = '{\"id\": 5}'")" "$(on gen f "SELECT to_jsonb(gen) FROM gen WHERE id = 5")"
wanted=$(on gen f "SELECT id, a, b FROM gen ORDER BY id")
check "merge of f" "$(on gen main "SELECT rowbranch.merge('f')")" "4 "
check "main has the rows of f" "$(on gen main "SELECT id, a, b FROM gen ORDER BY id")" "$wanted"
check "nothing is left to merge" "$(on gen main "SELECT count(*) FROM rowbranch.diff('f')")" "0 "

on gen main "SELECT rowbranch.create_branch('g')" >/dev/null
on gen g "UPDATE gen SET a = 11 WHERE id = 1; UPDATE gen SET a = 31 WHERE id = 3" >/dev/null
check "old_row of a row whose g could not be computed before the branch was made" \
  "$(on gen main "SELECT old_row FROM rowbranch.diff('g') WHERE pk = '{\"id\": 1}'")" '{"a": 10, "b": 0, "t": "x10", "id": 1} '
wanted=$(on gen g "SELECT id, a, b FROM gen ORDER BY id")
check "merge of g" "$(on gen main "SELECT rowbranch.merge('g')")" "2 "
check "main has the rows of g" "$(on gen main "SELECT id, a, b FROM gen ORDER BY id")" "$wanted"

on gen main "SELECT rowbranch.create_branch('h')" >/dev/null
on gen h "UPDATE gen SET a = 12 WHERE id = 1" >/dev/null
on gen main "UPDATE gen SET a = 13 WHERE id = 1" >/dev/null
before=$(on gen main "SELECT id, a, b FROM gen ORDER BY id")
check "conflicts on a row whose g cannot be computed in any of the three versions" \
  "$(on gen main "SELECT pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('h')")" \
  '{"id": 1}|{"a": 11, "b": 0, "t": "x11", "id": 1}|{"a": 12, "b": 0, "t": "x12", "id": 1}|{"a": 13, "b": 0, "t": "x13", "id": 1} '
check "merge of h is refused for that conflict" "$(on gen main "SELECT rowbranch.merge('h')")" "RB409 "
check "main keeps its rows" "$(on gen main "SELECT id, a, b FROM gen ORDER BY id")" "$before"

on gen main "SELECT rowbranch.create_branch('k')" >/dev/null
on gen k "UPDATE gen SET b = 3 WHERE id = 3" >/dev/null
on gen main "UPDATE gen SET b = 0 WHERE id = 3" >/dev/null
check "a conflict where only the parent's version cannot compute g" \
  "$(on gen main "SELECT base_row->'g', branch_row->'g', parent_row ? 'g' FROM rowbranch.conflicts('k')")" "6|10|f "

fresh casts
$P -d casts -c "CREATE EXTENSION pg_rowbranch;
  CREATE TABLE num (id int PRIMARY KEY, s text, n int GENERATED ALWAYS AS (s::int) VIRTUAL, w int GENERATED ALWAYS AS (length(s) * 1000000000) VIRTUAL);
  INSERT INTO num VALUES (1, '7'), (2, '8'); SELECT rowbranch.enable('num'); SELECT rowbranch.create_branch('f')" >/dev/null || exit 1
on casts f "UPDATE num SET s = 'seven' WHERE id = 1" >/dev/null
check "reading the two columns on f, as on a plain table" "$(on casts f "SELECT n FROM num WHERE id = 1"; on casts f "SELECT w FROM num WHERE id = 1")" "22P02 22003 "
check "new_row leaves out both columns, each failing with its own error" "$(on casts main "SELECT new_row FROM rowbranch.diff('f')")" \
  '{"s": "seven", "id": 1} '
check "merge of that branch" "$(on casts main "SELECT rowbranch.merge('f')")" "1 "

fresh policed
$P -d policed -c "CREATE EXTENSION pg_rowbranch;
  CREATE TABLE gen (id int PRIMARY KEY, a int, b int, g int GENERATED ALWAYS AS (a / b) VIRTUAL);
  INSERT INTO gen VALUES (1, 10, 2), (2, 20, 4), (3, -30, 5);
  SELECT rowbranch.enable('gen'); SELECT rowbranch.create_branch('f'); SELECT rowbranch.create_branch('x'); SELECT rowbranch.create_branch('z');
  GRANT USAGE ON SCHEMA rowbranch TO by_a, by_g; GRANT EXECUTE ON FUNCTION rowbranch.diff(text), rowbranch.merge(text) TO by_a, by_g;
  GRANT SELECT, INSERT, UPDATE, DELETE ON gen TO by_a, by_g; ALTER TABLE gen ENABLE ROW LEVEL SECURITY;
  CREATE POLICY on_a ON gen TO by_a USING (a > 0) WITH CHECK (a > 0);
  CREATE POLICY on_g ON gen TO by_g USING (g > 0) WITH CHECK (g > 0)" >/dev/null || exit 1
on policed f "UPDATE gen SET a = 22 WHERE id = 2" >/dev/null
on policed x "UPDATE gen SET a = -33 WHERE id = 3" >/dev/null
on policed z "UPDATE gen SET b = 0 WHERE id = 1" >/dev/null
check "diff by a role whose policy reads g shows a row whose g passes it" \
  "$(as policed main by_g "SELECT pk, new_row->'g' FROM rowbranch.diff('f')")" '{"id": 2}|5 '
check "diff by that role leaves out a row whose g its policy refuses" "$(as policed main by_g "SELECT count(*) FROM rowbranch.diff('x')")" "0 "
check "merge by that role of a branch that changed a row whose g passes its policy" "$(as policed main by_g "SELECT rowbranch.merge('f')")" "1 "
check "merge by that role of a branch that changed a row its policy hides" "$(as policed main by_g "SELECT rowbranch.merge('x')")" "42501 "
check "merge by a role whose policy reads a, of a branch whose row cannot compute g" "$(as policed main by_a "SELECT rowbranch.merge('z')")" "1 "
on policed main "SELECT rowbranch.create_branch('y')" >/dev/null
on policed y "UPDATE gen SET a = 11 WHERE id = 1" >/dev/null
check "a plain read by the role whose policy reads g, with a row whose g cannot be computed" "$(as policed main by_g "SELECT count(*) FROM gen")" "22012 "
check "diff by that role of a branch that changed that row raises as the read does" "$(as policed main by_g "SELECT count(*) FROM rowbranch.diff('y')")" "22012 "

echo "$failures failure(s)"
[ $failures -eq 0 ]
