setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, room int4range, during daterange, who text);
  INSERT INTO shop VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-01,2026-02-01)', 'b');
  CREATE TABLE calm (id int PRIMARY KEY, room int4range, during daterange, who text);
  INSERT INTO calm VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-01,2026-02-01)', 'b');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE shop, calm;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session calm
setup { SET client_min_messages = warning; }
step c_begin { BEGIN ISOLATION LEVEL REPEATABLE READ; }
step c_snapshot { SELECT 1; }
step c_enable { SELECT rowbranch.enable('calm'); }
step c_commit { COMMIT; }
step c_insert { INSERT INTO calm VALUES (3, '[1,2)', '[2026-05-01,2026-06-01)', 'c'); }
step c_count { SELECT count(*) FROM calm; }

session enabling
setup { SET client_min_messages = warning; }
step e_begin { BEGIN ISOLATION LEVEL REPEATABLE READ; }
step e_snapshot { SELECT 1; }
step e_enable { SELECT rowbranch.enable('shop'); }
step e_commit { COMMIT; }

session adding
setup { SET client_min_messages = warning; }
step a_begin { BEGIN; }
step a_add { ALTER TABLE shop ADD CONSTRAINT shop_room_during UNIQUE (room, during WITHOUT OVERLAPS); }
step a_commit { COMMIT; }

session on_main
setup { SET client_min_messages = warning; }
step m1 { INSERT INTO shop VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x'); }
step m2 { INSERT INTO shop VALUES (4, '[1,2)', '[2026-02-01,2026-03-01)', 'c'); }
step m3 { UPDATE shop SET during = '[2026-01-10,2026-02-10)' WHERE who = 'b'; }
step m4 { UPDATE shop SET during = '[2026-01-20,2026-02-20)' WHERE who = 'a'; }
step m5 { INSERT INTO shop VALUES (5, '[1,2)', '[2026-02-10,2026-03-05)', 'e') ON CONFLICT DO NOTHING; }
step m6 { DELETE FROM shop WHERE who = 'c' RETURNING who; }
step m7 { INSERT INTO shop VALUES (6, '[1,2)', '[2026-02-01,2026-03-01)', 'd') ON CONFLICT DO NOTHING; }
step m8 { INSERT INTO shop VALUES (7, '[1,2)', 'empty', 'm'); }
step m9 { UPDATE shop SET room = '[2,3)' WHERE who = 'a'; }
step m10 { SELECT id, room, during, who FROM shop ORDER BY id; }

permutation
  c_begin c_snapshot c_enable c_commit c_insert c_count
  e_begin e_snapshot a_begin a_add e_enable a_commit e_commit
  m1 m2 m3 m4 m5 m6 m7 m8 m9 m10
