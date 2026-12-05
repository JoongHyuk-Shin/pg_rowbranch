\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE codes (id int PRIMARY KEY, code text UNIQUE, slot int, val text);
INSERT INTO codes SELECT k, 'c' || k, k, 'v' || k FROM generate_series(1, 9) k;
SELECT rowbranch.enable('codes');
ALTER TABLE codes ADD CONSTRAINT codes_slot_key UNIQUE (slot);
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('g');
SELECT rowbranch.create_branch('h');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE codes SET code = 'tmp' WHERE id = 1;
UPDATE codes SET code = 'c1' WHERE id = 2;
UPDATE codes SET code = 'c2' WHERE id = 1;
UPDATE codes SET slot = NULL WHERE id = 3;
UPDATE codes SET slot = 3 WHERE id = 4;
UPDATE codes SET slot = 4 WHERE id = 5;
UPDATE codes SET slot = 5 WHERE id = 3;
\o
\c
SET client_min_messages = warning;
SELECT id, code, slot, val FROM codes ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, code, slot, val FROM codes ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.diff('f');
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, code, slot, val FROM codes ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, code, slot, val FROM codes ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE codes SET id = 60 WHERE id = 6;
DELETE FROM codes WHERE id = 7;
INSERT INTO codes VALUES (70, 'c7', 7, 'again');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.diff('g');
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('g');
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
SELECT id, code, slot, val FROM codes ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, code, slot, val FROM codes ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'h';
INSERT INTO codes VALUES (80, 'cX', 80, 'h');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO codes VALUES (81, 'cX', 81, 'm');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('h');
\o
\c
SET client_min_messages = warning;
SELECT id, code, slot, val FROM codes ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
SELECT id, code FROM codes WHERE id >= 80 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.diff('h');
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'h';
UPDATE codes SET code = 'cY' WHERE id = 80;
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.diff('h');
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('h');
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('h');
\c
SET client_min_messages = warning;
SELECT id, code, slot, val FROM codes ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
SELECT id, code, slot, val FROM codes ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'k';
UPDATE codes SET code = 'tmp' WHERE id = 8;
UPDATE codes SET code = 'c8' WHERE id = 9;
UPDATE codes SET code = 'c9' WHERE id = 8;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE codes SET val = 'main1' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.diff('k');
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('k');
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('k');
\c
SET client_min_messages = warning;
SELECT id, code, slot, val FROM codes ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT id, code, slot, val FROM codes ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO codes VALUES (99, 'c9', 99, 'dup');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO codes VALUES (98, 'c2', 4, 'dup');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM (SELECT code FROM codes GROUP BY code HAVING count(*) > 1) d;
\c
SET client_min_messages = warning;
DROP TABLE codes;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
