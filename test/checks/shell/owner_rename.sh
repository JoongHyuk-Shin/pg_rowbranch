#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_owner" \
  -c "DROP ROLE IF EXISTS rb_owner_a" -c "DROP ROLE IF EXISTS rb_owner_b" -c "DROP ROLE IF EXISTS rb_owner_c" \
  -c "CREATE DATABASE rb_owner" -c "CREATE ROLE rb_owner_b LOGIN" -c "CREATE ROLE rb_owner_a LOGIN IN ROLE rb_owner_b" \
  -c "CREATE ROLE rb_owner_c LOGIN"
export PGDATABASE=rb_owner
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
owners() { q -c "SELECT string_agg(c.relowner::regrole::text, ',' ORDER BY k.o) FROM rowbranch.enabled e
                   CROSS JOIN LATERAL unnest(ARRAY[e.user_rel, e.data_rel, e.base_rel]) WITH ORDINALITY k(rel, o)
                   JOIN pg_class c ON c.oid = k.rel WHERE e.user_rel = '$1'::regclass"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "GRANT CREATE ON SCHEMA public TO rb_owner_a, rb_owner_b, rb_owner_c"
setup -U rb_owner_a \
  -c "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, code text UNIQUE, n int, twice int GENERATED ALWAYS AS (n * 2) STORED)" \
  -c "INSERT INTO items (id, val, code, n) VALUES (1, 'a', 'c1', 1), (2, 'b', 'c2', 2)" \
  -c "CREATE VIEW before_vals AS SELECT id, val FROM items" -c "GRANT SELECT ON items, before_vals TO rb_owner_c" \
  -c "CREATE TABLE authors (id int PRIMARY KEY, name text)" \
  -c "CREATE TABLE books (id int PRIMARY KEY, author_id int REFERENCES authors (id), title text)" \
  -c "CREATE TABLE calc (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, a int)" \
  -c "INSERT INTO authors VALUES (1, 'ann')" -c "INSERT INTO books VALUES (10, 1, 't')" -c "INSERT INTO calc (a) VALUES (1)" \
  -c "CREATE TABLE shelves (id int, slot int, PRIMARY KEY (id, slot))" \
  -c "CREATE TABLE copies (id int PRIMARY KEY, shelf int, slot int, FOREIGN KEY (shelf, slot) REFERENCES shelves ON DELETE SET NULL (slot))" \
  -c "INSERT INTO shelves VALUES (1, 1)" -c "INSERT INTO copies VALUES (1, 1, 1)"
setup -c "CREATE TABLE towns (id int PRIMARY KEY)" -c "INSERT INTO towns VALUES (1)" \
  -c "CREATE TABLE stores (id int PRIMARY KEY, code int UNIQUE, town_id int)" -c "INSERT INTO stores VALUES (1, 10, 1)" \
  -c "CREATE TABLE notes (id int PRIMARY KEY, ref int REFERENCES stores (code))" -c "INSERT INTO notes VALUES (1, 10)" \
  -c "CREATE TABLE memos (id int PRIMARY KEY, ref int)" -c "CREATE TABLE memo_kids (FOREIGN KEY (ref) REFERENCES stores (code)) INHERITS (memos)"
setup -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'authors', 'books', 'calc', 'shelves', 'copies', 'stores']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')"

check "enable() gives both storage tables to the table's owner" "$(owners items)" "rb_owner_a,rb_owner_a,rb_owner_a"
check "the owner, not a superuser, adds a column" \
  "$(q -U rb_owner_a -c "ALTER TABLE items ADD COLUMN extra text NOT NULL DEFAULT 'x'" && on f -c "SELECT string_agg(id || extra, ',' ORDER BY id) FROM items")" "1x,2x"
check "the owner, not a superuser, drops a column" \
  "$(q -U rb_owner_a -c "ALTER TABLE items DROP COLUMN extra" && on f -c "SELECT count(*) FROM items")" "2"
check "a superuser adds a column with CHECK" \
  "$(q -c "ALTER TABLE items ADD COLUMN c int CHECK (c > 0)" && code f -c "UPDATE items SET c = -1 WHERE id = 1")" "23514"
check "the owner drops the column with CHECK" "$(q -U rb_owner_a -c "ALTER TABLE items DROP COLUMN c" && on f -c "SELECT count(*) FROM items")" "2"

check "OWNER TO run by an owner who is not a superuser" "$(q -U rb_owner_a -c "ALTER TABLE items OWNER TO rb_owner_b" && owners items)" \
  "rb_owner_b,rb_owner_b,rb_owner_b"
check "OWNER TO a role the caller cannot become" "$(code main -U rb_owner_b -c "ALTER TABLE items OWNER TO rb_owner_c")" "42501"
check "the new owner writes on f" "$(on f -U rb_owner_b -c "UPDATE items SET val = 'B' WHERE id = 2 RETURNING val")" "B"
check "a role granted SELECT before OWNER TO reads f and a view made before enable()" \
  "$(on f -U rb_owner_c -c "SELECT string_agg(val, ',' ORDER BY id) FROM items" -c "SELECT string_agg(val, ',' ORDER BY id) FROM before_vals")" "a,B
a,B"
check "OWNER TO with an action outside the list in one statement is refused" "$(code main -U rb_owner_b -c "ALTER TABLE items OWNER TO rb_owner_b, ENABLE ROW LEVEL SECURITY")" "0A000"

check "REASSIGN OWNED moves the tables of the old owner with their storage" \
  "$(q -c "REASSIGN OWNED BY rb_owner_a TO rb_owner_c" && owners books && owners calc)" "rb_owner_c,rb_owner_c,rb_owner_c
rb_owner_c,rb_owner_c,rb_owner_c"
check "the role that took the tables writes on f" \
  "$(on f -U rb_owner_c -c "INSERT INTO authors VALUES (2, 'bob')" -c "INSERT INTO books VALUES (11, 2, 'u')" -c "SELECT count(*) FROM books")" "2"

check "a role that does not own the table cannot rename a column" "$(code main -U rb_owner_c -c "ALTER TABLE items RENAME COLUMN val TO body")" "42501"
check "RENAME COLUMN to an internal column's name" "$(code main -U rb_owner_b -c "ALTER TABLE items RENAME COLUMN val TO rb_seq")" "42701"
check "RENAME COLUMN of an internal column" "$(code main -U rb_owner_b -c "ALTER TABLE items RENAME COLUMN rb_branch TO x")" "42703"
check "RENAME COLUMN to the name of another column" "$(code main -U rb_owner_b -c "ALTER TABLE items RENAME COLUMN val TO code")" "42701"
check "RENAME COLUMN of a foreign key column, and the key follows it" \
  "$(q -U rb_owner_c -c "ALTER TABLE books RENAME COLUMN author_id TO writer"; code f -c "INSERT INTO books (id, writer, title) VALUES (12, 99, 'x')"
     on main -c "UPDATE books SET writer = 1 WHERE id = 10 RETURNING writer")" "23503
1"
check "RENAME COLUMN of a column a foreign key references, and the key follows it" \
  "$(q -U rb_owner_c -c "ALTER TABLE authors RENAME COLUMN id TO aid"; code main -c "DELETE FROM authors WHERE aid = 1"
     code f -c "INSERT INTO books (id, writer, title) VALUES (12, 3, 'x')"; on main -c "INSERT INTO books VALUES (12, 1, 'm') RETURNING writer"
     code main -c "SELECT id FROM authors")" "23503
23503
1
42703"
check "RENAME COLUMN of the column ON DELETE SET NULL (slot) names" \
  "$(q -c "ALTER TABLE copies RENAME COLUMN slot TO place" && on main -c "DELETE FROM shelves WHERE id = 1" -c "SELECT shelf, coalesce(place::text, '-') FROM copies")" "1|-"
check "RENAME COLUMN of a column a plain table's foreign key references, and the key follows it" \
  "$(q -c "ALTER TABLE stores RENAME COLUMN code TO number"; code main -c "INSERT INTO notes VALUES (2, 99)"
     code f -c "DELETE FROM stores WHERE number = 10"; code main -c "SELECT code FROM stores")" "23503
23503
42703"
check "RENAME COLUMN of the referencing column of a foreign key to a plain table added after enable(), and the key follows it" \
  "$(q -c "ALTER TABLE stores ADD CONSTRAINT stores_town_fk FOREIGN KEY (town_id) REFERENCES towns" -c "ALTER TABLE stores RENAME COLUMN town_id TO town"
     code f -c "INSERT INTO stores VALUES (2, 20, 99)"; on main -c "INSERT INTO stores VALUES (2, 20, 1) RETURNING town"
     code main -c "DELETE FROM towns WHERE id = 1")" "23503
1
23503"
check "RENAME COLUMN of a plain table's referencing column of a foreign key to an enabled table, and the key follows it" \
  "$(q -c "ALTER TABLE notes RENAME COLUMN ref TO store_ref"; code main -c "INSERT INTO notes (id, store_ref) VALUES (3, 98)"
     on main -c "INSERT INTO notes (id, store_ref) VALUES (3, 10) RETURNING store_ref"; code f -c "DELETE FROM stores WHERE id = 1")" "23503
10
23503"
check "RENAME COLUMN through the inheritance parent of a plain table with a foreign key to an enabled table" \
  "$(q -c "ALTER TABLE memos RENAME COLUMN ref TO store_ref"; code main -c "INSERT INTO memo_kids (id, store_ref) VALUES (1, 97)"
     on main -c "INSERT INTO memo_kids (id, store_ref) VALUES (1, 10) RETURNING store_ref")" "23503
10"

check "a rolled back OWNER TO and RENAME COLUMN leave the table as it was" \
  "$(q -c "BEGIN" -c "ALTER TABLE items OWNER TO rb_owner_c" -c "ALTER TABLE items RENAME COLUMN val TO txt" -c "ROLLBACK" && owners items &&
     on f -U rb_owner_b -c "UPDATE items SET val = val || '!' WHERE id = 1 RETURNING val")" "rb_owner_b,rb_owner_b,rb_owner_b
a!"

check "RENAME COLUMN of the value column" "$(q -U rb_owner_b -c "ALTER TABLE items RENAME COLUMN val TO body" && on f -c "SELECT string_agg(body, ',' ORDER BY id) FROM items")" "a!,B"
check "a view made before enable() keeps its column name and follows the rename" \
  "$(on f -U rb_owner_c -c "SELECT string_agg(val, ',' ORDER BY id) FROM before_vals")" "a!,B"
check "RENAME COLUMN of the primary key column" \
  "$(q -U rb_owner_b -c "ALTER TABLE items RENAME COLUMN id TO key" &&
     on f -c "INSERT INTO items (key, body, code, n) VALUES (3, 'c', 'c3', 3)" \
       -c "INSERT INTO items (key, body) VALUES (3, 'C') ON CONFLICT (key) DO UPDATE SET body = EXCLUDED.body RETURNING key, body")" "3|C"
check "a duplicate key on f after the key column's rename" "$(code f -c "INSERT INTO items (key, body) VALUES (1, 'dup')")" "23505"
check "RENAME COLUMN of a unique column" \
  "$(q -U rb_owner_b -c "ALTER TABLE items RENAME COLUMN code TO tag" && code f -c "INSERT INTO items (key, body, tag) VALUES (4, 'd', 'c1')")" "23505"
check "RENAME COLUMN of a column a generated column reads" \
  "$(q -U rb_owner_b -c "ALTER TABLE items RENAME COLUMN n TO amount" && on f -c "UPDATE items SET amount = 10 WHERE key = 3 RETURNING twice")" "20"
check "RENAME COLUMN of an ALWAYS identity column" \
  "$(q -U rb_owner_c -c "ALTER TABLE calc RENAME COLUMN id TO cid" && code f -c "INSERT INTO calc (cid, a) VALUES (99, 1)")" "428C9"
check "the identity default after its rename" "$(on f -c "INSERT INTO calc (a) VALUES (2) RETURNING cid > 1")" "t"
check "diff of f under the new names" \
  "$(q -c "SELECT string_agg(pk::text || ' ' || op || ' ' || coalesce(new_row::text, '-'), '; ' ORDER BY pk::text) FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass")" \
  '{"key": 1} update {"key": 1, "tag": "c1", "body": "a!", "twice": 2, "amount": 1}; {"key": 2} update {"key": 2, "tag": "c2", "body": "B", "twice": 4, "amount": 2}; {"key": 3} insert {"key": 3, "tag": "c3", "body": "C", "twice": 20, "amount": 10}'
check "merge of f under the new names" "$(q -c "SELECT rowbranch.merge('f')" && on main -c "SELECT string_agg(key || body || twice, ',' ORDER BY key) FROM items")" "6
1a!2,2B4,3C20"
check "a branch made after the renames" \
  "$(q -c "SELECT rowbranch.create_branch('g')" >/dev/null && on g -U rb_owner_b -c "UPDATE items SET body = 'G' WHERE key = 3" && q -c "SELECT pk::text, new_row ->> 'body' FROM rowbranch.diff('g')")" '{"key": 3}|G'
check "a conflict under the new names" \
  "$(on main -c "UPDATE items SET body = 'M' WHERE key = 3" &&
     q -c "SELECT pk::text, branch_row ->> 'body', parent_row ->> 'body', (branch_row ? 'val')::text FROM rowbranch.conflicts('g')" &&
     code main -c "SELECT rowbranch.merge('g')")" '{"key": 3}|G|M|false
RB409'
exit $status
