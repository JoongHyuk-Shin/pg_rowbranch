setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');
  CREATE TABLE pairs (a int, b text, v text, PRIMARY KEY (b, a));
  INSERT INTO pairs VALUES (1, 'x', 'p'), (1, 'y', 'q'), (2, 'x', 'r');
  CREATE TABLE named ("Key" text PRIMARY KEY, v int);
  INSERT INTO named VALUES ('it''s', 1), ('B', 2);
  CREATE TABLE ids (u uuid PRIMARY KEY, v text);
  INSERT INTO ids VALUES ('00000000-0000-0000-0000-000000000001', 'one');
  CREATE TABLE users (id int PRIMARY KEY, email text UNIQUE, n int NOT NULL);
  INSERT INTO users VALUES (1, 'a@x', 0), (2, 'b@x', 0);
  SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'pairs', 'named', 'ids', 'users']::regclass[]) t;
  SELECT rowbranch.create_branch('f');
  SELECT rowbranch.create_branch('g');
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items, pairs, named, ids, users;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session on_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step f_pairs_write { UPDATE pairs SET v = 'P' WHERE a = 1 AND b = 'x'; DELETE FROM pairs WHERE a = 2; INSERT INTO pairs VALUES (3, 'z', 'new'); }
step f_pairs_dup { INSERT INTO pairs VALUES (1, 'y', 'dup'); }
step f_pairs { SELECT a, b, v FROM pairs ORDER BY b, a; }
step f_named_write { UPDATE named SET v = 10 WHERE "Key" = 'it''s'; INSERT INTO named VALUES ('b', 3); UPDATE named SET "Key" = 'C' WHERE "Key" = 'B'; }
step f_named_dup { INSERT INTO named VALUES ('it''s', 0); }
step f_named { SELECT * FROM named ORDER BY 1; }
step f_ids_write { UPDATE ids SET v = 'ONE'; INSERT INTO ids VALUES ('00000000-0000-0000-0000-000000000002', 'two'); }
step f_ids_dup { INSERT INTO ids VALUES ('00000000-0000-0000-0000-000000000001', 'dup'); }
step f_move { UPDATE items SET id = 70 WHERE id = 2; }
step f_reuse { INSERT INTO items VALUES (2, 'again'); }
step f_items { SELECT id, val FROM items ORDER BY id; }
step f_high { SELECT id, val FROM items WHERE id >= 900 ORDER BY id; }
step f_u1 { UPDATE users SET n = 1 WHERE id = 1; }
step f_u3_dup { INSERT INTO users VALUES (3, 'b@x', 0); }
step f_u1_dup { UPDATE users SET email = 'b@x' WHERE id = 1; }
step f_u5 { INSERT INTO users VALUES (5, 'c@x', 0); }
step f_u7 { DELETE FROM users WHERE id = 2; INSERT INTO users VALUES (7, 'b@x', 0); }
step f_u9 { UPDATE users SET email = 'z@x' WHERE id = 1; INSERT INTO users VALUES (9, 'a@x', 0); }
step f_u10 { INSERT INTO users VALUES (10, NULL, 0), (11, NULL, 0); }
step f_u12_dup { INSERT INTO users VALUES (12, 'z@x', 0); }
step f_users { SELECT id, coalesce(email, '-'), n FROM users ORDER BY id; }

session on_main
setup { SET client_min_messages = warning; SET statement_timeout = '20s'; }
step m_pairs_insert { INSERT INTO pairs VALUES (2, 'y', 'main'); }
step m_pairs { SELECT a, b, v FROM pairs ORDER BY b, a; }
step m_diff_pairs { SELECT jsonb_build_array(pk, op, old_row, new_row) FROM rowbranch.diff('f') WHERE tbl = 'pairs'::regclass ORDER BY pk::text; }
step m_named { SELECT * FROM named ORDER BY 1; }
step m_diff_named { SELECT jsonb_build_array(pk, op, old_row, new_row) FROM rowbranch.diff('f') WHERE tbl = 'named'::regclass ORDER BY pk::text; }
step m_ids { SELECT * FROM ids ORDER BY 1; }
step m_diff_ids { SELECT jsonb_build_array(pk, op, old_row, new_row) FROM rowbranch.diff('f') WHERE tbl = 'ids'::regclass ORDER BY pk::text; }
step m_count70 { SELECT count(*) FROM items WHERE id = 70; }
step m_items { SELECT id, val FROM items ORDER BY id; }
step m_insert70 { INSERT INTO items VALUES (70, 'main-70'); }
step m_i950 { INSERT INTO items VALUES (950, 'on-main'); }
step m_v950 { SELECT val FROM items WHERE id = 950; }
step m_u4 { INSERT INTO users VALUES (4, 'c@x', 0); }
step m_u6_dup { INSERT INTO users VALUES (6, 'c@x', 0); }
step m_u8_dup { INSERT INTO users VALUES (8, 'b@x', 0); }
step m_u2_dup { UPDATE users SET email = 'a@x' WHERE id = 2; }
step m_users { SELECT id, coalesce(email, '-'), n FROM users ORDER BY id; }

session first_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step fi_begin { BEGIN; }
step fi_900 { INSERT INTO items VALUES (900, 'first-900'); }
step fi_901 { INSERT INTO items VALUES (901, 'first-901'); }
step fi_950 { INSERT INTO items VALUES (950, 'first-950'); }
step fi_commit { COMMIT; }
step fi_rollback { ROLLBACK; }

session second_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step se_900 { INSERT INTO items VALUES (900, 'second'); }
step se_901 { INSERT INTO items VALUES (901, 'second'); }

session on_g
setup { SET client_min_messages = warning; SET statement_timeout = '20s'; SET rowbranch.branch = 'g'; }
step g_i950 { INSERT INTO items VALUES (950, 'on-g'); }
step g_v950 { SELECT val FROM items WHERE id = 950; }
step g_users { SELECT id, coalesce(email, '-'), n FROM users ORDER BY id; }

permutation
  f_pairs_write f_pairs_dup m_pairs_insert f_pairs m_pairs m_diff_pairs
  f_named_write f_named_dup f_named m_named m_diff_named
  f_ids_write f_ids_dup m_ids m_diff_ids
  f_move m_count70 m_items f_reuse m_insert70 f_items m_items
  fi_begin fi_900 se_900 fi_commit f_high
  fi_begin fi_901 se_901 fi_rollback f_high
  fi_begin fi_950 g_i950 m_i950 fi_commit f_high g_v950 m_v950
  f_u1 f_u3_dup f_u1_dup m_u4 f_u5 m_u6_dup f_u7 m_u8_dup f_u9 m_u2_dup f_u10 f_u12_dup
  f_users m_users g_users
