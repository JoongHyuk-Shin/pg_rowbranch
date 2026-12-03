#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/drop_branch_by_role_$(date +%s%N)
initdb -D $D -A trust -U postgres --no-sync >/dev/null || exit 1
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || { tail -3 $D.log; exit 1; }
trap 'pg_ctl -D $D -m fast stop >/dev/null' EXIT
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d drops"
failures=0
check() {
  if [ "$2" == "$3" ]; then echo "ok   $1"; else failures=$((failures + 1)); echo "FAIL $1: expected [$3], got [$2]"; fi
}
sql() { $P -c "$*" >/dev/null || exit 1; }
on() { local branch=$1; shift; $P -c "SET rowbranch.branch = '$branch'" -c "$*" >/dev/null || exit 1; }
drops() {
  local role=$1 branch=$2 setting=${3:-on} out
  out=$($P -v VERBOSITY=sqlstate -c "SET row_security = $setting" -c "BEGIN" -c "SET ROLE $role" \
    -c "SELECT rowbranch.drop_branch('$branch')" -c "ROLLBACK" 2>&1 | sed -nE 's/^ERROR:  ([0-9A-Z]{5}).*/\1/p' | head -1)
  echo "${out:-dropped}"
}
branches() { $P -c "SELECT string_agg(name, ' ' ORDER BY name) FROM rowbranch.branches()"; }
fresh() { sql "SELECT rowbranch.create_branch('$1', '${2:-main}')"; }

psql -X -q -h 127.0.0.1 -p "$PGPORT" -U postgres -d postgres -c "CREATE DATABASE drops" >/dev/null || exit 1
sql "CREATE EXTENSION pg_rowbranch;
CREATE ROLE writer; CREATE ROLE deleter; CREATE ROLE acct_only; CREATE ROLE permissive; CREATE ROLE restricted;
CREATE ROLE select_hides; CREATE ROLE no_delete_policy; CREATE ROLE schemaless; CREATE ROLE tabowner; CREATE ROLE definer; CREATE ROLE bypass BYPASSRLS;
GRANT CREATE ON SCHEMA public TO tabowner;
CREATE SCHEMA hidden;
GRANT USAGE ON SCHEMA rowbranch TO PUBLIC;
GRANT EXECUTE ON FUNCTION rowbranch.drop_branch(text), rowbranch.create_branch(text, text), rowbranch.branches() TO PUBLIC;
CREATE TABLE acct (id int PRIMARY KEY, holder text NOT NULL);
CREATE TABLE led (id int PRIMARY KEY, holder text NOT NULL);
CREATE TABLE hidden.tags (id int PRIMARY KEY);
INSERT INTO acct SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END FROM generate_series(1, 6) k;
INSERT INTO led SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END FROM generate_series(1, 6) k;
INSERT INTO hidden.tags VALUES (1);
SET ROLE tabowner;
CREATE TABLE owned (id int PRIMARY KEY, holder text NOT NULL);
INSERT INTO owned VALUES (1, 'app');
ALTER TABLE owned ENABLE ROW LEVEL SECURITY;
RESET ROLE;
SELECT rowbranch.enable('acct'); SELECT rowbranch.enable('led'); SELECT rowbranch.enable('hidden.tags'); SELECT rowbranch.enable('owned');
GRANT SELECT, INSERT, UPDATE ON acct, led TO writer;
GRANT DELETE ON acct, led TO deleter;
GRANT SELECT, INSERT, UPDATE, DELETE ON acct TO acct_only;
GRANT SELECT, INSERT, UPDATE, DELETE ON acct, led TO permissive, restricted, select_hides, no_delete_policy;
GRANT DELETE ON hidden.tags TO schemaless;
GRANT DELETE ON acct, led TO definer, bypass;
ALTER TABLE led ENABLE ROW LEVEL SECURITY;
CREATE POLICY delete_any ON led FOR DELETE TO deleter USING (true);
CREATE POLICY app_only ON led TO permissive USING (holder = 'app');
CREATE POLICY every ON led TO restricted USING (true);
CREATE POLICY not_other ON led AS RESTRICTIVE TO restricted USING (holder = 'app');
CREATE POLICY read_app ON led FOR SELECT TO select_hides, no_delete_policy USING (holder = 'app');
CREATE POLICY delete_all ON led FOR DELETE TO select_hides USING (true);
CREATE FUNCTION public.drop_as_definer(name text) RETURNS void LANGUAGE sql SECURITY DEFINER AS \$\$ SELECT rowbranch.drop_branch(name) \$\$;
ALTER FUNCTION public.drop_as_definer(text) OWNER TO definer;"

fresh f
on f "UPDATE acct SET holder = 'other' WHERE id = 2; DELETE FROM acct WHERE id = 3; INSERT INTO acct VALUES (7, 'app');
      UPDATE led SET holder = 'app' WHERE id = 4; INSERT INTO led VALUES (8, 'app')"
check "a role with SELECT, INSERT and UPDATE and no DELETE" "$(drops writer f)" "42501"
check "a role with DELETE alone on both tables and a DELETE policy on led that reaches every row" "$(drops deleter f)" "dropped"
check "a role with DELETE on both tables and no policy on led, which has row security" "$(drops definer f)" "42501"
check "a role with DELETE on acct only, the branch holding rows of acct and led" "$(drops acct_only f)" "42501"
check "a role whose permissive policy on led reaches every row the branch holds there" "$(drops permissive f)" "dropped"
check "the same role with row_security = off" "$(drops permissive f off)" "42501"
check "a role with DELETE and BYPASSRLS with row_security = off" "$(drops bypass f off)" "dropped"
check "a role under a restrictive policy that every row the branch holds on led passes" "$(drops restricted f)" "dropped"
check "the error of a role without DELETE" \
  "$($P -c "SET ROLE writer" -c "SELECT rowbranch.drop_branch('f')" 2>&1 | grep -E '^(ERROR|DETAIL)' | tr '\n' ' ')" \
  "ERROR:  permission denied for table acct DETAIL:  drop_branch('f') would delete rows of this table. "

on f "INSERT INTO led VALUES (9, 'other')"
check "a role whose permissive policy keeps a row the branch inserted on led from it" "$(drops permissive f)" "42501"
check "a role under a restrictive policy that keeps that row from it" "$(drops restricted f)" "42501"
check "a role whose SELECT policy hides that row and whose DELETE policy reaches it" "$(drops select_hides f)" "dropped"
check "a role with a SELECT policy and no DELETE policy on led" "$(drops no_delete_policy f)" "42501"
check "the error of a role under a policy" \
  "$($P -c "SET ROLE permissive" -c "SELECT rowbranch.drop_branch('f')" 2>&1 | grep -E '^(ERROR|DETAIL)' | tr '\n' ' ')" \
  "ERROR:  permission denied for table led DETAIL:  drop_branch('f') would delete rows of this table that its row-level security policies keep from this role. "
check "the rows of f after the refused drops" "$($P -c "SET rowbranch.branch = 'f'" -c "SELECT string_agg(id || holder, ' ' ORDER BY id) FROM led")" \
  "1other 2app 3other 4app 5other 6app 8app 9other"
check "f is still there after the refused drops" "$(branches)" "f main"

fresh only_acct
on only_acct "UPDATE acct SET holder = 'app' WHERE id = 1"
check "a role with DELETE on acct only, the branch holding rows of acct only" "$(drops acct_only only_acct)" "dropped"
check "a role without DELETE, the branch holding rows of acct only" "$(drops writer only_acct)" "42501"

fresh deleted_led
on deleted_led "DELETE FROM led WHERE id = 1"
check "a role whose policy keeps the row the branch deleted on led from it" "$(drops permissive deleted_led)" "dropped"
check "a role without DELETE, the branch having only deleted a row" "$(drops writer deleted_led)" "42501"

fresh empty
check "a role without any privilege, the branch holding no row" "$(drops schemaless empty)" "dropped"

fresh tagged
on tagged "INSERT INTO hidden.tags VALUES (2)"
check "a role with DELETE on a table in a schema it may not use" "$(drops schemaless tagged)" "42501"

fresh parent
fresh child parent
on parent "INSERT INTO acct VALUES (10, 'app')"
check "a role without DELETE drops a branch with a child branch" "$(drops writer parent)" "42501"
check "a role with DELETE drops a branch with a child branch" "$(drops deleter parent)" "RB400"

fresh by_owner
on by_owner "INSERT INTO owned VALUES (2, 'other')"
check "the owner of a table under row security, the branch holding rows of it only" "$(drops tabowner by_owner)" "dropped"
check "a role with no privilege on that table" "$(drops writer by_owner)" "42501"

check "a role without DELETE through a SECURITY DEFINER function of a role with DELETE" \
  "$($P -c "SET ROLE writer" -c "SELECT public.drop_as_definer('only_acct')" -c "SELECT string_agg(name, ' ' ORDER BY name) FROM rowbranch.branches()" 2>&1 | tail -1)" \
  "by_owner child deleted_led empty f main parent tagged"
check "a role with DELETE alone really drops f" "$($P -c "SET ROLE deleter" -c "SELECT rowbranch.drop_branch('f')" -c "SELECT count(*) FROM rowbranch.branches() WHERE name = 'f'" | tail -1)" "0"
check "the rows of main after the drops" "$($P -c "SELECT string_agg(id || holder, ' ' ORDER BY id) FROM led")" "1other 2app 3other 4app 5other 6app"

echo "$failures failure(s)"
[ "$failures" -eq 0 ]
