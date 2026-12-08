\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE visitor;
CREATE TABLE shop (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO shop SELECT k, k, 'b' || k, k FROM generate_series(1, 12) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON shop TO visitor;
CREATE TABLE twin (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO twin SELECT k, k, 'b' || k, k FROM generate_series(1, 12) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON twin TO visitor;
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
ALTER TABLE twin ADD COLUMN zebra int DEFAULT 5;
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD COLUMN zebra int DEFAULT 5;
\c
SET client_min_messages = warning;
ALTER TABLE twin ENABLE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
ALTER TABLE shop ENABLE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
CREATE POLICY twin_p ON twin USING (zebra > 3) WITH CHECK (zebra < 900);
\c
SET client_min_messages = warning;
CREATE POLICY shop_p ON shop USING (zebra > 3) WITH CHECK (zebra < 900);
\c
SET client_min_messages = warning;
SET ROLE visitor; UPDATE twin SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET ROLE visitor; UPDATE shop SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET ROLE visitor; UPDATE twin SET zebra = zebra + 2 WHERE id IN (7, 8) RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE visitor; UPDATE shop SET zebra = zebra + 2 WHERE id IN (7, 8) RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET ROLE visitor; DELETE FROM twin WHERE zebra = 5 AND id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE visitor; DELETE FROM shop WHERE zebra = 5 AND id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE visitor; DELETE FROM twin WHERE zebra = 5 AND id = 9 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE visitor; DELETE FROM shop WHERE zebra = 5 AND id = 9 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE visitor; SELECT id, zebra FROM twin WHERE id IN (1, 2, 3, 4, 5) ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE visitor; SELECT id, zebra FROM shop WHERE id IN (1, 2, 3, 4, 5) ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE visitor; INSERT INTO twin VALUES (20, 20, 'b20', 20, 1000);
\c
SET client_min_messages = warning;
SET ROLE visitor; INSERT INTO shop VALUES (20, 20, 'b20', 20, 1000);
\c
SET client_min_messages = warning;
SET ROLE visitor; INSERT INTO twin VALUES (1021, 21, 'b21', 21, 6) RETURNING zebra;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE visitor; INSERT INTO shop VALUES (1021, 21, 'b21', 21, 6) RETURNING zebra;
\c
SET client_min_messages = warning;
SET ROLE visitor; UPDATE twin SET zebra = 2 WHERE id = 5;
\c
SET client_min_messages = warning;
SET ROLE visitor; UPDATE shop SET zebra = 2 WHERE id = 5;
\c
SET client_min_messages = warning;
SET ROLE visitor; SELECT count(*) FROM twin WHERE id = 5;
\c
SET client_min_messages = warning;
SET ROLE visitor; SELECT count(*) FROM shop WHERE id = 5;
\c
SET client_min_messages = warning;
SET ROLE visitor; UPDATE twin SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 10 AND 11 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE visitor; UPDATE shop SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 10 AND 11 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
ALTER TABLE twin ADD COLUMN yak text DEFAULT 'y';
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD COLUMN yak text DEFAULT 'y';
\c
SET client_min_messages = warning;
CREATE POLICY twin_q ON twin AS RESTRICTIVE FOR UPDATE USING (yak = 'y');
\c
SET client_min_messages = warning;
CREATE POLICY shop_q ON shop AS RESTRICTIVE FOR UPDATE USING (yak = 'y');
\c
SET client_min_messages = warning;
SET ROLE visitor; UPDATE twin SET yak = 'z' WHERE id = 6 RETURNING id, yak;
\c
SET client_min_messages = warning;
SET ROLE visitor; UPDATE shop SET yak = 'z' WHERE id = 6 RETURNING id, yak;
\c
SET client_min_messages = warning;
SET ROLE visitor; UPDATE twin SET c = c + 1 WHERE id = 6 AND yak = 'y' RETURNING id, c;
\c
SET client_min_messages = warning;
SET ROLE visitor; UPDATE shop SET c = c + 1 WHERE id = 6 AND yak = 'y' RETURNING id, c;
\c
SET client_min_messages = warning;
SET ROLE visitor; UPDATE twin SET c = c + 1 WHERE id = 12 RETURNING id, c;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE visitor; UPDATE shop SET c = c + 1 WHERE id = 12 RETURNING id, c;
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
DROP OWNED BY visitor;
DROP ROLE visitor;
