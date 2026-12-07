setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE SCHEMA depot;
  CREATE TABLE depot.codes (id int PRIMARY KEY, n int CONSTRAINT codes_n_key UNIQUE DEFERRABLE INITIALLY DEFERRED);
  INSERT INTO depot.codes VALUES (1, 1), (2, 2);
  SELECT rowbranch.enable('depot.codes');
  SELECT rowbranch.create_branch('f');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE depot.codes;
  DROP SCHEMA depot;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session holder
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step h_update { BEGIN; UPDATE depot.codes SET n = 77 WHERE id = 1; }
step h_rollback { ROLLBACK; }

session checker
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step c_begin { BEGIN; SET CONSTRAINTS ALL IMMEDIATE; }
step c_update { UPDATE depot.codes SET n = 77 WHERE id = 2; }
step c_alter { ALTER TABLE depot.codes ADD COLUMN e int; SELECT 'altered' AS outcome; }
step c_rollback { ROLLBACK; }

permutation h_update c_begin c_update h_rollback c_alter c_rollback
