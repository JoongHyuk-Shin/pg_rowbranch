#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/branch_calls_by_role_$(date +%s%N)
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
as() { local db=$1 branch=$2 role=$3; shift 3; $P ${V:-} -d "$db" -c "SET rowbranch.branch = '$branch'" -c "SET ROLE $role" -c "$*" 2>&1; }
state() { V="-v VERBOSITY=sqlstate" as "$@" | sed -nE 's/^ERROR:  ([0-9A-Z]{5}).*/\1/p' | head -1; }
merges() { local out; out=$(V="-v VERBOSITY=sqlstate" as "$1" main "$2" "BEGIN; SELECT rowbranch.merge('$3'); ROLLBACK;" \
  | sed -nE 's/^ERROR:  ([0-9A-Z]{5}).*/\1/p; /^[0-9]+$/p' | head -1); echo "${out:-none}"; }
rows() { $P -d "$1" -c "SET rowbranch.branch = '$2'" -c "SELECT id, holder, secret FROM $3 ORDER BY id"; }

$P -d postgres -c "CREATE ROLE reader; CREATE ROLE noread; CREATE ROLE nowrite; CREATE ROLE inserter; CREATE ROLE policed;
  CREATE ROLE full_role; CREATE ROLE colup; CREATE ROLE app; CREATE ROLE alice; CREATE ROLE keyless" >/dev/null || exit 1
tables="CREATE EXTENSION pg_rowbranch;
CREATE TABLE acct (id int PRIMARY KEY, holder text NOT NULL, secret text);
CREATE TABLE led (id int PRIMARY KEY, holder text NOT NULL, secret text);
INSERT INTO acct SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END, 'SEC-A-' || k FROM generate_series(1, 6) k;
INSERT INTO led SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END, 'SEC-L-' || CASE WHEN k % 2 = 0 THEN 'APP' ELSE 'OTH' END || '-' || k
  FROM generate_series(1, 6) k;
SELECT rowbranch.enable('acct');
SELECT rowbranch.enable('led');
GRANT USAGE ON SCHEMA rowbranch TO PUBLIC;
GRANT EXECUTE ON FUNCTION rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.merge(text) TO PUBLIC;
ALTER TABLE led ENABLE ROW LEVEL SECURITY;"
changes="UPDATE led SET secret = 'SEC-L-OTH-1f' WHERE id = 1;
UPDATE led SET secret = 'SEC-L-APP-2f' WHERE id = 2;
DELETE FROM led WHERE id = 3;
INSERT INTO led VALUES (7, 'other', 'SEC-L-OTH-7f'), (8, 'app', 'SEC-L-APP-8f');
UPDATE acct SET secret = 'SEC-A-1f' WHERE id = 1;
DELETE FROM acct WHERE id = 3;
INSERT INTO acct VALUES (7, 'other', 'SEC-A-7f');"

fresh grants
$P -d grants -c "$tables" -c "SELECT rowbranch.create_branch('f')" \
  -c "GRANT SELECT (id, holder) ON acct, led TO reader; GRANT SELECT ON acct, led TO nowrite; GRANT SELECT, INSERT ON acct, led TO inserter;
      GRANT SELECT, INSERT, UPDATE, DELETE ON acct, led TO policed, full_role;
      CREATE POLICY own ON led TO policed USING (holder = 'app') WITH CHECK (holder = 'app');
      CREATE POLICY every ON led TO reader, nowrite, inserter, full_role USING (true) WITH CHECK (true)" >/dev/null || exit 1
as grants f postgres "$changes" >/dev/null
check "merge by a role with SELECT on two columns and no write privilege" "$(merges grants reader f)" "42501"
check "merge by a role with no privilege on the tables" "$(merges grants noread f)" "42501"
check "merge by a role with SELECT only" "$(merges grants nowrite f)" "42501"
check "merge by a role with SELECT and INSERT, of a branch that updated and deleted rows" "$(merges grants inserter f)" "42501"
check "merge by a role whose policy keeps the rows with holder other from it" "$(merges grants policed f)" "42501"
check "merge by a role with SELECT and INSERT, of a branch that only inserted rows into acct" \
  "$(as grants main postgres "SELECT rowbranch.create_branch('ins')" >/dev/null; as grants ins postgres "INSERT INTO acct VALUES (9, 'app', 'x')" >/dev/null; \
     merges grants inserter ins)" "1"
check "merge by a role with SELECT only, of a branch that only inserted rows into acct" "$(merges grants nowrite ins)" "42501"
check "rows of f after the refused merges" "$(rows grants f led | tr '\n' ' ')" "1|other|SEC-L-OTH-1f 2|app|SEC-L-APP-2f 4|app|SEC-L-APP-4 5|other|SEC-L-OTH-5 6|app|SEC-L-APP-6 7|other|SEC-L-OTH-7f 8|app|SEC-L-APP-8f "
check "rows of main after the refused merges" "$(rows grants main led | tr '\n' ' ')" "1|other|SEC-L-OTH-1 2|app|SEC-L-APP-2 3|other|SEC-L-OTH-3 4|app|SEC-L-APP-4 5|other|SEC-L-OTH-5 6|app|SEC-L-APP-6 "
check "diff by the role under the policy shows the rows it may read" \
  "$(as grants main policed "SELECT tbl, pk, op, new_row->>'secret' FROM rowbranch.diff('f') WHERE tbl = 'led'::regclass ORDER BY pk::text" | tr '\n' ' ')" \
  'led|{"id": 2}|update|SEC-L-APP-2f led|{"id": 8}|insert|SEC-L-APP-8f '
check "diff by a role with SELECT under a policy that lets it read every row gives every row" \
  "$(as grants main nowrite "SELECT count(*) FROM rowbranch.diff('f')")" "8"
check "diff by a role that may not read every column" "$(state grants main reader "SELECT * FROM rowbranch.diff('f')")" "42501"
as grants main postgres "UPDATE led SET secret = 'SEC-L-OTH-1m' WHERE id = 1; UPDATE led SET secret = 'SEC-L-APP-2m' WHERE id = 2;
  UPDATE led SET holder = 'other' WHERE id = 4; UPDATE led SET secret = 'SEC-L-APP-4f' WHERE id = 4" >/dev/null
as grants f postgres "UPDATE led SET secret = 'SEC-L-APP-4f' WHERE id = 4" >/dev/null
check "conflicts by the superuser" "$(as grants main postgres "SELECT pk FROM rowbranch.conflicts('f') WHERE tbl = 'led'::regclass ORDER BY pk::text" | tr '\n' ' ')" \
  '{"id": 1} {"id": 2} {"id": 4} '
check "conflicts by the role under the policy leave out rows whose branch, base or parent row it may not read" \
  "$(as grants main policed "SELECT pk, branch_row->>'secret' FROM rowbranch.conflicts('f') WHERE tbl = 'led'::regclass ORDER BY pk::text" | tr '\n' ' ')" \
  '{"id": 2}|SEC-L-APP-2f '
as grants main postgres "UPDATE led SET secret = 'SEC-L-OTH-1f', holder = 'app' WHERE id = 1; UPDATE led SET secret = 'SEC-L-APP-2f' WHERE id = 2;
  UPDATE led SET holder = 'app' WHERE id = 4" >/dev/null
as grants f postgres "UPDATE led SET holder = 'app' WHERE id = 1" >/dev/null
check "merge by a role with every privilege and a policy that lets it write every row" "$(as grants main full_role "SELECT rowbranch.merge('f')")" "9"
check "rows of main after that merge" "$(rows grants main led | tr '\n' ' ')" "1|app|SEC-L-OTH-1f 2|app|SEC-L-APP-2f 4|app|SEC-L-APP-4f 5|other|SEC-L-OTH-5 6|app|SEC-L-APP-6 7|other|SEC-L-OTH-7f 8|app|SEC-L-APP-8f "

fresh columns
$P -d columns -c "$tables" -c "SELECT rowbranch.create_branch('f'); SELECT rowbranch.create_branch('g'); SELECT rowbranch.create_branch('h');
  SELECT rowbranch.create_branch('d')" \
  -c "GRANT SELECT, UPDATE (secret) ON acct TO colup; GRANT SELECT (holder, secret), UPDATE ON acct TO keyless" >/dev/null || exit 1
as columns f postgres "UPDATE acct SET secret = 'changed' WHERE id IN (1, 2)" >/dev/null
as columns g postgres "UPDATE acct SET holder = 'moved' WHERE id = 1" >/dev/null
as columns h postgres "UPDATE acct SET secret = 'by key' WHERE id = 1" >/dev/null
as columns d postgres "DELETE FROM acct WHERE id = 3" >/dev/null
check "merge by a role with UPDATE on the one column the branch changed" "$(merges columns colup f)" "2"
check "merge by that role of a branch that changed a column it may not update" "$(merges columns colup g)" "42501"
check "merge by a role with UPDATE that may not read the key columns" "$(merges columns keyless h)" "42501"
check "merge by a role with SELECT and UPDATE and no DELETE, of a branch that deleted a row" "$(merges columns colup d)" "42501"

fresh policies
$P -d policies -c "$tables" -c "SELECT rowbranch.create_branch('mine'); SELECT rowbranch.create_branch('ins'); SELECT rowbranch.create_branch('moves');
  SELECT rowbranch.create_branch('dels'); SELECT rowbranch.create_branch('seen'); SELECT rowbranch.create_branch('takes');
  SELECT rowbranch.create_branch('edit')" \
  -c "GRANT SELECT, INSERT, UPDATE, DELETE ON acct, led TO app, keyless;
      CREATE POLICY own ON led TO app USING (holder = current_user) WITH CHECK (holder = current_user);
      CREATE POLICY ins_any ON led FOR INSERT TO app WITH CHECK (holder IN ('app', 'shared'));
      CREATE POLICY reads ON led FOR SELECT TO keyless USING (holder = 'app');
      CREATE POLICY writes ON led FOR UPDATE TO keyless USING (true) WITH CHECK (true)" >/dev/null || exit 1
as policies mine postgres "UPDATE led SET secret = 'mine' WHERE id = 2; DELETE FROM led WHERE id = 4; INSERT INTO led VALUES (8, 'app', 'new')" >/dev/null
as policies ins postgres "INSERT INTO led VALUES (9, 'other', 'theirs')" >/dev/null
as policies moves postgres "UPDATE led SET holder = 'shared' WHERE id = 2" >/dev/null
as policies dels postgres "DELETE FROM led WHERE id = 5" >/dev/null
as policies takes postgres "UPDATE led SET holder = 'app' WHERE id = 5" >/dev/null
as policies edit postgres "UPDATE led SET secret = 'edited' WHERE id = 2" >/dev/null
check "merge by a role whose policy (holder = current_user) passes every row the branch changed" "$(merges policies app mine)" "3"
check "merge by that role of a branch that inserted a row its insert policy refuses" "$(merges policies app ins)" "42501"
check "the message of that refusal" "$(as policies main app "SELECT rowbranch.merge('ins')" | sed -n 's/^ERROR:  //p')" \
  'new row violates row-level security policy for table "led"'
check "merge by that role of a branch that moved one of its rows out of its policy" "$(merges policies app moves)" "42501"
check "merge by that role of a branch that deleted a row its policy hides" "$(merges policies app dels)" "42501"
check "merge by that role of a branch that moved a row it may not update into its policy" "$(merges policies app takes)" "42501"
check "merge by a role whose update policy passes every row and whose select policy hides the updated row" \
  "$(merges policies keyless takes)" "42501"
check "merge by that role of a branch that moved a row out of its select policy" "$(merges policies keyless moves)" "42501"
check "merge by that role of a branch that changed only a row its select policy shows" "$(merges policies keyless edit)" "1"
check "merge by that role with row_security off" \
  "$(state policies main app "SET row_security = off; SELECT rowbranch.merge('mine')")" "42501"
as policies seen postgres "UPDATE led SET holder = 'app' WHERE id = 1; UPDATE led SET holder = 'other' WHERE id = 2" >/dev/null
check "diff by that role leaves out rows whose old or new row its policy hides" \
  "$(as policies main app "SELECT count(*) FROM rowbranch.diff('seen') WHERE tbl = 'led'::regclass")" "0"
check "diff by the superuser of the same branch" "$(as policies main postgres "SELECT count(*) FROM rowbranch.diff('seen') WHERE tbl = 'led'::regclass")" "2"

fresh owned
$P -d owned -c "CREATE EXTENSION pg_rowbranch; CREATE TABLE note (id int PRIMARY KEY, holder text); ALTER TABLE note OWNER TO alice;
  INSERT INTO note VALUES (1, 'x'), (2, 'y'); GRANT USAGE ON SCHEMA rowbranch TO alice;
  GRANT EXECUTE ON FUNCTION rowbranch.diff(text), rowbranch.merge(text) TO alice" \
  -c "SET ROLE alice; SELECT rowbranch.enable('note'); ALTER TABLE note ENABLE ROW LEVEL SECURITY;
      CREATE POLICY none ON note USING (false) WITH CHECK (false)" -c "RESET ROLE" -c "SELECT rowbranch.create_branch('f')" >/dev/null || exit 1
as owned f postgres "UPDATE note SET holder = 'z' WHERE id = 1; INSERT INTO note VALUES (3, 'w')" >/dev/null
check "diff by the owner of a table with row level security" "$(as owned main alice "SELECT count(*) FROM rowbranch.diff('f')")" "2"
check "merge by the owner of a table with row level security" "$(as owned main alice "SELECT rowbranch.merge('f')")" "2"

fresh keys
$P -d keys -c "CREATE EXTENSION pg_rowbranch; CREATE TABLE par (id int PRIMARY KEY); CREATE TABLE kid (id int PRIMARY KEY, par_id int REFERENCES par);
  INSERT INTO par VALUES (1), (2), (5); SELECT rowbranch.enable('par'); SELECT rowbranch.enable('kid');
  GRANT USAGE ON SCHEMA rowbranch TO keyless; GRANT EXECUTE ON FUNCTION rowbranch.merge(text) TO keyless;
  GRANT INSERT ON kid TO keyless" -c "SELECT rowbranch.create_branch('f')" >/dev/null || exit 1
as keys f postgres "INSERT INTO kid VALUES (1, 5)" >/dev/null
as keys main postgres "DELETE FROM par WHERE id = 5" >/dev/null
check "the foreign key error of merge by a role that may not read the key columns" \
  "$(as keys main keyless "SELECT rowbranch.merge('f')" | sed -nE 's/^(ERROR|DETAIL):  //p' | tr '\n' ' ')" \
  'merge of branch "f" into "main" violates foreign key constraint "kid_par_id_fkey" on table "kid" Key is not present in table "par". '
check "the same error for the superuser shows the key" "$(as keys main postgres "SELECT rowbranch.merge('f')" | sed -nE 's/^DETAIL:  //p')" \
  'Key (par_id)=(5) is not present in table "par".'

echo "$failures failure(s)"
[ $failures -eq 0 ]
