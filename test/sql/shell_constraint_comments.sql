\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE ROLE alice;
CREATE ROLE bob;
CREATE TABLE items (id int PRIMARY KEY, code text NOT NULL, tag text, n int, during int4range,
  CONSTRAINT items_code_key UNIQUE (code), CONSTRAINT items_tag_key UNIQUE (tag) DEFERRABLE, CONSTRAINT items_n_pos CHECK (n > 0),
  CONSTRAINT items_during_excl EXCLUDE USING gist (during WITH &&)) \;
CREATE TABLE items_kid (id int PRIMARY KEY, item int CONSTRAINT items_kid_fk REFERENCES items) \;
INSERT INTO items SELECT k, 'c' || k, 't' || k, k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 9) k \;
COMMENT ON CONSTRAINT items_pkey ON items IS 'key of items' \;
COMMENT ON CONSTRAINT items_code_key ON items IS 'code of items' \;
COMMENT ON CONSTRAINT items_tag_key ON items IS 'tag of items' \;
COMMENT ON CONSTRAINT items_n_pos ON items IS 'check of items' \;
COMMENT ON CONSTRAINT items_during_excl ON items IS 'exclusion of items' \;
COMMENT ON CONSTRAINT items_kid_fk ON items_kid IS 'fk of items' \;
COMMENT ON INDEX items_during_excl IS 'exclusion index of items' \;
ALTER INDEX items_during_excl SET (fillfactor = 60) \;
ALTER TABLE items OWNER TO alice \;
ALTER TABLE items_kid OWNER TO alice;
CREATE TABLE items_p (id int PRIMARY KEY, code text NOT NULL, tag text, n int, during int4range,
  CONSTRAINT items_p_code_key UNIQUE (code), CONSTRAINT items_p_tag_key UNIQUE (tag) DEFERRABLE, CONSTRAINT items_p_n_pos CHECK (n > 0),
  CONSTRAINT items_p_during_excl EXCLUDE USING gist (during WITH &&)) \;
CREATE TABLE items_p_kid (id int PRIMARY KEY, item int CONSTRAINT items_p_kid_fk REFERENCES items_p) \;
INSERT INTO items_p SELECT k, 'c' || k, 't' || k, k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 9) k \;
COMMENT ON CONSTRAINT items_p_pkey ON items_p IS 'key of items_p' \;
COMMENT ON CONSTRAINT items_p_code_key ON items_p IS 'code of items_p' \;
COMMENT ON CONSTRAINT items_p_tag_key ON items_p IS 'tag of items_p' \;
COMMENT ON CONSTRAINT items_p_n_pos ON items_p IS 'check of items_p' \;
COMMENT ON CONSTRAINT items_p_during_excl ON items_p IS 'exclusion of items_p' \;
COMMENT ON CONSTRAINT items_p_kid_fk ON items_p_kid IS 'fk of items_p' \;
COMMENT ON INDEX items_p_during_excl IS 'exclusion index of items_p' \;
ALTER INDEX items_p_during_excl SET (fillfactor = 60) \;
ALTER TABLE items_p OWNER TO alice \;
ALTER TABLE items_p_kid OWNER TO alice;
SELECT rowbranch.enable('items');
SELECT rowbranch.enable('items_kid');
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT description FROM pg_description WHERE description LIKE '% of items_p' AND description NOT LIKE '%fk of %' ORDER BY 1;
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
SELECT description FROM pg_description WHERE description LIKE '% of items' AND description NOT LIKE '%fk of %' ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass
  WHERE d.description = 'exclusion index of items_p';
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass
  WHERE d.description = 'exclusion index of items';
\c
SELECT comment FROM rowbranch.foreign_keys WHERE name = 'items_kid_fk';
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
ALTER TABLE items_p RENAME CONSTRAINT items_p_code_key TO items_p_code_u;
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
ALTER TABLE items RENAME CONSTRAINT items_code_key TO items_code_u;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
ALTER TABLE items_p RENAME CONSTRAINT items_p_tag_key TO items_p_tag_u;
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
ALTER TABLE items RENAME CONSTRAINT items_tag_key TO items_tag_u;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT description FROM pg_description WHERE description LIKE '% of items_p' AND description NOT LIKE '%fk of %' ORDER BY 1;
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
SELECT description FROM pg_description WHERE description LIKE '% of items' AND description NOT LIKE '%fk of %' ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
ALTER TABLE items_p ADD COLUMN extra int;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
ALTER TABLE items ADD COLUMN extra int;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
CREATE UNIQUE INDEX items_p_n_u ON items_p (n);
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
CREATE UNIQUE INDEX items_n_u ON items (n);
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT description FROM pg_description WHERE description LIKE '% of items_p' AND description NOT LIKE '%fk of %' ORDER BY 1;
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
SELECT description FROM pg_description WHERE description LIKE '% of items' AND description NOT LIKE '%fk of %' ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON CONSTRAINT items_p_code_u ON items_p IS NULL;
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
COMMENT ON CONSTRAINT items_code_u ON items IS NULL;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON CONSTRAINT items_p_pkey ON items_p IS 'late key of items_p';
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
COMMENT ON CONSTRAINT items_pkey ON items IS 'late key of items';
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON CONSTRAINT items_p_tag_u ON items_p IS 'late tag of items_p';
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
COMMENT ON CONSTRAINT items_tag_u ON items IS 'late tag of items';
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON CONSTRAINT items_p_during_excl ON items_p IS 'late exclusion of items_p';
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
COMMENT ON CONSTRAINT items_during_excl ON items IS 'late exclusion of items';
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON CONSTRAINT items_p_n_pos ON items_p IS '';
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
COMMENT ON CONSTRAINT items_n_pos ON items IS '';
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON CONSTRAINT items_p_kid_fk ON items_p_kid IS 'late fk of items_p';
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
COMMENT ON CONSTRAINT items_kid_fk ON items_kid IS 'late fk of items';
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON CONSTRAINT items_p_id_not_null ON items_p IS 'not null of items_p';
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
COMMENT ON CONSTRAINT items_id_not_null ON items IS 'not null of items';
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT description FROM pg_description WHERE description LIKE '% of items_p' AND description NOT LIKE '%fk of %' ORDER BY 1;
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
SELECT description FROM pg_description WHERE description LIKE '% of items' AND description NOT LIKE '%fk of %' ORDER BY 1;
\c
SELECT comment FROM rowbranch.foreign_keys WHERE name = 'items_kid_fk';
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON CONSTRAINT items_p_nope ON items_p IS 'nothing of items_p';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE alice;
COMMENT ON CONSTRAINT items_nope ON items IS 'nothing of items';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE alice;
COMMENT ON CONSTRAINT items_p_rb_branch_not_null ON items_p IS 'nothing of items_p';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE alice;
COMMENT ON CONSTRAINT items_rb_branch_not_null ON items IS 'nothing of items';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE bob;
COMMENT ON CONSTRAINT items_p_pkey ON items_p IS 'not mine of items_p';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE bob;
COMMENT ON CONSTRAINT items_pkey ON items IS 'not mine of items';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE bob;
COMMENT ON CONSTRAINT items_p_nope ON items_p IS 'not mine of items_p';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE bob;
COMMENT ON CONSTRAINT items_nope ON items IS 'not mine of items';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
SET ROLE alice;
BEGIN READ ONLY \; COMMENT ON CONSTRAINT items_p_pkey ON items_p IS 'read only of items_p';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
SET ROLE alice;
BEGIN READ ONLY \; COMMENT ON CONSTRAINT items_pkey ON items IS 'read only of items';
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT conname, obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'items_p'::regclass AND contype IN ('p', 'u', 't') ORDER BY 1;
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
SELECT conname, obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'items'::regclass AND contype IN ('p', 'u', 't') ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT description FROM pg_description WHERE description LIKE '% of items_p' AND description NOT LIKE '%fk of %' ORDER BY 1;
\c
SET rowbranch.branch = 'f';
SET ROLE alice;
SELECT description FROM pg_description WHERE description LIKE '% of items' AND description NOT LIKE '%fk of %' ORDER BY 1;
\c
\o /dev/null
SELECT rowbranch.drop_branch('f');
ALTER TABLE items_kid DROP CONSTRAINT items_kid_fk;
ALTER TABLE items_p_kid DROP CONSTRAINT items_p_kid_fk;
SELECT rowbranch.disable('items');
\o
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT conname, contype, obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'items_p'::regclass ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT conname, contype, obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = 'items'::regclass ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT description FROM pg_description WHERE description LIKE '% of items_p' AND description NOT LIKE '%fk of %' ORDER BY 1;
\c
SET rowbranch.branch = 'main';
SET ROLE alice;
SELECT description FROM pg_description WHERE description LIKE '% of items' AND description NOT LIKE '%fk of %' ORDER BY 1;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP TABLE items, items_p, items_p_kid, items_kid;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY alice, bob;
DROP ROLE alice, bob;
