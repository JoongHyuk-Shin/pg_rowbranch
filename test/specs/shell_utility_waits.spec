setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f');
  CREATE TABLE done ();
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items, done;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session holder
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step h_truncate { BEGIN; TRUNCATE items; }
step h_commit { COMMIT; }

session on_main
setup { SET client_min_messages = warning; SET lock_timeout = '1s'; }
step m_insert { INSERT INTO items VALUES (9, 'i'); }
step m_count { SELECT count(*) FROM items; }

session on_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step f_rows { SELECT string_agg(id || '=' || val, ',' ORDER BY id) AS f_rows FROM items; }

permutation h_truncate m_insert m_count h_commit f_rows
