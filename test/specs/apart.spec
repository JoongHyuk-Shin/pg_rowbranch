setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f');
  SELECT rowbranch.create_branch('g');
  SELECT rowbranch.create_branch('h', 'f');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session on_main
setup { SET client_min_messages = warning; SET statement_timeout = '10s'; }
step m_begin { BEGIN; }
step m_u1 { UPDATE items SET val = 'm1' WHERE id = 1; }
step m_u2 { UPDATE items SET val = 'm2' WHERE id = 2; }
step m_d3 { DELETE FROM items WHERE id = 3; }
step m_i4 { INSERT INTO items VALUES (4, 'm4'); }
step m_commit { COMMIT; }
step m_items { SELECT id, val FROM items ORDER BY id; }

session on_f
setup { SET client_min_messages = warning; SET statement_timeout = '10s'; SET rowbranch.branch = 'f'; }
step f_begin { BEGIN; }
step f_u1 { UPDATE items SET val = 'f1' WHERE id = 1; }
step f_u2 { UPDATE items SET val = 'f2' WHERE id = 2; }
step f_d3 { DELETE FROM items WHERE id = 3; }
step f_i4 { INSERT INTO items VALUES (4, 'f4'); }
step f_commit { COMMIT; }
step f_items { SELECT id, val FROM items ORDER BY id; }

session on_g
setup { SET client_min_messages = warning; SET statement_timeout = '10s'; SET rowbranch.branch = 'g'; }
step g_u2 { UPDATE items SET val = 'g2' WHERE id = 2; }
step g_u3 { UPDATE items SET val = 'g3' WHERE id = 3; }
step g_items { SELECT id, val FROM items ORDER BY id; }

session on_h
setup { SET client_min_messages = warning; SET statement_timeout = '10s'; SET rowbranch.branch = 'h'; }
step h_begin { BEGIN; }
step h_u2 { UPDATE items SET val = 'h2' WHERE id = 2; }
step h_i4 { INSERT INTO items VALUES (4, 'h4'); }
step h_commit { COMMIT; }
step h_items { SELECT id, val FROM items ORDER BY id; }

permutation
  m_begin m_u1 f_u1 m_commit
  f_begin f_u2 m_u2 g_u2 h_u2 f_commit
  m_begin m_d3 f_d3 g_u3 m_commit
  h_begin h_i4 f_i4 m_i4 h_commit
  m_items f_items g_items h_items
