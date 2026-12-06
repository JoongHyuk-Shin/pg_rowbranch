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
step u_unique { DO $$ BEGIN EXECUTE format('ALTER TABLE %I.public.shop ADD CONSTRAINT shop_who UNIQUE (who)', current_database()); END $$; }
step u_column { DO $$ BEGIN EXECUTE format('ALTER TABLE %I.public.shop ADD COLUMN extra int', current_database()); END $$; }
step u_check { DO $$ BEGIN EXECUTE format('ALTER TABLE %I.public.shop ADD CONSTRAINT shop_who_check CHECK (who <> %L)', current_database(), 'q'); END $$; }
step u_default { DO $$ BEGIN EXECUTE format('ALTER TABLE %I.public.shop ALTER COLUMN who SET DEFAULT %L', current_database(), 'z'); END $$; }
step u_not_null { DO $$ BEGIN EXECUTE format('ALTER TABLE %I.public.shop ALTER COLUMN who SET NOT NULL', current_database()); END $$; }
step u_index { DO $$ BEGIN EXECUTE format('CREATE UNIQUE INDEX shop_who_idx ON %I.public.shop (who)', current_database()); END $$; }
step a_new8a { INSERT INTO shop (id, room, during, who) VALUES (8, '[5,6)', '[2026-03-01,2026-04-01)', 'a'); }
step a_new8n { INSERT INTO shop (id, room, during, who) VALUES (8, '[5,6)', '[2026-03-01,2026-04-01)', 'n'); }
step a_new8q { INSERT INTO shop (id, room, during, who) VALUES (8, '[5,6)', '[2026-03-01,2026-04-01)', 'q'); }
step a_new9n { INSERT INTO shop (id, room, during, who) VALUES (9, '[5,6)', '[2026-03-01,2026-04-01)', 'n'); }
step a_new8 { INSERT INTO shop (id, room, during) VALUES (8, '[5,6)', '[2026-03-01,2026-04-01)'); }
step a_extra { UPDATE shop SET extra = id * 2; }
step a_who { SELECT id, who FROM shop ORDER BY id; }
step a_who_extra { SELECT id, who, extra FROM shop ORDER BY id; }

permutation c_begin c_call u_unique c_commit a_new8a a_new9n a_who
permutation c_begin c_call u_column c_commit a_extra a_new8n a_who_extra
permutation c_begin c_call u_check c_commit a_new8q a_new9n a_who
permutation c_begin c_call u_default c_commit a_new8 a_who
permutation c_begin c_call u_not_null c_commit a_new8 a_who
permutation c_begin c_call u_index c_commit a_new8a a_new9n a_who
