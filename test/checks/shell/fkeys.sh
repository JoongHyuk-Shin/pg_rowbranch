#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_fkeys" -c "CREATE DATABASE rb_fkeys"
export PGDATABASE=rb_fkeys
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
code() { on "$@" -v VERBOSITY=sqlstate | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

q -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE p (id int PRIMARY KEY, z int, UNIQUE (id, z))" -c "INSERT INTO p VALUES (1, 1)" \
  -c "CREATE TABLE c (id int PRIMARY KEY, p int, z int, FOREIGN KEY (p, z) REFERENCES p (id, z) MATCH FULL)" \
  -c "CREATE TABLE d (id int PRIMARY KEY, p int, z int, FOREIGN KEY (p, z) REFERENCES p (id, z) MATCH FULL DEFERRABLE INITIALLY DEFERRED)" \
  -c "CREATE TABLE e (id int PRIMARY KEY, p int, z int)" -c "INSERT INTO e VALUES (1, 1, NULL)" >/dev/null
check "enable takes a MATCH FULL key" "$(code main -c "SELECT rowbranch.enable('p')")" ""
check "a plain table's MATCH FULL key refuses a row with some key columns NULL" "$(code main -c "INSERT INTO c VALUES (1, 1, NULL)")" "23503"
check "a plain table's MATCH FULL key takes a row with every key column NULL" "$(q -c "INSERT INTO c VALUES (2, NULL, NULL) RETURNING id")" "2"
check "MATCH FULL from a plain table is refused while a row has some key columns NULL" \
  "$(code main -c "ALTER TABLE e ADD FOREIGN KEY (p, z) REFERENCES p (id, z) MATCH FULL")" "23503"
q -c "SELECT rowbranch.enable('d')" -c "SELECT rowbranch.create_branch('f')" >/dev/null
check "a deferred MATCH FULL key refuses a row with some key columns NULL at commit" \
  "$(code f -c "BEGIN" -c "INSERT INTO d VALUES (1, NULL, 1)" -c "COMMIT")" "23503"
check "a deferred MATCH FULL key takes the row once every key column is NULL before commit" \
  "$(on f -c "BEGIN" -c "INSERT INTO d VALUES (1, NULL, 1)" -c "UPDATE d SET z = NULL WHERE id = 1" -c "COMMIT" -c "SELECT count(*) FROM d")" "1"
q -c "SELECT rowbranch.drop_branch('f')" -c "DROP TABLE c, d, e" -c "DROP TABLE p" >/dev/null

q -c "CREATE TABLE authors (id bigint PRIMARY KEY, email text UNIQUE, name text)" \
  -c "CREATE TABLE books (id int PRIMARY KEY, author_id int REFERENCES authors (id), title text)" \
  -c "INSERT INTO authors VALUES (1, 'a@x', 'ann'), (2, 'b@x', 'bob'), (3, 'c@x', 'cy')" -c "INSERT INTO books VALUES (10, 1, 'a1'), (11, 2, 'b1')" \
  -c "CREATE TABLE notes (id int PRIMARY KEY, author_id int REFERENCES authors (id) ON DELETE RESTRICT ON UPDATE RESTRICT, body text)" \
  -c "INSERT INTO notes VALUES (1, 1, 'n')" \
  -c "CREATE TABLE mails (id int PRIMARY KEY, email text REFERENCES authors (email))" -c "INSERT INTO mails VALUES (1, 'b@x')" \
  -c "CREATE TABLE plain (id int PRIMARY KEY, author_id int REFERENCES authors (id))" -c "INSERT INTO plain VALUES (1, 3)" \
  -c "SELECT rowbranch.enable('books')" -c "SELECT rowbranch.enable('notes')" -c "SELECT rowbranch.enable('mails')" >/dev/null
check "a referencing table enabled first keeps the plain key until its parent is enabled" \
  "$(code main -c "INSERT INTO books VALUES (12, 9, 'x')")" "23503"
q -c "SELECT rowbranch.enable('authors')" >/dev/null
check "no foreign key constraint is left on the storage tables" \
  "$(q -c "SELECT count(*) FROM pg_constraint WHERE contype = 'f' AND connamespace = 'rowbranch'::regnamespace AND conrelid <> ALL (ARRAY['rowbranch.branch_list', 'rowbranch.branch_names']::regclass[])")" "0"
check "the plain table got its two check triggers" "$(q -c "SELECT count(*) FROM pg_trigger WHERE tgrelid = 'plain'::regclass AND NOT tgisinternal")" "2"
q -c "SELECT rowbranch.create_branch('f')" >/dev/null

check "int4 reference to a bigint key, missing" "$(code f -c "INSERT INTO books VALUES (13, 7, 'x')")" "23503"
check "int4 reference to a bigint key, present" "$(on f -c "INSERT INTO books VALUES (13, 2, 'x')" -c "SELECT count(*) FROM books")" "3"
check "reference to a unique column that is not the key, missing" "$(code f -c "INSERT INTO mails VALUES (2, 'z@x')")" "23503"
check "deleting the value of that column while referenced" "$(code f -c "UPDATE authors SET email = 'b2@x' WHERE id = 2")" "23503"
check "deleting a referenced row of that column on f" "$(code f -c "DELETE FROM authors WHERE id = 2")" "23503"

check "RESTRICT: swapping two keys, one referenced by a RESTRICT key" "$(code f -c "UPDATE authors SET id = 3 - id WHERE id IN (1, 2)")" "23001"
check "NO ACTION: swapping two referenced keys in one statement" \
  "$(on f -c "DELETE FROM notes" -c "UPDATE authors SET id = 3 - id WHERE id IN (1, 2)" -c "SELECT string_agg(id || name, ' ' ORDER BY id) FROM authors WHERE id < 3")" "1bob 2ann"

check "plain table: a key visible on every branch" "$(q -c "INSERT INTO plain VALUES (2, 2)" -c "SELECT count(*) FROM plain")" "2"
on f -c "INSERT INTO authors VALUES (5, 'e@x', 'eve')" >/dev/null
q -c "INSERT INTO authors VALUES (6, 'f@x', 'fay')" >/dev/null
check "plain table: a key only f has" "$(code main -c "INSERT INTO plain VALUES (3, 5)")" "23503"
check "plain table: a key only main has" "$(code main -c "INSERT INTO plain VALUES (3, 6)")" "23503"
check "plain table: update to a key only main has" "$(code main -c "UPDATE plain SET author_id = 6 WHERE id = 1")" "23503"
check "plain table: delete on f of a key only it references" "$(code f -c "DELETE FROM authors WHERE id = 3")" "23503"
check "plain table: delete on main of a key only it references" "$(code main -c "DELETE FROM authors WHERE id = 3")" "23503"
check "plain table: delete of a key it does not reference" "$(on main -c "DELETE FROM authors WHERE id = 6" -c "SELECT count(*) FROM authors WHERE id = 6")" "0"
q -c "ALTER TABLE plain RENAME TO plain2" >/dev/null
check "plain table: after a rename, a delete of a key it references" "$(code f -c "DELETE FROM authors WHERE id = 3")" "23503"
check "plain table: after a rename, an insert of a key only f has" "$(code main -c "INSERT INTO plain2 VALUES (4, 5)")" "23503"
q -c "DROP TABLE plain2" >/dev/null
check "parent writes after the plain table is dropped" "$(on f -c "DELETE FROM authors WHERE id = 5" -c "SELECT count(*) FROM authors WHERE id = 5")" "0"

q -c "CREATE TABLE staff (id int PRIMARY KEY, boss int REFERENCES staff (id))" -c "INSERT INTO staff VALUES (1, NULL), (2, 1)" \
  -c "CREATE TABLE pair_p (a int, b int, PRIMARY KEY (a, b))" -c "CREATE TABLE pair_c (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES pair_p)" \
  -c "INSERT INTO pair_p VALUES (1, 1)" -c "INSERT INTO pair_c VALUES (1, 1, 1), (2, 1, NULL)" >/dev/null
q -c "SELECT rowbranch.drop_branch('f')" -c "SELECT rowbranch.enable('staff')" -c "SELECT rowbranch.enable('pair_p')" -c "SELECT rowbranch.enable('pair_c')" \
  -c "SELECT rowbranch.create_branch('g')" >/dev/null
check "self-reference: a row and its boss in one statement" "$(on g -c "INSERT INTO staff VALUES (4, 3), (3, 2)" -c "SELECT count(*) FROM staff")" "4"
check "self-reference: a missing boss" "$(code g -c "INSERT INTO staff VALUES (5, 9)")" "23503"
check "self-reference: deleting a boss" "$(code g -c "DELETE FROM staff WHERE id = 3")" "23503"
check "self-reference: deleting a boss and its report together" "$(on g -c "DELETE FROM staff WHERE id IN (3, 4)" -c "SELECT count(*) FROM staff")" "2"
check "two columns: a pair that is missing" "$(code g -c "INSERT INTO pair_c VALUES (3, 1, 2)")" "23503"
check "two columns: a NULL in the pair references nothing" "$(on g -c "INSERT INTO pair_c VALUES (3, 9, NULL)" -c "SELECT count(*) FROM pair_c")" "3"
check "two columns: deleting a referenced pair" "$(code g -c "DELETE FROM pair_p")" "23503"

q -c "CREATE TABLE m_a (id int PRIMARY KEY)" -c "CREATE TABLE m_b (id int PRIMARY KEY, a int REFERENCES m_a (id))" -c "INSERT INTO m_a VALUES (1), (2)" \
  -c "CREATE TABLE m_plain (id int PRIMARY KEY, a int REFERENCES m_a (id))" -c "INSERT INTO m_plain VALUES (1, 2)" \
  -c "SELECT rowbranch.drop_branch('g')" -c "SELECT rowbranch.enable('m_a')" -c "SELECT rowbranch.enable('m_b')" -c "SELECT rowbranch.create_branch('h')" >/dev/null
on h -c "DELETE FROM m_a WHERE id = 1" >/dev/null
q -c "INSERT INTO m_b VALUES (1, 1)" >/dev/null
check "merge whose result breaks the key" "$(code main -c "SELECT rowbranch.merge('h')")" "23503"
check "conflicts of that merge" "$(q -c "SELECT count(*) FROM rowbranch.conflicts('h')")" "0"
check "main after the refused merge" "$(q -c "SELECT string_agg(id::text, ' ' ORDER BY id) FROM m_a")" "1 2"
q -c "UPDATE m_b SET a = 2 WHERE id = 1" >/dev/null
check "merge once main's row names another key" "$(q -c "SELECT rowbranch.merge('h')")" "1"

q -c "INSERT INTO m_a VALUES (3), (4)" -c "INSERT INTO pair_p VALUES (2, 2)" -c "SELECT rowbranch.create_branch('k')" \
  -c "SELECT rowbranch.create_branch('k2', 'k')" -c "SELECT rowbranch.create_branch('r')" -c "SELECT rowbranch.create_branch('pq')" >/dev/null
on k2 -c "INSERT INTO m_b VALUES (6, 3)" >/dev/null
on k -c "DELETE FROM m_a WHERE id = 3" >/dev/null
check "merge into a parent that is not main, of a row whose key the parent deleted" "$(code main -c "SELECT rowbranch.merge('k2')")" "23503"
on k2 -c "UPDATE m_b SET a = 2 WHERE id = 6" >/dev/null
check "merge into that parent once the row names another key" "$(q -c "SELECT rowbranch.merge('k2')")" "1"
on pq -c "INSERT INTO pair_c VALUES (7, 2, 2)" >/dev/null
q -c "DELETE FROM pair_p WHERE a = 2" >/dev/null
check "two columns: merge of a row whose pair main deleted" "$(code main -c "SELECT rowbranch.merge('pq')")" "23503"
on pq -c "UPDATE pair_c SET b = NULL WHERE id = 7" >/dev/null
check "two columns: merge once a NULL in the pair references nothing" "$(q -c "SELECT rowbranch.merge('pq')")" "1"
on r -c "DELETE FROM m_a WHERE id = 4" >/dev/null
q -c "SET session_replication_role = replica" -c "INSERT INTO m_plain VALUES (5, 4)" >/dev/null
check "plain table: merge deleting a row it references (planted past its triggers)" "$(code main -c "SELECT rowbranch.merge('r')")" "23503"
q -c "DELETE FROM m_plain WHERE id = 5" >/dev/null
check "plain table: merge once it no longer references the row" "$(q -c "SELECT rowbranch.merge('r')")" "1"
q -c "SELECT rowbranch.create_branch('em')" >/dev/null
on em -c "UPDATE authors SET email = 'c2@x' WHERE id = 3" >/dev/null
q -c "INSERT INTO mails VALUES (3, 'c@x')" >/dev/null
check "merge changing a unique column that main references since" "$(code main -c "SELECT rowbranch.merge('em')")" "23503"
q -c "DELETE FROM mails WHERE id = 3" >/dev/null
check "merge once main no longer references the old value" "$(q -c "SELECT rowbranch.merge('em')")" "1"

psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_fkeys_copy" -c "CREATE DATABASE rb_fkeys_copy"
pg_dump -d rb_fkeys 2>/dev/null | psql -X -q -d rb_fkeys_copy -f - >/dev/null 2>&1
export PGDATABASE=rb_fkeys_copy
check "restored copy: a missing key on a branch" "$(code h -c "INSERT INTO m_b VALUES (2, 9)")" "23503"
check "restored copy: a key the branch sees" "$(on h -c "INSERT INTO m_b VALUES (2, 2)" -c "SELECT count(*) FROM m_b")" "2"
check "restored copy: deleting a row the branch references" "$(code h -c "DELETE FROM m_a WHERE id = 2")" "23503"
check "restored copy: a plain table's missing key" "$(code main -c "INSERT INTO m_plain VALUES (2, 9)")" "23503"
check "restored copy: deleting a row a plain table references" "$(code main -c "DELETE FROM m_a WHERE id = 2")" "23503"
check "restored copy: deleting a row a pair references" "$(code main -c "DELETE FROM pair_p")" "23503"
exit $status
