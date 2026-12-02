#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_view_upserts" -c "CREATE DATABASE rb_view_upserts"
export PGDATABASE=rb_view_upserts
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
rows() { on "$1" -c "SELECT string_agg(id || ':' || email || ':' || n, ',' ORDER BY id) FROM items"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "DO \$\$ BEGIN CREATE ROLE rb_view_writer; EXCEPTION WHEN duplicate_object THEN NULL; END \$\$" \
  -c "DO \$\$ BEGIN CREATE ROLE rb_view_adder; EXCEPTION WHEN duplicate_object THEN NULL; END \$\$" \
  -c "DO \$\$ BEGIN CREATE ROLE rb_view_owner; EXCEPTION WHEN duplicate_object THEN NULL; END \$\$" \
  -c "DO \$\$ BEGIN CREATE ROLE rb_view_half; EXCEPTION WHEN duplicate_object THEN NULL; END \$\$"
stock="CREATE TABLE {t} (id int PRIMARY KEY, email text UNIQUE, n int);
INSERT INTO {t} VALUES (1, 'a@x', 1), (2, 'b@x', 2);
GRANT SELECT, INSERT ON {t} TO rb_view_owner;
GRANT SELECT (id, email), INSERT ON {t} TO rb_view_half;
CREATE VIEW {t}_owned AS SELECT id, email FROM {t}; ALTER VIEW {t}_owned OWNER TO rb_view_owner;
CREATE VIEW {t}_half AS SELECT id, email, n FROM {t}; ALTER VIEW {t}_half OWNER TO rb_view_half;
CREATE VIEW {t}_wide AS SELECT id, email, n FROM {t}; ALTER VIEW {t}_wide OWNER TO rb_view_owner;
GRANT SELECT (id, email), INSERT ON {t}_wide TO rb_view_half;
CREATE VIEW {t}_over AS SELECT id, email, n FROM {t}_wide; ALTER VIEW {t}_over OWNER TO rb_view_half;
GRANT SELECT, INSERT ON {t}_owned, {t}_half, {t}_over TO rb_view_adder;"
parts="CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, tag text);
INSERT INTO {t} VALUES (1, 10, 'a'), (2, 20, 'b');
GRANT SELECT, INSERT ON {t} TO rb_view_owner;"
parts_views="CREATE VIEW {t}_v AS SELECT * FROM {t};
CREATE VIEW {t}_owned AS SELECT * FROM {t}; ALTER VIEW {t}_owned OWNER TO rb_view_owner;
GRANT SELECT, INSERT ON {t}_owned TO rb_view_adder;"
setup -c "${stock//\{t\}/stock}" -c "${stock//\{t\}/stock_p}" -c "CREATE EXTENSION pg_rowbranch" -c "SELECT rowbranch.enable('stock')" \
  -c "${parts//\{t\}/parts}" -c "${parts//\{t\}/parts_p}" -c "SELECT rowbranch.enable('parts')" \
  -c "${parts_views//\{t\}/parts}" -c "${parts_views//\{t\}/parts_p}" \
  -c "CREATE TABLE items (id int PRIMARY KEY, email text NOT NULL UNIQUE, n int NOT NULL DEFAULT 0)" \
  -c "INSERT INTO items VALUES (1, 'a@x', 1), (2, 'b@x', 2), (3, 'c@x', -3)" \
  -c "CREATE VIEW live AS SELECT id, email, n FROM items WHERE n >= 0" \
  -c "CREATE VIEW renamed AS SELECT id AS key, email AS mail, n AS amount FROM items WHERE n >= 0 WITH CHECK OPTION" \
  -c "GRANT SELECT, INSERT, UPDATE ON live TO rb_view_writer" -c "GRANT SELECT, INSERT ON live TO rb_view_adder" \
  -c "SELECT rowbranch.enable('items')" \
  -c "CREATE VIEW defaulted AS SELECT id, email, n FROM items" -c "ALTER VIEW defaulted ALTER COLUMN n SET DEFAULT 77" \
  -c "CREATE VIEW partial AS SELECT email, id FROM items" \
  -c "CREATE VIEW low AS SELECT id AS key, email, n FROM items WHERE n < 50" \
  -c "CREATE VIEW low_pos AS SELECT key, email, n AS amount FROM low WHERE n >= 0 WITH CASCADED CHECK OPTION" \
  -c "CREATE VIEW low_local AS SELECT key, email, n FROM low WHERE n >= 0 WITH LOCAL CHECK OPTION" \
  -c "GRANT SELECT, INSERT, UPDATE ON low_pos TO rb_view_writer" \
  -c "SELECT rowbranch.create_branch('f')"

check "a role with rights only on the view updates an inherited row on f" \
  "$(on f -c "SET ROLE rb_view_writer" -c "INSERT INTO live VALUES (2, 'b@x', 5) ON CONFLICT (id) DO UPDATE SET n = live.n + 1 RETURNING n")" "3"
check "the same role through a conflict on the unique column" \
  "$(on f -c "SET ROLE rb_view_writer" -c "INSERT INTO live VALUES (20, 'b@x', 5) ON CONFLICT (email) DO UPDATE SET n = live.n + 1 RETURNING id, n")" "2|4"
check "that role still cannot read the table" "$(code f -c "SET ROLE rb_view_writer" -c "SELECT count(*) FROM items")" "42501"
check "a role without UPDATE on the view cannot take DO UPDATE" \
  "$(code f -c "SET ROLE rb_view_adder" -c "INSERT INTO live VALUES (2, 'b@x', 5) ON CONFLICT (id) DO UPDATE SET n = 9")" "42501"
check "that role can take DO NOTHING" \
  "$(on f -c "SET ROLE rb_view_adder" -c "INSERT INTO live VALUES (10, 'k@x', 1) ON CONFLICT (id) DO NOTHING RETURNING id")" "10"
check "DO UPDATE on a row the view hides" "$(code f -c "INSERT INTO live VALUES (3, 'c@x', 1) ON CONFLICT (id) DO UPDATE SET n = 9")" "55000"
check "DO NOTHING on a row the view hides skips it" "$(on f -c "INSERT INTO live VALUES (3, 'c@x', 1) ON CONFLICT (id) DO NOTHING RETURNING id")" ""
check "renamed columns, a new key" \
  "$(on f -c "INSERT INTO renamed VALUES (11, 'r@x', 5) ON CONFLICT (key) DO UPDATE SET amount = 1 RETURNING *")" "11|r@x|5"
check "renamed columns, a conflict on the renamed unique column" \
  "$(on f -c "INSERT INTO renamed VALUES (11, 'r@x', 5) ON CONFLICT (mail) DO UPDATE SET amount = renamed.amount + EXCLUDED.amount RETURNING key, amount")" "11|10"
check "the check option of the renamed view" \
  "$(code f -c "INSERT INTO renamed VALUES (11, 'r@x', -1) ON CONFLICT (key) DO UPDATE SET amount = EXCLUDED.amount")" "44000"
check "a column default of the view, VALUES" \
  "$(on f -c "INSERT INTO defaulted (id, email) VALUES (12, 'd@x') ON CONFLICT (id) DO NOTHING RETURNING n")" "77"
check "a column default of the view, DEFAULT and SELECT" \
  "$(on f -c "INSERT INTO defaulted VALUES (13, 'e@x', DEFAULT) ON CONFLICT DO NOTHING RETURNING n" -c "INSERT INTO defaulted (id, email) SELECT 14, 'g@x' ON CONFLICT (id) DO NOTHING RETURNING n")" "77
77"
check "RETURNING * of a view with some of the columns" \
  "$(on f -c "INSERT INTO partial VALUES ('p@x', 15) ON CONFLICT (id) DO NOTHING RETURNING *")" "p@x|15"
check "the rows of f" "$(rows f)" "1:a@x:1,2:b@x:4,3:c@x:-3,10:k@x:1,11:r@x:10,12:d@x:77,13:e@x:77,14:g@x:77,15:p@x:0"
check "main is unchanged" "$(rows main)" "1:a@x:1,2:b@x:2,3:c@x:-3"
check "a view over a view: the inner view's WHERE through the outer CASCADED check option" \
  "$(code f -c "INSERT INTO low_pos VALUES (4, 'n4@x', 70) ON CONFLICT (key) DO UPDATE SET amount = EXCLUDED.amount")" "44000"
check "a view over a view: a new key both views show, by a role with rights only on the outer view" \
  "$(on f -c "SET ROLE rb_view_writer" -c "INSERT INTO low_pos VALUES (4, 'n4@x', 7) ON CONFLICT (key) DO UPDATE SET amount = low_pos.amount + EXCLUDED.amount RETURNING key, amount")" "4|7"
check "a view over a view: the same key again, DO UPDATE" \
  "$(on f -c "INSERT INTO low_pos VALUES (4, 'n4@x', 7) ON CONFLICT (key) DO UPDATE SET amount = low_pos.amount + EXCLUDED.amount RETURNING key, amount")" "4|14"
check "a view over a view: a row the outer view hides" "$(code f -c "INSERT INTO low_pos VALUES (3, 'c@x', 1) ON CONFLICT (key) DO UPDATE SET amount = 9")" "55000"
check "a view over a view: a row the inner view hides, checked first" \
  "$(code f -c "UPDATE items SET n = 60 WHERE id = 4" -c "INSERT INTO low_pos VALUES (4, 'n4@x', 1) ON CONFLICT (key) DO UPDATE SET amount = 9")" "55000"
check "a LOCAL check option leaves the inner view's WHERE unchecked" \
  "$(on f -c "INSERT INTO low_local VALUES (16, 'l@x', 70) ON CONFLICT (key) DO NOTHING RETURNING key, n")" "16|70"
check "a PL/pgSQL variable in an upsert through the view on f" \
  "$(on f -c "DO \$\$ DECLARE k int := 1; BEGIN INSERT INTO live VALUES (k, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live.n + 100; END \$\$" -c "SELECT n FROM items WHERE id = 1")" "101"
check "one prepared upsert run on main, then on f, then on main" \
  "$(q -c "PREPARE up AS INSERT INTO live VALUES (\$1, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live.n + 1 RETURNING n" -c "EXECUTE up(1)" \
     -c "SET rowbranch.branch = 'f'" -c "EXECUTE up(1)" -c "RESET rowbranch.branch" -c "EXECUTE up(1)")" "2
102
3"

stock() {
  local run=(-v VERBOSITY=sqlstate -c "SET ROLE rb_view_adder")
  check "privileges through a view: $1" "$(on f "${run[@]}" -c "${2//TBL/stock}")|$(q "${run[@]}" -c "${2//TBL/stock_p}")" "$3|$3"
}
n=1
for target in "" "(id)" "(email)"; do
  n=$((n + 1))
  stock "the view's owner has them, $target" "INSERT INTO TBL_owned VALUES (${n}0, 'k$n@x'), (1, 'a@x') ON CONFLICT $target DO NOTHING RETURNING id" "${n}0"
  stock "the caller reads the table under the alias of the rewrite's own lookups, $target" \
    "INSERT INTO TBL_owned SELECT ${n}000 + rowbranch_seen.n, rowbranch_seen.email || '$n' FROM TBL rowbranch_seen ON CONFLICT $target DO NOTHING RETURNING id" "ERROR:  42501"
  stock "the view's owner lacks SELECT on a column of the view that the statement does not read, $target" \
    "INSERT INTO TBL_half (id, email) VALUES (${n}1, 'l$n@x') ON CONFLICT $target DO NOTHING RETURNING id" "ERROR:  42501"
  stock "the owner of the outer view lacks SELECT on a column of the inner view, $target" \
    "INSERT INTO TBL_over (id, email) VALUES (${n}2, 'm$n@x') ON CONFLICT $target DO NOTHING RETURNING id" "ERROR:  42501"
done
stock "the view's owner needs INSERT alone without a target and without RETURNING" \
  "INSERT INTO TBL_half (id, email) VALUES (90, 'z@x'), (91, 'b@x') ON CONFLICT DO NOTHING" ""
stock "the view's owner lacks SELECT on a column of the view, DO UPDATE on the key" \
  "INSERT INTO TBL_half (id, email) VALUES (92, 'y@x') ON CONFLICT (id) DO UPDATE SET email = 'y@x'" "ERROR:  42501"
check "privileges through a view: the rows on f, as on a plain table" \
  "$(on f -c "SELECT string_agg(s::text, ' ' ORDER BY id) FROM stock s")" "$(q -c "SELECT string_agg(s::text, ' ' ORDER BY id) FROM stock_p s")"

after="SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM TBL"
source_of() {
  local answers=() table branch
  for run in parts_p:main parts:main parts:f; do
    table=${run%%:*} branch=${run##*:}
    answers+=("$(on "$branch" -v VERBOSITY=sqlstate -c "BEGIN" "${@:4}" -c "${2//TBL/$table}" -c "${after//TBL/$table}" -c "ROLLBACK" | grep -v '^ERROR:  25P02$')")
  done
  check "a source with a subquery or WITH, plain, main and f: $1" "$(printf '%s\n--\n' "${answers[@]}")" "$(printf '%s\n--\n' "$3" "$3" "$3")"
}
source_of "a scalar subquery in VALUES" "INSERT INTO TBL_v VALUES (3, (SELECT 30), 'n') ON CONFLICT DO NOTHING RETURNING id" "3
1:10:a 2:20:b 3:30:n"
source_of "a scalar subquery in VALUES, DO UPDATE on the key" \
  "INSERT INTO TBL_v VALUES (2, 21, (SELECT 'n')) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id, code, tag" "2|20|n
1:10:a 2:20:n"
source_of "WITH before the INSERT" \
  "WITH src AS (SELECT 3 AS id, 20 AS code) INSERT INTO TBL_v SELECT id, code, 'n' FROM src ON CONFLICT (code) DO NOTHING RETURNING id" "1:10:a 2:20:b"
source_of "WITH in the SELECT" \
  "INSERT INTO TBL_v WITH src AS (SELECT 3 AS id, 20 AS code) SELECT id, code, 'n' FROM src ON CONFLICT (code) DO UPDATE SET tag = excluded.tag RETURNING id" "2
1:10:a 2:20:n"
source_of "a subquery in the SELECT's WHERE" \
  "INSERT INTO TBL_v SELECT id + 2, code + 20, tag FROM TBL WHERE id IN (SELECT 2) ON CONFLICT (code) DO NOTHING RETURNING id" "4
1:10:a 2:20:b 4:40:b"
source_of "a subquery in SET, WHERE and RETURNING" \
  "INSERT INTO TBL_v VALUES (2, 20, 'n') ON CONFLICT (code) DO UPDATE SET tag = (SELECT 'set') WHERE TBL_v.id IN (SELECT 2) RETURNING (SELECT 'r'), tag" "r|set
1:10:a 2:20:set"
source_of "SET = DEFAULT, which goes to the MERGE" \
  "WITH src AS (SELECT 3 AS id, 20 AS code) INSERT INTO TBL_v SELECT id, code, (SELECT 'n') FROM src ON CONFLICT (code) DO UPDATE SET code = DEFAULT RETURNING id, code" "2|
1:10:a 2:-:b"
source_of "a role with rights on the view alone reads the view in the subquery" \
  "INSERT INTO TBL_owned VALUES (3, 30, (SELECT tag FROM TBL_owned WHERE id = 1)) ON CONFLICT (code) DO NOTHING RETURNING tag; RESET ROLE" "a
1:10:a 2:20:b 3:30:a" -c "SET ROLE rb_view_adder"
source_of "that role cannot read the table in the subquery" \
  "INSERT INTO TBL_owned VALUES (3, 30, (SELECT tag FROM TBL WHERE id = 1)) ON CONFLICT (code) DO NOTHING RETURNING tag" "ERROR:  42501" -c "SET ROLE rb_view_adder"
source_of "a WITH entry whose name begins with rowbranch_" \
  "WITH rowbranch_src AS (SELECT 2 AS id, 21 AS code) INSERT INTO TBL_v SELECT id, code, 'n' FROM rowbranch_src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag" "n
1:10:a 2:20:n"
exit $status
