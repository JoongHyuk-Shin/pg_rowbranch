setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE uc (id int PRIMARY KEY, code text, n int);
  INSERT INTO uc SELECT g, 'c' || g, g FROM generate_series(1, 10) g;
  CREATE UNIQUE INDEX uc_pre ON uc (n, id);
  SELECT rowbranch.enable('uc');
  SELECT rowbranch.create_branch('uc_f');
  SET rowbranch.branch = 'uc_f';
  UPDATE uc SET code = 'c1' WHERE id = 1;
  UPDATE uc SET code = 'c3' WHERE id = 3;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE uc;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session holder
setup { SET client_min_messages = warning; SET rowbranch.branch = 'uc_f'; }
step h_update { BEGIN; UPDATE uc SET n = 100 WHERE id = 9; }
step h_commit { COMMIT; }

session builder
setup { SET client_min_messages = warning; }
step b_build { CREATE UNIQUE INDEX CONCURRENTLY uc_code ON uc (code); }

session on_main
setup { SET client_min_messages = warning; SET lock_timeout = '1s'; }
step m_insert { INSERT INTO uc VALUES (50, 'c50', 50) RETURNING id; }

session on_f
setup { SET client_min_messages = warning; SET lock_timeout = '1s'; SET rowbranch.branch = 'uc_f'; }
step f_insert { INSERT INTO uc VALUES (51, 'c5', 0) RETURNING id; }

permutation h_update b_build m_insert f_insert h_commit
