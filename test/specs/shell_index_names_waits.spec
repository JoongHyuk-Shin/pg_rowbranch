setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE ROLE rb_in_alice;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int);
  CREATE UNIQUE INDEX items_lower_u ON items ((lower(val)));
  CREATE INDEX items_n ON items (n);
  INSERT INTO items SELECT k, 'v' || k, k FROM generate_series(1, 20) k;
  ALTER TABLE items OWNER TO rb_in_alice;
  CREATE TABLE items_p (id int PRIMARY KEY, val text NOT NULL, n int);
  CREATE UNIQUE INDEX items_p_lower_u ON items_p ((lower(val)));
  CREATE INDEX items_p_n ON items_p (n);
  INSERT INTO items_p SELECT k, 'v' || k, k FROM generate_series(1, 20) k;
  ALTER TABLE items_p OWNER TO rb_in_alice;
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items, items_p;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
  DROP ROLE rb_in_alice;
}

session dropping
setup { SET client_min_messages = warning; }
step d_plain { BEGIN; DROP INDEX items_p_n; }
step d_enabled { BEGIN; DROP INDEX items_n; }
step d_commit { COMMIT; }

session commenting
setup { SET client_min_messages = warning; SET ROLE rb_in_alice; }
step c_plain { COMMENT ON INDEX items_p_n IS 'dropped meanwhile'; }
step c_enabled { COMMENT ON INDEX items_n IS 'dropped meanwhile'; }

session counting
setup { SET client_min_messages = warning; }
step comments { SELECT count(*) AS comments FROM pg_description WHERE description = 'dropped meanwhile'; }

permutation d_plain c_plain d_commit d_enabled c_enabled d_commit comments
