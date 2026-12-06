setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, room int4range, during daterange, who text);
  INSERT INTO shop VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-01,2026-02-01)', 'b');
  SELECT rowbranch.enable('shop');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE shop;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session calling
setup { SET client_min_messages = warning; }
step c_begin { BEGIN; }
step c_call { SELECT rowbranch.disable('shop'); }
step c_commit { COMMIT; }

session on_main
setup { SET client_min_messages = warning; }
step u_unique { ALTER TABLE shop ADD CONSTRAINT shop_who UNIQUE (who); }
step u_column { ALTER TABLE shop ADD COLUMN extra int; }
step u_temporal { ALTER TABLE shop ADD CONSTRAINT shop_room_during UNIQUE (room, during WITHOUT OVERLAPS); }
step u_check { ALTER TABLE shop ADD CONSTRAINT shop_who_check CHECK (who <> 'q'); }
step u_default { ALTER TABLE shop ALTER COLUMN who SET DEFAULT 'z'; }
step u_not_null { ALTER TABLE shop ALTER COLUMN who SET NOT NULL; }
step u_index { CREATE UNIQUE INDEX shop_who_idx ON shop (who); }
step a_new8a { INSERT INTO shop (id, room, during, who) VALUES (8, '[5,6)', '[2026-03-01,2026-04-01)', 'a'); }
step a_new8n { INSERT INTO shop (id, room, during, who) VALUES (8, '[5,6)', '[2026-03-01,2026-04-01)', 'n'); }
step a_new8q { INSERT INTO shop (id, room, during, who) VALUES (8, '[5,6)', '[2026-03-01,2026-04-01)', 'q'); }
step a_new9n { INSERT INTO shop (id, room, during, who) VALUES (9, '[5,6)', '[2026-03-01,2026-04-01)', 'n'); }
step a_new8 { INSERT INTO shop (id, room, during) VALUES (8, '[5,6)', '[2026-03-01,2026-04-01)'); }
step a_extra { UPDATE shop SET extra = id * 2; }
step a_new3 { INSERT INTO shop VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x'); }
step a_new4 { INSERT INTO shop VALUES (4, '[1,2)', '[2026-02-01,2026-03-01)', 'c'); }
step a_who { SELECT id, who FROM shop ORDER BY id; }
step a_who_extra { SELECT id, who, extra FROM shop ORDER BY id; }
step a_rows { SELECT id, room, during, who FROM shop ORDER BY id; }

permutation c_begin c_call u_unique c_commit a_new8a a_new9n a_who
permutation c_begin c_call u_column c_commit a_extra a_new8n a_who_extra
permutation c_begin c_call u_temporal c_commit a_new3 a_new4 a_rows
permutation c_begin c_call u_check c_commit a_new8q a_new9n a_who
permutation c_begin c_call u_default c_commit a_new8 a_who
permutation c_begin c_call u_not_null c_commit a_new8 a_who
permutation c_begin c_call u_index c_commit a_new8a a_new9n a_who
