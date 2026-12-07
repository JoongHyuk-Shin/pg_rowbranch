setup
{
  SET client_min_messages = warning;
  CREATE ROLE rb_many_other LOGIN;
  CREATE ROLE rb_many_heir;
  CREATE ROLE rb_many_owner LOGIN;
  GRANT rb_many_heir TO rb_many_owner WITH INHERIT FALSE;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int);
  INSERT INTO items SELECT k, 'v' || k, k FROM generate_series(1, 4) k;
  CREATE TABLE plain (id int PRIMARY KEY, val text NOT NULL, n int);
  INSERT INTO plain SELECT k, 'v' || k, k FROM generate_series(1, 4) k;
  CREATE TABLE teams (id int PRIMARY KEY);
  INSERT INTO teams VALUES (1), (2);
  CREATE TABLE plain_teams (id int PRIMARY KEY);
  INSERT INTO plain_teams VALUES (1), (2);
  GRANT CREATE ON SCHEMA public TO rb_many_heir;
  CREATE EXTENSION pg_rowbranch;
  SELECT rowbranch.enable('items');
  SELECT rowbranch.enable('teams');
  SELECT rowbranch.create_branch('f');
  CREATE FUNCTION sqlstate_of(statement text) RETURNS text LANGUAGE plpgsql AS $$
  BEGIN EXECUTE statement; RETURN 'ok'; EXCEPTION WHEN OTHERS THEN RETURN SQLSTATE; END $$;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items, plain, teams, plain_teams;
  DROP FUNCTION sqlstate_of(text);
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
  REVOKE CREATE ON SCHEMA public FROM rb_many_heir;
  DROP ROLE rb_many_other, rb_many_owner, rb_many_heir;
}

session admin
setup { SET client_min_messages = warning; }
step a_unique_before_column_items { ALTER TABLE items ADD CONSTRAINT code_key UNIQUE (code), ADD COLUMN code text; }
step a_unique_before_column_plain { ALTER TABLE plain ADD CONSTRAINT code_key UNIQUE (code), ADD COLUMN code text; }
step a_add_drop { SELECT sqlstate_of('ALTER TABLE items ADD COLUMN y int, DROP COLUMN y') AS on_items, sqlstate_of('ALTER TABLE plain ADD COLUMN y int, DROP COLUMN y') AS on_plain; }
step a_retype_twice_items { ALTER TABLE items ALTER COLUMN n TYPE bigint, ALTER COLUMN n TYPE text; }
step a_retype_twice_plain { ALTER TABLE plain ALTER COLUMN n TYPE bigint, ALTER COLUMN n TYPE text; }
step a_fkey_then_check
{
  SELECT sqlstate_of('ALTER TABLE items ADD CONSTRAINT n_team FOREIGN KEY (n) REFERENCES teams, ADD CONSTRAINT n_big CHECK (n > 100)') AS on_items,
         sqlstate_of('ALTER TABLE plain ADD CONSTRAINT n_team FOREIGN KEY (n) REFERENCES plain_teams, ADD CONSTRAINT n_big CHECK (n > 100)') AS on_plain;
}
step a_give_to_owner { ALTER TABLE items OWNER TO rb_many_owner; ALTER TABLE plain OWNER TO rb_many_owner; }
step a_owners { SELECT relname, relowner::regrole FROM pg_class WHERE oid IN ('items'::regclass, 'plain'::regclass) ORDER BY relname; }

session other
setup { SET client_min_messages = warning; SET SESSION AUTHORIZATION rb_many_other; }
step o_retype_twice { ALTER TABLE items ALTER COLUMN n TYPE bigint, ALTER COLUMN n TYPE text; }

session on_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step f_code_c { INSERT INTO items (id, val, code) VALUES (10, 'a', 'c'); }
step f_code_c_again { INSERT INTO items (id, val, code) VALUES (11, 'b', 'c'); }

session reader
setup { SET client_min_messages = warning; }
step r_begin { BEGIN; SELECT count(*) FROM items; }
step r_commit { COMMIT; }

session locker
setup { SET client_min_messages = warning; }
step l_disable_owner { ALTER TABLE items DISABLE TRIGGER USER, OWNER TO CURRENT_USER; }
step l_enable_fkey { ALTER TABLE items ENABLE TRIGGER USER, ADD CONSTRAINT lock_fk FOREIGN KEY (n) REFERENCES teams; }

session watcher
setup { SET client_min_messages = warning; }
step w_locks
{
  SELECT count(*) FILTER (WHERE l.granted AND l.mode <> 'AccessShareLock') AS held,
         count(*) FILTER (WHERE NOT l.granted AND l.mode = 'AccessExclusiveLock') AS waiting
    FROM pg_locks l JOIN pg_stat_activity a USING (pid)
   WHERE a.application_name LIKE '%/locker' AND l.relation = 'items'::regclass;
}

session owner
setup { SET client_min_messages = warning; SET SESSION AUTHORIZATION rb_many_owner; }
step ow_items { ALTER TABLE items OWNER TO rb_many_heir, DISABLE TRIGGER USER; }
step ow_plain { ALTER TABLE plain OWNER TO rb_many_heir, DISABLE TRIGGER USER; }

permutation a_unique_before_column_items a_unique_before_column_plain a_add_drop a_retype_twice_items a_retype_twice_plain o_retype_twice f_code_c f_code_c_again a_fkey_then_check r_begin l_disable_owner w_locks r_commit r_begin l_enable_fkey w_locks r_commit a_give_to_owner ow_items ow_plain a_owners
