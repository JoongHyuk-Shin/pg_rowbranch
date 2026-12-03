#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_alter_column" -c "DROP DATABASE IF EXISTS rb_alter_column_index" -c "DROP ROLE IF EXISTS rb_ac_reader" -c "DROP ROLE IF EXISTS rb_ac_owner" \
  -c "CREATE DATABASE rb_alter_column" -c "CREATE ROLE rb_ac_reader LOGIN" -c "CREATE ROLE rb_ac_owner LOGIN"
export PGDATABASE=rb_alter_column
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "GRANT CREATE ON SCHEMA public TO rb_ac_owner" \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int, code text UNIQUE, tag text DEFAULT 'none', len int GENERATED ALWAYS AS (length(val)) STORED, note text)" \
  -c "INSERT INTO items (id, val, n, code) VALUES (1, 'a', 10, 'c1'), (2, 'bb', 20, 'c2')" \
  -c "CREATE VIEW before_n AS SELECT id, n FROM items" \
  -c "CREATE VIEW before_val AS SELECT id, val FROM items" \
  -c "CREATE TABLE authors (id int PRIMARY KEY, name text)" \
  -c "CREATE TABLE books (id int PRIMARY KEY, author_id int REFERENCES authors (id), title text)" \
  -c "INSERT INTO authors VALUES (1, 'ann')" -c "INSERT INTO books VALUES (10, 1, 't')" \
  -c "CREATE TABLE kinds (k text PRIMARY KEY)" -c "INSERT INTO kinds VALUES ('a')" \
  -c "CREATE TABLE tagged (id int PRIMARY KEY, kind text REFERENCES kinds (k))" -c "INSERT INTO tagged VALUES (1, 'a')" \
  -c "CREATE TABLE nn (id int PRIMARY KEY, n int)" -c "INSERT INTO nn VALUES (1, 1), (2, NULL)" \
  -c "CREATE TABLE seen (n int)" -c "GRANT ALL ON seen TO rb_ac_owner" \
  -c "CREATE FUNCTION who_converts(int) RETURNS text LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO seen VALUES (-1); RETURN current_user || \$1; END \$\$" \
  -c "SET ROLE rb_ac_owner" -c "CREATE TABLE owned (id int PRIMARY KEY, n int, t text NOT NULL)" -c "INSERT INTO owned VALUES (1, 1, 'a'), (2, 2, 'b')" -c "RESET ROLE" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'authors', 'books', 'tagged', 'nn', 'owned']::regclass[]) t" \
  -c "CREATE VIEW after_tag AS SELECT id, tag FROM items" \
  -c "GRANT SELECT (id, note) ON items TO rb_ac_reader" \
  -c "ALTER TABLE items ALTER COLUMN note SET DEFAULT 'dflt'" \
  -c "COMMENT ON COLUMN items.note IS 'the note'" \
  -c "CREATE FUNCTION count_insert() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO seen VALUES (1); RETURN NULL; END \$\$" \
  -c "CREATE TRIGGER count_insert AFTER INSERT ON items FOR EACH STATEMENT EXECUTE FUNCTION count_insert()" \
  -c "SELECT rowbranch.create_branch('f')"
oid_of() { q -c "SELECT '$1'::regclass::oid"; }

check "a role that does not own the table" "$(on main -U rb_ac_reader -c "ALTER TABLE items ALTER COLUMN n SET NOT NULL" | grep -o 'ERROR: .*')" \
  "ERROR:  must be owner of table items"
check "TYPE of a primary key column" "$(q -c "ALTER TABLE nn ALTER COLUMN id TYPE bigint" && on f -c "SELECT pg_typeof(id) FROM nn WHERE id = 1")" "bigint"
check "TYPE of a column of a foreign key between enabled tables" \
  "$(q -c "ALTER TABLE books ALTER COLUMN author_id TYPE bigint" && on f -c "SELECT pg_typeof(author_id) FROM books")" "bigint"
check "TYPE of a column of a foreign key to a plain table works" "$(code main -c "ALTER TABLE tagged ALTER COLUMN kind TYPE varchar(10)")" ""
check "TYPE of a column a view made before enable() uses is refused" "$(code main -c "ALTER TABLE items ALTER COLUMN n TYPE bigint")" "0A000"
check "TYPE of a column a view made after enable() uses is refused" "$(code main -c "ALTER TABLE items ALTER COLUMN tag TYPE varchar(10)")" "0A000"
check "SET STATISTICS sets the target of the column of the data table" \
  "$(code main -c "ALTER TABLE items ALTER COLUMN n SET STATISTICS 100"; q -c "SELECT a.attstattarget FROM pg_attribute a JOIN rowbranch.enabled e ON e.data_rel = a.attrelid WHERE e.user_rel = 'items'::regclass AND a.attname = 'n'")" "100"
check "SET STORAGE sets the storage of the column of the data table and of the base table" \
  "$(code main -c "ALTER TABLE items ALTER COLUMN note SET STORAGE EXTERNAL"; q -c "SELECT string_agg(a.attstorage::text, ',' ORDER BY a.attrelid = e.base_rel) FROM pg_attribute a JOIN rowbranch.enabled e ON a.attrelid IN (e.data_rel, e.base_rel) WHERE e.user_rel = 'items'::regclass AND a.attname = 'note'")" "e,e"
check "SET NOT NULL with an action outside the list in one statement is refused" \
  "$(code main -c "ALTER TABLE items ALTER COLUMN n SET NOT NULL, ENABLE ROW LEVEL SECURITY")" "0A000"
check "an internal column" "$(code main -c "ALTER TABLE items ALTER COLUMN rb_seq DROP NOT NULL")" "42703"
check "a missing column" "$(code main -c "ALTER TABLE items ALTER COLUMN nope TYPE bigint")" "42703"
check "the refusals left the table as it was" \
  "$(q -c "SELECT string_agg(format('%s:%s', attname, format_type(atttypid, atttypmod)), ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'items'::regclass AND attnum > 0" \
       -c "SELECT count(*) FROM before_n")" \
  "id:integer,val:text,n:integer,code:text,tag:text,len:integer,note:text
2"

items_oid=$(oid_of items)
check "a rolled back TYPE leaves the view and its oid as they were" \
  "$(q -c "BEGIN" -c "ALTER TABLE items ALTER COLUMN note TYPE varchar(10)" -c "ROLLBACK"; oid_of items; q -c "SELECT format_type(atttypid, atttypmod) FROM pg_attribute WHERE attrelid = 'items'::regclass AND attname = 'note'")" \
  "$items_oid
text"
check "TYPE of a column no view uses" "$(q -c "ALTER TABLE items ALTER COLUMN note TYPE varchar(10)" && on f -c "SELECT pg_typeof(note) FROM items LIMIT 1")" "character varying"
check "the column grant, the view default, the comment and the statement trigger survive TYPE" \
  "$(on f -c "INSERT INTO items (id, val) VALUES (3, 'ccc') RETURNING note, len" && on f -U rb_ac_reader -c "SELECT string_agg(note, ',' ORDER BY id) FROM items" \
     && q -c "SELECT col_description('items'::regclass, 7)" -c "SELECT count(*) FROM seen")" \
  "dflt|3
dflt
the note
1"
check "views made before and after enable() follow the branch after TYPE" \
  "$(on f -c "SELECT string_agg(id || ':' || n, ',' ORDER BY id) FROM before_n" -c "SELECT string_agg(val, ',' ORDER BY id) FROM before_val" -c "SELECT count(*) FROM after_tag")" \
  "1:10,2:20
a,bb,ccc
3"
check "a value too long for the new type on f" "$(code f -c "UPDATE items SET note = 'eleven char' WHERE id = 1")" "22001"
check "a unique column still holds per branch after TYPE" "$(code f -c "INSERT INTO items (id, val, code) VALUES (4, 'd', 'c1')")" "23505"
check "TYPE that changes only the length" \
  "$(q -c "ALTER TABLE items ALTER COLUMN note TYPE varchar(20)" && on f -c "UPDATE items SET note = 'eleven char' WHERE id = 1 RETURNING note")" "eleven char"
check "TYPE that changes only the collation" \
  "$(q -c "ALTER TABLE items ALTER COLUMN note TYPE varchar(20) COLLATE \"POSIX\"" && on f -c "SELECT pg_collation_for(note) FROM items WHERE id = 1")" '"POSIX"'

check "SET NOT NULL refused while only a base row holds NULL" \
  "$(on main -c "UPDATE nn SET n = 2 WHERE id = 2" >/dev/null; on f -c "UPDATE nn SET n = 3 WHERE id = 2" >/dev/null; code main -c "ALTER TABLE nn ALTER COLUMN n SET NOT NULL")" "23502"
check "SET NOT NULL accepted once the base row is gone" \
  "$(on f -c "UPDATE nn SET n = 2 WHERE id = 2" >/dev/null; q -c "SELECT count(*) FROM rowbranch.diff('f') WHERE tbl = 'nn'::regclass" -c "SELECT rowbranch.merge('f') > 0" \
       -c "ALTER TABLE nn ALTER COLUMN n SET NOT NULL" && code f -c "INSERT INTO nn VALUES (3, NULL)")" "1
t
23502"
check "SET NOT NULL accepted while only a tombstone holds NULL" \
  "$(q -c "ALTER TABLE nn ALTER COLUMN n DROP NOT NULL" && on f -c "INSERT INTO nn VALUES (5, NULL)" -c "DELETE FROM nn WHERE id = 5" >/dev/null; code main -c "ALTER TABLE nn ALTER COLUMN n SET NOT NULL")" ""
check "no branch sees that tombstone" "$(on f -c "SELECT count(*) FROM nn WHERE n IS NULL" && on main -c "SELECT count(*) FROM nn WHERE n IS NULL")" "0
0"

check "an owner who is not a superuser runs SET NOT NULL, DROP NOT NULL and TYPE" \
  "$(setup -c "SELECT rowbranch.create_branch('g')"; q -U rb_ac_owner -c "ALTER TABLE owned ALTER COLUMN n SET NOT NULL" -c "ALTER TABLE owned ALTER COLUMN t DROP NOT NULL" \
       -c "ALTER TABLE owned ALTER COLUMN n TYPE bigint" -c "ALTER TABLE owned ALTER COLUMN t TYPE varchar(5)" && echo done)" "done"
check "the owner's USING expression runs as the owner" \
  "$(q -U rb_ac_owner -c "ALTER TABLE owned ALTER COLUMN n TYPE text USING public.who_converts(n::int)" && q -U rb_ac_owner -c "SET rowbranch.branch = 'g'" -c "SELECT string_agg(n, ',' ORDER BY id) FROM owned")" \
  "rb_ac_owner1,rb_ac_owner2"
check "the owner writes on a branch afterwards" \
  "$(q -U rb_ac_owner -c "SET rowbranch.branch = 'g'" -c "INSERT INTO owned VALUES (3, 'x', NULL) RETURNING id" && code g -U rb_ac_owner -c "INSERT INTO owned VALUES (4, NULL, 'y')")" "3
23502"
check "the owner deletes a NULL row on a branch under a NOT VALID NOT NULL and validates it" \
  "$(q -U rb_ac_owner -c "ALTER TABLE owned ADD CONSTRAINT owned_t_nn NOT NULL t NOT VALID" && q -U rb_ac_owner -c "SET rowbranch.branch = 'g'" -c "DELETE FROM owned WHERE id = 3 RETURNING id" \
       && q -U rb_ac_owner -c "ALTER TABLE owned VALIDATE CONSTRAINT owned_t_nn" && echo done)" "3
done"
check "the owner of the storage tables after TYPE" \
  "$(q -c "SELECT string_agg(DISTINCT relowner::regrole::text, ',') FROM pg_class WHERE oid IN (SELECT user_rel FROM rowbranch.enabled WHERE user_rel = 'owned'::regclass UNION ALL SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'owned'::regclass UNION ALL SELECT base_rel FROM rowbranch.enabled WHERE user_rel = 'owned'::regclass)")" \
  "rb_ac_owner"

psql -X -q -d postgres -c "CREATE DATABASE rb_alter_column_index"
export PGDATABASE=rb_alter_column_index
types() { q -c "SELECT string_agg(attname || ':' || format_type(atttypid, atttypmod), ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = '$1'::regclass AND attnum > 0 AND NOT attisdropped"; }
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "GRANT CREATE ON SCHEMA public TO rb_ac_owner" \
  -c "CREATE FUNCTION costly(int) RETURNS boolean LANGUAGE plpgsql IMMUTABLE COST 10000 AS \$\$ BEGIN RETURN \$1 <> 0; END \$\$" \
  -c "CREATE TABLE shop (id int PRIMARY KEY, qty int NOT NULL, price int NOT NULL, code text NOT NULL, kind int NOT NULL, total int GENERATED ALWAYS AS (qty * price) STORED, third numeric(12,2) GENERATED ALWAYS AS (price / 3.0) VIRTUAL NOT NULL)" \
  -c "CREATE UNIQUE INDEX shop_code_low ON shop (lower(code))" -c "CREATE UNIQUE INDEX shop_kind_once ON shop (price) WHERE kind > 0" \
  -c "INSERT INTO shop (id, qty, price, code, kind) SELECT k, k, k * 100, 'C' || k, k % 2 FROM generate_series(1, 6) k" \
  -c "CREATE TABLE meets (id int PRIMARY KEY, a numeric NOT NULL, b int NOT NULL, c text NOT NULL, g numeric GENERATED ALWAYS AS (a * 2) STORED UNIQUE)" \
  -c "CREATE UNIQUE INDEX meets_c ON meets (upper(c))" -c "CREATE TABLE flagged (id int PRIMARY KEY, code text, kind int)" \
  -c "CREATE UNIQUE INDEX flagged_code ON flagged (code) WHERE kind > 0" -c "INSERT INTO flagged VALUES (1, 'x', 1), (2, 'y', 0)" \
  -c "INSERT INTO meets (id, a, b, c) VALUES (1, 1, 1, 'x1'), (2, 2, 1, 'y2')" \
  -c "CREATE TABLE late (id int PRIMARY KEY, a numeric CONSTRAINT late_a UNIQUE DEFERRABLE)" -c "INSERT INTO late VALUES (1, 1), (2, 2)" \
  -c "CREATE TABLE late_main (id int PRIMARY KEY, a numeric CONSTRAINT late_main_a UNIQUE DEFERRABLE)" -c "INSERT INTO late_main VALUES (1, 1)" \
  -c "CREATE TABLE apart (id int PRIMARY KEY, a numeric, g numeric GENERATED ALWAYS AS (a * 2) STORED, CONSTRAINT apart_g EXCLUDE (g WITH =))" -c "INSERT INTO apart (id, a) VALUES (1, 1), (2, 2)" \
  -c "CREATE TABLE made_key (a numeric, n text, id numeric GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY)" -c "INSERT INTO made_key VALUES (1, 'a'), (2, 'b')" \
  -c "CREATE TABLE given_key (id numeric PRIMARY KEY, n text)" -c "INSERT INTO given_key VALUES (1, 'a'), (2, 'b')" \
  -c "CREATE TABLE ratio (id int PRIMARY KEY, n int NOT NULL)" -c "CREATE UNIQUE INDEX ratio_n ON ratio ((100 / n)) WHERE costly(n)" -c "INSERT INTO ratio VALUES (1, 0), (2, 1), (3, 2)" \
  -c "CREATE TABLE pairs (id int PRIMARY KEY, a int, b int)" -c "CREATE UNIQUE INDEX pairs_same ON pairs ((a = b), id)" -c "INSERT INTO pairs VALUES (1, 1, 10), (2, 2, 20)" \
  -c "CREATE TABLE gone (id int PRIMARY KEY, code text)" -c "CREATE UNIQUE INDEX gone_code ON gone (upper(code))" -c "INSERT INTO gone VALUES (1, 'a1'), (2, 'b2')" \
  -c "SET ROLE rb_ac_owner" \
  -c "CREATE FUNCTION norm(t text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS \$\$ BEGIN RAISE NOTICE 'norm as %', current_user; RETURN lower(t); END \$\$" \
  -c "CREATE TABLE normed (id int PRIMARY KEY, code text)" -c "CREATE UNIQUE INDEX normed_code ON normed (norm(code))" -c "INSERT INTO normed VALUES (1, 'A'), (2, NULL)" -c "RESET ROLE" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'meets', 'late', 'late_main', 'apart', 'made_key', 'given_key', 'ratio', 'pairs', 'gone', 'normed', 'flagged']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')"
check "twelve tables are enabled" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "12"
setup -c "SET rowbranch.branch = 'f'" -c "INSERT INTO shop (id, qty, price, code, kind) VALUES (20, 2, 2050, 'f20', 1)" \
  -c "INSERT INTO meets (id, a, b, c) VALUES (3, 1.1, 0, 'x3')" -c "INSERT INTO late VALUES (3, 1.1)" -c "INSERT INTO apart (id, a) VALUES (3, 1.1)" \
  -c "INSERT INTO made_key VALUES (1.1, 'f')" -c "INSERT INTO given_key VALUES (1.1, 'f')" -c "INSERT INTO flagged VALUES (3, 'x', 0)" -c "INSERT INTO normed VALUES (3, NULL)"
setup -c "UPDATE shop SET price = 111 WHERE id = 1" -c "INSERT INTO late_main VALUES (2, 1.1)" -c "UPDATE gone SET code = 'c3' WHERE id = 1" -c "SET rowbranch.branch = 'f'" -c "UPDATE gone SET code = 'd4' WHERE id = 1"

check "TYPE of a column an expression of a unique index reads" \
  "$(q -c "ALTER TABLE shop ALTER COLUMN code TYPE varchar(20)" && code main -c "INSERT INTO shop (id, qty, price, code, kind) VALUES (7, 7, 7000, 'c1', 0)"; \
     code f -c "INSERT INTO shop (id, qty, price, code, kind) VALUES (21, 1, 10010, 'c2', 0)"; code f -c "INSERT INTO shop (id, qty, price, code, kind) VALUES (21, 1, 10010, 'F20', 0)"; \
     on main -c "INSERT INTO shop (id, qty, price, code, kind) VALUES (7, 7, 7000, 'F20', 0) RETURNING pg_typeof(code)")" \
  "23505
23505
23505
character varying"
check "TYPE of a column the WHERE of a unique index reads" \
  "$(q -c "ALTER TABLE shop ALTER COLUMN kind TYPE bigint" && code f -c "INSERT INTO shop (id, qty, price, code, kind) VALUES (21, 1, 100, 'f21', 5000000000)"; \
     code f -c "INSERT INTO shop (id, qty, price, code, kind) VALUES (21, 1, 2050, 'f21', 5000000000)"; on f -c "INSERT INTO shop (id, qty, price, code, kind) VALUES (21, 1, 100, 'f21', 0) RETURNING pg_typeof(kind)")" \
  "23505
23505
bigint"
check "TYPE of a stored generated column" \
  "$(q -c "ALTER TABLE shop ALTER COLUMN total TYPE bigint" && on f -c "SELECT total, pg_typeof(total) FROM shop WHERE id IN (1, 20) ORDER BY id" && code f -c "UPDATE shop SET total = 1 WHERE id = 1"; \
     on f -c "UPDATE shop SET qty = 3 WHERE id = 20 RETURNING total, pg_typeof(total)")" \
  "100|bigint
4100|bigint
428C9
6150|bigint"
check "TYPE of a virtual generated column, also for a row main changed after the branch was made" \
  "$(q -c "ALTER TABLE shop ALTER COLUMN third TYPE numeric(12,5)" && on f -c "SELECT third FROM shop WHERE id IN (1, 2) ORDER BY id" && on main -c "SELECT third FROM shop WHERE id = 1")" \
  "33.33333
66.66667
37.00000"
check "TYPE of a virtual generated column to a type with a collation" \
  "$(q -c "ALTER TABLE shop ALTER COLUMN third TYPE text COLLATE \"C\"" && on f -c "SELECT left(third, 9), pg_collation_for(third) FROM shop WHERE id = 1")" "33.333333|\"C\""
check "the changes by themselves are not in diff" "$(q -c "SELECT string_agg(pk ->> 'id', ',' ORDER BY pk ->> 'id') FROM rowbranch.diff('f') WHERE tbl = 'shop'::regclass")" "20,21"
check "a generated column takes no USING, and its expression must fit the type" \
  "$(code main -c "ALTER TABLE shop ALTER COLUMN total TYPE int USING 3"; code main -c "ALTER TABLE shop ALTER COLUMN third TYPE int USING 3"; code main -c "ALTER TABLE shop ALTER COLUMN total TYPE date")" \
  "42611
42611
42804"
check "TYPE of a column a generated column is computed from is refused" "$(code main -c "ALTER TABLE shop ALTER COLUMN qty TYPE bigint"; code main -c "ALTER TABLE shop ALTER COLUMN price TYPE bigint")" "0A000
0A000"
meets_types=$(types meets)
check "TYPE that makes two rows of f equal under an expression" "$(code main -c "ALTER TABLE meets ALTER COLUMN c TYPE varchar(1) USING left(c, 1)")" "23505"
check "TYPE that brings a row of f under the WHERE of a unique index" "$(code main -c "ALTER TABLE flagged ALTER COLUMN kind TYPE bigint USING kind + 1")" "23505"
check "TYPE of a generated column that makes a row of main and a row of f equal" "$(code main -c "ALTER TABLE meets ALTER COLUMN g TYPE int")" "23505"
check "TYPE that makes two rows equal only in the base of a branch" \
  "$(code main -c "ALTER TABLE gone ALTER COLUMN code TYPE text USING CASE code WHEN 'a1' THEN 'b2' ELSE code END")" "23505"
check "TYPE of a column of a deferrable unique constraint that makes a row of main and a row of f equal, and two rows of main" \
  "$(code main -c "ALTER TABLE late ALTER COLUMN a TYPE int"; code main -c "ALTER TABLE late_main ALTER COLUMN a TYPE int")" \
  "23505
23505"
check "TYPE of a generated column of an exclusion constraint that makes a row of main and a row of f overlap" "$(code main -c "ALTER TABLE apart ALTER COLUMN g TYPE int")" "23P01"
check "TYPE of a primary key without USING that makes a row of main and a row of f equal, generated and given" \
  "$(code main -c "ALTER TABLE made_key ALTER COLUMN id TYPE int"; code main -c "ALTER TABLE given_key ALTER COLUMN id TYPE int"; code main -c "ALTER TABLE made_key ALTER COLUMN id TYPE int USING 3")" \
  "23505
23505
42611"
check "the refused changes changed nothing" \
  "$([ "$(types meets)" = "$meets_types" ] && types late; types apart; types made_key; types given_key; on f -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM made_key" -c "SELECT string_agg(c, ',' ORDER BY id) FROM meets")" \
  "id:integer,a:numeric
id:integer,a:numeric,g:numeric
a:numeric,n:text,id:numeric
id:numeric,n:text
2,2.2,4
x1,y2,x3"
check "TYPE of a generated primary key that keeps the keys apart" \
  "$(q -c "ALTER TABLE made_key ALTER COLUMN id TYPE numeric(10,1)" && code f -c "INSERT INTO made_key VALUES (1, 'x')"; on f -c "UPDATE made_key SET a = 7 WHERE id = 2 RETURNING id" -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM made_key")" \
  "23505
14.0
2.2,4.0,14.0"
check "TYPE does not compute a key expression for a row outside the WHERE" "$(code main -c "SET enable_indexscan = off" -c "SET enable_bitmapscan = off" -c "ALTER TABLE ratio ALTER COLUMN n TYPE smallint"; types ratio)" "id:integer,n:smallint"
check "TYPE runs the functions of an index as the table's owner, and NULL keys do not meet" \
  "$(q -c "ALTER TABLE normed ALTER COLUMN code TYPE varchar(9)" | grep -o 'norm as .*\|ERROR.*' | sort -u; types normed)" "norm as rb_ac_owner
id:integer,code:character varying(9)"
check "several TYPE actions take the old row, and an index that reads two of the columns is rebuilt once" \
  "$(q -c "ALTER TABLE pairs ALTER COLUMN a TYPE text USING b, ALTER COLUMN b TYPE text USING a, ADD COLUMN z int DEFAULT 1" && on f -c "SELECT string_agg(concat_ws(':', a, b, z), ',' ORDER BY id) FROM pairs")" \
  "10:1:1,20:2:1"
check "a statement of TYPE actions only" \
  "$(q -c "ALTER TABLE pairs ALTER COLUMN a TYPE int USING b::int, ALTER COLUMN b TYPE int USING a::int" && on f -c "SELECT string_agg(concat_ws(':', a, b, pg_typeof(a)), ',' ORDER BY id) FROM pairs")" \
  "1:10:integer,2:20:integer"
check "f merges after these changes" \
  "$(on f -c "UPDATE gone SET code = 'c3' WHERE id = 1" && q -c "SET client_min_messages = warning" -c "DELETE FROM shop WHERE id = 7" -c "SELECT rowbranch.merge('f') > 0" \
       -c "SELECT string_agg(concat_ws(':', id, code, kind, total), ',' ORDER BY id) FROM shop WHERE id > 6" -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM made_key")" \
  "t
20:f20:1:6150,21:f21:0:100
2.2,4.0,14.0"
exit $status
