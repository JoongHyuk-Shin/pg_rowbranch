\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE acct (id int PRIMARY KEY, email text NOT NULL, slot int, gone boolean NOT NULL DEFAULT false, body text);
CREATE UNIQUE INDEX acct_email_key ON acct (lower(email));
CREATE UNIQUE INDEX acct_slot_key ON acct (slot) WHERE NOT gone;
INSERT INTO acct VALUES (1, 'a@x.org', 1, false, 'a'), (2, 'b@x.org', 2, false, 'b'), (3, 'c@x.org', 3, true, 'c'), (4, 'd@x.org', 4, false, 'd'), (5, 'e@x.org', 5, false, 'e');
CREATE TABLE acct_m (id int PRIMARY KEY, email text NOT NULL, slot int, gone boolean NOT NULL DEFAULT false, body text);
CREATE UNIQUE INDEX acct_m_email_key ON acct_m (lower(email));
CREATE UNIQUE INDEX acct_m_slot_key ON acct_m (slot) WHERE NOT gone;
INSERT INTO acct_m VALUES (1, 'a@x.org', 1, false, 'a'), (2, 'b@x.org', 2, false, 'b'), (3, 'c@x.org', 3, true, 'c'), (4, 'd@x.org', 4, false, 'd'), (5, 'e@x.org', 5, false, 'e');
CREATE TABLE acct_f_plain (id int PRIMARY KEY, email text NOT NULL, slot int, gone boolean NOT NULL DEFAULT false, body text);
CREATE UNIQUE INDEX acct_f_plain_email_key ON acct_f_plain (lower(email));
CREATE UNIQUE INDEX acct_f_plain_slot_key ON acct_f_plain (slot) WHERE NOT gone;
INSERT INTO acct_f_plain VALUES (1, 'a@x.org', 1, false, 'a'), (2, 'b@x.org', 2, false, 'b'), (3, 'c@x.org', 3, true, 'c'), (4, 'd@x.org', 4, false, 'd'), (5, 'e@x.org', 5, false, 'e');
CREATE TABLE acct_m_plain (id int PRIMARY KEY, email text NOT NULL, slot int, gone boolean NOT NULL DEFAULT false, body text);
CREATE UNIQUE INDEX acct_m_plain_email_key ON acct_m_plain (lower(email));
CREATE UNIQUE INDEX acct_m_plain_slot_key ON acct_m_plain (slot) WHERE NOT gone;
INSERT INTO acct_m_plain VALUES (1, 'a@x.org', 1, false, 'a'), (2, 'b@x.org', 2, false, 'b'), (3, 'c@x.org', 3, true, 'c'), (4, 'd@x.org', 4, false, 'd'), (5, 'e@x.org', 5, false, 'e');
CREATE TABLE acct_start (id int PRIMARY KEY, email text NOT NULL, slot int, gone boolean NOT NULL DEFAULT false, body text);
CREATE UNIQUE INDEX acct_start_email_key ON acct_start (lower(email));
CREATE UNIQUE INDEX acct_start_slot_key ON acct_start (slot) WHERE NOT gone;
INSERT INTO acct_start VALUES (1, 'a@x.org', 1, false, 'a'), (2, 'b@x.org', 2, false, 'b'), (3, 'c@x.org', 3, true, 'c'), (4, 'd@x.org', 4, false, 'd'), (5, 'e@x.org', 5, false, 'e');
SELECT rowbranch.enable('acct');
SELECT rowbranch.enable('acct_m');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (10, 'A@X.org', 10) ON CONFLICT (lower(email)) DO UPDATE SET body = 'again' RETURNING id, email, slot, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (10, 'A@X.org', 10) ON CONFLICT (lower(email)) DO UPDATE SET body = 'again' RETURNING id, email, slot, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (11, 'new@x.org', 11) ON CONFLICT (lower(email)) DO UPDATE SET body = 'again' RETURNING id, email, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (11, 'new@x.org', 11) ON CONFLICT (lower(email)) DO UPDATE SET body = 'again' RETURNING id, email, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (12, 'B@x.org', 12) ON CONFLICT (lower(email)) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (12, 'B@x.org', 12) ON CONFLICT (lower(email)) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot, body) VALUES (13, 'm@x.org', 2, 'taken') ON CONFLICT (slot) WHERE NOT gone DO UPDATE SET body = EXCLUDED.body RETURNING id, slot, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot, body) VALUES (13, 'm@x.org', 2, 'taken') ON CONFLICT (slot) WHERE NOT gone DO UPDATE SET body = EXCLUDED.body RETURNING id, slot, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot, gone) VALUES (14, 'f@x.org', 2, true) ON CONFLICT (slot) WHERE NOT gone DO NOTHING RETURNING id, slot, gone;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot, gone) VALUES (14, 'f@x.org', 2, true) ON CONFLICT (slot) WHERE NOT gone DO NOTHING RETURNING id, slot, gone;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (15, 'g@x.org', 3) ON CONFLICT (slot) WHERE NOT gone DO NOTHING RETURNING id, slot;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (15, 'g@x.org', 3) ON CONFLICT (slot) WHERE NOT gone DO NOTHING RETURNING id, slot;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (1, 'h@x.org', 20) ON CONFLICT (lower(email)) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (1, 'h@x.org', 20) ON CONFLICT (lower(email)) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (16, 'i@x.org', 4) ON CONFLICT (slot) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (16, 'i@x.org', 4) ON CONFLICT (slot) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (17, 'j@x.org', 4) ON CONFLICT (slot) WHERE NOT gone AND slot > 0 DO UPDATE SET body = 'implied' RETURNING id, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (17, 'j@x.org', 4) ON CONFLICT (slot) WHERE NOT gone AND slot > 0 DO UPDATE SET body = 'implied' RETURNING id, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (18, 'k@x.org', 18), (19, 'K@x.org', 19) ON CONFLICT (lower(email)) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (18, 'k@x.org', 18), (19, 'K@x.org', 19) ON CONFLICT (lower(email)) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (20, 'A@x.org', 20) ON CONFLICT (lower(email)) DO UPDATE SET email = EXCLUDED.email, slot = EXCLUDED.slot WHERE acct_f_plain.body IS NOT NULL RETURNING id, email, slot;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (20, 'A@x.org', 20) ON CONFLICT (lower(email)) DO UPDATE SET email = EXCLUDED.email, slot = EXCLUDED.slot WHERE acct.body IS NOT NULL RETURNING id, email, slot;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (21, 'l@x.org', 21) ON CONFLICT (upper(email)) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (21, 'l@x.org', 21) ON CONFLICT (upper(email)) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (22, 'n@x.org', 5) ON CONFLICT (lower(email)) DO UPDATE SET body = 'other index';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (22, 'n@x.org', 5) ON CONFLICT (lower(email)) DO UPDATE SET body = 'other index';
\c
SET client_min_messages = warning;
DELETE FROM acct_f_plain WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM acct WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (23, 'B@X.ORG', 2) ON CONFLICT (lower(email)) DO UPDATE SET body = 'never' RETURNING id, email, slot, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (23, 'B@X.ORG', 2) ON CONFLICT (lower(email)) DO UPDATE SET body = 'never' RETURNING id, email, slot, body;
\c
SET client_min_messages = warning;
UPDATE acct_f_plain SET gone = true WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE acct SET gone = true WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain (id, email, slot) VALUES (24, 'o@x.org', 4) ON CONFLICT (slot) WHERE NOT gone DO UPDATE SET body = 'never' RETURNING id, slot, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct (id, email, slot) VALUES (24, 'o@x.org', 4) ON CONFLICT (slot) WHERE NOT gone DO UPDATE SET body = 'never' RETURNING id, slot, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_f_plain AS a (id, email, slot) VALUES (25, 'E@x.org', 25) ON CONFLICT (lower(email)) DO UPDATE SET body = a.body || '+' || EXCLUDED.email RETURNING old.body, new.body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO acct AS a (id, email, slot) VALUES (25, 'E@x.org', 25) ON CONFLICT (lower(email)) DO UPDATE SET body = a.body || '+' || EXCLUDED.email RETURNING old.body, new.body;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM acct_f_plain r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM acct r ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (10, 'A@X.org', 10) ON CONFLICT (lower(email)) DO UPDATE SET body = 'again' RETURNING id, email, slot, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (10, 'A@X.org', 10) ON CONFLICT (lower(email)) DO UPDATE SET body = 'again' RETURNING id, email, slot, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (11, 'new@x.org', 11) ON CONFLICT (lower(email)) DO UPDATE SET body = 'again' RETURNING id, email, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (11, 'new@x.org', 11) ON CONFLICT (lower(email)) DO UPDATE SET body = 'again' RETURNING id, email, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (12, 'B@x.org', 12) ON CONFLICT (lower(email)) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (12, 'B@x.org', 12) ON CONFLICT (lower(email)) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot, body) VALUES (13, 'm@x.org', 2, 'taken') ON CONFLICT (slot) WHERE NOT gone DO UPDATE SET body = EXCLUDED.body RETURNING id, slot, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot, body) VALUES (13, 'm@x.org', 2, 'taken') ON CONFLICT (slot) WHERE NOT gone DO UPDATE SET body = EXCLUDED.body RETURNING id, slot, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot, gone) VALUES (14, 'f@x.org', 2, true) ON CONFLICT (slot) WHERE NOT gone DO NOTHING RETURNING id, slot, gone;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot, gone) VALUES (14, 'f@x.org', 2, true) ON CONFLICT (slot) WHERE NOT gone DO NOTHING RETURNING id, slot, gone;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (15, 'g@x.org', 3) ON CONFLICT (slot) WHERE NOT gone DO NOTHING RETURNING id, slot;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (15, 'g@x.org', 3) ON CONFLICT (slot) WHERE NOT gone DO NOTHING RETURNING id, slot;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (1, 'h@x.org', 20) ON CONFLICT (lower(email)) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (1, 'h@x.org', 20) ON CONFLICT (lower(email)) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (16, 'i@x.org', 4) ON CONFLICT (slot) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (16, 'i@x.org', 4) ON CONFLICT (slot) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (17, 'j@x.org', 4) ON CONFLICT (slot) WHERE NOT gone AND slot > 0 DO UPDATE SET body = 'implied' RETURNING id, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (17, 'j@x.org', 4) ON CONFLICT (slot) WHERE NOT gone AND slot > 0 DO UPDATE SET body = 'implied' RETURNING id, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (18, 'k@x.org', 18), (19, 'K@x.org', 19) ON CONFLICT (lower(email)) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (18, 'k@x.org', 18), (19, 'K@x.org', 19) ON CONFLICT (lower(email)) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (20, 'A@x.org', 20) ON CONFLICT (lower(email)) DO UPDATE SET email = EXCLUDED.email, slot = EXCLUDED.slot WHERE acct_m_plain.body IS NOT NULL RETURNING id, email, slot;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (20, 'A@x.org', 20) ON CONFLICT (lower(email)) DO UPDATE SET email = EXCLUDED.email, slot = EXCLUDED.slot WHERE acct_m.body IS NOT NULL RETURNING id, email, slot;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (21, 'l@x.org', 21) ON CONFLICT (upper(email)) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (21, 'l@x.org', 21) ON CONFLICT (upper(email)) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (22, 'n@x.org', 5) ON CONFLICT (lower(email)) DO UPDATE SET body = 'other index';
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (22, 'n@x.org', 5) ON CONFLICT (lower(email)) DO UPDATE SET body = 'other index';
\c
SET client_min_messages = warning;
DELETE FROM acct_m_plain WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM acct_m WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (23, 'B@X.ORG', 2) ON CONFLICT (lower(email)) DO UPDATE SET body = 'never' RETURNING id, email, slot, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (23, 'B@X.ORG', 2) ON CONFLICT (lower(email)) DO UPDATE SET body = 'never' RETURNING id, email, slot, body;
\c
SET client_min_messages = warning;
UPDATE acct_m_plain SET gone = true WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE acct_m SET gone = true WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain (id, email, slot) VALUES (24, 'o@x.org', 4) ON CONFLICT (slot) WHERE NOT gone DO UPDATE SET body = 'never' RETURNING id, slot, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_m (id, email, slot) VALUES (24, 'o@x.org', 4) ON CONFLICT (slot) WHERE NOT gone DO UPDATE SET body = 'never' RETURNING id, slot, body;
\c
SET client_min_messages = warning;
INSERT INTO acct_m_plain AS a (id, email, slot) VALUES (25, 'E@x.org', 25) ON CONFLICT (lower(email)) DO UPDATE SET body = a.body || '+' || EXCLUDED.email RETURNING old.body, new.body;
\c
SET client_min_messages = warning;
INSERT INTO acct_m AS a (id, email, slot) VALUES (25, 'E@x.org', 25) ON CONFLICT (lower(email)) DO UPDATE SET body = a.body || '+' || EXCLUDED.email RETURNING old.body, new.body;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM acct_m_plain r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM acct_m r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM acct_start r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM acct r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(cur.id, was.id), CASE WHEN was.id IS NULL THEN 'insert' WHEN cur.id IS NULL THEN 'delete' ELSE 'update' END FROM acct_f_plain cur FULL JOIN acct_start was ON cur.id = was.id WHERE cur.id IS NULL OR was.id IS NULL OR to_jsonb(cur) IS DISTINCT FROM to_jsonb(was) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'acct'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM acct_f_plain r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM acct r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE acct_f_plain, acct_m_plain, acct_start, acct, acct_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
