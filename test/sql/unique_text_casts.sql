\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE texter;
GRANT CREATE, USAGE ON SCHEMA public TO texter;
CREATE SEQUENCE shop_secret;
SET ROLE texter;
CREATE TYPE shop_mark AS ENUM ('10', '20', '30', '999');
CREATE FUNCTION shop_tot(m shop_mark) RETURNS text LANGUAGE plpgsql AS $$ BEGIN BEGIN PERFORM nextval('public.shop_secret'); EXCEPTION WHEN insufficient_privilege THEN NULL; END; RETURN textin(enum_out(m)); END $$;
CREATE CAST (shop_mark AS text) WITH FUNCTION shop_tot(shop_mark);
CREATE TABLE shop (id int PRIMARY KEY, m shop_mark, note text);
INSERT INTO shop VALUES (1, '10', 'a'), (2, '20', 'b');
RESET ROLE;
CREATE SEQUENCE twin_secret;
SET ROLE texter;
CREATE TYPE twin_mark AS ENUM ('10', '20', '30', '999');
CREATE FUNCTION twin_tot(m twin_mark) RETURNS text LANGUAGE plpgsql AS $$ BEGIN BEGIN PERFORM nextval('public.twin_secret'); EXCEPTION WHEN insufficient_privilege THEN NULL; END; RETURN textin(enum_out(m)); END $$;
CREATE CAST (twin_mark AS text) WITH FUNCTION twin_tot(twin_mark);
CREATE TABLE twin (id int PRIMARY KEY, m twin_mark, note text);
INSERT INTO twin VALUES (1, '10', 'a'), (2, '20', 'b');
RESET ROLE;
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
SET ROLE texter; INSERT INTO twin VALUES (1001, '999', 'f1'), (1002, '999', 'f2') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE texter; INSERT INTO shop VALUES (1001, '999', 'f1'), (1002, '999', 'f2') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT setval('twin_secret', 1, false); SET ROLE texter; CREATE UNIQUE INDEX twin_m ON twin (m);
\c
SET client_min_messages = warning;
SELECT setval('shop_secret', 1, false); SET ROLE texter; CREATE UNIQUE INDEX shop_m ON shop (m);
\c
SET client_min_messages = warning;
SELECT is_called FROM twin_secret;
\c
SET client_min_messages = warning;
SELECT is_called FROM shop_secret;
\c
SET client_min_messages = warning;
SELECT setval('twin_secret', 1, false); SET ROLE texter; ALTER TABLE twin ADD CONSTRAINT twin_m_key UNIQUE (m);
\c
SET client_min_messages = warning;
SELECT setval('shop_secret', 1, false); SET ROLE texter; ALTER TABLE shop ADD CONSTRAINT shop_m_key UNIQUE (m);
\c
SET client_min_messages = warning;
SELECT is_called FROM twin_secret;
\c
SET client_min_messages = warning;
SELECT is_called FROM shop_secret;
\c
SET client_min_messages = warning;
SELECT setval('twin_secret', 1, false); SET ROLE texter; ALTER TABLE twin ADD COLUMN n twin_mark DEFAULT '10' UNIQUE;
\c
SET client_min_messages = warning;
SELECT setval('shop_secret', 1, false); SET ROLE texter; ALTER TABLE shop ADD COLUMN n shop_mark DEFAULT '10' UNIQUE;
\c
SET client_min_messages = warning;
SELECT is_called FROM twin_secret;
\c
SET client_min_messages = warning;
SELECT is_called FROM shop_secret;
\c
SET client_min_messages = warning;
SET ROLE texter; DELETE FROM twin WHERE id = 1002 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE texter; DELETE FROM shop WHERE id = 1002 RETURNING id;
\c
SET client_min_messages = warning;
SELECT setval('twin_secret', 1, false); SET ROLE texter; CREATE UNIQUE INDEX twin_m ON twin (m);
\c
SET client_min_messages = warning;
SELECT setval('shop_secret', 1, false); SET ROLE texter; CREATE UNIQUE INDEX shop_m ON shop (m);
\c
SET client_min_messages = warning;
SELECT setval('twin_secret', 1, false); SET ROLE texter; INSERT INTO twin VALUES (3, '20', 'dup');
\c
SET client_min_messages = warning;
SELECT setval('shop_secret', 1, false); SET ROLE texter; INSERT INTO shop VALUES (3, '20', 'dup');
\c
SET client_min_messages = warning;
SELECT is_called FROM twin_secret;
\c
SET client_min_messages = warning;
SELECT is_called FROM shop_secret;
\c
SET client_min_messages = warning;
SELECT setval('twin_secret', 1, false); SET ROLE texter; INSERT INTO twin VALUES (1003, '10', 'dup on f');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT setval('shop_secret', 1, false); SET ROLE texter; INSERT INTO shop VALUES (1003, '10', 'dup on f');
\c
SET client_min_messages = warning;
SELECT is_called FROM twin_secret;
\c
SET client_min_messages = warning;
SELECT is_called FROM shop_secret;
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
DROP SEQUENCE IF EXISTS shop_secret, twin_secret;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP CAST (shop_mark AS text);
DROP CAST (twin_mark AS text);
DROP FUNCTION shop_tot(shop_mark), twin_tot(twin_mark);
DROP TYPE shop_mark, twin_mark;
DROP OWNED BY texter;
DROP ROLE texter;
