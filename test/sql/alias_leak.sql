\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE keeper;
CREATE ROLE reader;
CREATE ROLE bob LOGIN;
GRANT CREATE, USAGE ON SCHEMA public TO keeper;
CREATE FUNCTION keeper_only(v int) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT v <> 13';
REVOKE EXECUTE ON FUNCTION keeper_only(int) FROM PUBLIC;
CREATE TABLE shop (id int PRIMARY KEY, during int4range, tag text, secret text, CONSTRAINT shop_apart EXCLUDE USING gist (during WITH &&));
INSERT INTO shop VALUES (1, '[1,5)', 'a', 'top'), (2, '[10,20)', 'b', 'low');
ALTER TABLE shop ENABLE ROW LEVEL SECURITY;
CREATE POLICY shop_some ON shop USING (id <> 1) WITH CHECK (true);
GRANT INSERT, UPDATE, SELECT (id, during, tag) ON shop TO bob;
CREATE TABLE twin (id int PRIMARY KEY, during int4range, tag text, secret text, CONSTRAINT twin_apart EXCLUDE USING gist (during WITH &&));
INSERT INTO twin VALUES (1, '[1,5)', 'a', 'top'), (2, '[10,20)', 'b', 'low');
ALTER TABLE twin ENABLE ROW LEVEL SECURITY;
CREATE POLICY twin_some ON twin USING (id <> 1) WITH CHECK (true);
GRANT INSERT, UPDATE, SELECT (id, during, tag) ON twin TO bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, during, tag) SELECT 900 + rowbranch_seen.id, int4range(900 + rowbranch_seen.id * 10, 900 + 5 + rowbranch_seen.id * 10), rowbranch_seen.secret FROM twin rowbranch_seen WHERE rowbranch_seen.id <= 2 ORDER BY rowbranch_seen.id ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, during, tag) SELECT 900 + rowbranch_seen.id, int4range(900 + rowbranch_seen.id * 10, 900 + 5 + rowbranch_seen.id * 10), rowbranch_seen.secret FROM shop rowbranch_seen WHERE rowbranch_seen.id <= 2 ORDER BY rowbranch_seen.id ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, during, tag) SELECT 800 + rowbranch_seen.id, int4range(800 + rowbranch_seen.id * 10, 800 + 5 + rowbranch_seen.id * 10), rowbranch_seen.tag FROM twin rowbranch_seen WHERE rowbranch_seen.id <= 2 ORDER BY rowbranch_seen.id ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, during, tag) SELECT 800 + rowbranch_seen.id, int4range(800 + rowbranch_seen.id * 10, 800 + 5 + rowbranch_seen.id * 10), rowbranch_seen.tag FROM shop rowbranch_seen WHERE rowbranch_seen.id <= 2 ORDER BY rowbranch_seen.id ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; WITH rowbranch_free AS (SELECT id, secret AS c FROM twin) INSERT INTO twin (id, during, tag) SELECT 700 + rowbranch_free.id, int4range(700 + rowbranch_free.id * 10, 700 + 5 + rowbranch_free.id * 10), rowbranch_free.c FROM rowbranch_free rowbranch_free WHERE rowbranch_free.id <= 2 ORDER BY rowbranch_free.id ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; WITH rowbranch_free AS (SELECT id, secret AS c FROM shop) INSERT INTO shop (id, during, tag) SELECT 700 + rowbranch_free.id, int4range(700 + rowbranch_free.id * 10, 700 + 5 + rowbranch_free.id * 10), rowbranch_free.c FROM rowbranch_free rowbranch_free WHERE rowbranch_free.id <= 2 ORDER BY rowbranch_free.id ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; WITH rowbranch_free AS (SELECT id, tag AS c FROM twin) INSERT INTO twin (id, during, tag) SELECT 600 + rowbranch_free.id, int4range(600 + rowbranch_free.id * 10, 600 + 5 + rowbranch_free.id * 10), rowbranch_free.c FROM rowbranch_free rowbranch_free WHERE rowbranch_free.id <= 2 ORDER BY rowbranch_free.id ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; WITH rowbranch_free AS (SELECT id, tag AS c FROM shop) INSERT INTO shop (id, during, tag) SELECT 600 + rowbranch_free.id, int4range(600 + rowbranch_free.id * 10, 600 + 5 + rowbranch_free.id * 10), rowbranch_free.c FROM rowbranch_free rowbranch_free WHERE rowbranch_free.id <= 2 ORDER BY rowbranch_free.id ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, during, tag) SELECT 500 + plainly.id, int4range(500 + plainly.id * 10, 500 + 5 + plainly.id * 10), plainly.tag FROM twin plainly WHERE plainly.id <= 2 ORDER BY plainly.id ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, during, tag) SELECT 500 + plainly.id, int4range(500 + plainly.id * 10, 500 + 5 + plainly.id * 10), plainly.tag FROM shop plainly WHERE plainly.id <= 2 ORDER BY plainly.id ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, during, tag) VALUES (50, '[2,3)', 'x') ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, during, tag) VALUES (50, '[2,3)', 'x') ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, during, tag) VALUES (51, '[30,35)', 'y') ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, during, tag) VALUES (51, '[30,35)', 'y') ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, during, tag) SELECT 400 + rowbranch_seen.id, int4range(400 + rowbranch_seen.id * 10, 400 + 5 + rowbranch_seen.id * 10), rowbranch_seen.secret FROM twin rowbranch_seen WHERE rowbranch_seen.id <= 2 ORDER BY rowbranch_seen.id ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, during, tag) SELECT 400 + rowbranch_seen.id, int4range(400 + rowbranch_seen.id * 10, 400 + 5 + rowbranch_seen.id * 10), rowbranch_seen.secret FROM shop rowbranch_seen WHERE rowbranch_seen.id <= 2 ORDER BY rowbranch_seen.id ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, during, tag) SELECT 300 + rowbranch_seen.id, int4range(300 + rowbranch_seen.id * 10, 300 + 5 + rowbranch_seen.id * 10), rowbranch_seen.tag FROM twin rowbranch_seen WHERE rowbranch_seen.id <= 2 ORDER BY rowbranch_seen.id ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, during, tag) SELECT 300 + rowbranch_seen.id, int4range(300 + rowbranch_seen.id * 10, 300 + 5 + rowbranch_seen.id * 10), rowbranch_seen.tag FROM shop rowbranch_seen WHERE rowbranch_seen.id <= 2 ORDER BY rowbranch_seen.id ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id, tag;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, during, tag) VALUES (60, '[3,4)', 'x') ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, during, tag) VALUES (60, '[3,4)', 'x') ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob; INSERT INTO twin (id, during, tag) VALUES (61, '[40,45)', 'z') ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob; INSERT INTO shop (id, during, tag) VALUES (61, '[40,45)', 'z') ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION keeper_only(integer);
DROP OWNED BY keeper, reader, bob;
DROP ROLE keeper, reader, bob;
