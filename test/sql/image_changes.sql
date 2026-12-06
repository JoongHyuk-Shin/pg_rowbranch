\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE prices (id int PRIMARY KEY, amount numeric, ratio float8, label text);
INSERT INTO prices VALUES (1, 2.5, 0, 'a'), (2, 10, 1.5, 'b'), (3, 7.00, 0, 'c'), (4, 1, 1, 'd');
SELECT rowbranch.enable('prices');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE prices SET amount = 2.50 WHERE id = 1; UPDATE prices SET ratio = '-0' WHERE id = 3; UPDATE prices SET label = 'D' WHERE id = 4;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, amount::text, ratio::text, label FROM prices ORDER BY id;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op, old_row ->> 'amount', new_row ->> 'amount' FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, amount::text, ratio::text, label FROM prices ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, amount::text, ratio::text, label FROM prices ORDER BY id;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op, old_row ->> 'amount', new_row ->> 'amount' FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE prices SET amount = 3 WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE prices SET amount = 10.0 WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', base_row ->> 'amount', branch_row ->> 'amount', parent_row ->> 'amount' FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT amount::text FROM prices WHERE id = 2;
\c
SET client_min_messages = warning;
SELECT amount::text FROM prices WHERE id = 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE prices SET amount = 3 WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET client_min_messages = warning;
SELECT id, amount::text, ratio::text, label FROM prices ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, amount::text, ratio::text, label FROM prices ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, amount::text, ratio::text, label FROM prices ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE prices;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
