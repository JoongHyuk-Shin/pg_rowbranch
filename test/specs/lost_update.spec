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
step hf_plus_a3 { UPDATE items SET val = val || '+A' WHERE id = 3; }
step hf_plus_a1 { UPDATE items SET val = val || '+A' WHERE id = 1; }
step hf_delete2 { DELETE FROM items WHERE id = 2; }
step hf_moved4 { UPDATE items SET val = 'moved' WHERE id = 4; }
step hf_kept6 { UPDATE items SET val = 'kept' WHERE id = 6; }
step hf_plus_c5 { UPDATE items SET val = val || '+C' WHERE id = 5; }
step hf_delete1 { DELETE FROM items WHERE id = 1; }
step hf_debit { UPDATE accounts SET balance = balance - 10 WHERE id = 1; }
step hf_commit { COMMIT; }

session wait_f
setup { SET client_min_messages = warning; SET rowbranch.branch = 'f'; }
step wf_plus_b3 { UPDATE items SET val = val || '+B' WHERE id = 3; }
step wf_read3 { SELECT val FROM items WHERE id = 3; }
step wf_plus_b1 { UPDATE items SET val = val || '+B' WHERE id = 1; }
step wf_read1 { SELECT val FROM items WHERE id = 1; }
step wf_plus_b2 { UPDATE items SET val = val || '+B' WHERE id = 2; }
step wf_read2 { SELECT val FROM items WHERE id = 2; }
step wf_if_v4 { UPDATE items SET val = val || '+B' WHERE val = 'v4' RETURNING val; }
step wf_read4 { SELECT val FROM items WHERE id = 4; }
step wf_if_own6 { DELETE FROM items WHERE val = 'own6' RETURNING id; }
step wf_read6 { SELECT val FROM items WHERE id = 6; }
step wf_plus_d { UPDATE items SET val = val || '+D' WHERE id IN (3, 5) RETURNING val; }
step wf_read35 { SELECT val FROM items WHERE id IN (3, 5) ORDER BY id; }
step wf_delete14 { DELETE FROM items WHERE id IN (1, 4) RETURNING id; }
step wf_read14 { SELECT id FROM items WHERE id IN (1, 4); }
step wf_debit { UPDATE accounts SET balance = balance - 10 WHERE id = 1 RETURNING balance; }
step wf_balance { SELECT balance FROM accounts WHERE id = 1; }
step wf_items { SELECT id, val FROM items ORDER BY id; }
step wf_accounts { SELECT id, owner, balance FROM accounts ORDER BY id; }

session hold_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step hm_begin { BEGIN; }
step hm_plus_a5 { UPDATE items SET val = val || '+A' WHERE id = 5; }
step hm_commit { COMMIT; }

session wait_main
setup { SET client_min_messages = warning; SET rowbranch.branch = 'main'; }
step wm_plus_b5 { UPDATE items SET val = val || '+B' WHERE id = 5 RETURNING val; }
step wm_read5 { SELECT val FROM items WHERE id = 5; }

session on_main
setup { SET client_min_messages = warning; }
step m_items { SELECT id, val FROM items ORDER BY id; }
step m_accounts { SELECT id, owner, balance FROM accounts ORDER BY id; }
step m_diff { SELECT tbl::text, pk ->> 'id', op, coalesce(new_row ->> 'val', new_row ->> 'balance', '-') FROM rowbranch.diff('f') ORDER BY 1, 2; }

session on_g
setup { SET client_min_messages = warning; SET rowbranch.branch = 'g'; }
step g_items { SELECT id, val FROM items ORDER BY id; }

permutation
  hf_begin hf_plus_a3 wf_plus_b3 hf_commit wf_read3
  hf_begin hf_plus_a1 wf_plus_b1 hf_commit wf_read1
  hf_begin hf_delete2 wf_plus_b2 hf_commit wf_read2
  hm_begin hm_plus_a5 wm_plus_b5 hm_commit wm_read5
  hf_begin hf_moved4 wf_if_v4 hf_commit wf_read4
  hf_begin hf_kept6 wf_if_own6 hf_commit wf_read6
  hf_begin hf_plus_c5 wf_plus_d hf_commit wf_read35
  hf_begin hf_delete1 wf_delete14 hf_commit wf_read14
  hf_begin hf_debit wf_debit hf_commit wf_balance
  hf_begin hf_debit wf_debit hf_commit wf_balance
  wf_items m_items g_items wf_accounts m_accounts m_diff
