setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TYPE pair AS (a text, b int);
  CREATE TABLE items (id int PRIMARY KEY, c pair, n int);
  INSERT INTO items VALUES (1, ROW('x', 1), 0), (2, ROW('y', 2), 0), (3, ROW('z', 3), 0);
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f');
  CREATE FUNCTION label(items) RETURNS int LANGUAGE sql AS 'SELECT $1.n * 10';
}

teardown
{
  SET client_min_messages = warning;
  DROP FUNCTION label(items);
  DROP TABLE items;
  DROP TYPE pair;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session writer
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step w_update3 { BEGIN; UPDATE items SET n = n + 1 WHERE id = 3; }
step w_commit { COMMIT; }

session on_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step f_hold1 { UPDATE items SET n = 1 WHERE id = 1; }
step f_whole_row_in_set { UPDATE items s SET c = ROW(to_jsonb(s)::text, 0) WHERE id = 1 RETURNING (c).a; }
step f_field_notation { UPDATE items s SET n = 2 WHERE id = 1 RETURNING s.label; }
step f_old_from_main { UPDATE items SET n = 5 WHERE id = 2 RETURNING old; }
step f_whole_row_waits { UPDATE items s SET n = n + 10 WHERE id = 3 RETURNING s; }
step f_n3 { SELECT n FROM items WHERE id = 3; }

permutation f_hold1 f_whole_row_in_set f_field_notation f_old_from_main w_update3 f_whole_row_waits w_commit f_n3
