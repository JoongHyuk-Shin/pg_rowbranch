setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE FUNCTION outcome(statement text) RETURNS text LANGUAGE plpgsql AS $$
  BEGIN EXECUTE statement; RETURN 'ok'; EXCEPTION WHEN OTHERS THEN RETURN SQLSTATE || ' ' || SQLERRM; END $$;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 6) g;
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f');
}
setup { SET rowbranch.branch = 'f'; UPDATE items SET val = 'F3' WHERE id = 3; }
setup { SELECT rowbranch.create_branch('g', 'f'); }
setup { SET rowbranch.branch = 'g'; UPDATE items SET val = 'G2' WHERE id = 2; }
setup { SELECT rowbranch.create_branch('x'); }
setup { ALTER TABLE rowbranch.branch_names DISABLE TRIGGER rowbranch_chain_changed; }

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items;
  DROP FUNCTION outcome(text);
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session planned
setup { SET client_min_messages = warning; SET plan_cache_mode = force_generic_plan; SET rowbranch.branch = 'x'; }
step p_prepare { PREPARE by_key(int) AS SELECT val FROM items WHERE id = $1; }
step p_before { EXECUTE by_key(2); }
step p_deeper { SELECT outcome('EXECUTE by_key(2)') AS deeper; }
step p_again { EXECUTE by_key(2); }
step p_other { EXECUTE by_key(3); }

session remaking
setup { SET client_min_messages = warning; }
step r_drop { SELECT rowbranch.drop_branch('x'); }
step r_create { SELECT rowbranch.create_branch('x', 'g'); }

permutation p_prepare p_before r_drop r_create p_deeper p_again p_other
