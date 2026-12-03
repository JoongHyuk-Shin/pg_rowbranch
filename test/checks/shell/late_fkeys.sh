#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_late_fkeys" -c "DROP ROLE IF EXISTS rb_lf_owner" -c "DROP ROLE IF EXISTS rb_lf_other" \
  -c "CREATE DATABASE rb_late_fkeys" -c "CREATE ROLE rb_lf_owner LOGIN" -c "CREATE ROLE rb_lf_other LOGIN"
export PGDATABASE=rb_late_fkeys
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
keys() { q -c "SELECT string_agg(k.name, ' ' ORDER BY k.name) FROM rowbranch.foreign_keys k"; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "GRANT CREATE ON SCHEMA public TO rb_lf_owner" \
  -c "CREATE TABLE authors (id int PRIMARY KEY, name text NOT NULL, mentor int)" \
  -c "CREATE TABLE books (id int PRIMARY KEY, author_id int, title text NOT NULL)" \
  -c "CREATE TABLE plain_tags (tag text PRIMARY KEY)" \
  -c "CREATE TABLE early_refs (id int PRIMARY KEY, author_id int CONSTRAINT early_refs_author REFERENCES authors)" \
  -c "CREATE TABLE early_books (id int PRIMARY KEY, author_id int CONSTRAINT early_books_author REFERENCES authors)" \
  -c "CREATE TABLE writers (id int PRIMARY KEY)" -c "CREATE TABLE essays (id int PRIMARY KEY, writer_id int)" \
  -c "SET ROLE rb_lf_owner" -c "CREATE TABLE owned (id int PRIMARY KEY, author_id int)" -c "RESET ROLE" \
  -c "INSERT INTO authors VALUES (1, 'ann', NULL), (2, 'bob', 1)" -c "INSERT INTO books VALUES (10, 1, 'a1')" \
  -c "INSERT INTO plain_tags VALUES ('x')" -c "INSERT INTO early_refs VALUES (1, 2)" \
  -c "INSERT INTO writers VALUES (1)" -c "INSERT INTO essays VALUES (1, 1)" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['authors', 'books', 'owned', 'writers', 'essays', 'early_books']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" -c "SELECT rowbranch.create_branch('f2', 'f')"

check "DROP CONSTRAINT of a key made before enable() between branched tables" \
  "$(code f -c "INSERT INTO early_books VALUES (1, 99)"; on main -c "ALTER TABLE early_books DROP CONSTRAINT early_books_author" -c "SET rowbranch.branch = 'f'" -c "INSERT INTO early_books VALUES (1, 99) RETURNING author_id")" \
  "23503
99"

refused() { check "$1" "$(code main -c "$2")" "0A000"; }
check "ON DELETE SET NULL naming a column outside the key" "$(code main -c "ALTER TABLE books ADD FOREIGN KEY (author_id) REFERENCES authors ON DELETE SET NULL (title)")" "42P10"
refused "ON UPDATE SET NULL from a plain table" "CREATE TABLE nulling_late (id int, author_id int); ALTER TABLE nulling_late ADD FOREIGN KEY (author_id) REFERENCES authors ON UPDATE SET NULL"
refused "DEFERRABLE from a plain table in ADD CONSTRAINT" "CREATE TABLE deferring_late (id int, author_id int); ALTER TABLE deferring_late ADD FOREIGN KEY (author_id) REFERENCES authors DEFERRABLE"
refused "MATCH FULL DEFERRABLE to a plain table" "ALTER TABLE books ADD FOREIGN KEY (title) REFERENCES plain_tags MATCH FULL DEFERRABLE"
refused "NOT ENFORCED" "ALTER TABLE books ADD FOREIGN KEY (author_id) REFERENCES authors NOT ENFORCED"
refused "NOT VALID from a plain table" "CREATE TABLE nv_refs (id int, author_id int); ALTER TABLE nv_refs ADD FOREIGN KEY (author_id) REFERENCES authors NOT VALID"
refused "ON DELETE CASCADE from a plain table in ADD CONSTRAINT" "CREATE TABLE cascading_late (id int, author_id int); ALTER TABLE cascading_late ADD FOREIGN KEY (author_id) REFERENCES authors ON DELETE CASCADE"
refused "INITIALLY DEFERRED from a plain table" "CREATE TABLE deferring (id int, author_id int REFERENCES authors INITIALLY DEFERRED)"
check "a key to a column without a unique constraint" "$(code main -c "ALTER TABLE books ADD FOREIGN KEY (title) REFERENCES authors (name)")" "42830"
check "a key from a branched table to a plain one that a row of main breaks" "$(code main -c "ALTER TABLE books ADD FOREIGN KEY (title) REFERENCES plain_tags")" "23503"
refused "a key from a plain partitioned table" "CREATE TABLE parted (id int, author_id int REFERENCES authors) PARTITION BY RANGE (id)"
refused "ON DELETE CASCADE from a plain table" "CREATE TABLE cascading (id int, author_id int REFERENCES authors ON DELETE CASCADE)"
check "a temporary table referencing a branched table" "$(code main -c "CREATE TEMP TABLE scratch (author_id int REFERENCES authors)")" "42P16"
check "a column that does not exist" "$(code main -c "ALTER TABLE books ADD FOREIGN KEY (nope) REFERENCES authors")" "42703"
check "incompatible types" "$(code main -c "ALTER TABLE books ADD FOREIGN KEY (title) REFERENCES authors")" "42804"
check "a key whose equality operator is outside pg_catalog" \
  "$(on main -c "CREATE FUNCTION int_num_eq(int, numeric) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT \$1::numeric = \$2'" \
       -c "CREATE OPERATOR === (LEFTARG = int, RIGHTARG = numeric, FUNCTION = int_num_eq)" \
       -c "ALTER OPERATOR FAMILY integer_ops USING btree ADD OPERATOR 3 === (int, numeric), OPERATOR 3 pg_catalog.= (numeric, numeric)" \
       -c "CREATE TABLE odd_refs (id int PRIMARY KEY, author_id numeric REFERENCES authors)" | grep -o 'cannot compare.*')" \
  "cannot compare its columns with an operator outside pg_catalog"
check "nothing recorded by the refusals" "$(keys)" "early_refs_author"

on f2 -c "INSERT INTO books VALUES (11, 9, 'b1')" >/dev/null
check "a key refused while only a branch of a branch breaks it" "$(on main -v VERBOSITY=default -c "ALTER TABLE books ADD FOREIGN KEY (author_id) REFERENCES authors" | grep DETAIL)" \
  'DETAIL:  Key (author_id)=(9) is not present in table "authors" on branch "f2".'
check "NOT VALID over a row only a branch of a branch sees, then VALIDATE refused naming that branch" \
  "$(on main -v VERBOSITY=default -c "ALTER TABLE books ADD CONSTRAINT books_nv FOREIGN KEY (author_id) REFERENCES authors NOT VALID" -c "ALTER TABLE books VALIDATE CONSTRAINT books_nv" | grep DETAIL)" \
  'DETAIL:  Key (author_id)=(9) is not present in table "authors" on branch "f2".'
check "locks of VALIDATE of a key, once no row breaks it" \
  "$(on f2 -c "DELETE FROM books WHERE id = 11"; on main -c "BEGIN" -c "ALTER TABLE books VALIDATE CONSTRAINT books_nv" \
       -c "SELECT string_agg(s.lock, ', ' ORDER BY s.lock) FROM (SELECT format('%s of %s %s', CASE l.relation WHEN e.user_rel THEN 'view' WHEN e.data_rel THEN 'data' ELSE 'base' END, e.user_rel, l.mode) AS lock FROM pg_locks l JOIN rowbranch.enabled e ON l.relation IN (e.user_rel, e.data_rel, e.base_rel) WHERE l.pid = pg_backend_pid() AND l.mode <> 'AccessShareLock') s" \
       -c "COMMIT" -c "ALTER TABLE books DROP CONSTRAINT books_nv")" \
  "base of books ShareUpdateExclusiveLock, data of authors RowShareLock, data of books ShareUpdateExclusiveLock, view of books ShareUpdateExclusiveLock"
check "a rolled back ADD FOREIGN KEY leaves nothing" \
  "$(on f2 -c "DELETE FROM books WHERE id = 11"; on main -c "BEGIN" -c "ALTER TABLE books ADD FOREIGN KEY (author_id) REFERENCES authors" -c "ROLLBACK"; keys)" "early_refs_author"
check "a key without a name gets PostgreSQL's name" \
  "$(on main -c "ALTER TABLE books ADD FOREIGN KEY (author_id) REFERENCES authors" -c "ALTER TABLE books ADD FOREIGN KEY (author_id) REFERENCES authors (id)"; keys)" \
  "books_author_id_fkey books_author_id_fkey1 early_refs_author"
check "a second key of one name" "$(code main -c "ALTER TABLE books ADD CONSTRAINT books_author_id_fkey FOREIGN KEY (author_id) REFERENCES authors")" "42710"
check "a CHECK with the name of a key" "$(code main -c "ALTER TABLE books ADD CONSTRAINT books_author_id_fkey1 CHECK (id > 0)")" "42710"
check "the key holds on f2, made before it" "$(code f2 -c "INSERT INTO books VALUES (12, 9, 'b2')")" "23503"
check "DROP CONSTRAINT of one of two keys on one column" "$(on main -c "ALTER TABLE books DROP CONSTRAINT books_author_id_fkey"; code f -c "INSERT INTO books VALUES (12, 9, 'b2')")" "23503"
check "DROP CONSTRAINT of a name that does not exist" "$(code main -c "ALTER TABLE books DROP CONSTRAINT books_author_id_fkey")" "42704"
check "DROP CONSTRAINT IF EXISTS of a name that does not exist" "$(on main -c "ALTER TABLE books DROP CONSTRAINT IF EXISTS books_author_id_fkey" -c "SELECT 'done'")" \
  'NOTICE:  constraint "books_author_id_fkey" of relation "books" does not exist, skipping
done'
check "a prepared DELETE planned before the key refuses to delete a referenced row" \
  "$(on main -v VERBOSITY=sqlstate -c "PREPARE gone AS DELETE FROM writers WHERE id = \$1" -c "EXECUTE gone(99)" \
       -c "ALTER TABLE essays ADD CONSTRAINT essays_writer FOREIGN KEY (writer_id) REFERENCES writers" -c "EXECUTE gone(1)" | grep -o '[0-9A-Z]\{5\}$')" "23503"
check "ADD FOREIGN KEY again after the prepared statements" "$(on main -c "ALTER TABLE books ADD CONSTRAINT again FOREIGN KEY (author_id) REFERENCES authors" -c "SELECT 'done'")" "done"
check "an upsert on f of an inherited row, pointed at a missing author" \
  "$(code f -c "INSERT INTO books VALUES (10, 99, 'x') ON CONFLICT (id) DO UPDATE SET author_id = 99")" "23503"

check "a self-reference made after enable()" \
  "$(on main -c "ALTER TABLE authors ADD CONSTRAINT mentor_fkey FOREIGN KEY (mentor) REFERENCES authors"; code f -c "UPDATE authors SET mentor = 7 WHERE id = 1")" "23503"
check "a self-reference holds on delete" "$(on f -c "INSERT INTO authors VALUES (3, 'cy', NULL), (4, 'dee', 3)"; code f -c "DELETE FROM authors WHERE id = 3")" "23503"

check "ADD FOREIGN KEY by a role that does not own the table" "$(code main -U rb_lf_other -c "ALTER TABLE owned ADD FOREIGN KEY (author_id) REFERENCES authors")" "42501"
check "ADD FOREIGN KEY by the owner without REFERENCES on the referenced table" \
  "$(code main -U rb_lf_owner -c "ALTER TABLE owned ADD FOREIGN KEY (author_id) REFERENCES authors")" "42501"
check "ADD FOREIGN KEY by an owner who is not a superuser, with REFERENCES" \
  "$(on main -c "GRANT REFERENCES ON authors TO rb_lf_owner"; on main -U rb_lf_owner -c "ALTER TABLE owned ADD FOREIGN KEY (author_id) REFERENCES authors"; code f -U rb_lf_owner -c "INSERT INTO owned VALUES (1, 77)")" "23503"
check "DROP CONSTRAINT of a key on a plain table by a role that does not own it" \
  "$(on main -c "CREATE TABLE plain_refs (id int PRIMARY KEY, author_id int CONSTRAINT plain_refs_author REFERENCES authors)"; code main -U rb_lf_other -c "ALTER TABLE plain_refs DROP CONSTRAINT plain_refs_author")" "42501"
check "a bigint column referencing an int key" \
  "$(on main -c "CREATE TABLE wide_refs (id int PRIMARY KEY, author_id bigint REFERENCES authors)"; code f -c "INSERT INTO wide_refs VALUES (1, 77)")" "23503"
check "CREATE TABLE referencing a branched table and a plain table" \
  "$(on main -c "CREATE TABLE both_refs (id int PRIMARY KEY, author_id int REFERENCES authors, tag text REFERENCES plain_tags)" -c "SELECT count(*) FROM pg_constraint WHERE conrelid = 'both_refs'::regclass AND contype = 'f'"; code main -c "INSERT INTO both_refs VALUES (1, 77, 'x')"; code main -c "INSERT INTO both_refs VALUES (1, 1, 'y')")" \
  "1
23503
23503"
check "a key made before enable() from a plain table can be dropped" \
  "$(on main -c "ALTER TABLE early_refs DROP CONSTRAINT early_refs_author" -c "SET rowbranch.branch = 'f2'" -c "DELETE FROM authors WHERE id = 2 RETURNING id")" "2"
check "DROP TABLE of a plain table with a key in a read-only transaction" \
  "$(on main -c "SET default_transaction_read_only = on" -c "DROP TABLE wide_refs")" "ERROR:  cannot execute DROP TABLE in a read-only transaction"
check "DROP TABLE of a plain table removes its keys" \
  "$(on main -c "DROP TABLE wide_refs, plain_refs" -c "SELECT count(*) FROM rowbranch.foreign_keys k WHERE k.name IN ('wide_refs_author_id_fkey', 'plain_refs_author')")" "0"
check "a DROP TABLE that is refused keeps the keys" \
  "$(on main -c "CREATE VIEW both_view AS SELECT * FROM both_refs"; code main -c "DROP TABLE both_refs"; q -c "SELECT count(*) FROM rowbranch.foreign_keys k WHERE k.name = 'both_refs_author_id_fkey'")" \
  "2BP01
1"

setup -c "DROP VIEW both_view" -c "DROP TABLE both_refs, owned" -c "SELECT rowbranch.drop_branch('f2')" -c "SELECT rowbranch.drop_branch('f')" \
  -c "CREATE TABLE notes (id int PRIMARY KEY, book_id int REFERENCES books)" -c "INSERT INTO notes VALUES (1, 10)" \
  -c "SELECT rowbranch.enable('notes')" \
  -c "CREATE TABLE shelves (id int PRIMARY KEY)" -c "CREATE TABLE slots (id int PRIMARY KEY, shelf_id int)" \
  -c "INSERT INTO shelves VALUES (1)" -c "INSERT INTO slots VALUES (1, 1), (2, 7)" \
  -c "ALTER TABLE slots ADD CONSTRAINT slots_shelf FOREIGN KEY (shelf_id) REFERENCES shelves NOT VALID" \
  -c "CREATE TABLE racks (id int PRIMARY KEY, zone int, UNIQUE (id, zone))" -c "CREATE TABLE boxes (id int PRIMARY KEY, rack_id int, zone int)" \
  -c "INSERT INTO racks VALUES (1, 1), (2, 1)" -c "INSERT INTO boxes VALUES (1, 1, 1), (2, 2, 1)" \
  -c "CREATE TABLE depots (id int, zone int, PRIMARY KEY (id, zone))" -c "CREATE TABLE loads (id int PRIMARY KEY, depot_id int, zone int, note text)" \
  -c "INSERT INTO depots VALUES (1, 1), (2, 1)" -c "INSERT INTO loads VALUES (1, 1, 1), (2, NULL, NULL)" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['shelves', 'slots', 'racks', 'boxes', 'loads']::regclass[]) t" -c "SELECT rowbranch.create_branch('h')"
check "enable() of a table that got a key after enable(): the key is per branch" \
  "$(code h -c "INSERT INTO notes VALUES (2, 50)"; on h -c "INSERT INTO books VALUES (50, NULL, 'h50')" -c "INSERT INTO notes VALUES (2, 50) RETURNING id"; code main -c "INSERT INTO notes VALUES (2, 50)")" \
  "23503
2
23503"
check "the plain table's check triggers went with enable()" "$(q -c "SELECT count(*) FROM pg_trigger t JOIN rowbranch.enabled e ON t.tgrelid = e.data_rel WHERE e.user_rel = 'notes'::regclass AND t.tgname LIKE 'rowbranch_insert_%'")" "0"

check "VALIDATE of a NOT VALID key made before enable(): refused while a row breaks it, through once none does" \
  "$(code main -c "ALTER TABLE slots VALIDATE CONSTRAINT slots_shelf"; on h -c "DELETE FROM slots WHERE id = 2" -c "RESET rowbranch.branch" -c "DELETE FROM slots WHERE id = 2" \
       -c "ALTER TABLE slots VALIDATE CONSTRAINT slots_shelf" -c "SELECT 'done'")" \
  "23503
done"
check "ON UPDATE CASCADE and ON DELETE CASCADE made after enable() act on the branch only" \
  "$(on main -c "ALTER TABLE slots DROP CONSTRAINT slots_shelf" -c "ALTER TABLE slots ADD CONSTRAINT slots_shelf FOREIGN KEY (shelf_id) REFERENCES shelves ON DELETE CASCADE ON UPDATE CASCADE"
     on h -c "UPDATE shelves SET id = 5 WHERE id = 1" -c "SELECT shelf_id FROM slots" -c "DELETE FROM shelves WHERE id = 5" -c "SELECT count(*) FROM slots"
     on main -c "SELECT shelf_id FROM slots")" \
  "5
0
1"
check "a DEFERRABLE INITIALLY DEFERRED key made after enable() waits for COMMIT or SET CONSTRAINTS on a branch" \
  "$(on main -c "ALTER TABLE slots DROP CONSTRAINT slots_shelf" -c "ALTER TABLE slots ADD CONSTRAINT slots_shelf FOREIGN KEY (shelf_id) REFERENCES shelves DEFERRABLE INITIALLY DEFERRED"
     on h -c "BEGIN" -c "INSERT INTO slots VALUES (10, 8)" -c "INSERT INTO shelves VALUES (8)" -c "COMMIT" -c "SELECT shelf_id FROM slots WHERE id = 10"
     code h -c "BEGIN" -c "INSERT INTO slots VALUES (11, 9)" -c "COMMIT"
     code h -c "BEGIN" -c "INSERT INTO slots VALUES (11, 9)" -c "SET CONSTRAINTS slots_shelf IMMEDIATE")" \
  "8
23503
23503"
check "a column's REFERENCES ... INITIALLY DEFERRED in ADD COLUMN is deferred" \
  "$(on main -c "ALTER TABLE slots ADD COLUMN spare int CONSTRAINT slots_spare REFERENCES shelves INITIALLY DEFERRED"
     on h -c "BEGIN" -c "INSERT INTO slots VALUES (12, NULL, 20)" -c "INSERT INTO shelves VALUES (20)" -c "COMMIT" -c "SELECT spare FROM slots WHERE id = 12")" \
  "20"
check "a DEFERRABLE INITIALLY IMMEDIATE key made after enable() checks at once unless SET CONSTRAINTS defers it" \
  "$(on main -c "ALTER TABLE slots DROP CONSTRAINT slots_spare" -c "ALTER TABLE slots ADD CONSTRAINT slots_spare FOREIGN KEY (spare) REFERENCES shelves DEFERRABLE"
     code h -c "INSERT INTO slots VALUES (13, NULL, 30)"
     on h -c "BEGIN" -c "SET CONSTRAINTS slots_spare DEFERRED" -c "INSERT INTO slots VALUES (13, NULL, 30)" -c "INSERT INTO shelves VALUES (30)" -c "COMMIT" -c "SELECT spare FROM slots WHERE id = 13")" \
  "23503
30"
check "DROP CONSTRAINT ends a deferrable key made after enable()" \
  "$(on main -c "ALTER TABLE slots DROP CONSTRAINT slots_shelf" -c "ALTER TABLE slots DROP CONSTRAINT slots_spare"
     on h -c "BEGIN" -c "INSERT INTO slots VALUES (14, 99, 99)" -c "COMMIT" -c "SELECT count(*) FROM slots WHERE id = 14"
     q -c "SELECT count(*) FROM pg_constraint WHERE conname IN ('slots_shelf', 'slots_spare')")" \
  "1
0"
check "ON UPDATE SET NULL and ON DELETE SET NULL with a column list made after enable() act on the branch only" \
  "$(on main -c "ALTER TABLE boxes ADD CONSTRAINT boxes_rack FOREIGN KEY (rack_id, zone) REFERENCES racks (id, zone) ON UPDATE SET NULL ON DELETE SET NULL (rack_id)"
     on h -c "DELETE FROM racks WHERE id = 1" -c "UPDATE racks SET id = 20 WHERE id = 2" -c "SELECT id, rack_id, zone FROM boxes ORDER BY id"
     on main -c "SELECT id, rack_id, zone FROM boxes ORDER BY id")" \
  "1||1
2||
1|1|1
2|2|1"

full="ALTER TABLE loads ADD CONSTRAINT loads_depot FOREIGN KEY (depot_id, zone) REFERENCES depots MATCH FULL"
check "MATCH FULL to a plain table is refused while only a branch holds a half NULL row, and added once it does not" \
  "$(on h -c "INSERT INTO loads VALUES (3, 9, NULL)"; code main -c "$full"; on h -c "DELETE FROM loads WHERE id = 3"; code main -c "$full"; keys | grep -o loads_depot)" \
  "23503
loads_depot"
check "MATCH FULL to a plain table: half NULL, unknown and all NULL rows on a branch, and an UPDATE that sets one column NULL" \
  "$(code h -c "INSERT INTO loads VALUES (4, NULL, 1)"; code h -c "INSERT INTO loads VALUES (4, 1, 7)"; code h -c "UPDATE loads SET zone = NULL WHERE id = 1"
     on h -c "INSERT INTO loads VALUES (4, NULL, NULL) RETURNING id" -c "UPDATE loads SET zone = NULL, depot_id = NULL WHERE id = 1 RETURNING id")" \
  "23503
23503
23503
4
1"
check "MATCH FULL to a plain table: deleting a referenced row, and one that no row references" \
  "$(code main -c "DELETE FROM depots WHERE id = 1"; on main -c "DELETE FROM depots WHERE id = 2 RETURNING id")" \
  "23503
2"
check "merge of a half NULL row written past the key" \
  "$(on h -c "ALTER TABLE loads DISABLE TRIGGER ALL" -c "INSERT INTO loads VALUES (5, 1, NULL)" -c "ALTER TABLE loads ENABLE TRIGGER ALL"
     code main -c "SELECT rowbranch.merge('h')"; on h -c "UPDATE loads SET depot_id = NULL WHERE id = 5 RETURNING id")" \
  "23503
5"
check "MATCH FULL NOT VALID to a plain table: an UPDATE of another column of a half NULL row is refused, of an unknown one not" \
  "$(on main -c "ALTER TABLE loads DROP CONSTRAINT loads_depot" -c "INSERT INTO loads VALUES (6, 1, NULL), (7, 8, 8)"
     q -c "SELECT rowbranch.create_branch('nv')" >/dev/null; on main -c "$full NOT VALID"
     code main -c "UPDATE loads SET note = 'x' WHERE id = 6"; code nv -c "UPDATE loads SET note = 'x' WHERE id = 6"
     on nv -c "UPDATE loads SET note = 'x' WHERE id IN (1, 2, 7) RETURNING id"; code nv -c "INSERT INTO loads VALUES (8, 1, NULL)")" \
  "23503
23503
1
2
7
23503"
check "VALIDATE of a MATCH FULL key to a plain table is refused while a branch sees a half NULL row" \
  "$(on nv -c "DELETE FROM loads WHERE id IN (6, 7)"; on main -c "DELETE FROM loads WHERE id IN (6, 7)"; on h -c "INSERT INTO loads VALUES (9, NULL, NULL)"
     on h -c "ALTER TABLE loads DISABLE TRIGGER ALL" -c "UPDATE loads SET zone = 1 WHERE id = 9" -c "ALTER TABLE loads ENABLE TRIGGER ALL"
     code main -c "ALTER TABLE loads VALIDATE CONSTRAINT loads_depot"; on h -c "DELETE FROM loads WHERE id = 9"
     on main -c "ALTER TABLE loads VALIDATE CONSTRAINT loads_depot" -c "SELECT validated FROM rowbranch.foreign_keys WHERE name = 'loads_depot'")" \
  "23503
t"
check "MATCH FULL holds per branch once the plain table is enabled" \
  "$(q -c "SELECT rowbranch.drop_branch('h')" -c "SELECT rowbranch.drop_branch('nv')" -c "SELECT rowbranch.enable('depots')" -c "SELECT rowbranch.create_branch('i')" >/dev/null
     on i -c "INSERT INTO depots VALUES (5, 5)" -c "INSERT INTO loads VALUES (10, 5, 5) RETURNING id"
     code i -c "INSERT INTO loads VALUES (11, 5, NULL)"; code main -c "INSERT INTO loads VALUES (10, 5, 5)")" \
  "10
23503
23503"

exit $status
