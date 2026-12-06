\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE COLLATION ci (provider = icu, locale = 'und-u-ks-level2', deterministic = false);
CREATE TABLE shop (id int PRIMARY KEY, c text, d text);
INSERT INTO shop VALUES (1, 'x', 'p'), (2, 'y', 'q');
CREATE UNIQUE INDEX shop_c_ci ON shop (c COLLATE ci);
CREATE UNIQUE INDEX shop_d_ci ON shop ((d || '') COLLATE ci);
CREATE TABLE twin (id int PRIMARY KEY, c text, d text);
INSERT INTO twin VALUES (1, 'x', 'p'), (2, 'y', 'q');
CREATE UNIQUE INDEX twin_c_ci ON twin (c COLLATE ci);
CREATE UNIQUE INDEX twin_d_ci ON twin ((d || '') COLLATE ci);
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
INSERT INTO twin VALUES (1003, 'z', 'r') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1003, 'z', 'r') RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN c TYPE varchar(10) USING CASE id WHEN 1003 THEN 'Y' ELSE c END;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN c TYPE varchar(10) USING CASE id WHEN 1003 THEN 'Y' ELSE c END;
\c
SET client_min_messages = warning;
SELECT id, c, pg_typeof(c) FROM twin WHERE id IN (2, 1003) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, c, pg_typeof(c) FROM shop WHERE id IN (2, 1003) ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1001, 'X', 'f1');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1001, 'X', 'f1');
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1002, 'f2', 'P');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1002, 'f2', 'P');
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (3, 'Y', 'm1');
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (3, 'Y', 'm1');
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (3, 'm2', 'Q');
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (3, 'm2', 'Q');
\c
SET client_min_messages = warning;
UPDATE twin SET c = 'Y' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET c = 'Y' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1004, 'Z', 's');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1004, 'Z', 's');
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1005, 'Y', 'u') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1005, 'Y', 'u') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1006, 'v', 'Q') ON CONFLICT ((d || '') COLLATE ci) DO UPDATE SET d = excluded.d RETURNING id, d;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1006, 'v', 'Q') ON CONFLICT ((d || '') COLLATE ci) DO UPDATE SET d = excluded.d RETURNING id, d;
\c
SET client_min_messages = warning;
SELECT id, c, d FROM twin WHERE id IN (1, 2, 1001, 1002, 1003, 1004, 1005, 1006) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, c, d FROM shop WHERE id IN (1, 2, 1001, 1002, 1003, 1004, 1005, 1006) ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (4, 'w', 'W') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (4, 'w', 'W') RETURNING id;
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
DROP COLLATION ci;
