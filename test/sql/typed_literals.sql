\set VERBOSITY sqlstate
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TYPE mood AS ENUM ('sad', 'ok', 'happy');
CREATE DOMAIN small AS int CHECK (VALUE < 1000);
CREATE TABLE typed (id int PRIMARY KEY, during int4range, d date, n int, j jsonb, a int[], ok boolean, num numeric(6,2), u uuid, b bytea, e mood, c char(3), v varchar(5), s small, t text);
INSERT INTO typed SELECT g, int4range(g, g + 3), DATE '2026-01-01' + g, g, jsonb_build_object('k', g), ARRAY[g, g + 1], g % 2 = 0, g + 0.25, NULL, decode('00ff', 'hex'), 'ok', 'abc', 'v' || g, g, 'row ' || g FROM generate_series(1, 24) g;
CREATE TABLE typed_m (id int PRIMARY KEY, during int4range, d date, n int, j jsonb, a int[], ok boolean, num numeric(6,2), u uuid, b bytea, e mood, c char(3), v varchar(5), s small, t text);
INSERT INTO typed_m SELECT g, int4range(g, g + 3), DATE '2026-01-01' + g, g, jsonb_build_object('k', g), ARRAY[g, g + 1], g % 2 = 0, g + 0.25, NULL, decode('00ff', 'hex'), 'ok', 'abc', 'v' || g, g, 'row ' || g FROM generate_series(1, 24) g;
CREATE TABLE plain_f (id int PRIMARY KEY, during int4range, d date, n int, j jsonb, a int[], ok boolean, num numeric(6,2), u uuid, b bytea, e mood, c char(3), v varchar(5), s small, t text);
INSERT INTO plain_f SELECT g, int4range(g, g + 3), DATE '2026-01-01' + g, g, jsonb_build_object('k', g), ARRAY[g, g + 1], g % 2 = 0, g + 0.25, NULL, decode('00ff', 'hex'), 'ok', 'abc', 'v' || g, g, 'row ' || g FROM generate_series(1, 24) g;
CREATE TABLE plain_m (id int PRIMARY KEY, during int4range, d date, n int, j jsonb, a int[], ok boolean, num numeric(6,2), u uuid, b bytea, e mood, c char(3), v varchar(5), s small, t text);
INSERT INTO plain_m SELECT g, int4range(g, g + 3), DATE '2026-01-01' + g, g, jsonb_build_object('k', g), ARRAY[g, g + 1], g % 2 = 0, g + 0.25, NULL, decode('00ff', 'hex'), 'ok', 'abc', 'v' || g, g, 'row ' || g FROM generate_series(1, 24) g;
CREATE TABLE plain_start (id int PRIMARY KEY, during int4range, d date, n int, j jsonb, a int[], ok boolean, num numeric(6,2), u uuid, b bytea, e mood, c char(3), v varchar(5), s small, t text);
INSERT INTO plain_start SELECT g, int4range(g, g + 3), DATE '2026-01-01' + g, g, jsonb_build_object('k', g), ARRAY[g, g + 1], g % 2 = 0, g + 0.25, NULL, decode('00ff', 'hex'), 'ok', 'abc', 'v' || g, g, 'row ' || g FROM generate_series(1, 24) g;
SELECT rowbranch.enable('typed');
SELECT rowbranch.enable('typed_m');
SELECT rowbranch.create_branch('f');
\o
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET during = '[5,12)', d = '2027-02-03', num = '1.005' WHERE id = 1 RETURNING id, during, d, num;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET during = '[5,12)', d = '2027-02-03', num = '1.005' WHERE id = 1 RETURNING id, during, d, num;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 101, during = '[5,12)' WHERE id = 2 RETURNING id, during;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 101, during = '[5,12)' WHERE id = 2 RETURNING id, during;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 102, d = '2027-02-03' WHERE id = 3 RETURNING id, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 102, d = '2027-02-03' WHERE id = 3 RETURNING id, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 103, n = '7' WHERE id = 4 RETURNING id, n;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 103, n = '7' WHERE id = 4 RETURNING id, n;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 104, j = '{"a": [1, 2]}' WHERE id = 5 RETURNING id, j;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 104, j = '{"a": [1, 2]}' WHERE id = 5 RETURNING id, j;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 105, a = '{7,8,9}' WHERE id = 6 RETURNING id, a;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 105, a = '{7,8,9}' WHERE id = 6 RETURNING id, a;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 106, ok = 'yes' WHERE id = 7 RETURNING id, ok;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 106, ok = 'yes' WHERE id = 7 RETURNING id, ok;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 107, num = '1.005' WHERE id = 8 RETURNING id, num;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 107, num = '1.005' WHERE id = 8 RETURNING id, num;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 108, u = 'a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11' WHERE id = 9 RETURNING id, u;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 108, u = 'a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11' WHERE id = 9 RETURNING id, u;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 109, b = '\x0102' WHERE id = 10 RETURNING id, b;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 109, b = '\x0102' WHERE id = 10 RETURNING id, b;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 110, e = 'happy' WHERE id = 11 RETURNING id, e;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 110, e = 'happy' WHERE id = 11 RETURNING id, e;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 111, c = 'x', v = 'vw' WHERE id = 12 RETURNING id, c, v, length(c);
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 111, c = 'x', v = 'vw' WHERE id = 12 RETURNING id, c, v, length(c);
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 112, s = '5' WHERE id = 13 RETURNING id, s;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 112, s = '5' WHERE id = 13 RETURNING id, s;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 113, s = '5000' WHERE id = 14 RETURNING id, s;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 113, s = '5000' WHERE id = 14 RETURNING id, s;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 114, v = 'too long' WHERE id = 14 RETURNING id, v;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 114, v = 'too long' WHERE id = 14 RETURNING id, v;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 115, e = 'angry' WHERE id = 14 RETURNING id, e;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 115, e = 'angry' WHERE id = 14 RETURNING id, e;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 116, d = NULL, n = DEFAULT, t = 'plain text' WHERE id = 15 RETURNING id, d, n, t;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 116, d = NULL, n = DEFAULT, t = 'plain text' WHERE id = 15 RETURNING id, d, n, t;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET (id, during, d) = (117, '[1,2)', '2027-03-04') WHERE id = 16 RETURNING id, during, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET (id, during, d) = (117, '[1,2)', '2027-03-04') WHERE id = 16 RETURNING id, during, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = id + 200, d = '2027-05-05', num = '2.5' WHERE id IN (17, 18) RETURNING id, d, num \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = id + 200, d = '2027-05-05', num = '2.5' WHERE id IN (17, 18) RETURNING id, d, num \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f x SET id = w.new, during = '[8,9)', ok = 'f' FROM (VALUES (19, 119)) w(old, new) WHERE x.id = w.old RETURNING x.id, during, ok;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed x SET id = w.new, during = '[8,9)', ok = 'f' FROM (VALUES (19, 119)) w(old, new) WHERE x.id = w.old RETURNING x.id, during, ok;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
PREPARE move AS UPDATE plain_f SET id = $1, during = $2, d = $3 WHERE id = $4 RETURNING id, during, d;
EXECUTE move(120, '[3,4)', '2027-06-07', 20);
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
PREPARE move AS UPDATE typed SET id = $1, during = $2, d = $3 WHERE id = $4 RETURNING id, during, d;
EXECUTE move(120, '[3,4)', '2027-06-07', 20);
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 121, a[2] = '42' WHERE id = 21 RETURNING id, a;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 121, a[2] = '42' WHERE id = 21 RETURNING id, a;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 122, num = '12345.678' WHERE id = 22 RETURNING id, num;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 122, num = '12345.678' WHERE id = 22 RETURNING id, num;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_f SET id = 123, d = '2027-13-45' WHERE id = 22 RETURNING id, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE typed SET id = 123, d = '2027-13-45' WHERE id = 22 RETURNING id, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO plain_f (id, during, d, num, c) VALUES (300, '[1,5)', '2027-08-09', '3.14159', 'q') RETURNING id, during, d, num, c;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO typed (id, during, d, num, c) VALUES (300, '[1,5)', '2027-08-09', '3.14159', 'q') RETURNING id, during, d, num, c;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO plain_f (id, during, d) VALUES (300, '[2,6)', '2027-09-10') ON CONFLICT (id) DO UPDATE SET during = '[7,8)', d = '2027-10-11' RETURNING id, during, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO typed (id, during, d) VALUES (300, '[2,6)', '2027-09-10') ON CONFLICT (id) DO UPDATE SET during = '[7,8)', d = '2027-10-11' RETURNING id, during, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
DELETE FROM plain_f WHERE during = '[23,26)' RETURNING id;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM typed WHERE during = '[23,26)' RETURNING id;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM plain_f r ORDER BY id;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM typed r ORDER BY id;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET during = '[5,12)', d = '2027-02-03', num = '1.005' WHERE id = 1 RETURNING id, during, d, num;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET during = '[5,12)', d = '2027-02-03', num = '1.005' WHERE id = 1 RETURNING id, during, d, num;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 101, during = '[5,12)' WHERE id = 2 RETURNING id, during;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 101, during = '[5,12)' WHERE id = 2 RETURNING id, during;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 102, d = '2027-02-03' WHERE id = 3 RETURNING id, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 102, d = '2027-02-03' WHERE id = 3 RETURNING id, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 103, n = '7' WHERE id = 4 RETURNING id, n;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 103, n = '7' WHERE id = 4 RETURNING id, n;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 104, j = '{"a": [1, 2]}' WHERE id = 5 RETURNING id, j;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 104, j = '{"a": [1, 2]}' WHERE id = 5 RETURNING id, j;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 105, a = '{7,8,9}' WHERE id = 6 RETURNING id, a;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 105, a = '{7,8,9}' WHERE id = 6 RETURNING id, a;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 106, ok = 'yes' WHERE id = 7 RETURNING id, ok;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 106, ok = 'yes' WHERE id = 7 RETURNING id, ok;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 107, num = '1.005' WHERE id = 8 RETURNING id, num;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 107, num = '1.005' WHERE id = 8 RETURNING id, num;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 108, u = 'a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11' WHERE id = 9 RETURNING id, u;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 108, u = 'a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11' WHERE id = 9 RETURNING id, u;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 109, b = '\x0102' WHERE id = 10 RETURNING id, b;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 109, b = '\x0102' WHERE id = 10 RETURNING id, b;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 110, e = 'happy' WHERE id = 11 RETURNING id, e;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 110, e = 'happy' WHERE id = 11 RETURNING id, e;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 111, c = 'x', v = 'vw' WHERE id = 12 RETURNING id, c, v, length(c);
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 111, c = 'x', v = 'vw' WHERE id = 12 RETURNING id, c, v, length(c);
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 112, s = '5' WHERE id = 13 RETURNING id, s;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 112, s = '5' WHERE id = 13 RETURNING id, s;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 113, s = '5000' WHERE id = 14 RETURNING id, s;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 113, s = '5000' WHERE id = 14 RETURNING id, s;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 114, v = 'too long' WHERE id = 14 RETURNING id, v;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 114, v = 'too long' WHERE id = 14 RETURNING id, v;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 115, e = 'angry' WHERE id = 14 RETURNING id, e;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 115, e = 'angry' WHERE id = 14 RETURNING id, e;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 116, d = NULL, n = DEFAULT, t = 'plain text' WHERE id = 15 RETURNING id, d, n, t;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 116, d = NULL, n = DEFAULT, t = 'plain text' WHERE id = 15 RETURNING id, d, n, t;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET (id, during, d) = (117, '[1,2)', '2027-03-04') WHERE id = 16 RETURNING id, during, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET (id, during, d) = (117, '[1,2)', '2027-03-04') WHERE id = 16 RETURNING id, during, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = id + 200, d = '2027-05-05', num = '2.5' WHERE id IN (17, 18) RETURNING id, d, num \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = id + 200, d = '2027-05-05', num = '2.5' WHERE id IN (17, 18) RETURNING id, d, num \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m x SET id = w.new, during = '[8,9)', ok = 'f' FROM (VALUES (19, 119)) w(old, new) WHERE x.id = w.old RETURNING x.id, during, ok;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m x SET id = w.new, during = '[8,9)', ok = 'f' FROM (VALUES (19, 119)) w(old, new) WHERE x.id = w.old RETURNING x.id, during, ok;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
PREPARE move AS UPDATE plain_m SET id = $1, during = $2, d = $3 WHERE id = $4 RETURNING id, during, d;
EXECUTE move(120, '[3,4)', '2027-06-07', 20);
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
PREPARE move AS UPDATE typed_m SET id = $1, during = $2, d = $3 WHERE id = $4 RETURNING id, during, d;
EXECUTE move(120, '[3,4)', '2027-06-07', 20);
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 121, a[2] = '42' WHERE id = 21 RETURNING id, a;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 121, a[2] = '42' WHERE id = 21 RETURNING id, a;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 122, num = '12345.678' WHERE id = 22 RETURNING id, num;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 122, num = '12345.678' WHERE id = 22 RETURNING id, num;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE plain_m SET id = 123, d = '2027-13-45' WHERE id = 22 RETURNING id, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE typed_m SET id = 123, d = '2027-13-45' WHERE id = 22 RETURNING id, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO plain_m (id, during, d, num, c) VALUES (300, '[1,5)', '2027-08-09', '3.14159', 'q') RETURNING id, during, d, num, c;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO typed_m (id, during, d, num, c) VALUES (300, '[1,5)', '2027-08-09', '3.14159', 'q') RETURNING id, during, d, num, c;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO plain_m (id, during, d) VALUES (300, '[2,6)', '2027-09-10') ON CONFLICT (id) DO UPDATE SET during = '[7,8)', d = '2027-10-11' RETURNING id, during, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO typed_m (id, during, d) VALUES (300, '[2,6)', '2027-09-10') ON CONFLICT (id) DO UPDATE SET during = '[7,8)', d = '2027-10-11' RETURNING id, during, d;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
DELETE FROM plain_m WHERE during = '[23,26)' RETURNING id;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
DELETE FROM typed_m WHERE during = '[23,26)' RETURNING id;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM plain_m r ORDER BY id;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM typed_m r ORDER BY id;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM typed r ORDER BY id;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM plain_start r ORDER BY id;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'typed'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SELECT coalesce(cur.id, was.id), CASE WHEN was.id IS NULL THEN 'insert' WHEN cur.id IS NULL THEN 'delete' ELSE 'update' END FROM plain_f cur FULL JOIN plain_start was ON cur.id = was.id WHERE cur.id IS NULL OR was.id IS NULL OR to_jsonb(cur) IS DISTINCT FROM to_jsonb(was) ORDER BY 1;
\c
SET client_min_messages = warning;
DROP TABLE plain_f, plain_m, plain_start, typed, typed_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP TYPE mood, small;
