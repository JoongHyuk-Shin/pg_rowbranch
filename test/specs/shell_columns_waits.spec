setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE ports (id int PRIMARY KEY, code int UNIQUE);
  INSERT INTO ports VALUES (1, 10), (2, 20);
  CREATE TABLE port_notes (id int PRIMARY KEY, ref int REFERENCES ports (code));
  INSERT INTO port_notes VALUES (1, 10);
  SELECT rowbranch.enable('ports');
  SELECT rowbranch.create_branch('df');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE port_notes, ports;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session altering
setup { SET client_min_messages = warning; }
step a_drop { BEGIN; ALTER TABLE port_notes DROP COLUMN ref; }
step a_commit { COMMIT; }

session deleting
setup { SET client_min_messages = warning; }
step d_delete { DELETE FROM ports WHERE id = 1 RETURNING id; }

permutation a_drop d_delete a_commit
