\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_enum_keys;
CREATE DATABASE rb_enum_keys;
\c rb_enum_keys :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE TYPE mark AS ENUM ('10', '20', '30', '40', '50', '60', '70');
CREATE FUNCTION mark_num(m mark) RETURNS int LANGUAGE sql IMMUTABLE AS 'SELECT (m::text)::int';
CREATE CAST (mark AS int) WITH FUNCTION mark_num(mark) AS IMPLICIT;
CREATE TYPE pair AS (a int, b int);
CREATE FUNCTION pair_num(p pair) RETURNS int LANGUAGE sql IMMUTABLE AS 'SELECT p.a * 10 + p.b';
CREATE CAST (pair AS int) WITH FUNCTION pair_num(pair) AS IMPLICIT;
CREATE TYPE tone AS ENUM ('a1', 'a2', 'b1', 'b2');
CREATE FUNCTION tone_num(t tone) RETURNS int LANGUAGE sql IMMUTABLE AS 'SELECT ascii(t::text)';
CREATE CAST (tone AS int) WITH FUNCTION tone_num(tone) AS IMPLICIT;
CREATE DOMAIN dtone AS tone;
CREATE TABLE shop (id mark PRIMARY KEY, u mark UNIQUE, note text) \;
        CREATE TABLE shop_kid (k int PRIMARY KEY, m mark REFERENCES shop (id)) \;
        CREATE TABLE shop_cas (k int PRIMARY KEY, m mark REFERENCES shop (id) ON DELETE CASCADE) \;
        CREATE TABLE shop_pair (id pair PRIMARY KEY, note text) \;
        CREATE TABLE shop_ex (id mark PRIMARY KEY, r int4range, m mark, s int4range, EXCLUDE USING gist (r WITH &&)) \;
        CREATE UNIQUE INDEX shop_ex_m ON shop_ex ((coalesce(m, '70'))) \;
        CREATE TABLE shop_dom (id dtone PRIMARY KEY, note text, alt dtone) \;
        CREATE UNIQUE INDEX shop_dom_alt ON shop_dom ((coalesce(alt, id))) \;
        INSERT INTO shop VALUES ('10', '10', 'a'), ('20', '20', 'b') \;
        INSERT INTO shop_pair VALUES ((1, 0), 'a'), ((2, 0), 'b') \;
        INSERT INTO shop_ex VALUES ('10', '[1,5)', '10'), ('20', '[5,9)', NULL) \;
        INSERT INTO shop_dom VALUES ('a1', 'a'), ('a2', 'c'), ('b1', 'b'), ('b2', 'd');
CREATE TABLE twin (id mark PRIMARY KEY, u mark UNIQUE, note text) \;
        CREATE TABLE twin_kid (k int PRIMARY KEY, m mark REFERENCES twin (id)) \;
        CREATE TABLE twin_cas (k int PRIMARY KEY, m mark REFERENCES twin (id) ON DELETE CASCADE) \;
        CREATE TABLE twin_pair (id pair PRIMARY KEY, note text) \;
        CREATE TABLE twin_ex (id mark PRIMARY KEY, r int4range, m mark, s int4range, EXCLUDE USING gist (r WITH &&)) \;
        CREATE UNIQUE INDEX twin_ex_m ON twin_ex ((coalesce(m, '70'))) \;
        CREATE TABLE twin_dom (id dtone PRIMARY KEY, note text, alt dtone) \;
        CREATE UNIQUE INDEX twin_dom_alt ON twin_dom ((coalesce(alt, id))) \;
        INSERT INTO twin VALUES ('10', '10', 'a'), ('20', '20', 'b') \;
        INSERT INTO twin_pair VALUES ((1, 0), 'a'), ((2, 0), 'b') \;
        INSERT INTO twin_ex VALUES ('10', '[1,5)', '10'), ('20', '[5,9)', NULL) \;
        INSERT INTO twin_dom VALUES ('a1', 'a'), ('a2', 'c'), ('b1', 'b'), ('b2', 'd');
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_kid');
SELECT rowbranch.enable('shop_cas');
SELECT rowbranch.enable('shop_pair');
SELECT rowbranch.enable('shop_ex');
SELECT rowbranch.enable('shop_dom');
SELECT rowbranch.create_branch('f');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SELECT 1 FROM twin a JOIN twin b ON a.id = b.id;
\c
SELECT 1 FROM twin_pair a JOIN twin_pair b ON a.id = b.id;
\c
CREATE TABLE twin_eq (m mark, EXCLUDE USING btree (m WITH =));
\c
INSERT INTO twin VALUES ('30', '30', 'c') RETURNING id, u;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop VALUES ('30', '30', 'c') RETURNING id, u;
\c
INSERT INTO twin VALUES ('40', '40', 'd') RETURNING id, u;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES ('40', '40', 'd') RETURNING id, u;
\c
INSERT INTO twin VALUES ('10', '60', 'dup');
\c
SET rowbranch.branch = 'main';
INSERT INTO shop VALUES ('10', '60', 'dup');
\c
INSERT INTO twin VALUES ('50', '20', 'dup');
\c
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES ('50', '20', 'dup');
\c
UPDATE twin SET u = '50' WHERE note = 'c' RETURNING id, u;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET u = '50' WHERE note = 'c' RETURNING id, u;
\c
UPDATE twin SET u = '10' WHERE note = 'c';
\c
SET rowbranch.branch = 'main';
UPDATE shop SET u = '10' WHERE note = 'c';
\c
UPDATE twin SET note = 'B' WHERE id = '20';
\c
SET rowbranch.branch = 'main';
UPDATE shop SET note = 'B' WHERE id = '20';
\c
INSERT INTO twin VALUES ('30', '60', 'x') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, u, note;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop VALUES ('30', '60', 'x') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, u, note;
\c
INSERT INTO twin VALUES ('60', '40', 'y') ON CONFLICT (u) DO UPDATE SET note = 'upf' RETURNING id, u, note;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES ('60', '40', 'y') ON CONFLICT (u) DO UPDATE SET note = 'upf' RETURNING id, u, note;
\c
INSERT INTO twin VALUES ('70', '50', 'z') ON CONFLICT DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop VALUES ('70', '50', 'z') ON CONFLICT DO NOTHING RETURNING id;
\c
SELECT id + 1, u + 1 FROM twin WHERE note = 'b';
\c
SET rowbranch.branch = 'f';
SELECT id + 1, u + 1 FROM shop WHERE note = 'b';
\c
UPDATE twin t SET note = 'j' FROM (VALUES ('up')) v(n) WHERE t.note = v.n RETURNING t.id, t.note;
\c
SET rowbranch.branch = 'main';
UPDATE shop t SET note = 'j' FROM (VALUES ('up')) v(n) WHERE t.note = v.n RETURNING t.id, t.note;
\c
UPDATE twin SET note = 'o' WHERE note = 'j' RETURNING old.note, new.note, old.id;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET note = 'o' WHERE note = 'j' RETURNING old.note, new.note, old.id;
\c
MERGE INTO twin t USING (VALUES ('o', 'mm')) v(n, m) ON t.note = v.n WHEN MATCHED THEN UPDATE SET note = v.m RETURNING t.id;
\c
SET rowbranch.branch = 'main';
MERGE INTO shop t USING (VALUES ('o', 'mm')) v(n, m) ON t.note = v.n WHEN MATCHED THEN UPDATE SET note = v.m RETURNING t.id;
\c
INSERT INTO twin_pair VALUES ((3, 0), 'c') RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_pair VALUES ((3, 0), 'c') RETURNING id;
\c
INSERT INTO twin_pair VALUES ((4, 0), 'd') RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_pair VALUES ((4, 0), 'd') RETURNING id;
\c
INSERT INTO twin_pair VALUES ((1, 0), 'dup');
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_pair VALUES ((1, 0), 'dup');
\c
INSERT INTO twin_pair VALUES ((2, 0), 'x') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, note;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_pair VALUES ((2, 0), 'x') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, note;
\c
UPDATE twin_pair SET id = (5, 0) WHERE note = 'a' RETURNING id;
\c
SET rowbranch.branch = 'main';
UPDATE shop_pair SET id = (5, 0) WHERE note = 'a' RETURNING id;
\c
DELETE FROM twin_pair USING (VALUES ('c')) v(n) WHERE twin_pair.note = v.n RETURNING twin_pair.id;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop_pair USING (VALUES ('c')) v(n) WHERE shop_pair.note = v.n RETURNING shop_pair.id;
\c
INSERT INTO twin_ex VALUES ('30', '[10,12)', '30') RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_ex VALUES ('30', '[10,12)', '30') RETURNING id;
\c
INSERT INTO twin_ex VALUES ('40', '[12,14)', '40', '[1,3)') RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_ex VALUES ('40', '[12,14)', '40', '[1,3)') RETURNING id;
\c
INSERT INTO twin_ex VALUES ('45', '[50,51)', '45', '[2,4)') RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_ex VALUES ('45', '[50,51)', '45', '[2,4)') RETURNING id;
\c
INSERT INTO twin_ex VALUES ('50', '[4,6)', '50');
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_ex VALUES ('50', '[4,6)', '50');
\c
INSERT INTO twin_ex VALUES ('50', '[13,15)', '50');
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_ex VALUES ('50', '[13,15)', '50');
\c
INSERT INTO twin_ex VALUES ('50', '[20,21)', '10');
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_ex VALUES ('50', '[20,21)', '10');
\c
INSERT INTO twin_ex VALUES ('50', '[20,21)', NULL);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_ex VALUES ('50', '[20,21)', NULL);
\c
INSERT INTO twin_ex VALUES ('60', '[30,31)', '40') ON CONFLICT ((coalesce(m, '70'))) DO UPDATE SET r = '[31,32)' RETURNING id, r;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_ex VALUES ('60', '[30,31)', '40') ON CONFLICT ((coalesce(m, '70'))) DO UPDATE SET r = '[31,32)' RETURNING id, r;
\c
INSERT INTO twin_ex VALUES ('60', '[30,31)', '10') ON CONFLICT ((coalesce(m, '70'))) DO UPDATE SET r = excluded.r RETURNING id, r;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_ex VALUES ('60', '[30,31)', '10') ON CONFLICT ((coalesce(m, '70'))) DO UPDATE SET r = excluded.r RETURNING id, r;
\c
INSERT INTO twin_ex VALUES ('70', '[31,33)', '60') ON CONFLICT DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_ex VALUES ('70', '[31,33)', '60') ON CONFLICT DO NOTHING RETURNING id;
\c
INSERT INTO twin_ex VALUES ('70', '[40,41)', '60') ON CONFLICT DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_ex VALUES ('70', '[40,41)', '60') ON CONFLICT DO NOTHING RETURNING id;
\c
ALTER TABLE twin_ex ADD CONSTRAINT twin_ex_s EXCLUDE USING gist (s WITH &&);
\c
SET rowbranch.branch = 'main';
ALTER TABLE shop_ex ADD CONSTRAINT shop_ex_s EXCLUDE USING gist (s WITH &&);
\c
INSERT INTO twin_dom VALUES ('a1', 'dup');
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_dom VALUES ('a1', 'dup');
\c
INSERT INTO twin_dom VALUES ('a1', 'y') ON CONFLICT (id) DO UPDATE SET note = 'upf' RETURNING id, note;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_dom VALUES ('a1', 'y') ON CONFLICT (id) DO UPDATE SET note = 'upf' RETURNING id, note;
\c
UPDATE twin_dom t SET note = 'j' FROM (VALUES ('upf')) v(n) WHERE t.note = v.n RETURNING t.id, t.note;
\c
SET rowbranch.branch = 'f';
UPDATE shop_dom t SET note = 'j' FROM (VALUES ('upf')) v(n) WHERE t.note = v.n RETURNING t.id, t.note;
\c
UPDATE twin_dom SET note = 'o' WHERE note = 'c' RETURNING old.note, new.note, old.id;
\c
SET rowbranch.branch = 'f';
UPDATE shop_dom SET note = 'o' WHERE note = 'c' RETURNING old.note, new.note, old.id;
\c
MERGE INTO twin_dom t USING (VALUES ('o', 'mm')) v(n, m) ON t.note = v.n WHEN MATCHED THEN UPDATE SET note = v.m RETURNING t.id;
\c
SET rowbranch.branch = 'f';
MERGE INTO shop_dom t USING (VALUES ('o', 'mm')) v(n, m) ON t.note = v.n WHEN MATCHED THEN UPDATE SET note = v.m RETURNING t.id;
\c
INSERT INTO twin_dom VALUES ('a2', 'w') ON CONFLICT ((coalesce(alt, id))) DO UPDATE SET note = 'ex' RETURNING id, note;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop_dom VALUES ('a2', 'w') ON CONFLICT ((coalesce(alt, id))) DO UPDATE SET note = 'ex' RETURNING id, note;
\c
INSERT INTO twin_dom VALUES ('b1', 'w') ON CONFLICT ((coalesce(alt, id))) DO UPDATE SET note = 'exm' RETURNING id, note;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_dom VALUES ('b1', 'w') ON CONFLICT ((coalesce(alt, id))) DO UPDATE SET note = 'exm' RETURNING id, note;
\c
INSERT INTO twin_dom VALUES ('b2', 'x') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, note;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop_dom VALUES ('b2', 'x') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, note;
\c
UPDATE twin_dom t SET note = 'jm' FROM (VALUES ('up')) v(n) WHERE t.note = v.n RETURNING t.id, t.note;
\c
SET rowbranch.branch = 'main';
UPDATE shop_dom t SET note = 'jm' FROM (VALUES ('up')) v(n) WHERE t.note = v.n RETURNING t.id, t.note;
\c
UPDATE twin_dom SET note = 'om' WHERE note = 'jm' RETURNING old.note, new.note, old.id;
\c
SET rowbranch.branch = 'main';
UPDATE shop_dom SET note = 'om' WHERE note = 'jm' RETURNING old.note, new.note, old.id;
\c
SELECT note FROM twin_dom WHERE id = 'b1' ORDER BY note;
\c
SET rowbranch.branch = 'main';
SELECT note FROM shop_dom WHERE id = 'b1' ORDER BY note;
\c
SET rowbranch.branch = 'f';
CREATE FUNCTION pg_temp.rowbranch_lines(q text) RETURNS int LANGUAGE plpgsql AS $$ DECLARE l text; n int := 0; BEGIN FOR l IN EXECUTE 'EXPLAIN (COSTS OFF) ' || q LOOP IF l LIKE '%rowbranch.%' THEN n := n + 1; END IF; END LOOP; RETURN n; END $$;
SELECT pg_temp.rowbranch_lines('SELECT * FROM shop') + pg_temp.rowbranch_lines('SELECT * FROM shop_pair') AS rowbranch_lines;
\c
SELECT rowbranch.merge('f');
\c
SELECT string_agg(to_jsonb(r)::text, ' ' ORDER BY to_jsonb(r)::text) FROM shop r;
\c
SELECT string_agg(to_jsonb(r)::text, ' ' ORDER BY to_jsonb(r)::text) FROM twin r;
\c
SELECT string_agg(to_jsonb(r)::text, ' ' ORDER BY to_jsonb(r)::text) FROM shop_pair r;
\c
SELECT string_agg(to_jsonb(r)::text, ' ' ORDER BY to_jsonb(r)::text) FROM twin_pair r;
\c
SELECT string_agg(to_jsonb(r)::text, ' ' ORDER BY to_jsonb(r)::text) FROM shop_ex r;
\c
SELECT string_agg(to_jsonb(r)::text, ' ' ORDER BY to_jsonb(r)::text) FROM twin_ex r;
\c
SELECT string_agg(to_jsonb(r)::text, ' ' ORDER BY to_jsonb(r)::text) FROM shop_dom r;
\c
SELECT string_agg(to_jsonb(r)::text, ' ' ORDER BY to_jsonb(r)::text) FROM twin_dom r;
\c
INSERT INTO twin_kid VALUES (1, '10');
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g');
SET rowbranch.branch = 'g';
INSERT INTO shop VALUES ('70', '70', 'g');
\o
\c
INSERT INTO shop_kid VALUES (1, '10') RETURNING k;
\c
INSERT INTO shop_kid VALUES (2, '70') RETURNING k;
\c
SET rowbranch.branch = 'g';
INSERT INTO shop_kid VALUES (3, '70') RETURNING k;
\c
DELETE FROM shop WHERE note = 'a';
\c
UPDATE shop SET id = '60' WHERE note = 'a';
\c
INSERT INTO shop_cas VALUES (1, '20'), (2, '40') RETURNING k \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
DELETE FROM shop WHERE note = 'b' RETURNING id;
\c
SELECT string_agg(k || ':' || m, ' ' ORDER BY k) FROM shop_cas;
\c
SELECT rowbranch.merge('g');
\c
SELECT string_agg(k || ':' || m, ' ' ORDER BY k) FROM shop_kid;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_enum_keys;
