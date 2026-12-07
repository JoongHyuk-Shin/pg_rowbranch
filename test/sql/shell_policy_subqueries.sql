\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_policy_subqueries;
DROP ROLE IF EXISTS rb_ps_alice;
DROP ROLE IF EXISTS rb_ps_bob;
DROP ROLE IF EXISTS rb_ps_carol;
CREATE DATABASE rb_policy_subqueries;
CREATE ROLE rb_ps_alice;
CREATE ROLE rb_ps_bob;
CREATE ROLE rb_ps_carol;
\c rb_policy_subqueries :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
GRANT USAGE ON SCHEMA rowbranch TO rb_ps_alice;
GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO rb_ps_alice;
GRANT CREATE ON SCHEMA public TO rb_ps_alice, rb_ps_bob;
CREATE TABLE items (id int PRIMARY KEY, owner text NOT NULL, team text NOT NULL, body text) \;
INSERT INTO items VALUES (1, 'rb_ps_bob', 'red', 'b1'), (2, 'rb_ps_carol', 'red', 'c2'), (3, 'rb_ps_alice', 'blue', 'a3'), (4, 'rb_ps_alice', 'gray', 'a4') \;
CREATE TABLE shares (grp text, member text, PRIMARY KEY (grp, member)) \;
INSERT INTO shares VALUES ('red', 'rb_ps_bob'), ('red', 'rb_ps_carol'), ('gray', 'rb_ps_carol') \;
ALTER TABLE items OWNER TO rb_ps_alice \;
ALTER TABLE shares OWNER TO rb_ps_alice \;
ALTER TABLE items ENABLE ROW LEVEL SECURITY \;
ALTER TABLE shares ENABLE ROW LEVEL SECURITY \;
GRANT SELECT, INSERT, UPDATE, DELETE ON items TO rb_ps_bob, rb_ps_carol \;
GRANT SELECT ON shares TO rb_ps_bob, rb_ps_carol;
CREATE TABLE items_main (id int PRIMARY KEY, owner text NOT NULL, team text NOT NULL, body text) \;
INSERT INTO items_main VALUES (1, 'rb_ps_bob', 'red', 'b1'), (2, 'rb_ps_carol', 'red', 'c2'), (3, 'rb_ps_alice', 'blue', 'a3'), (4, 'rb_ps_alice', 'gray', 'a4') \;
CREATE TABLE shares_main (grp text, member text, PRIMARY KEY (grp, member)) \;
INSERT INTO shares_main VALUES ('red', 'rb_ps_bob'), ('red', 'rb_ps_carol'), ('gray', 'rb_ps_carol') \;
ALTER TABLE items_main OWNER TO rb_ps_alice \;
ALTER TABLE shares_main OWNER TO rb_ps_alice \;
ALTER TABLE items_main ENABLE ROW LEVEL SECURITY \;
ALTER TABLE shares_main ENABLE ROW LEVEL SECURITY \;
GRANT SELECT, INSERT, UPDATE, DELETE ON items_main TO rb_ps_bob, rb_ps_carol \;
GRANT SELECT ON shares_main TO rb_ps_bob, rb_ps_carol;
CREATE TABLE items_f (id int PRIMARY KEY, owner text NOT NULL, team text NOT NULL, body text) \;
INSERT INTO items_f VALUES (1, 'rb_ps_bob', 'red', 'b1'), (2, 'rb_ps_carol', 'red', 'c2'), (3, 'rb_ps_alice', 'blue', 'a3'), (4, 'rb_ps_alice', 'gray', 'a4') \;
CREATE TABLE shares_f (grp text, member text, PRIMARY KEY (grp, member)) \;
INSERT INTO shares_f VALUES ('red', 'rb_ps_bob'), ('red', 'rb_ps_carol'), ('gray', 'rb_ps_carol') \;
ALTER TABLE items_f OWNER TO rb_ps_alice \;
ALTER TABLE shares_f OWNER TO rb_ps_alice \;
ALTER TABLE items_f ENABLE ROW LEVEL SECURITY \;
ALTER TABLE shares_f ENABLE ROW LEVEL SECURITY \;
GRANT SELECT, INSERT, UPDATE, DELETE ON items_f TO rb_ps_bob, rb_ps_carol \;
GRANT SELECT ON shares_f TO rb_ps_bob, rb_ps_carol;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE early (id int PRIMARY KEY, team text NOT NULL);
CREATE TABLE early_main (id int PRIMARY KEY, team text NOT NULL);
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO early VALUES (1, 'red'), (2, 'blue');
ALTER TABLE early OWNER TO rb_ps_alice;
GRANT SELECT ON early TO rb_ps_bob;
ALTER TABLE early ENABLE ROW LEVEL SECURITY;
CREATE POLICY early_share ON early USING (EXISTS (SELECT 1 FROM shares_main s WHERE s.grp = team AND s.member = current_user));
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO early_main VALUES (1, 'red'), (2, 'blue');
ALTER TABLE early_main OWNER TO rb_ps_alice;
GRANT SELECT ON early_main TO rb_ps_bob;
ALTER TABLE early_main ENABLE ROW LEVEL SECURITY;
CREATE POLICY early_share ON early_main USING (EXISTS (SELECT 1 FROM shares_main s WHERE s.grp = team AND s.member = current_user));
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE rb_ps_alice;
SELECT rowbranch.enable('items');
SELECT rowbranch.enable('shares');
SELECT rowbranch.enable('early');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO shares VALUES ('blue', 'rb_ps_bob');
RESET rowbranch.branch;
INSERT INTO shares_f VALUES ('blue', 'rb_ps_bob');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET ROLE rb_ps_alice \; CREATE POLICY via_share ON items USING (owner = current_user OR EXISTS (SELECT 1 FROM shares s WHERE s.grp = team AND s.member = current_user)) WITH CHECK (team IN (SELECT s.grp FROM shares s WHERE s.member = current_user));
\c
SET ROLE rb_ps_alice \; CREATE POLICY via_share ON items_main USING (owner = current_user OR EXISTS (SELECT 1 FROM shares_main s WHERE s.grp = team AND s.member = current_user)) WITH CHECK (team IN (SELECT s.grp FROM shares_main s WHERE s.member = current_user));
\c
SET ROLE rb_ps_alice \; CREATE POLICY via_share ON items_f USING (owner = current_user OR EXISTS (SELECT 1 FROM shares_f s WHERE s.grp = team AND s.member = current_user)) WITH CHECK (team IN (SELECT s.grp FROM shares_f s WHERE s.member = current_user));
\c
SET ROLE rb_ps_alice \; CREATE POLICY not_gray ON shares USING (grp <> 'gray');
\c
SET ROLE rb_ps_alice \; CREATE POLICY not_gray ON shares_main USING (grp <> 'gray');
\c
SET ROLE rb_ps_alice \; CREATE POLICY not_gray ON shares_f USING (grp <> 'gray');
\c
SET ROLE rb_ps_bob \; CREATE VIEW items_bob AS SELECT * FROM items \; GRANT SELECT ON items_bob TO rb_ps_carol;
\c
SET ROLE rb_ps_bob \; CREATE VIEW items_main_bob AS SELECT * FROM items_main \; GRANT SELECT ON items_main_bob TO rb_ps_carol;
\c
SET ROLE rb_ps_bob \; CREATE VIEW items_f_bob AS SELECT * FROM items_f \; GRANT SELECT ON items_f_bob TO rb_ps_carol;
\c
SET ROLE rb_ps_alice \; CREATE VIEW items_inv WITH (security_invoker) AS SELECT * FROM items \; GRANT SELECT ON items_inv TO rb_ps_bob, rb_ps_carol;
\c
SET ROLE rb_ps_alice \; CREATE VIEW items_main_inv WITH (security_invoker) AS SELECT * FROM items_main \; GRANT SELECT ON items_main_inv TO rb_ps_bob, rb_ps_carol;
\c
SET ROLE rb_ps_alice \; CREATE VIEW items_f_inv WITH (security_invoker) AS SELECT * FROM items_f \; GRANT SELECT ON items_f_inv TO rb_ps_bob, rb_ps_carol;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ps_bob;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items;
\c
SET ROLE rb_ps_bob;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_main;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ps_carol;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items;
\c
SET ROLE rb_ps_carol;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_main;
\c
SET rowbranch.branch = 'main';
PREPARE p AS SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items;
SET ROLE rb_ps_bob;
EXECUTE p;
RESET ROLE;
SET ROLE rb_ps_carol;
EXECUTE p;
RESET ROLE;
EXECUTE p;
\c
PREPARE p AS SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_main;
SET ROLE rb_ps_bob;
EXECUTE p;
RESET ROLE;
SET ROLE rb_ps_carol;
EXECUTE p;
RESET ROLE;
EXECUTE p;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ps_carol;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_bob;
\c
SET ROLE rb_ps_carol;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_main_bob;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ps_carol;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_inv;
\c
SET ROLE rb_ps_carol;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_main_inv;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ps_bob;
INSERT INTO items VALUES (10, 'rb_ps_bob', 'blue', 'new') RETURNING id;
\c
SET ROLE rb_ps_bob;
INSERT INTO items_main VALUES (10, 'rb_ps_bob', 'blue', 'new') RETURNING id;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ps_bob;
INSERT INTO items VALUES (2, 'rb_ps_carol', 'red', 'up') ON CONFLICT (id) DO UPDATE SET body = excluded.body RETURNING id, body;
\c
SET ROLE rb_ps_bob;
INSERT INTO items_main VALUES (2, 'rb_ps_carol', 'red', 'up') ON CONFLICT (id) DO UPDATE SET body = excluded.body RETURNING id, body;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ps_bob;
INSERT INTO items VALUES (1, 'rb_ps_bob', 'gray', 'g') ON CONFLICT (id) DO UPDATE SET team = excluded.team RETURNING id;
\c
SET ROLE rb_ps_bob;
INSERT INTO items_main VALUES (1, 'rb_ps_bob', 'gray', 'g') ON CONFLICT (id) DO UPDATE SET team = excluded.team RETURNING id;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ps_bob;
UPDATE items SET body = 'by bob' WHERE id = 2 RETURNING id;
DELETE FROM items WHERE team = 'red' AND owner <> current_user RETURNING id;
\c
SET ROLE rb_ps_bob;
UPDATE items_main SET body = 'by bob' WHERE id = 2 RETURNING id;
DELETE FROM items_main WHERE team = 'red' AND owner <> current_user RETURNING id;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items;
SELECT string_agg(grp || ':' || member, ' ' ORDER BY grp, member) FROM shares;
\c
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_main;
SELECT string_agg(grp || ':' || member, ' ' ORDER BY grp, member) FROM shares_main;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ps_bob;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items;
\c
SET ROLE rb_ps_bob;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_f;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ps_carol;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items;
\c
SET ROLE rb_ps_carol;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_f;
\c
SET rowbranch.branch = 'f';
PREPARE p AS SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items;
SET ROLE rb_ps_bob;
EXECUTE p;
RESET ROLE;
SET ROLE rb_ps_carol;
EXECUTE p;
RESET ROLE;
EXECUTE p;
\c
PREPARE p AS SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_f;
SET ROLE rb_ps_bob;
EXECUTE p;
RESET ROLE;
SET ROLE rb_ps_carol;
EXECUTE p;
RESET ROLE;
EXECUTE p;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ps_carol;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_bob;
\c
SET ROLE rb_ps_carol;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_f_bob;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ps_carol;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_inv;
\c
SET ROLE rb_ps_carol;
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_f_inv;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ps_bob;
INSERT INTO items VALUES (20, 'rb_ps_bob', 'blue', 'new') RETURNING id;
\c
SET ROLE rb_ps_bob;
INSERT INTO items_f VALUES (20, 'rb_ps_bob', 'blue', 'new') RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ps_bob;
INSERT INTO items VALUES (2, 'rb_ps_carol', 'red', 'up') ON CONFLICT (id) DO UPDATE SET body = excluded.body RETURNING id, body;
\c
SET ROLE rb_ps_bob;
INSERT INTO items_f VALUES (2, 'rb_ps_carol', 'red', 'up') ON CONFLICT (id) DO UPDATE SET body = excluded.body RETURNING id, body;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ps_bob;
INSERT INTO items VALUES (1, 'rb_ps_bob', 'gray', 'g') ON CONFLICT (id) DO UPDATE SET team = excluded.team RETURNING id;
\c
SET ROLE rb_ps_bob;
INSERT INTO items_f VALUES (1, 'rb_ps_bob', 'gray', 'g') ON CONFLICT (id) DO UPDATE SET team = excluded.team RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ps_bob;
UPDATE items SET body = 'by bob' WHERE id = 2 RETURNING id;
DELETE FROM items WHERE team = 'red' AND owner <> current_user RETURNING id;
\c
SET ROLE rb_ps_bob;
UPDATE items_f SET body = 'by bob' WHERE id = 2 RETURNING id;
DELETE FROM items_f WHERE team = 'red' AND owner <> current_user RETURNING id;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items;
SELECT string_agg(grp || ':' || member, ' ' ORDER BY grp, member) FROM shares;
\c
SELECT string_agg(id || ':' || owner || ':' || team || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM items_f;
SELECT string_agg(grp || ':' || member, ' ' ORDER BY grp, member) FROM shares_f;
\c
SET ROLE rb_ps_bob;
SELECT string_agg(id::text, ' ' ORDER BY id) FROM early;
\c
SET ROLE rb_ps_bob;
SELECT string_agg(id::text, ' ' ORDER BY id) FROM early_main;
\c
SET ROLE rb_ps_alice \; CREATE POLICY back ON shares USING (EXISTS (SELECT 1 FROM items i WHERE i.team = grp));
\c
SET ROLE rb_ps_alice \; CREATE POLICY back ON shares_main USING (EXISTS (SELECT 1 FROM items_main i WHERE i.team = grp));
\c
SET ROLE rb_ps_alice \; CREATE POLICY back ON shares_f USING (EXISTS (SELECT 1 FROM items_f i WHERE i.team = grp));
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ps_bob;
SELECT count(*) FROM items;
\c
SET ROLE rb_ps_bob;
SELECT count(*) FROM items_main;
\c
SELECT 1;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_policy_subqueries;
DROP OWNED BY rb_ps_alice, rb_ps_bob, rb_ps_carol;
DROP ROLE rb_ps_alice, rb_ps_bob, rb_ps_carol;
