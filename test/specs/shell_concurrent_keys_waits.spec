setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items VALUES (1,'a'),(2,'b'),(3,'c');
  SELECT rowbranch.enable('items');
  CREATE TABLE coded (id int GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, a int, val text);
  INSERT INTO coded (a, val) VALUES (1,'a'),(2,'b'),(3,'c');
  SELECT rowbranch.enable('coded');
  SELECT rowbranch.create_branch('f');
}

setup
{
  SET client_min_messages = warning;
  SET rowbranch.branch = 'f';
  DELETE FROM items WHERE id = 2;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items, coded;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session holder
setup { SET client_min_messages = warning; }
step h_f_insert { SET rowbranch.branch = 'f'; BEGIN; INSERT INTO items VALUES (2,'A'); }
step h_f_delete { SET rowbranch.branch = 'f'; BEGIN; DELETE FROM items WHERE id = 3; }
step h_main_update { RESET rowbranch.branch; BEGIN; UPDATE items SET val = 'M1' WHERE id = 1; }
step h_g_upsert { SET rowbranch.branch = 'g'; BEGIN; INSERT INTO items VALUES (2, 'A') ON CONFLICT (id) DO UPDATE SET val = items.val || '+' || excluded.val; }
step h_g_delete { SET rowbranch.branch = 'g'; BEGIN; DELETE FROM items WHERE id = 3; }
step h_g_nothing { SET rowbranch.branch = 'g'; BEGIN; INSERT INTO items VALUES (2, 'N') ON CONFLICT DO NOTHING; }
step h_coded_update { RESET rowbranch.branch; BEGIN; UPDATE coded SET val = val || '+A' WHERE id = 2; }
step h_coded_delete { RESET rowbranch.branch; BEGIN; DELETE FROM coded WHERE id = 6; }
step h_commit { COMMIT; }

session other
setup { SET client_min_messages = warning; }
step o_f_insert { SET rowbranch.branch = 'f'; INSERT INTO items VALUES (2,'B'); }
step o_main_update { RESET rowbranch.branch; UPDATE items SET val = 'C' WHERE id = 3; }
step o_f_update { SET rowbranch.branch = 'f'; UPDATE items SET val = 'F1' WHERE id = 1; }
step o_create_g { RESET rowbranch.branch; SELECT rowbranch.create_branch('g'); }
step o_g_upsert_2 { SET rowbranch.branch = 'g'; INSERT INTO items VALUES (2, 'B') ON CONFLICT (id) DO UPDATE SET val = items.val || '+' || excluded.val RETURNING val; }
step o_g_upsert_3 { SET rowbranch.branch = 'g'; INSERT INTO items VALUES (3, 'B') ON CONFLICT (id) DO UPDATE SET val = items.val || '+' || excluded.val RETURNING val; }
step o_move_onto_updated { RESET rowbranch.branch; INSERT INTO coded AS t (a, val) VALUES (1, 'x') ON CONFLICT (id) DO UPDATE SET a = 9, val = t.val || '+B' RETURNING id, val; }
step o_move_onto_deleted { RESET rowbranch.branch; INSERT INTO coded AS t (a, val) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET a = 3, val = t.val || '+B' RETURNING id, val; }

session timed
setup { SET client_min_messages = warning; SET lock_timeout = '500ms'; }
step t_g_update { SET rowbranch.branch = 'g'; UPDATE items SET val = 'U' WHERE id = 2; }

session reader
setup { SET client_min_messages = warning; }
step main { SET rowbranch.branch = 'main'; SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS main FROM items; }
step f { SET rowbranch.branch = 'f'; SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS f FROM items; }
step g { SET rowbranch.branch = 'g'; SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS g FROM items; }
step coded { RESET rowbranch.branch; SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS coded FROM coded; }

permutation h_f_insert o_f_insert h_commit f h_f_delete o_main_update h_commit main f h_main_update o_f_update h_commit main f o_create_g h_g_upsert o_g_upsert_2 h_commit h_g_delete o_g_upsert_3 h_commit g main h_g_nothing t_g_update h_commit g h_coded_update o_move_onto_updated h_commit h_coded_delete o_move_onto_deleted h_commit coded
