#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_policy_changes" \
  -c "DROP ROLE IF EXISTS rb_pc_alice" -c "DROP ROLE IF EXISTS rb_pc_bob" -c "DROP ROLE IF EXISTS rb_pc_carol" \
  -c "CREATE DATABASE rb_policy_changes" -c "CREATE ROLE rb_pc_alice" -c "CREATE ROLE rb_pc_bob" -c "CREATE ROLE rb_pc_carol"
export PGDATABASE=rb_policy_changes
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1 </dev/null; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }

gate() {
  echo "CREATE TABLE $1 (id int PRIMARY KEY, owner text NOT NULL, team text NOT NULL, body text);
INSERT INTO $1 VALUES (1, 'rb_pc_bob', 'red', 'b1'), (2, 'rb_pc_carol', 'red', 'c2'), (3, 'rb_pc_alice', 'blue', 'a3'), (4, 'rb_pc_carol', 'gray', 'c4');
ALTER TABLE $1 OWNER TO rb_pc_alice;
ALTER TABLE $1 ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON $1 USING (owner = current_user);
GRANT SELECT, INSERT, UPDATE, DELETE ON $1 TO rb_pc_bob, rb_pc_carol;"
}
setup -c "CREATE EXTENSION pg_rowbranch" -c "GRANT USAGE ON SCHEMA rowbranch TO rb_pc_alice" \
  -c "GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO rb_pc_alice" \
  -c "$(gate gate)" -c "$(gate gate_main)" -c "$(gate gate_f)"
setup -c "SET ROLE rb_pc_alice" -c "SELECT rowbranch.enable('gate')"
setup -c "SELECT rowbranch.create_branch('f')"
setup -c "SET rowbranch.branch = 'f'" -c "UPDATE gate SET body = 'f2' WHERE id = 2" -c "RESET rowbranch.branch" \
  -c "UPDATE gate_f SET body = 'f2' WHERE id = 2" -c "UPDATE gate SET body = 'm2' WHERE id = 2" -c "UPDATE gate_main SET body = 'm2' WHERE id = 2"
check "tables enabled before the statements" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "1"

# Runs the statements on gate on branch $2 and on its plain twin gate_$2, each in one session, and checks both print the same.
same() {
  local what=$1 branch=$2
  shift 2
  local enabled=() plain=()
  for sql in "$@"; do
    enabled+=(-c "${sql//\{t\}/gate}")
    plain+=(-c "${sql//\{t\}/gate_$branch}")
  done
  check "$what on $branch" "$(PGOPTIONS="-c rowbranch.branch=$branch" q "${enabled[@]}")" "$(q "${plain[@]}")"
}
# Runs a statement once on gate and on both plain twins and checks all three give the same.
ddl() {
  local what=$1 sql=$2
  local enabled
  enabled=$(q -c "${sql//\{t\}/gate}")
  check "$what (main)" "$enabled" "$(q -c "${sql//\{t\}/gate_main}")"
  check "$what (f)" "$enabled" "$(q -c "${sql//\{t\}/gate_f}")"
}
ROWS="SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM {t}"

ddl "a policy for bob alone" "SET ROLE rb_pc_alice; CREATE POLICY bob_all ON {t} TO rb_pc_bob USING (true) WITH CHECK (true);"
ddl "FORCE by the owner" "SET ROLE rb_pc_alice; ALTER TABLE {t} FORCE ROW LEVEL SECURITY;"
for b in main f; do
  n=$([ $b = main ] && echo 10 || echo 20)
  same "bob reads every row under FORCE, through his policy alone" $b "SET ROLE rb_pc_bob" "$ROWS"
  same "carol reads her own rows under FORCE" $b "SET ROLE rb_pc_carol" "$ROWS"
  same "the owner reads her own rows under FORCE" $b "SET ROLE rb_pc_alice" "$ROWS"
  same "a superuser reads every row under FORCE" $b "$ROWS"
  same "bob inserts a row of carol's under FORCE" $b "SET ROLE rb_pc_bob" "INSERT INTO {t} VALUES ($n, 'rb_pc_carol', 'red', 'by bob') RETURNING id"
  same "bob updates a row of carol's under FORCE" $b "SET ROLE rb_pc_bob" "UPDATE {t} SET body = 'set by bob' WHERE id = 4 RETURNING id, body"
  same "bob upserts a row of carol's under FORCE" $b "SET ROLE rb_pc_bob" \
    "INSERT INTO {t} VALUES (2, 'rb_pc_carol', 'red', 'x') ON CONFLICT (id) DO UPDATE SET body = 'upserted by bob' RETURNING id, body"
  same "the owner inserts a row of bob's under FORCE" $b "SET ROLE rb_pc_alice" "INSERT INTO {t} VALUES ($((n + 1)), 'rb_pc_bob', 'red', 'x')"
  same "the owner updates a row of bob's under FORCE" $b "SET ROLE rb_pc_alice" "UPDATE {t} SET body = 'x' WHERE id = 1 RETURNING id"
  same "the owner's COPY FROM under FORCE" $b "SET ROLE rb_pc_alice" "COPY {t} FROM STDIN"
  same "the owner upserts her own row under FORCE" $b "SET ROLE rb_pc_alice" \
    "INSERT INTO {t} VALUES (3, 'rb_pc_alice', 'blue', 'x') ON CONFLICT (id) DO UPDATE SET body = 'upserted by alice' RETURNING id, body"
  same "the owner's prepared read, before and after NO FORCE in the same session" $b "SET ROLE rb_pc_alice" \
    "PREPARE seen AS $ROWS" "EXECUTE seen" "ALTER TABLE {t} NO FORCE ROW LEVEL SECURITY" "EXECUTE seen" \
    "ALTER TABLE {t} FORCE ROW LEVEL SECURITY" "EXECUTE seen"
  same "bob's prepared read, before and after ALTER POLICY in the same session" $b "SET ROLE rb_pc_bob" \
    "PREPARE seen AS $ROWS" "EXECUTE seen" "RESET ROLE" "ALTER POLICY bob_all ON {t} USING (team <> 'gray')" "SET ROLE rb_pc_bob" \
    "EXECUTE seen" "RESET ROLE" "ALTER POLICY bob_all ON {t} USING (true)" "SET ROLE rb_pc_bob" "EXECUTE seen"
  same "rows after the writes under FORCE" $b "$ROWS"
done

ddl "a policy that names its table with its schema" \
  "SET ROLE rb_pc_alice; CREATE POLICY by_schema ON {t} FOR SELECT TO rb_pc_carol USING (public.{t}.team = 'blue');"
ddl "a policy that names its table with the database and schema" \
  "SET ROLE rb_pc_alice; CREATE POLICY by_database ON {t} FOR SELECT TO rb_pc_carol USING (rb_policy_changes.public.{t}.id = 1);"
ddl "a WITH CHECK that names its table" "SET ROLE rb_pc_alice; CREATE POLICY checked ON {t} AS RESTRICTIVE FOR INSERT WITH CHECK ({t}.body <> 'no');"
ddl "a policy whose subquery gives the table's name to a list of values" \
  "SET ROLE rb_pc_alice; CREATE POLICY open_teams ON {t} FOR SELECT TO rb_pc_carol USING (EXISTS (SELECT 1 FROM (VALUES ('red', true), ('blue', false)) {t}(name, open) WHERE {t}.name = team AND {t}.open));"
for b in main f; do
  n=$([ $b = main ] && echo 30 || echo 40)
  same "carol reads through policies that name the table" $b "SET ROLE rb_pc_carol" "$ROWS"
  same "bob's insert that a WITH CHECK naming the table refuses" $b "SET ROLE rb_pc_bob" "INSERT INTO {t} VALUES ($n, 'rb_pc_bob', 'red', 'no')"
done
ddl "ALTER POLICY ... USING that names its table" "SET ROLE rb_pc_alice; ALTER POLICY by_schema ON {t} USING ({t}.team = 'red' AND NOT {t}.id = 1);"
ddl "ALTER POLICY ... RENAME TO" "SET ROLE rb_pc_alice; ALTER POLICY by_schema ON {t} RENAME TO by_team;"
ddl "DROP POLICY of the old name" "SET ROLE rb_pc_alice; DROP POLICY by_schema ON {t};"
ddl "ALTER POLICY ... TO and WITH CHECK" "SET ROLE rb_pc_alice; ALTER POLICY checked ON {t} TO rb_pc_carol WITH CHECK (body <> 'yes');"
for b in main f; do
  n=$([ $b = main ] && echo 50 || echo 60)
  same "carol reads after ALTER POLICY and RENAME" $b "SET ROLE rb_pc_carol" "$ROWS"
  same "bob's insert after the WITH CHECK moved to carol" $b "SET ROLE rb_pc_bob" "INSERT INTO {t} VALUES ($n, 'rb_pc_bob', 'red', 'no') RETURNING id"
  same "carol's insert that the moved WITH CHECK refuses" $b "SET ROLE rb_pc_carol" "INSERT INTO {t} VALUES ($((n + 1)), 'rb_pc_carol', 'red', 'yes')"
done
ddl "DROP POLICY of the new name" "SET ROLE rb_pc_alice; DROP POLICY by_team ON {t};"
setup -c "SELECT rowbranch.create_branch('later', 'f')"
check "bob reads on a branch made later" \
  "$(PGOPTIONS="-c rowbranch.branch=later" q -c "SET ROLE rb_pc_bob" -c "${ROWS//\{t\}/gate}")" "$(q -c "SET ROLE rb_pc_bob" -c "${ROWS//\{t\}/gate_f}")"
check "carol reads on a branch made later" \
  "$(PGOPTIONS="-c rowbranch.branch=later" q -c "SET ROLE rb_pc_carol" -c "${ROWS//\{t\}/gate}")" "$(q -c "SET ROLE rb_pc_carol" -c "${ROWS//\{t\}/gate_f}")"
exit $status
