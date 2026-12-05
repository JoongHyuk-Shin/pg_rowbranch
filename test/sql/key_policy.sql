\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE keeper;
CREATE TABLE shop (id int PRIMARY KEY, owner text, note text);
INSERT INTO shop SELECT k, CASE WHEN k % 2 = 1 THEN 'keeper' ELSE 'other' END, 'n' || k FROM generate_series(1, 20) k;
ALTER TABLE shop ENABLE ROW LEVEL SECURITY;
CREATE POLICY shop_own ON shop USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000);
GRANT SELECT, INSERT, UPDATE, DELETE ON shop TO keeper;
CREATE TABLE twin (id int PRIMARY KEY, owner text, note text);
INSERT INTO twin SELECT k, CASE WHEN k % 2 = 1 THEN 'keeper' ELSE 'other' END, 'n' || k FROM generate_series(1, 20) k;
ALTER TABLE twin ENABLE ROW LEVEL SECURITY;
CREATE POLICY twin_own ON twin USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000);
GRANT SELECT, INSERT, UPDATE, DELETE ON twin TO keeper;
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
SET ROLE keeper; UPDATE twin SET id = 106, owner = 'keeper' WHERE id = 6 RETURNING *;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE shop SET id = 106, owner = 'keeper' WHERE id = 6 RETURNING *;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE twin SET id = 108, owner = 'keeper' WHERE id = 8 RETURNING *;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; UPDATE shop SET id = 108, owner = 'keeper' WHERE id = 8 RETURNING *;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE twin SET id = 102 WHERE note = 'n4' RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE shop SET id = 102 WHERE note = 'n4' RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE twin SET id = 110 WHERE note = 'n10' RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; UPDATE shop SET id = 110 WHERE note = 'n10' RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE twin SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE shop SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE twin SET id = 105 WHERE id = 5 RETURNING id, owner, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; UPDATE shop SET id = 105 WHERE id = 5 RETURNING id, owner, note;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE twin SET id = 2000 WHERE id = 7;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE shop SET id = 2000 WHERE id = 7;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE twin SET id = id + 200 WHERE id IN (9, 12) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE shop SET id = id + 200 WHERE id IN (9, 12) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE twin SET id = 14 WHERE id = 13;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; UPDATE shop SET id = 14 WHERE id = 13;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE twin SET id = 116, owner = 'other' WHERE id = 15;
\c
SET client_min_messages = warning;
SET ROLE keeper; UPDATE shop SET id = 116, owner = 'other' WHERE id = 15;
\c
SET client_min_messages = warning;
SET ROLE keeper; SELECT id, owner, note FROM twin WHERE id IN (3, 4, 6, 7, 9, 12, 15, 102, 103, 106, 116, 209, 212) ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE keeper; SELECT id, owner, note FROM shop WHERE id IN (3, 4, 6, 7, 9, 12, 15, 102, 103, 106, 116, 209, 212) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, owner, note FROM twin WHERE id IN (3, 4, 6, 7, 9, 12, 15, 102, 103, 106, 116, 209, 212) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, owner, note FROM shop WHERE id IN (3, 4, 6, 7, 9, 12, 15, 102, 103, 106, 116, 209, 212) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, owner, note FROM twin WHERE id IN (5, 8, 10, 13, 14, 105, 108, 110) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, owner, note FROM shop WHERE id IN (5, 8, 10, 13, 14, 105, 108, 110) ORDER BY id;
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
DROP OWNED BY keeper;
DROP ROLE keeper;
