setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items VALUES (1, 'v1'), (2, 'v2'), (3, 'v3'), (4, 'v4'), (5, 'v5'), (6, 'v6');
  CREATE TABLE accounts (id int PRIMARY KEY, owner text NOT NULL UNIQUE, balance int NOT NULL);
  INSERT INTO accounts VALUES (1, 'ann', 100), (2, 'bob', 50);
  CREATE FUNCTION sqlstate_of(statement text) RETURNS text LANGUAGE plpgsql AS $$
  BEGIN EXECUTE statement; RETURN 'ok'; EXCEPTION WHEN OTHERS THEN RETURN SQLSTATE; END $$;
  SELECT rowbranch.enable('items');
  SELECT rowbranch.enable('accounts');
  SELECT rowbranch.create_branch('f');
  SELECT rowbranch.create_branch('g');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items, accounts;
  DROP FUNCTION sqlstate_of(text);
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session holder
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step h_begin { BEGIN; }
step h_update1 { UPDATE items SET val = 'new1' WHERE id = 1; }
step h_delete2 { DELETE FROM items WHERE id = 2; }
step h_lock4 { SELECT * FROM items WHERE id = 4 FOR UPDATE; }
step h_lock6 { SELECT * FROM items WHERE id = 6 FOR UPDATE; }
step h_update3 { UPDATE items SET val = 'new3' WHERE id = 3; }
step h_commit { COMMIT; }

session on_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step f_own { UPDATE items SET val = 'own' || id WHERE id IN (3, 6); }
step f_lock1 { SELECT val FROM items WHERE id = 1 FOR UPDATE; }
step f_read1 { SELECT val FROM items WHERE id = 1; }
step f_lock2 { SELECT val FROM items WHERE id = 2 FOR UPDATE; }
step f_read2 { SELECT val FROM items WHERE id = 2; }
step f_nowait4 { SELECT sqlstate_of('SELECT id FROM items WHERE id = 4 FOR UPDATE NOWAIT'); }
step f_nowait6 { SELECT sqlstate_of('SELECT id FROM items WHERE id = 6 FOR UPDATE NOWAIT'); }
step f_skip { SELECT id FROM items ORDER BY id FOR UPDATE SKIP LOCKED; }
step f_other5 { UPDATE items SET val = 'f-other' WHERE id = 5; }
step f_after4 { UPDATE items SET val = 'after4' WHERE id = 4; }
step f_after6 { UPDATE items SET val = 'after6' WHERE id = 6; }
step f_lock3 { SELECT val FROM items WHERE id = 3 FOR UPDATE; }
step f_read3 { SELECT val FROM items WHERE id = 3; }
step f_items { SELECT id, val FROM items ORDER BY id; }

session timed_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; SET lock_timeout = '1s'; }
step t_update4 { UPDATE items SET val = 'blocked' WHERE id = 4; }
step t_delete4 { DELETE FROM items WHERE id = 4; }
step t_update6 { UPDATE items SET val = 'blocked' WHERE id = 6; }
step t_delete6 { DELETE FROM items WHERE id = 6; }
step t_holding { SELECT state FROM pg_stat_activity WHERE application_name LIKE '%/holder'; }

session on_main
setup { SET client_min_messages = warning; }
step main_update4 { UPDATE items SET val = 'main4' WHERE id = 4; }
step main_update6 { UPDATE items SET val = 'main6' WHERE id = 6; }
step main_items { SELECT id, val FROM items ORDER BY id; }

session on_g
setup { SET client_min_messages = warning; SET rowbranch.branch = 'g'; }
step g_update4 { UPDATE items SET val = 'g4' WHERE id = 4; }
step g_update6 { UPDATE items SET val = 'g6' WHERE id = 6; }
step g_items { SELECT id, val FROM items ORDER BY id; }

permutation
  f_own
  h_begin h_update1 f_lock1 h_commit f_read1
  h_begin h_delete2 f_lock2 h_commit f_read2
  h_begin h_lock4 f_nowait4 f_skip f_other5 main_update4 g_update4 t_update4(*) t_delete4(*) t_holding h_commit f_after4
  h_begin h_lock6 f_nowait6 f_skip f_other5 main_update6 g_update6 t_update6(*) t_delete6(*) t_holding h_commit f_after6
  h_begin h_update3 f_lock3 h_commit f_read3
  f_items main_items g_items
