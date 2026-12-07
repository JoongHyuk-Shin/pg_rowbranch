setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE items SET val = 'F' WHERE id = 1;
  RESET rowbranch.branch;
  UPDATE items SET val = 'M' WHERE id = 3;
  SELECT rowbranch.create_branch('g', 'f');
  SET rowbranch.branch = 'g';
  UPDATE items SET val = 'G' WHERE id = 2;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session reader
setup { SET client_min_messages = warning; }
step savepoint_create { BEGIN; SET LOCAL rowbranch.branch = 'tmp'; SAVEPOINT s; SELECT count(*) AS created FROM rowbranch.create_branch('tmp'); }
step read_tmp { SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS rows FROM items; }
step rollback_to_read { ROLLBACK TO s; SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS rows FROM items; }
step abort { ROLLBACK; RESET rowbranch.branch; }
step set_tmp { SET rowbranch.branch = 'tmp'; }
step begin_create { BEGIN; SELECT count(*) AS created FROM rowbranch.create_branch('tmp'); }
step next_read { ROLLBACK; BEGIN; SELECT count(*) AS created FROM rowbranch.create_branch('other'); SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS rows FROM items; }

session committed
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step rc_first { BEGIN; SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS rows FROM items; }
step rc_again { SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS rows FROM items; COMMIT; }

session repeatable
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step rr_first { BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS rows FROM items; }
step rr_again { SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS rows FROM items; COMMIT; }

session other
setup { SET client_min_messages = warning; }
step later_commit { SELECT txid_current() > 0 AS committed; }
step hold { BEGIN; SELECT txid_current() > 0 AS holding; }
step release { COMMIT; }

session merger
setup { SET client_min_messages = warning; }
step merge_beside { SELECT rowbranch.merge('f') IS NOT NULL AS merged; }

permutation savepoint_create later_commit read_tmp rollback_to_read abort
permutation set_tmp begin_create later_commit read_tmp next_read abort
permutation hold rc_first rr_first merge_beside rc_again rr_again release
