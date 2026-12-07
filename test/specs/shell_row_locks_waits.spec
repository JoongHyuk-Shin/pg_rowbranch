setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 6) g;
  CREATE TABLE other (k int);
  INSERT INTO other VALUES (2), (5);
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('g');
  SELECT rowbranch.create_branch('h');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items, other;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session locker_g
setup { SET client_min_messages = warning; SET rowbranch.branch = 'g'; }
step lg_limit { BEGIN; SELECT id FROM items ORDER BY id LIMIT 1 FOR UPDATE; }
step lg_commit { COMMIT; }

session writer_g
setup { SET client_min_messages = warning; SET rowbranch.branch = 'g'; SET lock_timeout = '300ms'; }
step wg_update { UPDATE items SET val = 'g2' WHERE id = 2; }

session locker_h
setup { SET client_min_messages = warning; SET rowbranch.branch = 'h'; }
step lh_join { BEGIN; SELECT i.id FROM items i JOIN other o ON o.k = i.id WHERE i.id = 5 FOR UPDATE OF i; }
step lh_commit { COMMIT; }

session writer_h
setup { SET client_min_messages = warning; SET rowbranch.branch = 'h'; SET lock_timeout = '300ms'; }
step wh_update { UPDATE items SET val = 'h2' WHERE id = 2; }

permutation lg_limit wg_update lg_commit
permutation lh_join wh_update lh_commit
