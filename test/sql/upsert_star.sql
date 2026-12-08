\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
SELECT rowbranch.enable('items');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE items SET val = 'B' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET val = items.val || '+' || EXCLUDED.val RETURNING *;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (7, 'n'), (1, 'y') ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (7, 'no'), (8, 'e') ON CONFLICT DO NOTHING RETURNING *;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items AS t VALUES (3, 'z') ON CONFLICT (id) DO UPDATE SET val = t.val || EXCLUDED.val RETURNING t.*;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (3, '!') ON CONFLICT (id) DO UPDATE SET val = items.val || EXCLUDED.val RETURNING items.*, val AS again;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET val = items.val || '+' || EXCLUDED.val RETURNING *;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (7, 'n'), (1, 'y') ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (7, 'no'), (8, 'e') ON CONFLICT DO NOTHING RETURNING *;
\c
SET client_min_messages = warning;
INSERT INTO items AS t VALUES (3, 'z') ON CONFLICT (id) DO UPDATE SET val = t.val || EXCLUDED.val RETURNING t.*;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (3, '!') ON CONFLICT (id) DO UPDATE SET val = items.val || EXCLUDED.val RETURNING items.*, val AS again;
\c
SET client_min_messages = warning;
SELECT id, val FROM items ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
