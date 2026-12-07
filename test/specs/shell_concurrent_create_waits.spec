setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items VALUES (1, 'a'), (2, 'b');
  SELECT rowbranch.enable('items');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session creating
setup { SET client_min_messages = warning; }
step c_begin { BEGIN; SELECT rowbranch.create_branch('f1'); }
step c_commit { COMMIT; }
step c_f3 { SELECT rowbranch.create_branch('f3'); }

session writing
setup { SET client_min_messages = warning; }
step w_update { UPDATE items SET val = 'B' WHERE id = 2; }
step w_rr { BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT count(*) FROM items; }
step w_rr_update { UPDATE items SET val = 'A' WHERE id = 1; }
step w_commit { COMMIT; }

session reading
setup { SET client_min_messages = warning; }
step on_f1 { SET rowbranch.branch = 'f1'; SELECT string_agg(id || ':' || val, ' ' ORDER BY id) AS f1 FROM items; }
step on_f3 { SET rowbranch.branch = 'f3'; SELECT string_agg(id || ':' || val, ' ' ORDER BY id) AS f3 FROM items; }

permutation c_begin w_update c_commit on_f1 w_rr c_f3 w_rr_update w_commit on_f3
