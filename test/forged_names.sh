#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_forged_names" -c "DROP ROLE IF EXISTS rb_forger" \
  -c "CREATE DATABASE rb_forged_names" -c "CREATE ROLE rb_forger"
export PGDATABASE=rb_forged_names
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
as_forger() { local branch=$1; shift; on "$branch" -c "SET ROLE rb_forger" -v VERBOSITY=sqlstate "$@"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

table="CREATE TABLE {t} (n int PRIMARY KEY, val text, grp int, secret text);
INSERT INTO {t} SELECT k, 'v' || k, k % 3, 's' || k FROM generate_series(1, 12) k;
GRANT SELECT (n, val, grp), INSERT (n, val), UPDATE (val) ON {t} TO rb_forger;"
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE groups (grp int PRIMARY KEY, label text)" \
  -c "INSERT INTO groups VALUES (0, 'zero'), (1, 'one'), (2, 'two')" -c "GRANT SELECT ON groups TO rb_forger" \
  -c "${table//\{t\}/sec}" -c "${table//\{t\}/sec_p}" -c "${table//\{t\}/sec_q}" \
  -c "SELECT rowbranch.enable('sec')" -c "SELECT rowbranch.create_branch('f')"

twin() { local branch=$1 statement=$2 plain=$3; check "$statement on ${branch:-main}" \
  "$(as_forger "${branch:-main}" -c "${statement//\{t\}/sec}")" "$(as_forger main -c "${statement//\{t\}/$plain}")"; }
for pair in "main sec_p" "f sec_q"; do
  set -- $pair
  twin "$1" "INSERT INTO {t} AS t (n, val) VALUES (2, 'x') ON CONFLICT (n) DO UPDATE SET val = (SELECT max(i.secret) AS rowbranch_paired FROM {t} i) RETURNING t.val" "$2"
  twin "$1" "UPDATE {t} t SET val = 'k' FROM groups rowbranch_key WHERE t.grp = rowbranch_key.grp AND t.val = 'v4' RETURNING t.val" "$2"
done
check "an INSERT into a plain table through a function aliased like the extension's marker keeps its command tag" \
  "$(psql -X -At -c "INSERT INTO sec_p SELECT k, 'm', 0, 'm' FROM generate_series(100, 100) AS rowbranch_update_key(k)" 2>&1)" "INSERT 0 1"
check "the rows of the enabled table on main and on f equal the plain tables'" \
  "$(q -c "SELECT n, val FROM sec ORDER BY n" && on f -c "SELECT n, val FROM sec ORDER BY n")" \
  "$(q -c "SELECT n, val FROM sec_p WHERE n < 100 ORDER BY n" && q -c "SELECT n, val FROM sec_q ORDER BY n")"
exit $status
