#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_columns" -c "DROP ROLE IF EXISTS rb_columns_reader" \
  -c "CREATE DATABASE rb_columns" -c "CREATE ROLE rb_columns_reader LOGIN"
export PGDATABASE=rb_columns
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
for t in teams p_teams; do
  m=${t%teams}members
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, code int NOT NULL UNIQUE, tag int, extra int, name text, UNIQUE (tag, extra))" \
    -c "CREATE TABLE $m (id int PRIMARY KEY, team_id int REFERENCES $t ON DELETE CASCADE, team_code int, t1 int, t2 int, name text,
          CONSTRAINT ${m}_code_fk FOREIGN KEY (team_code) REFERENCES $t (code) ON DELETE SET NULL,
          CONSTRAINT ${m}_pair_fk FOREIGN KEY (t1, t2) REFERENCES $t (tag, extra))" \
    -c "INSERT INTO $t VALUES (1, 10, 1, 1, 'a'), (2, 20, 2, 2, 'b'), (3, 30, 3, 3, 'c')" \
    -c "INSERT INTO $m VALUES (10, 1, 10, 1, 1, 'x'), (20, 2, 20, 2, 2, 'y'), (30, 3, 30, NULL, NULL, 'z')"
done
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, note text, code text UNIQUE, rank int DEFAULT 1)" \
  -c "INSERT INTO items VALUES (1, 'a', 'n1', 'c1'), (2, 'b', 'n2', 'c2')" \
  -c "CREATE VIEW before_vals AS SELECT id, val FROM items" \
  -c "CREATE VIEW before_notes AS SELECT id, note FROM items" \
  -c "CREATE TABLE calc (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, a int NOT NULL, twice int GENERATED ALWAYS AS (a * 2) STORED, b int)" \
  -c "INSERT INTO calc (a, b) VALUES (10, 1)" \
  -c "CREATE TABLE authors (id int PRIMARY KEY, name text NOT NULL, born int)" \
  -c "CREATE TABLE books (id int PRIMARY KEY, author_id int REFERENCES authors (id), title text, pages int)" \
  -c "INSERT INTO authors VALUES (1, 'ann', 1970)" -c "INSERT INTO books VALUES (10, 1, 't', 100)" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'calc', 'authors', 'books', 'teams', 'members']::regclass[]) t" \
  -c "CREATE VIEW after_vals AS SELECT id, upper(val) AS val FROM items" \
  -c "CREATE VIEW over_after AS SELECT count(*) AS n FROM after_vals" \
  -c "GRANT SELECT (id, val) ON items TO rb_columns_reader WITH GRANT OPTION" \
  -c "GRANT SELECT ON before_vals TO rb_columns_reader" \
  -c "ALTER TABLE items ALTER COLUMN val SET DEFAULT 'dflt'" -c "ALTER TABLE items ALTER COLUMN rank SET DEFAULT 2" \
  -c "COMMENT ON COLUMN items.val IS 'the value'" \
  -c "CREATE TABLE seen (n int)" \
  -c "CREATE FUNCTION count_insert() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO seen VALUES (1); RETURN NULL; END \$\$" \
  -c "CREATE TRIGGER count_insert AFTER INSERT ON items FOR EACH STATEMENT EXECUTE FUNCTION count_insert()" \
  -c "SELECT rowbranch.create_branch('f')" -c "SELECT rowbranch.create_branch('kf')"
oid_of() { q -c "SELECT '$1'::regclass::oid"; }
after_oid=$(oid_of after_vals)
items_oid=$(oid_of items)

check "a role that does not own the table" "$(on main -U rb_columns_reader -c "ALTER TABLE items ADD COLUMN x int" | grep -o 'ERROR: .*')" \
  "ERROR:  must be owner of table items"
check "ADD COLUMN PRIMARY KEY is refused" "$(code main -c "ALTER TABLE items ADD COLUMN u int PRIMARY KEY")" "0A000"
check "ADD COLUMN serial fills every row, rolled back" "$(q -c "BEGIN" -c "ALTER TABLE items ADD COLUMN s serial" -c "SELECT count(DISTINCT s) FROM items" -c "ROLLBACK")" "2"
check "ADD COLUMN GENERATED ... VIRTUAL computes every row, rolled back" "$(q -c "BEGIN" -c "ALTER TABLE items ADD COLUMN g int GENERATED ALWAYS AS (id) VIRTUAL" -c "SELECT count(*) FILTER (WHERE g = id) = count(*) FROM items" -c "ROLLBACK")" "t"
check "DROP COLUMN of a key column is refused" "$(code main -c "ALTER TABLE items DROP COLUMN id")" "0A000"
check "DROP COLUMN of an internal column" "$(code main -c "ALTER TABLE items DROP COLUMN rb_seq")" "42703"
check "DROP COLUMN of a missing column" "$(code main -c "ALTER TABLE items DROP COLUMN nope")" "42703"
check "ADD COLUMN with an action outside the list in one statement is refused" "$(code main -c "ALTER TABLE items ADD COLUMN x int, ENABLE ROW LEVEL SECURITY")" "0A000"
check "DROP COLUMN of a referencing column drops its key, rolled back" \
  "$(q -c "BEGIN" -c "ALTER TABLE books DROP COLUMN author_id" -c "SELECT count(*) FROM rowbranch.foreign_keys WHERE name = 'books_author_id_fkey'" -c "ROLLBACK")" "0"
check "DROP COLUMN that a view uses, without CASCADE" "$(code main -c "ALTER TABLE items DROP COLUMN note")" "2BP01"
check "the view and the table after the refused DROP" "$(q -c "SELECT string_agg(attname, ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'items'::regclass AND attnum > 0" -c "SELECT count(*) FROM before_notes")" "id,val,note,code,rank
2"

check "ADD COLUMN keeps the view's oid" "$(q -c "ALTER TABLE items ADD COLUMN qty int NOT NULL DEFAULT 7" && oid_of items)" "$items_oid"
check "rows of f after ADD COLUMN" "$(on f -c "SELECT id, val, qty FROM items ORDER BY id")" "1|a|7
2|b|7"
check "the view default set before ADD COLUMN still applies" "$(on f -c "INSERT INTO items (id) VALUES (3) RETURNING val, qty, rank")" "dflt|7|2"
check "a statement trigger on the table fired" "$(q -c "SELECT count(*) FROM seen")" "1"
check "a unique column still holds per branch after ADD COLUMN" "$(code f -c "INSERT INTO items (id, code) VALUES (4, 'c1')")" "23505"

check "DROP COLUMN ... CASCADE drops the view that used the column" \
  "$(q -c "ALTER TABLE items DROP COLUMN note CASCADE" && q -c "SELECT to_regclass('before_notes') IS NULL")" "t"
check "views over the table keep their oids and follow the branch" \
  "$(oid_of after_vals; on f -c "SELECT string_agg(val, ',' ORDER BY id) FROM after_vals" -c "SELECT n FROM over_after" -c "SELECT string_agg(val, ',' ORDER BY id) FROM before_vals")" \
  "$after_oid
A,B,DFLT
3
a,b,dflt"
check "columns of the table after DROP COLUMN" \
  "$(q -c "SELECT string_agg(attname, ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'items'::regclass AND attnum > 0")" "id,val,code,rank,qty"
check "a column grant and its grant option survive DROP COLUMN" \
  "$(on f -U rb_columns_reader -c "SELECT string_agg(val, ',' ORDER BY id) FROM items" -c "GRANT SELECT (val) ON items TO PUBLIC" && code f -U rb_columns_reader -c "SELECT qty FROM items")" "a,b,dflt
42501"
check "a grant on a view made before enable() survives" "$(on f -U rb_columns_reader -c "SELECT count(*) FROM before_vals")" "3"
check "the view default, the comment and the statement trigger survive DROP COLUMN" \
  "$(on f -c "INSERT INTO items (id) VALUES (5) RETURNING val, rank" && q -c "SELECT col_description('items'::regclass, 2)" -c "SELECT count(*) FROM seen")" "dflt|2
the value
2"
check "a unique column still holds per branch after DROP COLUMN" "$(code f -c "INSERT INTO items (id, code) VALUES (6, 'c2')")" "23505"
check "dropping the unique column drops its index" "$(q -c "ALTER TABLE items DROP COLUMN code" && on f -c "INSERT INTO items (id) VALUES (6)" -c "SELECT count(*) FROM items")" "5"
check "diff of f after the changes" "$(q -c "SELECT string_agg(pk ->> 'id' || ':' || op || ':' || new_row::text, ' ' ORDER BY pk ->> 'id') FROM rowbranch.diff('f')")" \
  '3:insert:{"id": 3, "qty": 7, "val": "dflt", "rank": 2} 5:insert:{"id": 5, "qty": 7, "val": "dflt", "rank": 2} 6:insert:{"id": 6, "qty": 7, "val": "dflt", "rank": 2}'
check "merge of f after the changes" "$(q -c "SELECT rowbranch.merge('f')" && on main -c "SELECT count(*) FROM items")" "3
5"

check "ADD COLUMN on a table with generated and ALWAYS identity columns" \
  "$(q -c "ALTER TABLE calc ADD COLUMN c int DEFAULT 3" && on f -c "INSERT INTO calc (a) VALUES (20) RETURNING a, twice, c")" "20|40|3"
check "an explicit identity value is still refused" "$(code f -c "INSERT INTO calc (id, a) VALUES (99, 1)")" "428C9"
check "DROP COLUMN that a generated column uses, without CASCADE" "$(code main -c "ALTER TABLE calc DROP COLUMN a")" "2BP01"
check "DROP COLUMN of another column of that table" \
  "$(q -c "ALTER TABLE calc DROP COLUMN b" && on f -c "UPDATE calc SET a = 5 WHERE a = 20 RETURNING twice, c")" "10|3"
check "the identity default after DROP COLUMN" "$(on f -c "INSERT INTO calc (a) VALUES (1) RETURNING id > 1")" "t"
check "DROP COLUMN ... CASCADE of the column a generated column uses" \
  "$(q -c "SET client_min_messages = warning" -c "ALTER TABLE calc DROP COLUMN a CASCADE" && on f -c "INSERT INTO calc (c) VALUES (8) RETURNING c" && q -c "SELECT count(*) FROM pg_trigger WHERE tgrelid = 'calc'::regclass AND tgname = 'rowbranch_generate'")" "8
1"
check "an explicit identity value after the generated column went" "$(code f -c "INSERT INTO calc (id, c) VALUES (99, 1)")" "428C9"

check "foreign keys hold after columns change on both tables" \
  "$(q -c "ALTER TABLE authors ADD COLUMN alive boolean NOT NULL DEFAULT true" -c "ALTER TABLE books DROP COLUMN pages" -c "ALTER TABLE authors DROP COLUMN born" && code f -c "INSERT INTO books VALUES (11, 99, 'x')")" "23503"
check "deleting a referenced author after the change" "$(code f -c "DELETE FROM authors WHERE id = 1")" "23503"
check "a new book on f after the change" "$(on f -c "INSERT INTO books VALUES (12, 1, 'y')" -c "SELECT string_agg(id || ':' || title, ',' ORDER BY id) FROM books")" "10:t,12:y"

check "a rolled back DROP COLUMN leaves the view, its oid and the base twin as they were" \
  "$(oid_before=$(oid_of authors); q -c "BEGIN" -c "ALTER TABLE authors DROP COLUMN alive" -c "ROLLBACK"; [ "$(oid_of authors)" = "$oid_before" ] && echo same; on f -c "SELECT id, name, alive FROM authors")" "same
1|ann|t"

check "DROP COLUMN of a referenced column without CASCADE fails as on a table" \
  "$(q -v SHOW_CONTEXT=never -c "ALTER TABLE teams DROP COLUMN code")" "$(q -c "ALTER TABLE p_teams DROP COLUMN code" | sed 's/p_//g')"
check "CASCADE of another column of the statement does not cover the referenced column" \
  "$(code main -c "ALTER TABLE teams DROP COLUMN name CASCADE, DROP COLUMN code")/$(code main -c "ALTER TABLE p_teams DROP COLUMN name CASCADE, DROP COLUMN code")" "2BP01/2BP01"
check "DROP COLUMN ... CASCADE of a referenced column drops the key, as on a table" \
  "$(q -c "ALTER TABLE teams DROP COLUMN code CASCADE")" "$(q -c "ALTER TABLE p_teams DROP COLUMN code CASCADE" | sed 's/p_//g')"
check "a value the dropped key refused, on a branch made before" "$(on kf -c "INSERT INTO members VALUES (40, 1, 999, NULL, NULL, 'o') RETURNING team_code")" "999"
check "DROP CONSTRAINT of the dropped key" "$(code main -c "ALTER TABLE members DROP CONSTRAINT members_code_fk")" "42704"
check "the other keys still hold" "$(code kf -c "INSERT INTO members VALUES (41, 99, 1, NULL, NULL, 'o')")/$(code kf -c "INSERT INTO members VALUES (41, 1, 1, 9, 9, 'o')")" "23503/23503"
check "deleting a team still cascades through the other key" "$(on kf -c "DELETE FROM teams WHERE id = 3" -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM members")" "10,20,40"
check "DROP COLUMN of one column of a two-column key drops the key" \
  "$(q -c "ALTER TABLE members DROP COLUMN t2" && on kf -c "INSERT INTO members VALUES (42, 1, 5, 77, 'p') RETURNING t1" && code main -c "ALTER TABLE members DROP CONSTRAINT members_pair_fk")" "77
42704"
check "the referenced unique constraint of that key stays" "$(code kf -c "INSERT INTO teams VALUES (8, 1, 1, 'dup')")" "23505"
check "DROP COLUMN of the referencing column of the cascading key" \
  "$(q -c "ALTER TABLE members DROP COLUMN team_id" && on kf -c "DELETE FROM teams WHERE id = 1" -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM members")" "10,20,40,42"
check "DROP CONSTRAINT of that key" "$(code main -c "ALTER TABLE members DROP CONSTRAINT members_team_id_fkey")" "42704"
check "a branch made after the drops has no keys left" \
  "$(q -c "SELECT rowbranch.create_branch('kl', 'kf')" >/dev/null && on kl -c "DELETE FROM teams WHERE id = 2" -c "INSERT INTO members VALUES (43, 999, 999, 'q')" -c "SELECT count(*) FROM members")" "5"
check "merge of kf after the drops" "$(q -c "SELECT rowbranch.merge('kf')" && on main -c "SELECT string_agg(id || ':' || coalesce(team_code, 0) || ':' || coalesce(t1, 0), ',' ORDER BY id) FROM members")" "5
10:10:1,20:20:2,40:999:0,42:5:77"
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_columns_plain" -c "CREATE DATABASE rb_columns_plain" 2>/dev/null
export PGDATABASE=rb_columns_plain
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "CREATE TABLE yards (id int PRIMARY KEY, code int UNIQUE)" -c "INSERT INTO yards VALUES (1, 10)" \
  -c "CREATE SCHEMA gone" -c "CREATE TABLE gone.yard_notes (id int PRIMARY KEY, ref int REFERENCES yards (code))" \
  -c "CREATE TABLE gone.yard_towns (id int PRIMARY KEY)" -c "INSERT INTO gone.yard_towns VALUES (1)" \
  -c "CREATE TABLE ports (id int PRIMARY KEY, code int UNIQUE)" -c "INSERT INTO ports VALUES (1, 10), (2, 20)" \
  -c "CREATE TABLE port_notes (id int PRIMARY KEY, ref int REFERENCES ports (code))" -c "INSERT INTO port_notes VALUES (1, 10)"
for t in depots p_depots; do
  setup -c "CREATE TABLE ${t}_towns (id int PRIMARY KEY, name text, \"Zip\" int, part int, UNIQUE (\"Zip\", part))" \
    -c "INSERT INTO ${t}_towns SELECT k, 'town' || k, k, k FROM generate_series(1, 4) k" \
    -c "CREATE TABLE $t (id int PRIMARY KEY, code int UNIQUE, tag int UNIQUE, town_id int, zip int, part int)" \
    -c "INSERT INTO $t SELECT k, k * 10, k * 100, k, k, k FROM generate_series(1, 4) k" \
    -c "CREATE TABLE ${t}_notes (id int PRIMARY KEY, ref int REFERENCES $t (code), \"Tag\" int REFERENCES $t (tag))" \
    -c "INSERT INTO ${t}_notes VALUES (1, 10, 100), (2, 20, 200)" \
    -c "CREATE TABLE ${t}_base (id int, ref int)" -c "CREATE TABLE ${t}_kid () INHERITS (${t}_base)" -c "CREATE TABLE ${t}_own (ref int) INHERITS (${t}_base)" \
    -c "ALTER TABLE ${t}_own ADD FOREIGN KEY (ref) REFERENCES $t (code)" \
    -c "ALTER TABLE ${t}_kid ADD FOREIGN KEY (ref) REFERENCES $t (code)" -c "INSERT INTO ${t}_kid VALUES (1, 30)"
done
setup -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['depots', 'yards', 'ports']::regclass[]) t" -c "SELECT rowbranch.create_branch('df')"
for t in depots p_depots; do
  setup -c "ALTER TABLE $t ADD CONSTRAINT ${t}_town_fk FOREIGN KEY (town_id) REFERENCES ${t}_towns" \
    -c "ALTER TABLE $t ADD CONSTRAINT ${t}_zip_fk FOREIGN KEY (zip, part) REFERENCES ${t}_towns (\"Zip\", part)"
done
twin() {
  local what=$1 branch=$2 statement=$3 expected=$4 plain
  plain=$(q -c "${statement//@/p_depots}" | sed 's/p_depots/depots/g')
  check "$what" "$(on "$branch" -v SHOW_CONTEXT=never -c "${statement//@/depots}" | sed 's/ on branch "[a-z]*"//')" "$plain"
  case $plain in *"$expected"*) ;; *) echo "FAIL $what: a table gave [$plain], not [$expected]"; status=1 ;; esac
}
twin "DROP COLUMN of the plain referencing column, rolled back" main "BEGIN; ALTER TABLE @_notes DROP COLUMN ref; ROLLBACK" ""
twin "the key holds after the rollback" main "INSERT INTO @_notes VALUES (9, 999, NULL)" "depots_notes_ref_fkey"
twin "DROP COLUMN of it, then DROP CONSTRAINT of its key, in one statement" main "ALTER TABLE @_notes DROP COLUMN ref, DROP CONSTRAINT @_notes_ref_fkey" \
  'constraint "depots_notes_ref_fkey" of relation "depots_notes" does not exist'
twin "DROP COLUMN of it beside DROP COLUMN of another key's column" main "ALTER TABLE @_notes DROP COLUMN ref, DROP COLUMN \"Tag\"" ""
twin "deleting the row it referenced, on a branch made before" df "DELETE FROM @ WHERE id = 1 RETURNING id" "1"
twin "DROP CONSTRAINT of the dropped key of the plain table" main "ALTER TABLE @_notes DROP CONSTRAINT @_notes_ref_fkey" "does not exist"
twin "the column added back with its key, in one statement with another DROP" main \
  "ALTER TABLE @_notes ADD COLUMN ref int REFERENCES @ (code); ALTER TABLE @_notes DROP CONSTRAINT @_notes_ref_fkey, DROP COLUMN ref, ADD COLUMN ref int REFERENCES @ (code)" ""
twin "the key added back holds" main "INSERT INTO @_notes VALUES (9, 999)" "depots_notes_ref_fkey"
twin "DROP COLUMN of the plain referencing column with ONLY the parent keeps the child's key" main \
  "BEGIN; ALTER TABLE ONLY @_base DROP COLUMN ref; DELETE FROM @ WHERE id = 3; ROLLBACK" "depots_kid_ref_fkey"
twin "DROP COLUMN through the inheritance parent drops the child's key" main "ALTER TABLE @_base DROP COLUMN ref" ""
twin "the key of a child that also defines the column itself stays" main \
  "INSERT INTO @_own VALUES (1, 999)" "depots_own_ref_fkey"
twin "DROP COLUMN of the child's own column" main "ALTER TABLE @_own DROP COLUMN ref" ""
twin "deleting the row the child referenced" df "DELETE FROM @ WHERE id = 3 RETURNING id" "3"
twin "DROP COLUMN of the referenced column, without CASCADE" main "ALTER TABLE @ DROP COLUMN code" "cannot drop column code of table depots because other objects depend on it"
twin "DROP COLUMN of the referenced column, with CASCADE" main "ALTER TABLE @ DROP COLUMN code CASCADE" "drop cascades to constraint depots_notes_ref_fkey on table depots_notes"
twin "a value the key to the enabled table refused" main "INSERT INTO @_notes VALUES (9, 999) RETURNING ref" "999"
twin "DROP COLUMN of the plain referenced column, without CASCADE" main "ALTER TABLE @_towns DROP COLUMN name, DROP COLUMN id" "cannot drop column id of table depots_towns because other objects depend on it"
twin "the key to the plain table holds after the refusal" df "INSERT INTO @ (id, town_id) VALUES (9, 99)" "depots_town_fk"
twin "DROP COLUMN of one column of a two-column key with CASCADE, of the other without" main "ALTER TABLE @_towns DROP COLUMN part CASCADE, DROP COLUMN \"Zip\"" "drop cascades to constraint depots_zip_fk on table depots"
twin "values the two-column key refused" df "INSERT INTO @ (id, zip, part) VALUES (9, 99, 99) RETURNING id" "9"
twin "the other key to the plain table still holds" df "INSERT INTO @ (id, town_id) VALUES (10, 99)" "depots_town_fk"
twin "DROP COLUMN of the referencing column of a key to a plain table" main "ALTER TABLE @ DROP COLUMN town_id" ""
twin "deleting a row of the plain table it referenced" main "DELETE FROM @_towns WHERE id = 4 RETURNING id" "4"
twin "the column added back with its key, a value of it on a branch" main "ALTER TABLE @ ADD COLUMN town_id int REFERENCES @_towns" ""
twin "the key added back holds" df "INSERT INTO @ (id, town_id) VALUES (10, 99)" "depots_town_id_fkey"
twin "DROP COLUMN of the plain referenced column, with CASCADE" main "ALTER TABLE @_towns DROP COLUMN id CASCADE" "drop cascades to constraint depots_town_id_fkey on table depots"
twin "a value the key to the plain table refused" df "INSERT INTO @ (id, town_id) VALUES (10, 99) RETURNING id" "10"
twin "TRUNCATE of the plain table, no key left" main "TRUNCATE @_towns; SELECT count(*) FROM @_towns" "0"
check "no key row is left" "$(q -c "SELECT count(*) FROM rowbranch.foreign_keys k WHERE k.name LIKE 'depots%'")" "0"
check "merge of df after the drops" "$(q -c "SELECT rowbranch.merge('df')" && q -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM depots")" "4
2,4,9,10"

setup -c "ALTER TABLE yards ADD COLUMN town_id int REFERENCES gone.yard_towns" \
  -c "SET client_min_messages = warning" -c "DROP SCHEMA gone CASCADE"
check "DROP COLUMN of the columns of keys whose plain tables went with their schema" \
  "$(q -c "ALTER TABLE yards DROP COLUMN code" -c "ALTER TABLE yards DROP COLUMN town_id" -c "INSERT INTO yards VALUES (2) RETURNING id" \
       -c "SELECT count(*) FROM rowbranch.foreign_keys k WHERE k.name LIKE 'yard%'")" "2
0"

yes_after() { for _ in $(seq 100); do [ "$(q -c "$1")" = "$2" ] && return; sleep 0.1; done; echo "FAIL waited in vain: $1"; status=1; }
q -c "BEGIN" -c "ALTER TABLE port_notes DROP COLUMN ref" \
  -c "DO \$\$ BEGIN FOR i IN 1..100 LOOP EXIT WHEN EXISTS (SELECT 1 FROM pg_stat_activity WHERE query LIKE 'DELETE FROM ports%' AND wait_event_type = 'Lock'); PERFORM pg_sleep(0.1); PERFORM pg_stat_clear_snapshot(); END LOOP; END \$\$" \
  -c "COMMIT" >/dev/null &
altering=$!
yes_after "SELECT count(*) > 0 FROM pg_locks l JOIN pg_class c ON c.oid = l.relation WHERE c.relname = 'ports' AND l.mode = 'AccessExclusiveLock' AND l.granted" "t"
check "a DELETE that waits for another session's DROP COLUMN of the plain referencing column" "$(q -c "DELETE FROM ports WHERE id = 1 RETURNING id")" "1"
wait $altering
exit $status
