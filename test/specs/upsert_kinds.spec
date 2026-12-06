setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE people (id int PRIMARY KEY, email text NOT NULL UNIQUE, val text NOT NULL);
  CREATE TABLE teams (id int PRIMARY KEY, name text NOT NULL);
  CREATE TABLE members (id int PRIMARY KEY, team_id int REFERENCES teams (id), val text NOT NULL);
  CREATE TABLE sized (id int PRIMARY KEY, val text NOT NULL, len int GENERATED ALWAYS AS (length(val)) STORED);
  CREATE TABLE counted (id int PRIMARY KEY, val text NOT NULL, rev int NOT NULL DEFAULT 0);
  CREATE FUNCTION count_rev() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.rev := OLD.rev + 1; RETURN NEW; END $$;
  CREATE TRIGGER counted_rev BEFORE UPDATE ON counted FOR EACH ROW EXECUTE FUNCTION count_rev();
  INSERT INTO teams VALUES (1, 't1');
  INSERT INTO people VALUES (1, 'p1@x', 'v1');
  INSERT INTO members VALUES (1, 1, 'v1');
  INSERT INTO sized VALUES (1, 'v1');
  INSERT INTO counted VALUES (1, 'v1');
  SELECT rowbranch.enable('teams');
  SELECT rowbranch.enable('people');
  SELECT rowbranch.enable('members');
  SELECT rowbranch.enable('sized');
  SELECT rowbranch.enable('counted');
  SELECT rowbranch.create_branch('f');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE members, teams, people, sized, counted;
  DROP FUNCTION count_rev();
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_people50 { INSERT INTO people VALUES (50, 'p50@x', 'A') ON CONFLICT (id) DO UPDATE SET val = people.val || '+A'; }
step hf_people1 { INSERT INTO people VALUES (1, 'p1@x', 'A') ON CONFLICT (id) DO UPDATE SET val = people.val || '+A'; }
step hf_members50 { INSERT INTO members VALUES (50, 1, 'A') ON CONFLICT (id) DO UPDATE SET val = members.val || '+A'; }
step hf_members1 { INSERT INTO members VALUES (1, 1, 'A') ON CONFLICT (id) DO UPDATE SET val = members.val || '+A'; }
step hf_sized50 { INSERT INTO sized (id, val) VALUES (50, 'A') ON CONFLICT (id) DO UPDATE SET val = sized.val || '+A'; }
step hf_sized1 { INSERT INTO sized (id, val) VALUES (1, 'A') ON CONFLICT (id) DO UPDATE SET val = sized.val || '+A'; }
step hf_counted50 { INSERT INTO counted (id, val) VALUES (50, 'A') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+A'; }
step hf_counted1 { INSERT INTO counted (id, val) VALUES (1, 'A') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+A'; }
step hf_commit { COMMIT; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_people50 { INSERT INTO people VALUES (50, 'p50@x', 'B') ON CONFLICT (id) DO UPDATE SET val = people.val || '+B' RETURNING val; }
step lf_people1 { INSERT INTO people VALUES (1, 'p1@x', 'B') ON CONFLICT (id) DO UPDATE SET val = people.val || '+B' RETURNING val; }
step lf_members50 { INSERT INTO members VALUES (50, 1, 'B') ON CONFLICT (id) DO UPDATE SET val = members.val || '+B' RETURNING val; }
step lf_members1 { INSERT INTO members VALUES (1, 1, 'B') ON CONFLICT (id) DO UPDATE SET val = members.val || '+B' RETURNING val; }
step lf_sized50 { INSERT INTO sized (id, val) VALUES (50, 'B') ON CONFLICT (id) DO UPDATE SET val = sized.val || '+B' RETURNING val; }
step lf_sized1 { INSERT INTO sized (id, val) VALUES (1, 'B') ON CONFLICT (id) DO UPDATE SET val = sized.val || '+B' RETURNING val; }
step lf_counted50 { INSERT INTO counted (id, val) VALUES (50, 'B') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+B' RETURNING val; }
step lf_counted1 { INSERT INTO counted (id, val) VALUES (1, 'B') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+B' RETURNING val; }
step lf_read_people50 { SELECT val FROM people WHERE id = 50; }
step lf_read_people1 { SELECT val FROM people WHERE id = 1; }
step lf_read_members50 { SELECT val FROM members WHERE id = 50; }
step lf_read_members1 { SELECT val FROM members WHERE id = 1; }
step lf_read_sized50 { SELECT val, len FROM sized WHERE id = 50; }
step lf_read_sized1 { SELECT val, len FROM sized WHERE id = 1; }
step lf_read_counted50 { SELECT val, rev FROM counted WHERE id = 50; }
step lf_read_counted1 { SELECT val, rev FROM counted WHERE id = 1; }
step lf_people { SELECT id, val FROM people ORDER BY id; }
step lf_members { SELECT id, val FROM members ORDER BY id; }
step lf_sized { SELECT id, val FROM sized ORDER BY id; }
step lf_counted { SELECT id, val FROM counted ORDER BY id; }

session hold_main
setup { SET client_min_messages = warning; }
step hm_begin { BEGIN; }
step hm_people51 { INSERT INTO people VALUES (51, 'p51@x', 'A') ON CONFLICT (id) DO UPDATE SET val = people.val || '+A'; }
step hm_members51 { INSERT INTO members VALUES (51, 1, 'A') ON CONFLICT (id) DO UPDATE SET val = members.val || '+A'; }
step hm_sized51 { INSERT INTO sized (id, val) VALUES (51, 'A') ON CONFLICT (id) DO UPDATE SET val = sized.val || '+A'; }
step hm_counted51 { INSERT INTO counted (id, val) VALUES (51, 'A') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+A'; }
step hm_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; }
step lm_people51 { INSERT INTO people VALUES (51, 'p51@x', 'B') ON CONFLICT (id) DO UPDATE SET val = people.val || '+B' RETURNING val; }
step lm_members51 { INSERT INTO members VALUES (51, 1, 'B') ON CONFLICT (id) DO UPDATE SET val = members.val || '+B' RETURNING val; }
step lm_sized51 { INSERT INTO sized (id, val) VALUES (51, 'B') ON CONFLICT (id) DO UPDATE SET val = sized.val || '+B' RETURNING val; }
step lm_counted51 { INSERT INTO counted (id, val) VALUES (51, 'B') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+B' RETURNING val; }
step lm_read_people51 { SELECT val FROM people WHERE id = 51; }
step lm_read_members51 { SELECT val FROM members WHERE id = 51; }
step lm_read_sized51 { SELECT val, len FROM sized WHERE id = 51; }
step lm_read_counted51 { SELECT val, rev FROM counted WHERE id = 51; }
step lm_people { SELECT id, val FROM people ORDER BY id; }
step lm_members { SELECT id, val FROM members ORDER BY id; }
step lm_sized { SELECT id, val FROM sized ORDER BY id; }
step lm_counted { SELECT id, val FROM counted ORDER BY id; }

permutation
  hf_begin hf_people50 lf_people50 hf_commit lf_read_people50
  hm_begin hm_people51 lm_people51 hm_commit lm_read_people51
  hf_begin hf_people1 lf_people1 hf_commit lf_read_people1
  hf_begin hf_members50 lf_members50 hf_commit lf_read_members50
  hm_begin hm_members51 lm_members51 hm_commit lm_read_members51
  hf_begin hf_members1 lf_members1 hf_commit lf_read_members1
  hf_begin hf_sized50 lf_sized50 hf_commit lf_read_sized50
  hm_begin hm_sized51 lm_sized51 hm_commit lm_read_sized51
  hf_begin hf_sized1 lf_sized1 hf_commit lf_read_sized1
  hf_begin hf_counted50 lf_counted50 hf_commit lf_read_counted50
  hm_begin hm_counted51 lm_counted51 hm_commit lm_read_counted51
  hf_begin hf_counted1 lf_counted1 hf_commit lf_read_counted1
  lm_people lf_people lm_members lf_members lm_sized lf_sized lm_counted lf_counted
