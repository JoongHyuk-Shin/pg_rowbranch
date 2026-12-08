\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_main (id int PRIMARY KEY, email text NOT NULL UNIQUE, n int NOT NULL DEFAULT 0);
CREATE VIEW live_items_on_main AS SELECT id, email, n FROM items_on_main WHERE n >= 0;
INSERT INTO items_on_main VALUES (1, 'a@x', 1), (2, 'b@x', 2), (3, 'c@x', -3), (4, 'd@x', 4), (5, 'e@x', 5), (6, 'f@x', 6);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, email text NOT NULL UNIQUE, n int NOT NULL DEFAULT 0);
CREATE VIEW live_items AS SELECT id, email, n FROM items WHERE n >= 0;
INSERT INTO items VALUES (1, 'a@x', 1), (2, 'b@x', 2), (3, 'c@x', -3), (4, 'd@x', 4), (5, 'e@x', 5), (6, 'f@x', 6);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('items');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_f (id int PRIMARY KEY, email text NOT NULL UNIQUE, n int NOT NULL DEFAULT 0);
CREATE VIEW live_items_on_f AS SELECT id, email, n FROM items_on_f WHERE n >= 0;
SET session_replication_role = replica;
INSERT INTO items_on_f SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_f AS SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_g (id int PRIMARY KEY, email text NOT NULL UNIQUE, n int NOT NULL DEFAULT 0);
CREATE VIEW live_items_on_g AS SELECT id, email, n FROM items_on_g WHERE n >= 0;
SET session_replication_role = replica;
INSERT INTO items_on_g SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_g AS SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE VIEW checked_items_on_main AS SELECT id, email, n FROM items_on_main WHERE n >= 0 WITH CHECK OPTION;
CREATE VIEW checked_items_on_f AS SELECT id, email, n FROM items_on_f WHERE n >= 0 WITH CHECK OPTION;
CREATE VIEW checked_items_on_g AS SELECT id, email, n FROM items_on_g WHERE n >= 0 WITH CHECK OPTION;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW checked_items AS SELECT id, email, n FROM items WHERE n >= 0 WITH CHECK OPTION;
\o
\c
SET client_min_messages = warning;
DELETE FROM items_on_f WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM items WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET n = -4 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET n = -4 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_k (id int PRIMARY KEY, email text NOT NULL UNIQUE, n int NOT NULL DEFAULT 0);
CREATE VIEW live_items_on_k AS SELECT id, email, n FROM items_on_k WHERE n >= 0;
CREATE VIEW checked_items_on_k AS SELECT id, email, n FROM items_on_k WHERE n >= 0 WITH CHECK OPTION;
SET session_replication_role = replica;
INSERT INTO items_on_k SELECT * FROM items_on_f;
CREATE TABLE items_on_base_of_k AS SELECT * FROM items_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_main (id, email, n) VALUES (1, 'a@x', 50) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items (id, email, n) VALUES (1, 'a@x', 50) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_main (id, email, n) VALUES (2, 'b2@x', 50) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items (id, email, n) VALUES (2, 'b2@x', 50) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_main (id, email, n) VALUES (20, 'b@x', 7) ON CONFLICT (email) DO UPDATE SET n = live_items_on_main.n + EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items (id, email, n) VALUES (20, 'b@x', 7) ON CONFLICT (email) DO UPDATE SET n = live_items.n + EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_main (id, email, n) VALUES (20, 'new20@x', 7) ON CONFLICT (id) DO UPDATE SET n = 0 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items (id, email, n) VALUES (20, 'new20@x', 7) ON CONFLICT (id) DO UPDATE SET n = 0 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_main (id, email, n) VALUES (20, 'again20@x', 8), (20 + 1, 'more20@x', 9) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items (id, email, n) VALUES (20, 'again20@x', 8), (20 + 1, 'more20@x', 9) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_main (id, email, n) VALUES (3, 'hidden@x', 1) ON CONFLICT (id) DO UPDATE SET n = 30 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items (id, email, n) VALUES (3, 'hidden@x', 1) ON CONFLICT (id) DO UPDATE SET n = 30 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_main (id, email, n) VALUES (4, 'd@x', 1) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n WHERE live_items_on_main.n > 100 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items (id, email, n) VALUES (4, 'd@x', 1) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n WHERE live_items.n > 100 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_main AS v (id, email, n) VALUES (5, 'e@x', 1) ON CONFLICT (id) DO UPDATE SET email = 'E@x', n = v.n * 2 RETURNING email, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items AS v (id, email, n) VALUES (5, 'e@x', 1) ON CONFLICT (id) DO UPDATE SET email = 'E@x', n = v.n * 2 RETURNING email, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_main (id, email, n) VALUES (6, 'f@x', 1) ON CONFLICT ON CONSTRAINT items_on_main_pkey DO UPDATE SET n = 60;
\c
SET client_min_messages = warning;
INSERT INTO live_items (id, email, n) VALUES (6, 'f@x', 1) ON CONFLICT ON CONSTRAINT items_pkey DO UPDATE SET n = 60;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_main (id, email, n) VALUES (6, 'a@x', 1) ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email;
\c
SET client_min_messages = warning;
INSERT INTO live_items (id, email, n) VALUES (6, 'a@x', 1) ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_main (id, email, n) VALUES (4, 'd@x', -9) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n;
\c
SET client_min_messages = warning;
INSERT INTO checked_items (id, email, n) VALUES (4, 'd@x', -9) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_main (id, email, n) VALUES (4, 'd@x', 44) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING n;
\c
SET client_min_messages = warning;
INSERT INTO checked_items (id, email, n) VALUES (4, 'd@x', 44) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING n;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_main (id, email, n) VALUES (20 + 5, 'neg20@x', -1) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO checked_items (id, email, n) VALUES (20 + 5, 'neg20@x', -1) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_main (id, email) SELECT id + 100, 'copy' || id || '20@x' FROM live_items_on_main WHERE id <= 2 ON CONFLICT (id) DO UPDATE SET n = live_items_on_main.n + 1 RETURNING id, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO live_items (id, email) SELECT id + 100, 'copy' || id || '20@x' FROM live_items WHERE id <= 2 ON CONFLICT (id) DO UPDATE SET n = live_items.n + 1 RETURNING id, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
WITH w AS (INSERT INTO live_items_on_main (id, email, n) VALUES (1, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live_items_on_main.n + 1 RETURNING n) SELECT n FROM w;
\c
SET client_min_messages = warning;
WITH w AS (INSERT INTO live_items (id, email, n) VALUES (1, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live_items.n + 1 RETURNING n) SELECT n FROM w;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_f (id, email, n) VALUES (1, 'a@x', 50) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO live_items (id, email, n) VALUES (1, 'a@x', 50) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_f (id, email, n) VALUES (2, 'b2@x', 50) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO live_items (id, email, n) VALUES (2, 'b2@x', 50) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_f (id, email, n) VALUES (30, 'b@x', 7) ON CONFLICT (email) DO UPDATE SET n = live_items_on_f.n + EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO live_items (id, email, n) VALUES (30, 'b@x', 7) ON CONFLICT (email) DO UPDATE SET n = live_items.n + EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_f (id, email, n) VALUES (30, 'new30@x', 7) ON CONFLICT (id) DO UPDATE SET n = 0 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO live_items (id, email, n) VALUES (30, 'new30@x', 7) ON CONFLICT (id) DO UPDATE SET n = 0 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_f (id, email, n) VALUES (30, 'again30@x', 8), (30 + 1, 'more30@x', 9) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO live_items (id, email, n) VALUES (30, 'again30@x', 8), (30 + 1, 'more30@x', 9) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_f (id, email, n) VALUES (3, 'hidden@x', 1) ON CONFLICT (id) DO UPDATE SET n = 30 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO live_items (id, email, n) VALUES (3, 'hidden@x', 1) ON CONFLICT (id) DO UPDATE SET n = 30 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_f (id, email, n) VALUES (4, 'd@x', 1) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n WHERE live_items_on_f.n > 100 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO live_items (id, email, n) VALUES (4, 'd@x', 1) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n WHERE live_items.n > 100 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_f AS v (id, email, n) VALUES (5, 'e@x', 1) ON CONFLICT (id) DO UPDATE SET email = 'E@x', n = v.n * 2 RETURNING email, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO live_items AS v (id, email, n) VALUES (5, 'e@x', 1) ON CONFLICT (id) DO UPDATE SET email = 'E@x', n = v.n * 2 RETURNING email, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_f (id, email, n) VALUES (6, 'f@x', 1) ON CONFLICT ON CONSTRAINT items_on_f_pkey DO UPDATE SET n = 60;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO live_items (id, email, n) VALUES (6, 'f@x', 1) ON CONFLICT ON CONSTRAINT items_pkey DO UPDATE SET n = 60;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_f (id, email, n) VALUES (6, 'a@x', 1) ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO live_items (id, email, n) VALUES (6, 'a@x', 1) ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_f (id, email, n) VALUES (4, 'd@x', -9) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO checked_items (id, email, n) VALUES (4, 'd@x', -9) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_f (id, email, n) VALUES (4, 'd@x', 44) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO checked_items (id, email, n) VALUES (4, 'd@x', 44) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING n;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_f (id, email, n) VALUES (30 + 5, 'neg30@x', -1) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO checked_items (id, email, n) VALUES (30 + 5, 'neg30@x', -1) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_f (id, email) SELECT id + 100, 'copy' || id || '30@x' FROM live_items_on_f WHERE id <= 2 ON CONFLICT (id) DO UPDATE SET n = live_items_on_f.n + 1 RETURNING id, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO live_items (id, email) SELECT id + 100, 'copy' || id || '30@x' FROM live_items WHERE id <= 2 ON CONFLICT (id) DO UPDATE SET n = live_items.n + 1 RETURNING id, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
WITH w AS (INSERT INTO live_items_on_f (id, email, n) VALUES (1, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live_items_on_f.n + 1 RETURNING n) SELECT n FROM w;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH w AS (INSERT INTO live_items (id, email, n) VALUES (1, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live_items.n + 1 RETURNING n) SELECT n FROM w;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_g (id, email, n) VALUES (1, 'a@x', 50) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO live_items (id, email, n) VALUES (1, 'a@x', 50) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_g (id, email, n) VALUES (2, 'b2@x', 50) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO live_items (id, email, n) VALUES (2, 'b2@x', 50) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_g (id, email, n) VALUES (40, 'b@x', 7) ON CONFLICT (email) DO UPDATE SET n = live_items_on_g.n + EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO live_items (id, email, n) VALUES (40, 'b@x', 7) ON CONFLICT (email) DO UPDATE SET n = live_items.n + EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_g (id, email, n) VALUES (40, 'new40@x', 7) ON CONFLICT (id) DO UPDATE SET n = 0 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO live_items (id, email, n) VALUES (40, 'new40@x', 7) ON CONFLICT (id) DO UPDATE SET n = 0 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_g (id, email, n) VALUES (40, 'again40@x', 8), (40 + 1, 'more40@x', 9) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO live_items (id, email, n) VALUES (40, 'again40@x', 8), (40 + 1, 'more40@x', 9) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_g (id, email, n) VALUES (3, 'hidden@x', 1) ON CONFLICT (id) DO UPDATE SET n = 30 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO live_items (id, email, n) VALUES (3, 'hidden@x', 1) ON CONFLICT (id) DO UPDATE SET n = 30 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_g (id, email, n) VALUES (4, 'd@x', 1) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n WHERE live_items_on_g.n > 100 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO live_items (id, email, n) VALUES (4, 'd@x', 1) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n WHERE live_items.n > 100 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_g AS v (id, email, n) VALUES (5, 'e@x', 1) ON CONFLICT (id) DO UPDATE SET email = 'E@x', n = v.n * 2 RETURNING email, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO live_items AS v (id, email, n) VALUES (5, 'e@x', 1) ON CONFLICT (id) DO UPDATE SET email = 'E@x', n = v.n * 2 RETURNING email, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_g (id, email, n) VALUES (6, 'f@x', 1) ON CONFLICT ON CONSTRAINT items_on_g_pkey DO UPDATE SET n = 60;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO live_items (id, email, n) VALUES (6, 'f@x', 1) ON CONFLICT ON CONSTRAINT items_pkey DO UPDATE SET n = 60;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_g (id, email, n) VALUES (6, 'a@x', 1) ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO live_items (id, email, n) VALUES (6, 'a@x', 1) ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_g (id, email, n) VALUES (4, 'd@x', -9) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO checked_items (id, email, n) VALUES (4, 'd@x', -9) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_g (id, email, n) VALUES (4, 'd@x', 44) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO checked_items (id, email, n) VALUES (4, 'd@x', 44) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING n;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_g (id, email, n) VALUES (40 + 5, 'neg40@x', -1) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO checked_items (id, email, n) VALUES (40 + 5, 'neg40@x', -1) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_g (id, email) SELECT id + 100, 'copy' || id || '40@x' FROM live_items_on_g WHERE id <= 2 ON CONFLICT (id) DO UPDATE SET n = live_items_on_g.n + 1 RETURNING id, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO live_items (id, email) SELECT id + 100, 'copy' || id || '40@x' FROM live_items WHERE id <= 2 ON CONFLICT (id) DO UPDATE SET n = live_items.n + 1 RETURNING id, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
WITH w AS (INSERT INTO live_items_on_g (id, email, n) VALUES (1, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live_items_on_g.n + 1 RETURNING n) SELECT n FROM w;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
WITH w AS (INSERT INTO live_items (id, email, n) VALUES (1, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live_items.n + 1 RETURNING n) SELECT n FROM w;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_k (id, email, n) VALUES (1, 'a@x', 50) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO live_items (id, email, n) VALUES (1, 'a@x', 50) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_k (id, email, n) VALUES (2, 'b2@x', 50) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO live_items (id, email, n) VALUES (2, 'b2@x', 50) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_k (id, email, n) VALUES (50, 'b@x', 7) ON CONFLICT (email) DO UPDATE SET n = live_items_on_k.n + EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO live_items (id, email, n) VALUES (50, 'b@x', 7) ON CONFLICT (email) DO UPDATE SET n = live_items.n + EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_k (id, email, n) VALUES (50, 'new50@x', 7) ON CONFLICT (id) DO UPDATE SET n = 0 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO live_items (id, email, n) VALUES (50, 'new50@x', 7) ON CONFLICT (id) DO UPDATE SET n = 0 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_k (id, email, n) VALUES (50, 'again50@x', 8), (50 + 1, 'more50@x', 9) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO live_items (id, email, n) VALUES (50, 'again50@x', 8), (50 + 1, 'more50@x', 9) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_k (id, email, n) VALUES (3, 'hidden@x', 1) ON CONFLICT (id) DO UPDATE SET n = 30 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO live_items (id, email, n) VALUES (3, 'hidden@x', 1) ON CONFLICT (id) DO UPDATE SET n = 30 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_k (id, email, n) VALUES (4, 'd@x', 1) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n WHERE live_items_on_k.n > 100 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO live_items (id, email, n) VALUES (4, 'd@x', 1) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n WHERE live_items.n > 100 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_k AS v (id, email, n) VALUES (5, 'e@x', 1) ON CONFLICT (id) DO UPDATE SET email = 'E@x', n = v.n * 2 RETURNING email, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO live_items AS v (id, email, n) VALUES (5, 'e@x', 1) ON CONFLICT (id) DO UPDATE SET email = 'E@x', n = v.n * 2 RETURNING email, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_k (id, email, n) VALUES (6, 'f@x', 1) ON CONFLICT ON CONSTRAINT items_on_k_pkey DO UPDATE SET n = 60;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO live_items (id, email, n) VALUES (6, 'f@x', 1) ON CONFLICT ON CONSTRAINT items_pkey DO UPDATE SET n = 60;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_k (id, email, n) VALUES (6, 'a@x', 1) ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO live_items (id, email, n) VALUES (6, 'a@x', 1) ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_k (id, email, n) VALUES (4, 'd@x', -9) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO checked_items (id, email, n) VALUES (4, 'd@x', -9) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_k (id, email, n) VALUES (4, 'd@x', 44) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO checked_items (id, email, n) VALUES (4, 'd@x', 44) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING n;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_k (id, email, n) VALUES (50 + 5, 'neg50@x', -1) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO checked_items (id, email, n) VALUES (50 + 5, 'neg50@x', -1) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_k (id, email) SELECT id + 100, 'copy' || id || '50@x' FROM live_items_on_k WHERE id <= 2 ON CONFLICT (id) DO UPDATE SET n = live_items_on_k.n + 1 RETURNING id, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO live_items (id, email) SELECT id + 100, 'copy' || id || '50@x' FROM live_items WHERE id <= 2 ON CONFLICT (id) DO UPDATE SET n = live_items.n + 1 RETURNING id, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
WITH w AS (INSERT INTO live_items_on_k (id, email, n) VALUES (1, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live_items_on_k.n + 1 RETURNING n) SELECT n FROM w;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
WITH w AS (INSERT INTO live_items (id, email, n) VALUES (1, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live_items.n + 1 RETURNING n) SELECT n FROM w;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_k b FULL JOIN items_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_m (id int PRIMARY KEY, email text NOT NULL UNIQUE, n int NOT NULL DEFAULT 0);
CREATE VIEW live_items_on_m AS SELECT id, email, n FROM items_on_m WHERE n >= 0;
CREATE VIEW checked_items_on_m AS SELECT id, email, n FROM items_on_m WHERE n >= 0 WITH CHECK OPTION;
SET session_replication_role = replica;
INSERT INTO items_on_m SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_m AS SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_m (id, email, n) VALUES (1, 'a@x', 50) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO live_items (id, email, n) VALUES (1, 'a@x', 50) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_m (id, email, n) VALUES (2, 'b2@x', 50) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO live_items (id, email, n) VALUES (2, 'b2@x', 50) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_m (id, email, n) VALUES (80, 'b@x', 7) ON CONFLICT (email) DO UPDATE SET n = live_items_on_m.n + EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO live_items (id, email, n) VALUES (80, 'b@x', 7) ON CONFLICT (email) DO UPDATE SET n = live_items.n + EXCLUDED.n RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_m (id, email, n) VALUES (80, 'new80@x', 7) ON CONFLICT (id) DO UPDATE SET n = 0 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO live_items (id, email, n) VALUES (80, 'new80@x', 7) ON CONFLICT (id) DO UPDATE SET n = 0 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_m (id, email, n) VALUES (80, 'again80@x', 8), (80 + 1, 'more80@x', 9) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO live_items (id, email, n) VALUES (80, 'again80@x', 8), (80 + 1, 'more80@x', 9) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_m (id, email, n) VALUES (3, 'hidden@x', 1) ON CONFLICT (id) DO UPDATE SET n = 30 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO live_items (id, email, n) VALUES (3, 'hidden@x', 1) ON CONFLICT (id) DO UPDATE SET n = 30 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_m (id, email, n) VALUES (4, 'd@x', 1) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n WHERE live_items_on_m.n > 100 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO live_items (id, email, n) VALUES (4, 'd@x', 1) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n WHERE live_items.n > 100 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_m AS v (id, email, n) VALUES (5, 'e@x', 1) ON CONFLICT (id) DO UPDATE SET email = 'E@x', n = v.n * 2 RETURNING email, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO live_items AS v (id, email, n) VALUES (5, 'e@x', 1) ON CONFLICT (id) DO UPDATE SET email = 'E@x', n = v.n * 2 RETURNING email, n;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_m (id, email, n) VALUES (6, 'f@x', 1) ON CONFLICT ON CONSTRAINT items_on_m_pkey DO UPDATE SET n = 60;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO live_items (id, email, n) VALUES (6, 'f@x', 1) ON CONFLICT ON CONSTRAINT items_pkey DO UPDATE SET n = 60;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_m (id, email, n) VALUES (6, 'a@x', 1) ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO live_items (id, email, n) VALUES (6, 'a@x', 1) ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_m (id, email, n) VALUES (4, 'd@x', -9) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO checked_items (id, email, n) VALUES (4, 'd@x', -9) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_m (id, email, n) VALUES (4, 'd@x', 44) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO checked_items (id, email, n) VALUES (4, 'd@x', 44) ON CONFLICT (id) DO UPDATE SET n = EXCLUDED.n RETURNING n;
\c
SET client_min_messages = warning;
INSERT INTO checked_items_on_m (id, email, n) VALUES (80 + 5, 'neg80@x', -1) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO checked_items (id, email, n) VALUES (80 + 5, 'neg80@x', -1) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO live_items_on_m (id, email) SELECT id + 100, 'copy' || id || '80@x' FROM live_items_on_m WHERE id <= 2 ON CONFLICT (id) DO UPDATE SET n = live_items_on_m.n + 1 RETURNING id, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO live_items (id, email) SELECT id + 100, 'copy' || id || '80@x' FROM live_items WHERE id <= 2 ON CONFLICT (id) DO UPDATE SET n = live_items.n + 1 RETURNING id, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
WITH w AS (INSERT INTO live_items_on_m (id, email, n) VALUES (1, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live_items_on_m.n + 1 RETURNING n) SELECT n FROM w;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
WITH w AS (INSERT INTO live_items (id, email, n) VALUES (1, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live_items.n + 1 RETURNING n) SELECT n FROM w;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_items AS SELECT coalesce(b.id, o.id) AS id FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM items_on_main WHERE id IN (SELECT id FROM moved_items);
INSERT INTO items_on_main SELECT * FROM items_on_m WHERE id IN (SELECT id FROM moved_items);
DELETE FROM items_on_m;
DELETE FROM items_on_base_of_m;
INSERT INTO items_on_m SELECT * FROM items_on_main;
INSERT INTO items_on_base_of_m SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_k b FULL JOIN items_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP VIEW live_items_on_main, live_items, live_items_on_f, live_items_on_g, checked_items_on_main, checked_items_on_f, checked_items_on_g, checked_items, live_items_on_k, checked_items_on_k, live_items_on_m, checked_items_on_m;
DROP TABLE items_on_main, items, items_on_f, items_on_base_of_f, items_on_g, items_on_base_of_g, items_on_k, items_on_base_of_k, items_on_m, items_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
