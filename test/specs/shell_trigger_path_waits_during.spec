setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, qty int, note text);
  INSERT INTO shop SELECT k, 5, 'n' FROM generate_series(100, 399) k;
  CREATE TABLE twin (id int PRIMARY KEY, qty int, note text);
  INSERT INTO twin SELECT k, 5, 'n' FROM generate_series(100, 399) k;
  SELECT rowbranch.enable('shop');
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE shop SET qty = qty WHERE id >= 300;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE shop, twin;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session deleter
setup { SET client_min_messages = warning; }
step delete_twin150 { SET rowbranch.branch = 'main'; BEGIN; DELETE FROM twin WHERE id = 150; DO $$ BEGIN PERFORM pg_advisory_xact_lock(1); END $$; }
step delete_shop150 { SET rowbranch.branch = 'main'; BEGIN; DELETE FROM shop WHERE id = 150; DO $$ BEGIN PERFORM pg_advisory_xact_lock(1); END $$; }
step delete_twin250 { SET rowbranch.branch = 'main'; BEGIN; DELETE FROM twin WHERE id = 250; DO $$ BEGIN PERFORM pg_advisory_xact_lock(1); END $$; }
step delete_shop250 { SET rowbranch.branch = 'f'; BEGIN; DELETE FROM shop WHERE id = 250; DO $$ BEGIN PERFORM pg_advisory_xact_lock(1); END $$; }
step delete_twin350 { SET rowbranch.branch = 'main'; BEGIN; DELETE FROM twin WHERE id = 350; DO $$ BEGIN PERFORM pg_advisory_xact_lock(1); END $$; }
step delete_shop350 { SET rowbranch.branch = 'f'; BEGIN; DELETE FROM shop WHERE id = 350; DO $$ BEGIN PERFORM pg_advisory_xact_lock(1); END $$; }
step delete_commit { COMMIT; }

session inserter
setup { SET client_min_messages = warning; }
step insert_twin150 { SET rowbranch.branch = 'main'; INSERT INTO twin SELECT 150, 3, 'new' FROM pg_advisory_xact_lock(1) RETURNING id, qty, note; }
step insert_shop150 { SET rowbranch.branch = 'main'; INSERT INTO shop SELECT 150, 3, 'new' FROM pg_advisory_xact_lock(1) RETURNING id, qty, note; }
step insert_twin250 { SET rowbranch.branch = 'main'; INSERT INTO twin SELECT 250, 3, 'new' FROM pg_advisory_xact_lock(1) RETURNING id, qty, note; }
step insert_shop250 { SET rowbranch.branch = 'f'; INSERT INTO shop SELECT 250, 3, 'new' FROM pg_advisory_xact_lock(1) RETURNING id, qty, note; }
step insert_twin350 { SET rowbranch.branch = 'main'; INSERT INTO twin SELECT 350, 3, 'new' FROM pg_advisory_xact_lock(1) RETURNING id, qty, note; }
step insert_shop350 { SET rowbranch.branch = 'f'; INSERT INTO shop SELECT 350, 3, 'new' FROM pg_advisory_xact_lock(1) RETURNING id, qty, note; }

session reader
setup { SET client_min_messages = warning; }
step after_twin150 { SET rowbranch.branch = 'main'; SELECT id, qty, note FROM twin WHERE id = 150; }
step after_shop150 { SET rowbranch.branch = 'main'; SELECT id, qty, note FROM shop WHERE id = 150; }
step after_twin250 { SET rowbranch.branch = 'main'; SELECT id, qty, note FROM twin WHERE id = 250; }
step after_shop250 { SET rowbranch.branch = 'f'; SELECT id, qty, note FROM shop WHERE id = 250; }
step after_twin350 { SET rowbranch.branch = 'main'; SELECT id, qty, note FROM twin WHERE id = 350; }
step after_shop350 { SET rowbranch.branch = 'f'; SELECT id, qty, note FROM shop WHERE id = 350; }

permutation delete_twin150 insert_twin150 delete_commit after_twin150
permutation delete_shop150 insert_shop150 delete_commit after_shop150
permutation delete_twin250 insert_twin250 delete_commit after_twin250
permutation delete_shop250 insert_shop250 delete_commit after_shop250
permutation delete_twin350 insert_twin350 delete_commit after_twin350
permutation delete_shop350 insert_shop350 delete_commit after_shop350
