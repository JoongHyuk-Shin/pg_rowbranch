setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE lots (id int PRIMARY KEY, a int, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE);
  INSERT INTO lots (id, a) SELECT k, k FROM generate_series(1, 9) k;
  CREATE TABLE picks (id int PRIMARY KEY, b int, r int GENERATED ALWAYS AS (b / 10) STORED);
  INSERT INTO picks (id, b) VALUES (1, 20);
  ALTER TABLE picks ADD FOREIGN KEY (r) REFERENCES lots (s) NOT VALID;
  CREATE TABLE moves (id int PRIMARY KEY, r int REFERENCES lots (s) ON UPDATE CASCADE);
  INSERT INTO moves VALUES (1, 12);
  CREATE TABLE plain_picks (id int PRIMARY KEY, r int REFERENCES lots (s));
  INSERT INTO plain_picks VALUES (1, 14);
  SELECT count(rowbranch.enable(t)) AS enabled FROM unnest(ARRAY['lots', 'picks', 'moves']::regclass[]) t;
  SELECT rowbranch.create_branch('k');
}

setup
{
  SET client_min_messages = warning;
  SET rowbranch.branch = 'k';
  UPDATE picks SET b = 60 WHERE id = 1;
  UPDATE lots SET a = 51 WHERE id = 1;
  UPDATE picks SET b = 1020 WHERE id = 1;
  RESET rowbranch.branch;
}

setup
{
  SET client_min_messages = warning;
  SELECT rowbranch.create_branch('kk', 'k');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE plain_picks, moves, picks, lots;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session holder
setup { SET client_min_messages = warning; SET rowbranch.branch = 'k'; }
step h_lots { BEGIN; UPDATE lots SET a = a + 30 WHERE id = 4; }
step h_picks { BEGIN; UPDATE picks SET b = b + 1 WHERE id = 1; }
step h_commit { COMMIT; }

session racer
setup { SET client_min_messages = warning; SET rowbranch.branch = 'k'; }
step r_lots { UPDATE lots SET a = a + 30 WHERE id = 4 RETURNING a; }
step r_picks { UPDATE picks SET b = b + 1 WHERE id = 1 RETURNING b; }

permutation h_lots r_lots h_commit h_picks r_picks h_commit
