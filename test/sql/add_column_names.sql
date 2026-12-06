\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE depot (id int PRIMARY KEY, sku text NOT NULL, qty int);
INSERT INTO depot VALUES (1, 'a', 1), (2, 'b', 2);
CREATE TABLE depot_m (id int PRIMARY KEY, sku text NOT NULL, qty int);
INSERT INTO depot_m VALUES (1, 'a', 1), (2, 'b', 2);
CREATE TABLE depot_f_plain (id int PRIMARY KEY, sku text NOT NULL, qty int);
INSERT INTO depot_f_plain VALUES (1, 'a', 1), (2, 'b', 2);
CREATE TABLE depot_m_plain (id int PRIMARY KEY, sku text NOT NULL, qty int);
INSERT INTO depot_m_plain VALUES (1, 'a', 1), (2, 'b', 2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('depot');
SELECT rowbranch.enable('depot_m');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain ADD COLUMN later int CHECK (later > 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot ADD COLUMN later int CHECK (later > 0);
\c
SET client_min_messages = warning;
INSERT INTO depot_f_plain (id, sku, later) VALUES (9, 'z', -1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO depot (id, sku, later) VALUES (9, 'z', -1);
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain DROP CONSTRAINT depot_f_plain_later_check;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot DROP CONSTRAINT depot_later_check;
\c
SET client_min_messages = warning;
INSERT INTO depot_f_plain (id, sku, later) VALUES (9, 'z', -1) RETURNING id, later;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO depot (id, sku, later) VALUES (9, 'z', -1) RETURNING id, later;
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain ADD COLUMN lo int CHECK (lo > 0) CHECK (lo < 10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot ADD COLUMN lo int CHECK (lo > 0) CHECK (lo < 10);
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain DROP CONSTRAINT depot_f_plain_lo_check1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot DROP CONSTRAINT depot_lo_check1;
\c
SET client_min_messages = warning;
INSERT INTO depot_f_plain (id, sku, lo) VALUES (10, 'y', 50) RETURNING id, lo;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO depot (id, sku, lo) VALUES (10, 'y', 50) RETURNING id, lo;
\c
SET client_min_messages = warning;
INSERT INTO depot_f_plain (id, sku, lo) VALUES (11, 'x', 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO depot (id, sku, lo) VALUES (11, 'x', 0);
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain ADD COLUMN IF NOT EXISTS lo int CHECK (lo > 5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot ADD COLUMN IF NOT EXISTS lo int CHECK (lo > 5);
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain ADD CONSTRAINT depot_f_plain_lo_check1 CHECK (lo < 100);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot ADD CONSTRAINT depot_lo_check1 CHECK (lo < 100);
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain ADD CONSTRAINT depot_f_plain_lo_check CHECK (lo < 100);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot ADD CONSTRAINT depot_lo_check CHECK (lo < 100);
\c
SET client_min_messages = warning;
INSERT INTO depot_f_plain (id, sku, lo) VALUES (12, 'w', 200);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO depot (id, sku, lo) VALUES (12, 'w', 200);
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain ADD COLUMN a1 int CHECK (a1 > 0), ADD COLUMN a2 int DEFAULT 3 CHECK (a2 > 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot ADD COLUMN a1 int CHECK (a1 > 0), ADD COLUMN a2 int DEFAULT 3 CHECK (a2 > 0);
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain DROP CONSTRAINT depot_f_plain_a1_check, DROP CONSTRAINT depot_f_plain_a2_check;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot DROP CONSTRAINT depot_a1_check, DROP CONSTRAINT depot_a2_check;
\c
SET client_min_messages = warning;
INSERT INTO depot_f_plain (id, sku, a1, a2) VALUES (13, 'v', -1, -1) RETURNING id, a1, a2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO depot (id, sku, a1, a2) VALUES (13, 'v', -1, -1) RETURNING id, a1, a2;
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain ADD COLUMN named int CONSTRAINT depot_f_plain_positive CHECK (named > 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot ADD COLUMN named int CONSTRAINT depot_positive CHECK (named > 0);
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain DROP CONSTRAINT depot_f_plain_positive;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot DROP CONSTRAINT depot_positive;
\c
SET client_min_messages = warning;
CREATE TABLE depot_f_plain_kid (id int PRIMARY KEY);
INSERT INTO depot_f_plain_kid VALUES (1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
CREATE TABLE depot_kid (id int PRIMARY KEY);
INSERT INTO depot_kid VALUES (1);
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain_kid ADD COLUMN bad int DEFAULT 999 REFERENCES depot_f_plain;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot_kid ADD COLUMN bad int DEFAULT 999 REFERENCES depot;
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain_kid ADD COLUMN parent int DEFAULT 1 REFERENCES depot_f_plain;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot_kid ADD COLUMN parent int DEFAULT 1 REFERENCES depot;
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain_kid ADD COLUMN other int REFERENCES depot_f_plain (id);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot_kid ADD COLUMN other int REFERENCES depot (id);
\c
SET client_min_messages = warning;
INSERT INTO depot_f_plain_kid VALUES (2, 2, 2) RETURNING *;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO depot_kid VALUES (2, 2, 2) RETURNING *;
\c
SET client_min_messages = warning;
INSERT INTO depot_f_plain_kid VALUES (3, 777, NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO depot_kid VALUES (3, 777, NULL);
\c
SET client_min_messages = warning;
INSERT INTO depot_f_plain_kid VALUES (4, 2, 777);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO depot_kid VALUES (4, 2, 777);
\c
SET client_min_messages = warning;
DELETE FROM depot_f_plain WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM depot WHERE id = 1;
\c
SET client_min_messages = warning;
DELETE FROM depot_f_plain WHERE id = 9 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM depot WHERE id = 9 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO depot_f_plain_kid VALUES (5, 9, NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO depot_kid VALUES (5, 9, NULL);
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain_kid DROP CONSTRAINT depot_f_plain_kid_parent_fkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot_kid DROP CONSTRAINT depot_kid_parent_fkey;
\c
SET client_min_messages = warning;
DELETE FROM depot_f_plain WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM depot WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM depot_f_plain WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM depot WHERE id = 2;
\c
SET client_min_messages = warning;
ALTER TABLE depot_f_plain_kid DROP CONSTRAINT depot_f_plain_kid_other_fkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE depot_kid DROP CONSTRAINT depot_kid_other_fkey;
\c
SET client_min_messages = warning;
DELETE FROM depot_f_plain WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM depot WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, sku, qty, later, lo, a1, a2, named FROM depot_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, sku, qty, later, lo, a1, a2, named FROM depot ORDER BY id;
\c
SET client_min_messages = warning;
SELECT * FROM depot_f_plain_kid ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT * FROM depot_kid ORDER BY id;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain ADD COLUMN later int CHECK (later > 0);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m ADD COLUMN later int CHECK (later > 0);
\c
SET client_min_messages = warning;
INSERT INTO depot_m_plain (id, sku, later) VALUES (9, 'z', -1);
\c
SET client_min_messages = warning;
INSERT INTO depot_m (id, sku, later) VALUES (9, 'z', -1);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain DROP CONSTRAINT depot_m_plain_later_check;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m DROP CONSTRAINT depot_m_later_check;
\c
SET client_min_messages = warning;
INSERT INTO depot_m_plain (id, sku, later) VALUES (9, 'z', -1) RETURNING id, later;
\c
SET client_min_messages = warning;
INSERT INTO depot_m (id, sku, later) VALUES (9, 'z', -1) RETURNING id, later;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain ADD COLUMN lo int CHECK (lo > 0) CHECK (lo < 10);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m ADD COLUMN lo int CHECK (lo > 0) CHECK (lo < 10);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain DROP CONSTRAINT depot_m_plain_lo_check1;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m DROP CONSTRAINT depot_m_lo_check1;
\c
SET client_min_messages = warning;
INSERT INTO depot_m_plain (id, sku, lo) VALUES (10, 'y', 50) RETURNING id, lo;
\c
SET client_min_messages = warning;
INSERT INTO depot_m (id, sku, lo) VALUES (10, 'y', 50) RETURNING id, lo;
\c
SET client_min_messages = warning;
INSERT INTO depot_m_plain (id, sku, lo) VALUES (11, 'x', 0);
\c
SET client_min_messages = warning;
INSERT INTO depot_m (id, sku, lo) VALUES (11, 'x', 0);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain ADD COLUMN IF NOT EXISTS lo int CHECK (lo > 5);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m ADD COLUMN IF NOT EXISTS lo int CHECK (lo > 5);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain ADD CONSTRAINT depot_m_plain_lo_check1 CHECK (lo < 100);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m ADD CONSTRAINT depot_m_lo_check1 CHECK (lo < 100);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain ADD CONSTRAINT depot_m_plain_lo_check CHECK (lo < 100);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m ADD CONSTRAINT depot_m_lo_check CHECK (lo < 100);
\c
SET client_min_messages = warning;
INSERT INTO depot_m_plain (id, sku, lo) VALUES (12, 'w', 200);
\c
SET client_min_messages = warning;
INSERT INTO depot_m (id, sku, lo) VALUES (12, 'w', 200);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain ADD COLUMN a1 int CHECK (a1 > 0), ADD COLUMN a2 int DEFAULT 3 CHECK (a2 > 0);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m ADD COLUMN a1 int CHECK (a1 > 0), ADD COLUMN a2 int DEFAULT 3 CHECK (a2 > 0);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain DROP CONSTRAINT depot_m_plain_a1_check, DROP CONSTRAINT depot_m_plain_a2_check;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m DROP CONSTRAINT depot_m_a1_check, DROP CONSTRAINT depot_m_a2_check;
\c
SET client_min_messages = warning;
INSERT INTO depot_m_plain (id, sku, a1, a2) VALUES (13, 'v', -1, -1) RETURNING id, a1, a2;
\c
SET client_min_messages = warning;
INSERT INTO depot_m (id, sku, a1, a2) VALUES (13, 'v', -1, -1) RETURNING id, a1, a2;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain ADD COLUMN named int CONSTRAINT depot_m_plain_positive CHECK (named > 0);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m ADD COLUMN named int CONSTRAINT depot_m_positive CHECK (named > 0);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain DROP CONSTRAINT depot_m_plain_positive;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m DROP CONSTRAINT depot_m_positive;
\c
SET client_min_messages = warning;
CREATE TABLE depot_m_plain_kid (id int PRIMARY KEY);
INSERT INTO depot_m_plain_kid VALUES (1);
\c
SET client_min_messages = warning;
CREATE TABLE depot_m_kid (id int PRIMARY KEY);
INSERT INTO depot_m_kid VALUES (1);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain_kid ADD COLUMN bad int DEFAULT 999 REFERENCES depot_m_plain;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_kid ADD COLUMN bad int DEFAULT 999 REFERENCES depot_m;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain_kid ADD COLUMN parent int DEFAULT 1 REFERENCES depot_m_plain;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_kid ADD COLUMN parent int DEFAULT 1 REFERENCES depot_m;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain_kid ADD COLUMN other int REFERENCES depot_m_plain (id);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_kid ADD COLUMN other int REFERENCES depot_m (id);
\c
SET client_min_messages = warning;
INSERT INTO depot_m_plain_kid VALUES (2, 2, 2) RETURNING *;
\c
SET client_min_messages = warning;
INSERT INTO depot_m_kid VALUES (2, 2, 2) RETURNING *;
\c
SET client_min_messages = warning;
INSERT INTO depot_m_plain_kid VALUES (3, 777, NULL);
\c
SET client_min_messages = warning;
INSERT INTO depot_m_kid VALUES (3, 777, NULL);
\c
SET client_min_messages = warning;
INSERT INTO depot_m_plain_kid VALUES (4, 2, 777);
\c
SET client_min_messages = warning;
INSERT INTO depot_m_kid VALUES (4, 2, 777);
\c
SET client_min_messages = warning;
DELETE FROM depot_m_plain WHERE id = 1;
\c
SET client_min_messages = warning;
DELETE FROM depot_m WHERE id = 1;
\c
SET client_min_messages = warning;
DELETE FROM depot_m_plain WHERE id = 9 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM depot_m WHERE id = 9 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO depot_m_plain_kid VALUES (5, 9, NULL);
\c
SET client_min_messages = warning;
INSERT INTO depot_m_kid VALUES (5, 9, NULL);
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain_kid DROP CONSTRAINT depot_m_plain_kid_parent_fkey;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_kid DROP CONSTRAINT depot_m_kid_parent_fkey;
\c
SET client_min_messages = warning;
DELETE FROM depot_m_plain WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM depot_m WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM depot_m_plain WHERE id = 2;
\c
SET client_min_messages = warning;
DELETE FROM depot_m WHERE id = 2;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_plain_kid DROP CONSTRAINT depot_m_plain_kid_other_fkey;
\c
SET client_min_messages = warning;
ALTER TABLE depot_m_kid DROP CONSTRAINT depot_m_kid_other_fkey;
\c
SET client_min_messages = warning;
DELETE FROM depot_m_plain WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM depot_m WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, sku, qty, later, lo, a1, a2, named FROM depot_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, sku, qty, later, lo, a1, a2, named FROM depot_m ORDER BY id;
\c
SET client_min_messages = warning;
SELECT * FROM depot_m_plain_kid ORDER BY id;
\c
SET client_min_messages = warning;
SELECT * FROM depot_m_kid ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE depot_f_plain, depot_m_plain, depot, depot_m, depot_f_plain_kid, depot_kid, depot_m_plain_kid, depot_m_kid;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
