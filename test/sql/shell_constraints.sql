\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_constraints;
DROP ROLE IF EXISTS rb_co_owner;
DROP ROLE IF EXISTS rb_co_other;
CREATE DATABASE rb_constraints;
CREATE ROLE rb_co_owner LOGIN;
CREATE ROLE rb_co_other LOGIN;
\c rb_constraints :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
GRANT CREATE ON SCHEMA public TO rb_co_owner;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int, code text CONSTRAINT items_code_key UNIQUE, CONSTRAINT early CHECK (n <> 13));
INSERT INTO items VALUES (1, 'a', -1, 'c1'), (2, 'b', 2, 'c2');
CREATE FUNCTION is_small(int) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT $1 < 100';
CREATE FUNCTION small_lt(int, int) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT $1 < $2';
CREATE OPERATOR <<< (LEFTARG = int, RIGHTARG = int, FUNCTION = small_lt);
CREATE DOMAIN small AS int CHECK (VALUE < 100);
SET ROLE rb_co_owner;
CREATE TABLE owned (id int PRIMARY KEY, n int, t text);
INSERT INTO owned VALUES (1, 1, 'a'), (2, 2, 'b');
RESET ROLE;
CREATE TABLE holed (id int PRIMARY KEY, gone text, n int);
ALTER TABLE holed DROP COLUMN gone;
INSERT INTO holed VALUES (1, -1);
CREATE TABLE pending (id int PRIMARY KEY, n int, s text);
INSERT INTO pending VALUES (1, -1, 'a'), (2, 2, 'b'), (3, -3, 'c');
CREATE TABLE nn (id int PRIMARY KEY, a text, b int NOT NULL, c int);
INSERT INTO nn VALUES (1, NULL, 1, 1), (2, 'b', 2, 2), (3, 'c', 3, NULL);
SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'owned', 'holed', 'pending', 'nn']::regclass[]) t;
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET n = 5 WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE items SET n = 7 WHERE id = 1;
\o
\c
SET rowbranch.branch = 'f';
SELECT n FROM items WHERE id = 1;
\c
SET rowbranch.branch = 'main';
SELECT n FROM items WHERE id = 1;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CONSTRAINT n_positive CHECK (n > 0);
\c
SET rowbranch.branch = 'main';
SELECT op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE holed SET n = 5 WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE holed SET n = 7 WHERE id = 1;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE holed ADD CHECK (n > 0);
\c
SET rowbranch.branch = 'main';
ALTER TABLE holed ADD CHECK (n > -10);
\c
SET rowbranch.branch = 'f';
INSERT INTO holed VALUES (2, -20);
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CONSTRAINT qualified CHECK (items.n > -50);
\c
SET rowbranch.branch = 'f';
UPDATE items SET n = -60 WHERE id = 2;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CHECK (NOT rb_dead);
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CHECK (items IS NOT NULL);
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CHECK (n < 1000);
ALTER TABLE items ADD CHECK (n < 2000);
SELECT conname FROM pg_constraint WHERE contype = 'c' AND conrelid = (SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'items'::regclass) ORDER BY 1;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items DROP CONSTRAINT early;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (13, 'x', 13) RETURNING n;
\c
SET rowbranch.branch = 'main';
BEGIN;
ALTER TABLE items ADD CONSTRAINT gone CHECK (n < 50);
ROLLBACK;
SET rowbranch.branch = 'f';
UPDATE items SET n = 60 WHERE id = 2 RETURNING n;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (20, 'y', 1, 'c2');
\c
SET rowbranch.branch = 'main';
DROP INDEX items_code_key;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items DROP CONSTRAINT items_code_key;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (20, 'y', 1, 'c2') RETURNING id;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CONSTRAINT items_n_check UNIQUE (val);
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CONSTRAINT items_val_key UNIQUE (val);
ALTER TABLE items ADD CONSTRAINT items_val_key CHECK (n > -10);
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (21, 'a', 1) ON CONFLICT ON CONSTRAINT items_val_key DO UPDATE SET n = 100 RETURNING id, n;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (2, 'q', 1) ON CONFLICT ON CONSTRAINT items_pkey DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (22, 'z', 1) ON CONFLICT ON CONSTRAINT items_code_key DO NOTHING;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CONSTRAINT ne CHECK (n > 5000) NOT ENFORCED;
\c
SET rowbranch.branch = 'f';
UPDATE items SET n = 4 WHERE id = 2 RETURNING n;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD PRIMARY KEY (val);
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CONSTRAINT ex EXCLUDE USING brin (val WITH =);
\c
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX loose ON items (val, id);
ALTER TABLE items ADD CONSTRAINT loose UNIQUE USING INDEX loose;
ALTER TABLE items DROP CONSTRAINT loose;
SELECT 'dropped';
\c
SET rowbranch.branch = 'main';
DROP INDEX loose;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CONSTRAINT d UNIQUE USING INDEX items_val_key DEFERRABLE;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ALTER CONSTRAINT items_val_key DEFERRABLE;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME CONSTRAINT items_val_not_null TO renamed;
ALTER TABLE items RENAME CONSTRAINT renamed TO items_val_not_null;
SELECT 'done';
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (31, NULL, 1);
\c
\set VERBOSITY terse
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (29, 'r29', 1);
ALTER TABLE items RENAME CONSTRAINT items_n_check TO n_small;
INSERT INTO items VALUES (30, 'r30', 1500);
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME CONSTRAINT n_small TO items_pkey;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME CONSTRAINT items_n_check TO other;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME CONSTRAINT items_val_key TO owned;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME CONSTRAINT items_pkey TO n_small;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CONSTRAINT items_n_check CHECK (n < 3000);
ALTER TABLE items DROP CONSTRAINT items_n_check;
SELECT 'done';
\c
SET rowbranch.branch = 'main';
ALTER TABLE nn ADD CONSTRAINT nn_a NOT NULL a NOT VALID;
UPDATE nn SET a = 'a' WHERE id = 1;
SELECT 'done';
\c
SET rowbranch.branch = 'main';
ALTER TABLE nn VALIDATE CONSTRAINT nn_a;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE nn SET c = 3 WHERE id = 3;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE nn ADD CONSTRAINT nn_c NOT NULL c;
\c
SET rowbranch.branch = 'main';
ALTER TABLE nn ADD COLUMN e int DEFAULT 0;
ALTER TABLE nn ADD NOT NULL e;
ALTER TABLE nn ADD COLUMN d int DEFAULT 1, ADD NOT NULL d;
SELECT string_agg(conname, ' ' ORDER BY conname) FROM pg_constraint WHERE conrelid = (SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'nn'::regclass) AND conname ~ '_[de]_';
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
ALTER TABLE nn DROP CONSTRAINT nn_b_not_null;
UPDATE nn SET b = NULL WHERE id = 2;
SELECT rowbranch.create_branch('g');
\o
\c
SET rowbranch.branch = 'main';
UPDATE nn SET b = 5 WHERE id = 2 RETURNING b;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SELECT rowbranch.drop_branch('g');
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE items DROP CONSTRAINT items_pkey;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CHECK (n > -10), ENABLE ROW LEVEL SECURITY;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CHECK (is_small(n));
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET n = 99 WHERE id = 1;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CHECK (length(val) < 10);
ALTER TABLE items ADD CHECK (is_small(n));
ALTER TABLE items ADD CHECK (n <<< 100);
ALTER TABLE items ADD CHECK (n::small IS NOT NULL);
SELECT 'done';
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (31, 'r31', 150);
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ADD CONSTRAINT cast_ok CHECK (n::bigint < 5000 AND val <> '');
SELECT 'done';
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT a_not_77 CHECK (n <> 77);
REVOKE EXECUTE ON FUNCTION is_small(int) FROM PUBLIC;
GRANT INSERT ON items TO rb_co_other;
CREATE TABLE plain_items (id int PRIMARY KEY, val text NOT NULL, n int, CONSTRAINT a_not_77 CHECK (n <> 77), CHECK (is_small(n)));
GRANT INSERT ON plain_items TO rb_co_other;
\o
\c rb_constraints rb_co_other
SET rowbranch.branch = 'main';
INSERT INTO items VALUES (40, 'r40', 77);
\c
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (40, 'r40', 77);
\c
SET rowbranch.branch = 'main';
INSERT INTO plain_items VALUES (40, 'r40', 77);
\c
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD CHECK (n > 0);
\c
SET rowbranch.branch = 'main';
ALTER TABLE items DROP CONSTRAINT cast_ok;
\c
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD CHECK (n > 0) NOT VALID;
\c
SET rowbranch.branch = 'main';
ALTER TABLE owned RENAME CONSTRAINT owned_pkey TO x;
\c rb_constraints rb_co_owner
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD CONSTRAINT owned_t_key UNIQUE (t);
SET rowbranch.branch = 'f';
INSERT INTO owned VALUES (3, 3, 'a');
\c
SET rowbranch.branch = 'main';
ALTER TABLE owned DROP CONSTRAINT owned_t_key;
SET rowbranch.branch = 'f';
INSERT INTO owned VALUES (3, 3, 'a') RETURNING id;
\c
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD CONSTRAINT owned_n_excl EXCLUDE (n WITH =);
SET rowbranch.branch = 'f';
INSERT INTO owned VALUES (5, 1, 'e');
\c
SET rowbranch.branch = 'main';
ALTER TABLE owned DROP CONSTRAINT owned_n_excl;
SET rowbranch.branch = 'f';
INSERT INTO owned VALUES (5, 1, 'e') RETURNING id;
\c rb_constraints :"boot"
SET rowbranch.branch = 'main';
ALTER TABLE owned ADD CONSTRAINT owned_n CHECK (n > 0);
\c rb_constraints rb_co_owner
SET rowbranch.branch = 'main';
ALTER TABLE owned DROP CONSTRAINT owned_n;
SET rowbranch.branch = 'f';
INSERT INTO owned VALUES (4, -4, 'd') RETURNING n;
\c rb_constraints :"boot"
SET rowbranch.branch = 'main';
ALTER TABLE pending ADD CONSTRAINT pending_pos CHECK (n >= 0) NOT VALID;
SELECT 'done';
\c
SET rowbranch.branch = 'main';
DELETE FROM pending WHERE id = 1 RETURNING id;
\c
SET rowbranch.branch = 'f';
DELETE FROM pending WHERE id = 3 RETURNING id;
\c
SET rowbranch.branch = 'main';
UPDATE pending SET n = 3 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM pending WHERE id = 1;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE pending VALIDATE CONSTRAINT pending_pos;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SELECT rowbranch.drop_branch('f');
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE nn VALIDATE CONSTRAINT nn_a;
SELECT convalidated FROM pg_constraint WHERE conname = 'nn_a';
\c
SET rowbranch.branch = 'main';
ALTER TABLE pending VALIDATE CONSTRAINT pending_pos;
ALTER TABLE pending VALIDATE CONSTRAINT pending_pos;
SELECT convalidated FROM pg_constraint WHERE conname = 'pending_pos';
\c
SET rowbranch.branch = 'main';
ALTER TABLE pending ADD CONSTRAINT pending_small CHECK (n < 100) NOT VALID;
BEGIN;
ALTER TABLE pending VALIDATE CONSTRAINT pending_small;
SELECT count(*), string_agg(DISTINCT l.mode, ',') FROM pg_locks l JOIN pg_class c ON c.oid = l.relation WHERE l.pid = pg_backend_pid() AND (c.relname = 'pending' OR (c.relnamespace = 'rowbranch'::regnamespace AND c.relkind = 'r' AND c.relname ~ '^(data|base)_[0-9]+$'));
COMMIT;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE plain_pending (id int PRIMARY KEY, n int, s text);
ALTER TABLE plain_pending ADD CONSTRAINT pending_pos CHECK (n >= 0);
ALTER TABLE plain_pending ADD CONSTRAINT pending_small CHECK (n < 100);
CREATE TABLE pending_copy (LIKE pending INCLUDING CONSTRAINTS);
CREATE TABLE plain_copy (LIKE plain_pending INCLUDING CONSTRAINTS);
\o
\c
SELECT string_agg(conname || ' ' || convalidated || ' ' || pg_get_constraintdef(oid), ', ' ORDER BY conname) FROM pg_constraint WHERE conrelid = 'pending_copy'::regclass AND contype = 'c';
\c
SELECT string_agg(conname || ' ' || convalidated || ' ' || pg_get_constraintdef(oid), ', ' ORDER BY conname) FROM pg_constraint WHERE conrelid = 'plain_copy'::regclass AND contype = 'c';
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE pending ADD CONSTRAINT pending_wide CHECK (n > -100 OR s = 'x') NOT VALID;
ALTER TABLE plain_pending ADD CONSTRAINT pending_wide CHECK (n > -100 OR s = 'x') NOT VALID;
ALTER TABLE pending ADD CONSTRAINT pending_ne CHECK (n > 1000) NOT ENFORCED;
ALTER TABLE plain_pending ADD CONSTRAINT pending_ne CHECK (n > 1000) NOT ENFORCED;
SELECT rowbranch.disable('pending');
\o
\c
SELECT string_agg(conname || ' ' || convalidated || ' ' || pg_get_constraintdef(oid), ', ' ORDER BY conname) FROM pg_constraint WHERE conrelid = 'pending'::regclass AND contype = 'c';
\c
SELECT string_agg(conname || ' ' || convalidated || ' ' || pg_get_constraintdef(oid), ', ' ORDER BY conname) FROM pg_constraint WHERE conrelid = 'plain_pending'::regclass AND contype = 'c';
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_constraints;
DROP OWNED BY rb_co_owner, rb_co_other;
DROP ROLE rb_co_owner, rb_co_other;
