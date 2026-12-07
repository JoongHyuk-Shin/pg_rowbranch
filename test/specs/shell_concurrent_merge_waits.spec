setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f');
  CREATE FUNCTION merge_state(branch text) RETURNS text LANGUAGE plpgsql AS $$
  BEGIN
    RETURN rowbranch.merge(branch)::text;
  EXCEPTION WHEN OTHERS THEN
    RETURN SQLSTATE;
  END $$;
  CREATE FUNCTION layer_rows() RETURNS text LANGUAGE plpgsql AS $$
  DECLARE
    layers text;
  BEGIN
    EXECUTE format('SELECT string_agg(DISTINCT rb_branch::text, %L) FROM %s', ' ', (SELECT data_rel FROM rowbranch.enabled)) INTO layers;
    RETURN layers;
  END $$;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items;
  DROP FUNCTION merge_state(text), layer_rows();
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session writer
setup { SET client_min_messages = warning; }
step w_f_begin { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET val = 'F' WHERE id = 1; }
step w_main_begin_3 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items SET val = 'M' WHERE id = 3; }
step w_main_begin_1 { SET rowbranch.branch = 'main'; BEGIN; UPDATE items SET val = 'M' WHERE id = 1; }
step w_f_late { SET rowbranch.branch = 'f'; UPDATE items SET val = 'late' WHERE id = 2; }
step w_main_insert { SET rowbranch.branch = 'main'; INSERT INTO items VALUES (4, 'main-late'); }
step w_create_h_begin { SET rowbranch.branch = 'main'; BEGIN; SELECT rowbranch.create_branch('h', 'f'); }
step w_commit { COMMIT; }

session merger
setup { SET client_min_messages = warning; }
step m_merge { SET rowbranch.branch = 'main'; SELECT rowbranch.merge('f'); }
step m_merge_state { SET rowbranch.branch = 'main'; SELECT merge_state('f'); }
step m_merge_begin { SET rowbranch.branch = 'main'; BEGIN; SELECT rowbranch.merge('f'); }
step m_commit { COMMIT; }

session timed
setup { SET client_min_messages = warning; SET lock_timeout = '1s'; }
step t_create_h { SET rowbranch.branch = 'main'; SELECT rowbranch.create_branch('h', 'f'); }
step t_merge { SET rowbranch.branch = 'main'; SELECT rowbranch.merge('f'); }

session reader
setup { SET client_min_messages = warning; }
step r_f_1 { SET rowbranch.branch = 'f'; UPDATE items SET val = 'F' WHERE id = 1; }
step r_main_3 { SET rowbranch.branch = 'main'; UPDATE items SET val = 'M' WHERE id = 3; }
step r_main_late { SET rowbranch.branch = 'main'; UPDATE items SET val = 'late' WHERE id = 2; }
step r_merge_h { SET rowbranch.branch = 'main'; SELECT rowbranch.merge('h') AS merge_h; }
step r_drop_all { SET rowbranch.branch = 'main'; SELECT rowbranch.drop_branch('h'); SELECT rowbranch.drop_branch('f'); }
step main { SET rowbranch.branch = 'main'; SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS main FROM items; }
step f { SET rowbranch.branch = 'f'; SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS f FROM items; }
step h { SET rowbranch.branch = 'h'; SELECT string_agg(id || '=' || val, ' ' ORDER BY id) AS h FROM items; }
step diff_f { SELECT coalesce(string_agg(pk->>'id' || ':' || op, ' ' ORDER BY pk->>'id'), '-') AS diff_f FROM rowbranch.diff('f'); }
step diff_h { SELECT coalesce(string_agg(pk->>'id' || ':' || op, ' ' ORDER BY pk->>'id'), '-') AS diff_h FROM rowbranch.diff('h'); }
step conflicts_f { SELECT coalesce(string_agg(pk->>'id', ' ' ORDER BY pk->>'id'), '-') AS conflicts_f FROM rowbranch.conflicts('f'); }
step layers { SELECT count(*) AS layers, layer_rows() AS layer_of_rows FROM rowbranch.branch_list; }

permutation w_f_begin m_merge w_commit main f
permutation r_f_1 m_merge_begin w_f_late m_commit main f diff_f
permutation r_f_1 m_merge_begin w_main_insert m_commit main f diff_f
permutation w_main_begin_3 r_f_1 m_merge w_commit main f
permutation r_f_1 w_main_begin_1 m_merge_state w_commit main f conflicts_f
permutation r_f_1 r_main_3 m_merge_begin t_create_h m_commit r_main_late f h diff_h
permutation r_f_1 r_main_3 w_create_h_begin t_merge w_commit r_main_late f h r_merge_h h r_drop_all layers
