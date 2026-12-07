setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE tu_shop_p (pid int PRIMARY KEY);
  INSERT INTO tu_shop_p VALUES (1), (2);
  CREATE TABLE tu_shop (id int PRIMARY KEY, code int, tag text UNIQUE, pid int REFERENCES tu_shop_p);
  INSERT INTO tu_shop VALUES (1, 10, 'm1', 1), (2, 20, 'm2', 1), (3, 30, 'm3', 2), (4, 40, 'm4', 2), (5, 50, 'm5', 2);
  CREATE TABLE tu_shop_c (cid int PRIMARY KEY, ref int REFERENCES tu_shop);
  INSERT INTO tu_shop_c VALUES (1, 4);
  CREATE TABLE tu_f_p (pid int PRIMARY KEY);
  INSERT INTO tu_f_p VALUES (1), (2);
  CREATE TABLE tu_f (id int PRIMARY KEY, code int, tag text UNIQUE, pid int REFERENCES tu_f_p);
  INSERT INTO tu_f VALUES (1, 10, 'm1', 1), (2, 20, 'm2', 1), (3, 30, 'm3', 2), (4, 40, 'm4', 2), (5, 50, 'm5', 2);
  CREATE TABLE tu_f_c (cid int PRIMARY KEY, ref int REFERENCES tu_f);
  INSERT INTO tu_f_c VALUES (1, 4);
  SELECT rowbranch.enable('tu_shop_p');
  SELECT rowbranch.enable('tu_shop');
  SELECT rowbranch.enable('tu_shop_c');
  SELECT rowbranch.create_branch('f');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE tu_shop_c, tu_shop, tu_shop_p, tu_f_c, tu_f, tu_f_p;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session shop_hold
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step sh_update { BEGIN; UPDATE tu_shop SET code = code + 1 WHERE id = 4; }
step sh_commit { COMMIT; }

session shop
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step s_upsert { WITH a AS (INSERT INTO tu_shop VALUES (1130, 130, 'w1', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (4, 0, 'x', 2) ON CONFLICT (id) DO UPDATE SET code = tu_shop.code + 10 RETURNING id) SELECT (SELECT count(*) FROM a) AS a, (SELECT count(*) FROM b) AS b; }
step s_same { SELECT (SELECT string_agg(id || ':' || code, ',' ORDER BY id) FROM tu_shop WHERE id IN (4, 1130)) AS on_f, (SELECT string_agg(id || ':' || code, ',' ORDER BY id) FROM tu_f WHERE id IN (4, 1130)) AS plain; }

session plain_hold
setup { SET client_min_messages = warning; }
step ph_update { BEGIN; UPDATE tu_f SET code = code + 1 WHERE id = 4; }
step ph_commit { COMMIT; }

session plain
setup { SET client_min_messages = warning; }
step p_upsert { WITH a AS (INSERT INTO tu_f VALUES (1130, 130, 'w1', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_f VALUES (4, 0, 'x', 2) ON CONFLICT (id) DO UPDATE SET code = tu_f.code + 10 RETURNING id) SELECT (SELECT count(*) FROM a) AS a, (SELECT count(*) FROM b) AS b; }

permutation sh_update s_upsert sh_commit ph_update p_upsert ph_commit s_same
