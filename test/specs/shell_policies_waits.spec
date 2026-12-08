setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE FUNCTION outcome(statement text) RETURNS text LANGUAGE plpgsql AS $$
  BEGIN EXECUTE statement; RETURN 'ok'; EXCEPTION WHEN OTHERS THEN RETURN SQLSTATE || ' ' || SQLERRM; END $$;
  CREATE ROLE rb_pol_bob;
  CREATE ROLE rb_pol_carol;
  CREATE TABLE items (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
  CREATE TABLE plain_main (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
  GRANT SELECT, INSERT, UPDATE, DELETE ON items, plain_main TO rb_pol_bob, rb_pol_carol;
  ALTER TABLE items ENABLE ROW LEVEL SECURITY;
  ALTER TABLE plain_main ENABLE ROW LEVEL SECURITY;
  CREATE POLICY own_rows ON items USING (owner = current_user) WITH CHECK (owner = current_user);
  CREATE POLICY carol_reads ON items FOR SELECT TO rb_pol_carol USING (true);
  CREATE POLICY own_rows ON plain_main USING (owner = current_user) WITH CHECK (owner = current_user);
  CREATE POLICY carol_reads ON plain_main FOR SELECT TO rb_pol_carol USING (true);
  INSERT INTO items VALUES (1, 'rb_pol_bob', 'b1'), (2, 'rb_pol_bob', 'b2'), (3, 'rb_pol_carol', 'c3'), (5, 'dave', 'd5');
  INSERT INTO plain_main SELECT * FROM items;
  SELECT rowbranch.enable('items');
  SELECT rowbranch.create_branch('f');
  CREATE TABLE plain_f (LIKE plain_main INCLUDING ALL);
  INSERT INTO plain_f SELECT * FROM plain_main;
  GRANT SELECT, INSERT, UPDATE, DELETE ON plain_f TO rb_pol_bob, rb_pol_carol;
  ALTER TABLE plain_f ENABLE ROW LEVEL SECURITY;
  CREATE POLICY own_rows ON plain_f USING (owner = current_user) WITH CHECK (owner = current_user);
  CREATE POLICY carol_reads ON plain_f FOR SELECT TO rb_pol_carol USING (true);
  UPDATE items SET body = 'o3' WHERE id = 3;
  UPDATE plain_main SET body = 'o3' WHERE id = 3;
  UPDATE plain_f SET body = 'o3' WHERE id = 3;
}

setup
{
  SET client_min_messages = warning;
  SET rowbranch.branch = 'f';
  UPDATE items SET body = 'o3' WHERE id = 3;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items, plain_main, plain_f;
  DROP FUNCTION outcome(text);
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
  DROP ROLE rb_pol_bob, rb_pol_carol;
}

session giver
setup { SET client_min_messages = warning; }
step give_main { SET rowbranch.branch = 'main'; BEGIN; UPDATE items SET owner = 'rb_pol_bob' WHERE id = 3; }
step give_plain_main { SET rowbranch.branch = 'main'; BEGIN; UPDATE plain_main SET owner = 'rb_pol_bob' WHERE id = 3; }
step give_f { SET rowbranch.branch = 'f'; BEGIN; UPDATE items SET owner = 'rb_pol_bob' WHERE id = 3; }
step give_plain_f { SET rowbranch.branch = 'f'; BEGIN; UPDATE plain_f SET owner = 'rb_pol_bob' WHERE id = 3; }
step g_commit { COMMIT; }

session carol
setup { SET client_min_messages = warning; }
step merge_main { RESET SESSION AUTHORIZATION; SET rowbranch.branch = 'main'; SET SESSION AUTHORIZATION rb_pol_carol; SELECT outcome('MERGE INTO items t USING (VALUES (3)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = ''raced''') AS merged; }
step merge_plain_main { RESET SESSION AUTHORIZATION; SET rowbranch.branch = 'main'; SET SESSION AUTHORIZATION rb_pol_carol; SELECT outcome('MERGE INTO plain_main t USING (VALUES (3)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = ''raced''') AS merged; }
step merge_f { RESET SESSION AUTHORIZATION; SET rowbranch.branch = 'f'; SET SESSION AUTHORIZATION rb_pol_carol; SELECT outcome('MERGE INTO items t USING (VALUES (3)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = ''raced''') AS merged; }
step merge_plain_f { RESET SESSION AUTHORIZATION; SET rowbranch.branch = 'f'; SET SESSION AUTHORIZATION rb_pol_carol; SELECT outcome('MERGE INTO plain_f t USING (VALUES (3)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = ''raced''') AS merged; }
step carol_reset { RESET SESSION AUTHORIZATION; }

permutation give_main merge_main g_commit give_plain_main merge_plain_main g_commit give_f merge_f g_commit give_plain_f merge_plain_f g_commit carol_reset
