#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_policy_subqueries" \
  -c "DROP ROLE IF EXISTS rb_ps_alice" -c "DROP ROLE IF EXISTS rb_ps_bob" -c "DROP ROLE IF EXISTS rb_ps_carol" \
  -c "CREATE DATABASE rb_policy_subqueries" -c "CREATE ROLE rb_ps_alice" -c "CREATE ROLE rb_ps_bob" -c "CREATE ROLE rb_ps_carol"
export PGDATABASE=rb_policy_subqueries
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1 </dev/null; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }

tables() {
  echo "CREATE TABLE items$1 (id int PRIMARY KEY, owner text NOT NULL, team text NOT NULL, body text);
INSERT INTO items$1 VALUES (1, 'rb_ps_bob', 'red', 'b1'), (2, 'rb_ps_carol', 'red', 'c2'), (3, 'rb_ps_alice', 'blue', 'a3'), (4, 'rb_ps_alice', 'gray', 'a4');
CREATE TABLE shares$1 (grp text, member text, PRIMARY KEY (grp, member));
INSERT INTO shares$1 VALUES ('red', 'rb_ps_bob'), ('red', 'rb_ps_carol'), ('gray', 'rb_ps_carol');
ALTER TABLE items$1 OWNER TO rb_ps_alice;
ALTER TABLE shares$1 OWNER TO rb_ps_alice;
ALTER TABLE items$1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE shares$1 ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE, DELETE ON items$1 TO rb_ps_bob, rb_ps_carol;
GRANT SELECT ON shares$1 TO rb_ps_bob, rb_ps_carol;"
}
setup -c "CREATE EXTENSION pg_rowbranch" -c "GRANT USAGE ON SCHEMA rowbranch TO rb_ps_alice" \
  -c "GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO rb_ps_alice" \
  -c "GRANT CREATE ON SCHEMA public TO rb_ps_alice, rb_ps_bob" \
  -c "$(tables '')" -c "$(tables _main)" -c "$(tables _f)"
setup -c "CREATE TABLE early (id int PRIMARY KEY, team text NOT NULL)" -c "CREATE TABLE early_main (id int PRIMARY KEY, team text NOT NULL)"
for t in early early_main; do
  setup -c "INSERT INTO $t VALUES (1, 'red'), (2, 'blue')" -c "ALTER TABLE $t OWNER TO rb_ps_alice" \
    -c "GRANT SELECT ON $t TO rb_ps_bob" -c "ALTER TABLE $t ENABLE ROW LEVEL SECURITY" \
    -c "CREATE POLICY early_share ON $t USING (EXISTS (SELECT 1 FROM shares_main s WHERE s.grp = team AND s.member = current_user))"
done
setup -c "SET ROLE rb_ps_alice" -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.enable('shares')" \
  -c "SELECT rowbranch.enable('early')"
setup -c "SELECT rowbranch.create_branch('f')"
setup -c "SET rowbranch.branch = 'f'" -c "INSERT INTO shares VALUES ('blue', 'rb_ps_bob')" -c "RESET rowbranch.branch" \
  -c "INSERT INTO shares_f VALUES ('blue', 'rb_ps_bob')"
check "tables enabled before the statements" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "3"

# Runs the statements on items and shares on branch $2 and on their plain twins items_$2 and shares_$2, each in one
# session, and checks both print the same.
same() {
  local what=$1 branch=$2
  shift 2
  local enabled=() plain=()
  for sql in "$@"; do
    sql=${sql//\{s\}/shares}
    enabled+=(-c "${sql//\{t\}/items}")
    sql=${sql//shares/shares_$branch}
    plain+=(-c "${sql//\{t\}/items_$branch}")
  done
  check "$what on $branch" "$(PGOPTIONS="-c rowbranch.branch=$branch" q "${enabled[@]}")" "$(q "${plain[@]}")"
}
# Runs a statement once on items and shares and on both sets of plain twins and checks all three give the same.
ddl() {
  local what=$1 sql=$2 enabled
  enabled=$(q -c "$(echo "${sql//\{s\}/shares}" | sed 's/{t}/items/g')")
  for b in main f; do
    check "$what ($b)" "$enabled" "$(q -c "$(echo "${sql//\{s\}/shares_$b}" | sed "s/{t}/items_$b/g")")"
  done
}
ROWS="SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM {t}"

ddl "a policy reading shares" "SET ROLE rb_ps_alice; CREATE POLICY via_share ON {t} USING (owner = current_user OR EXISTS (SELECT 1 FROM {s} s WHERE s.grp = team AND s.member = current_user)) WITH CHECK (team IN (SELECT s.grp FROM {s} s WHERE s.member = current_user));"
ddl "a policy on shares itself" "SET ROLE rb_ps_alice; CREATE POLICY not_gray ON {s} USING (grp <> 'gray');"
ddl "bob's own view" "SET ROLE rb_ps_bob; CREATE VIEW {t}_bob AS SELECT * FROM {t}; GRANT SELECT ON {t}_bob TO rb_ps_carol;"
ddl "a security_invoker view" "SET ROLE rb_ps_alice; CREATE VIEW {t}_inv WITH (security_invoker) AS SELECT * FROM {t}; GRANT SELECT ON {t}_inv TO rb_ps_bob, rb_ps_carol;"
for b in main f; do
  n=$([ $b = main ] && echo 10 || echo 20)
  same "bob reads through the policy" $b "SET ROLE rb_ps_bob" "$ROWS"
  same "carol reads, her gray share hidden by the policy on shares" $b "SET ROLE rb_ps_carol" "$ROWS"
  same "a prepared read across a role change" $b "PREPARE p AS $ROWS" "SET ROLE rb_ps_bob" "EXECUTE p" "RESET ROLE" \
    "SET ROLE rb_ps_carol" "EXECUTE p" "RESET ROLE" "EXECUTE p"
  same "carol reads bob's view as bob" $b "SET ROLE rb_ps_carol" "${ROWS% FROM *} FROM {t}_bob"
  same "carol reads the security_invoker view as herself" $b "SET ROLE rb_ps_carol" "${ROWS% FROM *} FROM {t}_inv"
  same "bob inserts a blue row (a share only on f)" $b "SET ROLE rb_ps_bob" \
    "INSERT INTO {t} VALUES ($n, 'rb_ps_bob', 'blue', 'new') RETURNING id"
  same "bob upserts carol's red row" $b "SET ROLE rb_ps_bob" \
    "INSERT INTO {t} VALUES (2, 'rb_ps_carol', 'red', 'up') ON CONFLICT (id) DO UPDATE SET body = excluded.body RETURNING id, body"
  same "bob upserts a row into gray" $b "SET ROLE rb_ps_bob" \
    "INSERT INTO {t} VALUES (1, 'rb_ps_bob', 'gray', 'g') ON CONFLICT (id) DO UPDATE SET team = excluded.team RETURNING id"
  same "bob updates and deletes through the share" $b "SET ROLE rb_ps_bob" \
    "UPDATE {t} SET body = 'by bob' WHERE id = 2 RETURNING id" "DELETE FROM {t} WHERE team = 'red' AND owner <> current_user RETURNING id"
  same "the rows after the writes" $b "$ROWS" "SELECT string_agg(grp || ':' || member, ' ' ORDER BY grp, member) FROM {s}"
done

check "a policy made before enable() reading a plain table" \
  "$(q -c "SET ROLE rb_ps_bob" -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM early")" \
  "$(q -c "SET ROLE rb_ps_bob" -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM early_main")"
ddl "a policy on shares reading items" "SET ROLE rb_ps_alice; CREATE POLICY back ON {s} USING (EXISTS (SELECT 1 FROM {t} i WHERE i.team = grp));"
same "bob reads a cycle of policies" main "SET ROLE rb_ps_bob" "SELECT count(*) FROM {t}"
check "the server is still up" "$(q -c "SELECT 1")" "1"
exit $status
