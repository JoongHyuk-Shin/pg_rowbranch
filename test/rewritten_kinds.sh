#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_rewritten_kinds" -c "CREATE DATABASE rb_rewritten_kinds"
export PGDATABASE=rb_rewritten_kinds
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

tables="CREATE TABLE {teams} (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE {members} (id int PRIMARY KEY, team_id int REFERENCES {teams} (id), val text NOT NULL);
CREATE TABLE {sized} (id int PRIMARY KEY, val text NOT NULL, len int GENERATED ALWAYS AS (length(val)) STORED);
CREATE TABLE {counted} (id int PRIMARY KEY, val text NOT NULL);
CREATE TRIGGER noted_before BEFORE UPDATE OR DELETE ON {counted} FOR EACH STATEMENT EXECUTE FUNCTION note();
CREATE TRIGGER noted_after AFTER UPDATE OR DELETE ON {counted} FOR EACH STATEMENT EXECUTE FUNCTION note();
CREATE TRIGGER row_before BEFORE UPDATE OR DELETE ON {counted} FOR EACH ROW EXECUTE FUNCTION note();
CREATE TRIGGER row_after AFTER UPDATE OR DELETE ON {counted} FOR EACH ROW EXECUTE FUNCTION note();
CREATE TABLE {strict} (id int PRIMARY KEY, team_id int REFERENCES {teams} (id));
CREATE TRIGGER refused AFTER UPDATE ON {strict} FOR EACH ROW EXECUTE FUNCTION refuse();
INSERT INTO {strict} VALUES (1, NULL);
INSERT INTO {teams} VALUES (1, 't1'), (2, 't2'), (3, 't3'), (4, 't4');
INSERT INTO {members} VALUES (1, 1, 'v1'), (2, 1, 'v2'), (3, 2, 'v3');
INSERT INTO {sized} SELECT k, 'v' || k FROM generate_series(1, 4) k;
INSERT INTO {counted} SELECT k, 'v' || k FROM generate_series(1, 4) k;"
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE seen (what text)" \
  -c "CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO seen VALUES (TG_NAME || ' ' || TG_OP || ' ' || pg_trigger_depth() || ' ' || (SELECT count(*) FROM seen)); IF TG_LEVEL = 'ROW' AND TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END \$\$" \
  -c "CREATE FUNCTION refuse() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN RAISE EXCEPTION 'refused'; END \$\$" \
  -c "$(echo "$tables" | sed 's/{\([a-z]*\)}/\1/g')" -c "$(echo "$tables" | sed 's/{\([a-z]*\)}/\1_p/g')" \
  -c "CREATE TABLE loose (id int PRIMARY KEY, team_id int); INSERT INTO loose VALUES (1, 99)" \
  -c "ALTER TABLE loose ADD FOREIGN KEY (team_id) REFERENCES teams NOT VALID" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['teams', 'members', 'sized', 'counted', 'strict', 'loose']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')"
seen() { q -c "WITH gone AS (DELETE FROM seen RETURNING what) SELECT string_agg(what, ',' ORDER BY what) FROM gone"; }
plan() { on "$1" -c "EXPLAIN (COSTS OFF) $2" | grep -c "Insert on data_"; }

for statement in "UPDATE teams SET name = name || '!' WHERE id = 1" "DELETE FROM teams WHERE id = 4" \
                 "UPDATE members SET val = val || '!' WHERE id = 1" "DELETE FROM members WHERE id = 1" \
                 "UPDATE sized SET val = val || '!' WHERE id = 1" "DELETE FROM sized WHERE id = 1" \
                 "UPDATE counted SET val = val || '!' WHERE id = 1" "DELETE FROM counted WHERE id = 1"; do
  check "rewritten onto the storage table: $statement" "$(plan f "$statement")" "1"
done
check "rewritten onto the storage table: a SET of a referencing column" "$(plan f "UPDATE members SET team_id = 2 WHERE id = 1")" "1"
check "a SET of a referenced key column takes the key rewrite" "$(plan f "UPDATE teams SET id = 5 WHERE id = 4")" "1"

for branch in f main; do
  check "DELETE of a referenced row on $branch fails as on a plain table" \
    "$(code "$branch" -c "DELETE FROM teams WHERE id = 1") $(code main -c "DELETE FROM teams_p WHERE id = 1")" "23503 23503"
done
check "DELETE of a row referenced only from f's own row on f" \
  "$(on f -c "UPDATE members SET team_id = 3 WHERE id = 3" >/dev/null; code f -c "DELETE FROM teams WHERE id = 3")" "23503"
check "the same DELETE on main, where nothing references it" "$(on main -c "DELETE FROM teams WHERE id = 3 RETURNING id")" "3"
check "DELETE of a row no longer referenced on f" \
  "$(on f -c "DELETE FROM members WHERE team_id = 2" >/dev/null; on f -c "DELETE FROM teams WHERE id = 2 RETURNING id")" "2"
check "an UPDATE of a referenced row that leaves the key alone" "$(on f -c "UPDATE teams SET name = 'one' WHERE id = 1 RETURNING name")" "one"

check "RETURNING of the generated column of a row f inherits" "$(on f -c "UPDATE sized SET val = 'longer' WHERE id = 2 RETURNING len")" "6"
check "RETURNING of the generated column of f's own row" "$(on f -c "UPDATE sized SET val = val || '+' WHERE id = 2 RETURNING val, len")" "longer+|7"
check "the generated column read back on f and on main" "$(on f -c "SELECT len FROM sized WHERE id = 2" && q -c "SELECT len FROM sized WHERE id = 2")" "7
2"
for branch in f main; do
  check "SET of the generated column to DEFAULT on $branch, rewritten and as on a plain table" \
    "$(plan "$branch" "UPDATE sized SET val = 'abcd', len = DEFAULT WHERE id = 3") $(on "$branch" -c "UPDATE sized SET val = 'abcd', len = DEFAULT WHERE id = 3 RETURNING *")" \
    "1 $(q -c "UPDATE sized_p SET val = 'abcd', len = DEFAULT WHERE id = 3 RETURNING *")"
done

seen >/dev/null
for statement in "UPDATE {t} SET val = val || '!' WHERE id = 2" "UPDATE {t} SET val = 'x' WHERE id = 99" \
                 "UPDATE {t} SET val = 'x' WHERE false" "DELETE FROM {t} WHERE id = 3" "DELETE FROM {t} WHERE id = 99" \
                 "MERGE INTO {t} t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || 'm'" \
                 "MERGE INTO {t} t USING (VALUES (99)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x'" \
                 "MERGE INTO {t} t USING (VALUES (4)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE"; do
  expected="$(q -c "${statement//\{t\}/counted_p}" && seen)"
  check "statement triggers on f: ${statement//\{t\}/counted}" "$(on f -c "${statement//\{t\}/counted}" && seen)" "$expected"
  check "statement triggers on main: ${statement//\{t\}/counted}" "$(q -c "${statement//\{t\}/counted}" && seen)" "$expected"
done
check "a MERGE that only updates is rewritten onto the storage table" \
  "$(plan f "MERGE INTO counted t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = 'x'")" "1"
check "TRUNCATE fires no statement trigger" "$(on f -c "TRUNCATE counted" && seen)" ""
check "a merge, which writes the storage table itself, fires none" \
  "$(q -c "SELECT rowbranch.create_branch('g')" >/dev/null && on g -c "UPDATE counted SET val = 'g' WHERE id = 1" >/dev/null && seen >/dev/null \
     && q -c "SELECT rowbranch.merge('g')" && seen && q -c "SELECT val FROM counted WHERE id = 1")" "1

g"
for branch in f main; do
  check "an UPDATE on $branch is checked before an AFTER row trigger fires, as on a plain table" \
    "$(code "$branch" -c "UPDATE strict SET team_id = 98 WHERE id = 1") $(code "$branch" -c "UPDATE strict SET team_id = 1 WHERE id = 1")" \
    "$(code main -c "UPDATE strict_p SET team_id = 98 WHERE id = 1") $(code main -c "UPDATE strict_p SET team_id = 1 WHERE id = 1")"
  check "an UPDATE on $branch to a row that its own WITH inserts, also with a new key" \
    "$(on "$branch" -c "WITH w AS (INSERT INTO teams VALUES (60, 't') RETURNING id) UPDATE members SET team_id = w.id FROM w WHERE members.id = 2 RETURNING team_id" \
         -c "WITH w AS (INSERT INTO teams VALUES (61, 't') RETURNING id) UPDATE members SET id = 20, team_id = w.id FROM w WHERE members.id = 1 RETURNING members.id, team_id" | xargs)" "60 20|61"
  check "a new key for a row on $branch whose reference is broken under NOT VALID and set to the value it has" \
    "$(on "$branch" -c "UPDATE loose SET team_id = 99 WHERE id = 1 RETURNING id" -c "UPDATE loose SET id = 20, team_id = 99 WHERE id = 1 RETURNING id" | xargs)" "1 20"
done
exit $status
