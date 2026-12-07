setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items VALUES (1,'a'),(2,'b'),(3,'c'),(4,'d');
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session main
setup { SET client_min_messages = warning; }
step m_update { BEGIN; UPDATE items SET val = 'M1' WHERE id = 1; }
step m_commit { COMMIT; }
step m_diff { SELECT string_agg(pk->>'id' || ' ' || op || ' ' || coalesce(old_row->>'val', '-') || '>' || coalesce(new_row->>'val', '-'), ', ' ORDER BY (pk->>'id')::int) AS diff FROM rowbranch.diff('f'); }

session branch
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step f_update { UPDATE items SET val = 'F1' WHERE id = 1; }

permutation m_update f_update m_commit m_diff
