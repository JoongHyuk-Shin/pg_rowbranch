setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
  CREATE FUNCTION sqlstate_of(statement text) RETURNS text LANGUAGE plpgsql AS $$
  BEGIN EXECUTE statement; RETURN 'ok'; EXCEPTION WHEN OTHERS THEN RETURN SQLSTATE; END $$;
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('feature');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items;
  DROP FUNCTION sqlstate_of(text);
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session on_feature
setup { SET client_min_messages = warning; SET rowbranch.branch = 'feature'; }
step f_write { UPDATE items SET val = 'B' WHERE id = 2; DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (4, 'd'); }
step f_items { SELECT id, val FROM items ORDER BY id; }
step f_count { SELECT count(*) FROM items WHERE val = 'B'; }
step f_begin { BEGIN; }
step f_insert { INSERT INTO items VALUES (10, 'slow'); }
step f_ids { SELECT id FROM items ORDER BY id; }
step f_commit { COMMIT; }

session on_main
setup { SET client_min_messages = warning; }
step m_items { SELECT id, val FROM items ORDER BY id; }
step m_write { UPDATE items SET val = 'A' WHERE id = 1; INSERT INTO items VALUES (5, 'e'); }
step m_count { SELECT count(*) FROM items WHERE val = 'B'; }
step m_other { SELECT rowbranch.create_branch('other'); }

session named_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step n_items { SELECT id, val FROM items ORDER BY id; }

session on_nope
setup { SET client_min_messages = warning; }
step nope_select { SET rowbranch.branch = 'nope'; SELECT sqlstate_of('SELECT * FROM items'); }
step nope_insert { SET rowbranch.branch = 'nope'; SELECT sqlstate_of('INSERT INTO items VALUES (9, ''z'')'); }

session on_other
setup { SET client_min_messages = warning; SET rowbranch.branch = 'other'; }
step o_insert { INSERT INTO items VALUES (11, 'fast'); }
step o_items { SELECT id, val FROM items ORDER BY id; }

permutation
  f_write f_items m_items n_items
  m_write f_items f_count m_count
  nope_select nope_insert
  m_other f_begin f_insert o_insert f_ids f_commit o_items
