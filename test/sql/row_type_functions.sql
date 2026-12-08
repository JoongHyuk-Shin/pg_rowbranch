\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO shop VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
CREATE FUNCTION shop_all() RETURNS SETOF shop LANGUAGE plpgsql AS $$ BEGIN RETURN QUERY SELECT * FROM shop ORDER BY id; END $$;
CREATE FUNCTION shop_one(k int) RETURNS shop LANGUAGE sql AS $$ SELECT * FROM shop WHERE id = k $$;
CREATE FUNCTION shop_label(r shop) RETURNS text LANGUAGE sql AS $$ SELECT r.id::text || ':' || r.note $$;
CREATE FUNCTION shop_bump(r shop) RETURNS shop LANGUAGE plpgsql AS $$ BEGIN r.code := r.code + 1; RETURN r; END $$;
CREATE FUNCTION shop_total() RETURNS bigint LANGUAGE plpgsql AS $$ DECLARE r shop%ROWTYPE; total bigint := 0; BEGIN FOR r IN SELECT * FROM shop LOOP total := total + r.code; END LOOP; RETURN total; END $$;
CREATE TABLE twin (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO twin VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
CREATE FUNCTION twin_all() RETURNS SETOF twin LANGUAGE plpgsql AS $$ BEGIN RETURN QUERY SELECT * FROM twin ORDER BY id; END $$;
CREATE FUNCTION twin_one(k int) RETURNS twin LANGUAGE sql AS $$ SELECT * FROM twin WHERE id = k $$;
CREATE FUNCTION twin_label(r twin) RETURNS text LANGUAGE sql AS $$ SELECT r.id::text || ':' || r.note $$;
CREATE FUNCTION twin_bump(r twin) RETURNS twin LANGUAGE plpgsql AS $$ BEGIN r.code := r.code + 1; RETURN r; END $$;
CREATE FUNCTION twin_total() RETURNS bigint LANGUAGE plpgsql AS $$ DECLARE r twin%ROWTYPE; total bigint := 0; BEGIN FOR r IN SELECT * FROM twin LOOP total := total + r.code; END LOOP; RETURN total; END $$;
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
SELECT id, code, note FROM twin_all() \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT id, code, note FROM shop_all() \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT twin_total();
\c
SET client_min_messages = warning;
SELECT shop_total();
\c
SET client_min_messages = warning;
SELECT count(*) FROM twin_all() x JOIN twin y USING (id);
\c
SET client_min_messages = warning;
SELECT count(*) FROM shop_all() x JOIN shop y USING (id);
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1004, 10040, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (1004, 10040, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, note FROM twin_all() WHERE id IN (1, 1004) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, note FROM shop_all() WHERE id IN (1, 1004) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT x.id, x.note FROM twin_one(2) x;
\c
SET client_min_messages = warning;
SELECT x.id, x.note FROM shop_one(2) x;
\c
SET client_min_messages = warning;
SELECT twin_label(s) FROM twin s WHERE s.id <= 3 ORDER BY s.id;
\c
SET client_min_messages = warning;
SELECT shop_label(s) FROM shop s WHERE s.id <= 3 ORDER BY s.id;
\c
SET client_min_messages = warning;
SELECT twin_label(s) FROM twin s WHERE s.id IN (3, 1004) ORDER BY s.id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_label(s) FROM shop s WHERE s.id IN (3, 1004) ORDER BY s.id;
\c
SET client_min_messages = warning;
SELECT (q.b).code FROM (SELECT twin_bump(s) AS b FROM twin s WHERE s.id = 1) q;
\c
SET client_min_messages = warning;
SELECT (q.b).code FROM (SELECT shop_bump(s) AS b FROM shop s WHERE s.id = 1) q;
\c
SET client_min_messages = warning;
INSERT INTO twin SELECT 5, 50, note FROM twin_all() WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop SELECT 5, 50, note FROM shop_all() WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
CREATE FUNCTION twin_late() RETURNS SETOF twin LANGUAGE sql AS $$ SELECT * FROM twin ORDER BY id $$;
\c
SET client_min_messages = warning;
CREATE FUNCTION shop_late() RETURNS SETOF shop LANGUAGE sql AS $$ SELECT * FROM shop ORDER BY id $$;
\c
SET client_min_messages = warning;
SELECT count(*) FROM twin_late() WHERE id <= 5;
\c
SET client_min_messages = warning;
SELECT count(*) FROM shop_late() WHERE id <= 5;
\c
SET client_min_messages = warning;
SELECT twin_label(l) FROM twin_late() l WHERE l.id = 2;
\c
SET client_min_messages = warning;
SELECT shop_label(l) FROM shop_late() l WHERE l.id = 2;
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
DROP FUNCTION shop_all(), shop_one(integer), shop_label(shop), shop_bump(shop), shop_total(), twin_all(), twin_one(integer), twin_label(twin), twin_bump(twin), twin_total(), twin_late(), shop_late();
DROP TABLE twin, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
