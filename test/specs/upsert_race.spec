setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
  INSERT INTO items VALUES (1, 'v1'), (2, 'v2'), (3, 'v3'), (4, 'v4'), (5, 'v5'), (6, 'v6');
  CREATE TABLE accounts (id int PRIMARY KEY, owner text NOT NULL UNIQUE, balance int NOT NULL);
  INSERT INTO accounts VALUES (1, 'ann', 100), (2, 'bob', 50);
  SELECT rowbranch.enable('items');
  SELECT rowbranch.enable('accounts');
  SELECT rowbranch.create_branch('f');
  SELECT rowbranch.create_branch('g');
  SET rowbranch.branch = 'f';
  UPDATE items SET val = 'own' || id WHERE id IN (3, 6);
  DELETE FROM items WHERE id = 1;
  RESET rowbranch.branch;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE items, accounts;
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session hold_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step hf_begin { BEGIN; }
step hf_a50 { INSERT INTO items VALUES (50, 'A') ON CONFLICT (id) DO UPDATE SET val = items.val || '+A'; }
step hf_a1 { INSERT INTO items VALUES (1, 'A') ON CONFLICT (id) DO UPDATE SET val = items.val || '+A'; }
step hf_a2 { INSERT INTO items VALUES (2, 'A') ON CONFLICT (id) DO UPDATE SET val = items.val || '+A'; }
step hf_n52 { INSERT INTO items VALUES (52, 'A') ON CONFLICT DO NOTHING; }
step hf_commit { COMMIT; }

session late_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step lf_b50 { INSERT INTO items VALUES (50, 'B') ON CONFLICT (id) DO UPDATE SET val = items.val || '+B' RETURNING val; }
step lf_b1 { INSERT INTO items VALUES (1, 'B') ON CONFLICT (id) DO UPDATE SET val = items.val || '+B' RETURNING val; }
step lf_b2 { INSERT INTO items VALUES (2, 'B') ON CONFLICT (id) DO UPDATE SET val = items.val || '+B' RETURNING val; }
step lf_n52 { INSERT INTO items VALUES (52, 'B') ON CONFLICT DO NOTHING RETURNING val; }
step lf_read50 { SELECT val FROM items WHERE id = 50; }
step lf_read1 { SELECT val FROM items WHERE id = 1; }
step lf_read2 { SELECT val FROM items WHERE id = 2; }
step lf_read52 { SELECT val FROM items WHERE id = 52; }
step lf_items { SELECT id, val FROM items ORDER BY id; }

session hold_main
setup { SET client_min_messages = warning; }
step hm_begin { BEGIN; }
step hm_a51 { INSERT INTO items VALUES (51, 'A') ON CONFLICT (id) DO UPDATE SET val = items.val || '+A'; }
step hm_commit { COMMIT; }

session late_main
setup { SET client_min_messages = warning; }
step lm_b51 { INSERT INTO items VALUES (51, 'B') ON CONFLICT (id) DO UPDATE SET val = items.val || '+B' RETURNING val; }
step lm_read51 { SELECT val FROM items WHERE id = 51; }
step lm_items { SELECT id, val FROM items ORDER BY id; }

session on_g
setup { SET client_min_messages = warning; SET rowbranch.branch = 'g'; }
step g_items { SELECT id, val FROM items ORDER BY id; }

permutation
  hf_begin hf_a50 lf_b50 hf_commit lf_read50
  hm_begin hm_a51 lm_b51 hm_commit lm_read51
  hf_begin hf_a1 lf_b1 hf_commit lf_read1
  hf_begin hf_a2 lf_b2 hf_commit lf_read2
  hf_begin hf_n52 lf_n52 hf_commit lf_read52
  lf_items lm_items g_items
