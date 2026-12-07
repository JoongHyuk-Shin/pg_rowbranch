setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE parent (id int PRIMARY KEY);
  INSERT INTO parent VALUES (1), (2);
  SELECT rowbranch.enable('parent');
  CREATE FUNCTION disable_state(tbl regclass) RETURNS text LANGUAGE plpgsql AS $$
  BEGIN
    PERFORM rowbranch.disable(tbl);
    RETURN 'disabled';
  EXCEPTION WHEN OTHERS THEN
    RETURN SQLSTATE;
  END $$;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE parent;
  DROP FUNCTION disable_state(regclass);
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session other
setup { SET client_min_messages = warning; }
step o_create_begin { BEGIN; SELECT rowbranch.create_branch('race'); }
step o_drop { SELECT rowbranch.drop_branch('race'); }
step o_delete_begin { BEGIN; DELETE FROM parent WHERE id = 2; }
step o_commit { COMMIT; }

session disabling
setup { SET client_min_messages = warning; }
step d_refused { SELECT disable_state('parent'); }
step d_disable { SELECT rowbranch.disable('parent'); }
step d_ids { SELECT id FROM parent; }

permutation o_create_begin d_refused o_commit o_drop o_delete_begin d_disable o_commit d_ids
