setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 30) g;
  CREATE TABLE p_main AS SELECT * FROM items;
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f', 'main');
  CREATE TABLE p_f AS SELECT * FROM p_main;
  SET rowbranch.branch = 'f';
  BEGIN; UPDATE items SET val = 'f' WHERE id <= 6; DELETE FROM items WHERE id IN (7, 8); INSERT INTO items VALUES (101, 'f101'); COMMIT;
  RESET rowbranch.branch;
  BEGIN; UPDATE p_f SET val = 'f' WHERE id <= 6; DELETE FROM p_f WHERE id IN (7, 8); INSERT INTO p_f VALUES (101, 'f101'); COMMIT;
  SET rowbranch.branch = 'main';
  BEGIN; UPDATE items SET val = 'm-late' WHERE id = 9; DELETE FROM items WHERE id = 10; COMMIT;
  RESET rowbranch.branch;
  BEGIN; UPDATE p_main SET val = 'm-late' WHERE id = 9; DELETE FROM p_main WHERE id = 10; COMMIT;
  SELECT rowbranch.create_branch('g', 'f');
  CREATE TABLE p_g AS SELECT * FROM p_f;
  SET rowbranch.branch = 'g';
  BEGIN; UPDATE items SET val = 'g' WHERE id IN (2, 11); DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (7, 'g7'); COMMIT;
  RESET rowbranch.branch;
  BEGIN; UPDATE p_g SET val = 'g' WHERE id IN (2, 11); DELETE FROM p_g WHERE id = 3; INSERT INTO p_g VALUES (7, 'g7'); COMMIT;
  SET rowbranch.branch = 'f';
  BEGIN; UPDATE items SET val = 'f-late' WHERE id = 4; INSERT INTO items VALUES (102, 'f102'); DELETE FROM items WHERE id = 12; COMMIT;
  RESET rowbranch.branch;
  BEGIN; UPDATE p_f SET val = 'f-late' WHERE id = 4; INSERT INTO p_f VALUES (102, 'f102'); DELETE FROM p_f WHERE id = 12; COMMIT;
  SELECT rowbranch.create_branch('h', 'g');
  CREATE TABLE p_h AS SELECT * FROM p_g;
  SET rowbranch.branch = 'h';
  BEGIN; UPDATE items SET val = 'h' WHERE id = 13; DELETE FROM items WHERE id = 101; COMMIT;
  RESET rowbranch.branch;
  BEGIN; UPDATE p_h SET val = 'h' WHERE id = 13; DELETE FROM p_h WHERE id = 101; COMMIT;
  SET rowbranch.branch = 'g';
  BEGIN; UPDATE items SET val = 'g-late' WHERE id IN (5, 14); COMMIT;
  RESET rowbranch.branch;
  BEGIN; UPDATE p_g SET val = 'g-late' WHERE id IN (5, 14); COMMIT;
  SELECT rowbranch.create_branch('i', 'h');
  CREATE TABLE p_i AS SELECT * FROM p_h;
  SET rowbranch.branch = 'i';
  BEGIN; UPDATE items SET val = 'i' WHERE id = 15; INSERT INTO items VALUES (8, 'i8'); COMMIT;
  RESET rowbranch.branch;
  BEGIN; UPDATE p_i SET val = 'i' WHERE id = 15; INSERT INTO p_i VALUES (8, 'i8'); COMMIT;
  SET rowbranch.branch = 'h';
  BEGIN; UPDATE items SET val = 'h-late' WHERE id = 16; DELETE FROM items WHERE id = 17; COMMIT;
  RESET rowbranch.branch;
  BEGIN; UPDATE p_h SET val = 'h-late' WHERE id = 16; DELETE FROM p_h WHERE id = 17; COMMIT;
  SELECT rowbranch.create_branch('j', 'i');
  CREATE TABLE p_j AS SELECT * FROM p_i;
  SET rowbranch.branch = 'j';
  BEGIN; DELETE FROM items WHERE id = 7; UPDATE items SET val = 'j' WHERE id = 1; COMMIT;
  RESET rowbranch.branch;
  BEGIN; DELETE FROM p_j WHERE id = 7; UPDATE p_j SET val = 'j' WHERE id = 1; COMMIT;
  SELECT rowbranch.create_branch('k', 'j');
  CREATE TABLE p_k AS SELECT * FROM p_j;
  SET rowbranch.branch = 'k';
  BEGIN; INSERT INTO items VALUES (3, 'k3'); UPDATE items SET val = 'k' WHERE id = 18; COMMIT;
  RESET rowbranch.branch;
  BEGIN; INSERT INTO p_k VALUES (3, 'k3'); UPDATE p_k SET val = 'k' WHERE id = 18; COMMIT;
  SET rowbranch.branch = 'j';
  BEGIN; UPDATE items SET val = 'j-late' WHERE id = 19; COMMIT;
  RESET rowbranch.branch;
  BEGIN; UPDATE p_j SET val = 'j-late' WHERE id = 19; COMMIT;
  SET rowbranch.branch = 'i';
  BEGIN; UPDATE items SET val = 'i-late' WHERE id = 20; COMMIT;
  RESET rowbranch.branch;
  BEGIN; UPDATE p_i SET val = 'i-late' WHERE id = 20; COMMIT;
  RESET rowbranch.branch;
  SELECT rowbranch.create_branch('x', 'h');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items;
  DROP TABLE p_main, p_f, p_g, p_h, p_i, p_j, p_k;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session planning
setup
{
  SET client_min_messages = warning;
  SET plan_cache_mode = force_generic_plan;
  SET rowbranch.branch = 'x';
  PREPARE all_rows AS SELECT string_agg(id || '=' || val, ' ' ORDER BY id) FROM items;
  CREATE FUNCTION pg_temp.all_rows() RETURNS text LANGUAGE plpgsql AS $$ DECLARE r text; BEGIN SELECT string_agg(id || '=' || val, ' ' ORDER BY id) FROM items INTO r; RETURN r; END $$;
}
step p_execute { EXECUTE all_rows; }
step p_function { SELECT pg_temp.all_rows(); }

session remaking
setup { SET client_min_messages = warning; }
step r_remake { SELECT rowbranch.drop_branch('x'); SELECT rowbranch.create_branch('x', 'k'); }

session reading
setup { SET client_min_messages = warning; }
step plain_h { SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS plain_h FROM p_h; }
step plain_k { SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS plain_k FROM p_k; }

permutation plain_h p_execute p_function r_remake p_execute p_function plain_k
