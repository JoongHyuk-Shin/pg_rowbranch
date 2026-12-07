\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_policy_changes;
DROP ROLE IF EXISTS rb_pc_alice;
DROP ROLE IF EXISTS rb_pc_bob;
DROP ROLE IF EXISTS rb_pc_carol;
CREATE DATABASE rb_policy_changes;
CREATE ROLE rb_pc_alice;
CREATE ROLE rb_pc_bob;
CREATE ROLE rb_pc_carol;
\c rb_policy_changes :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
GRANT USAGE ON SCHEMA rowbranch TO rb_pc_alice;
GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO rb_pc_alice;
CREATE TABLE gate (id int PRIMARY KEY, owner text NOT NULL, team text NOT NULL, body text) \;
INSERT INTO gate VALUES (1, 'rb_pc_bob', 'red', 'b1'), (2, 'rb_pc_carol', 'red', 'c2'), (3, 'rb_pc_alice', 'blue', 'a3'), (4, 'rb_pc_carol', 'gray', 'c4') \;
ALTER TABLE gate OWNER TO rb_pc_alice \;
ALTER TABLE gate ENABLE ROW LEVEL SECURITY \;
CREATE POLICY own ON gate USING (owner = current_user) \;
GRANT SELECT, INSERT, UPDATE, DELETE ON gate TO rb_pc_bob, rb_pc_carol;
CREATE TABLE gate_main (id int PRIMARY KEY, owner text NOT NULL, team text NOT NULL, body text) \;
INSERT INTO gate_main VALUES (1, 'rb_pc_bob', 'red', 'b1'), (2, 'rb_pc_carol', 'red', 'c2'), (3, 'rb_pc_alice', 'blue', 'a3'), (4, 'rb_pc_carol', 'gray', 'c4') \;
ALTER TABLE gate_main OWNER TO rb_pc_alice \;
ALTER TABLE gate_main ENABLE ROW LEVEL SECURITY \;
CREATE POLICY own ON gate_main USING (owner = current_user) \;
GRANT SELECT, INSERT, UPDATE, DELETE ON gate_main TO rb_pc_bob, rb_pc_carol;
CREATE TABLE gate_f (id int PRIMARY KEY, owner text NOT NULL, team text NOT NULL, body text) \;
INSERT INTO gate_f VALUES (1, 'rb_pc_bob', 'red', 'b1'), (2, 'rb_pc_carol', 'red', 'c2'), (3, 'rb_pc_alice', 'blue', 'a3'), (4, 'rb_pc_carol', 'gray', 'c4') \;
ALTER TABLE gate_f OWNER TO rb_pc_alice \;
ALTER TABLE gate_f ENABLE ROW LEVEL SECURITY \;
CREATE POLICY own ON gate_f USING (owner = current_user) \;
GRANT SELECT, INSERT, UPDATE, DELETE ON gate_f TO rb_pc_bob, rb_pc_carol;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE rb_pc_alice;
SELECT rowbranch.enable('gate');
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
UPDATE gate SET body = 'f2' WHERE id = 2;
RESET rowbranch.branch;
UPDATE gate_f SET body = 'f2' WHERE id = 2;
UPDATE gate SET body = 'm2' WHERE id = 2;
UPDATE gate_main SET body = 'm2' WHERE id = 2;
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET ROLE rb_pc_alice \; CREATE POLICY bob_all ON gate TO rb_pc_bob USING (true) WITH CHECK (true);
\c
SET ROLE rb_pc_alice \; CREATE POLICY bob_all ON gate_main TO rb_pc_bob USING (true) WITH CHECK (true);
\c
SET ROLE rb_pc_alice \; CREATE POLICY bob_all ON gate_f TO rb_pc_bob USING (true) WITH CHECK (true);
\c
SET ROLE rb_pc_alice \; ALTER TABLE gate FORCE ROW LEVEL SECURITY;
\c
SET ROLE rb_pc_alice \; ALTER TABLE gate_main FORCE ROW LEVEL SECURITY;
\c
SET ROLE rb_pc_alice \; ALTER TABLE gate_f FORCE ROW LEVEL SECURITY;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_bob;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SET ROLE rb_pc_bob;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_main;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_main;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_alice;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SET ROLE rb_pc_alice;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_main;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_bob;
INSERT INTO gate VALUES (10, 'rb_pc_carol', 'red', 'by bob') RETURNING id;
\c
SET ROLE rb_pc_bob;
INSERT INTO gate_main VALUES (10, 'rb_pc_carol', 'red', 'by bob') RETURNING id;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_bob;
UPDATE gate SET body = 'set by bob' WHERE id = 4 RETURNING id, body;
\c
SET ROLE rb_pc_bob;
UPDATE gate_main SET body = 'set by bob' WHERE id = 4 RETURNING id, body;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_bob;
INSERT INTO gate VALUES (2, 'rb_pc_carol', 'red', 'x') ON CONFLICT (id) DO UPDATE SET body = 'upserted by bob' RETURNING id, body;
\c
SET ROLE rb_pc_bob;
INSERT INTO gate_main VALUES (2, 'rb_pc_carol', 'red', 'x') ON CONFLICT (id) DO UPDATE SET body = 'upserted by bob' RETURNING id, body;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_alice;
INSERT INTO gate VALUES (11, 'rb_pc_bob', 'red', 'x');
\c
SET ROLE rb_pc_alice;
INSERT INTO gate_main VALUES (11, 'rb_pc_bob', 'red', 'x');
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_alice;
UPDATE gate SET body = 'x' WHERE id = 1 RETURNING id;
\c
SET ROLE rb_pc_alice;
UPDATE gate_main SET body = 'x' WHERE id = 1 RETURNING id;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_alice;
COPY gate FROM STDIN;
\.
\c
SET ROLE rb_pc_alice;
COPY gate_main FROM STDIN;
\.
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_alice;
INSERT INTO gate VALUES (3, 'rb_pc_alice', 'blue', 'x') ON CONFLICT (id) DO UPDATE SET body = 'upserted by alice' RETURNING id, body;
\c
SET ROLE rb_pc_alice;
INSERT INTO gate_main VALUES (3, 'rb_pc_alice', 'blue', 'x') ON CONFLICT (id) DO UPDATE SET body = 'upserted by alice' RETURNING id, body;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_alice;
PREPARE seen AS SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
EXECUTE seen;
ALTER TABLE gate NO FORCE ROW LEVEL SECURITY;
EXECUTE seen;
ALTER TABLE gate FORCE ROW LEVEL SECURITY;
EXECUTE seen;
\c
SET ROLE rb_pc_alice;
PREPARE seen AS SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_main;
EXECUTE seen;
ALTER TABLE gate_main NO FORCE ROW LEVEL SECURITY;
EXECUTE seen;
ALTER TABLE gate_main FORCE ROW LEVEL SECURITY;
EXECUTE seen;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_bob;
PREPARE seen AS SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
EXECUTE seen;
RESET ROLE;
ALTER POLICY bob_all ON gate USING (team <> 'gray');
SET ROLE rb_pc_bob;
EXECUTE seen;
RESET ROLE;
ALTER POLICY bob_all ON gate USING (true);
SET ROLE rb_pc_bob;
EXECUTE seen;
\c
SET ROLE rb_pc_bob;
PREPARE seen AS SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_main;
EXECUTE seen;
RESET ROLE;
ALTER POLICY bob_all ON gate_main USING (team <> 'gray');
SET ROLE rb_pc_bob;
EXECUTE seen;
RESET ROLE;
ALTER POLICY bob_all ON gate_main USING (true);
SET ROLE rb_pc_bob;
EXECUTE seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_main;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_bob;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SET ROLE rb_pc_bob;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_f;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_f;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_alice;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SET ROLE rb_pc_alice;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_f;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_bob;
INSERT INTO gate VALUES (20, 'rb_pc_carol', 'red', 'by bob') RETURNING id;
\c
SET ROLE rb_pc_bob;
INSERT INTO gate_f VALUES (20, 'rb_pc_carol', 'red', 'by bob') RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_bob;
UPDATE gate SET body = 'set by bob' WHERE id = 4 RETURNING id, body;
\c
SET ROLE rb_pc_bob;
UPDATE gate_f SET body = 'set by bob' WHERE id = 4 RETURNING id, body;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_bob;
INSERT INTO gate VALUES (2, 'rb_pc_carol', 'red', 'x') ON CONFLICT (id) DO UPDATE SET body = 'upserted by bob' RETURNING id, body;
\c
SET ROLE rb_pc_bob;
INSERT INTO gate_f VALUES (2, 'rb_pc_carol', 'red', 'x') ON CONFLICT (id) DO UPDATE SET body = 'upserted by bob' RETURNING id, body;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_alice;
INSERT INTO gate VALUES (21, 'rb_pc_bob', 'red', 'x');
\c
SET ROLE rb_pc_alice;
INSERT INTO gate_f VALUES (21, 'rb_pc_bob', 'red', 'x');
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_alice;
UPDATE gate SET body = 'x' WHERE id = 1 RETURNING id;
\c
SET ROLE rb_pc_alice;
UPDATE gate_f SET body = 'x' WHERE id = 1 RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_alice;
COPY gate FROM STDIN;
\.
\c
SET ROLE rb_pc_alice;
COPY gate_f FROM STDIN;
\.
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_alice;
INSERT INTO gate VALUES (3, 'rb_pc_alice', 'blue', 'x') ON CONFLICT (id) DO UPDATE SET body = 'upserted by alice' RETURNING id, body;
\c
SET ROLE rb_pc_alice;
INSERT INTO gate_f VALUES (3, 'rb_pc_alice', 'blue', 'x') ON CONFLICT (id) DO UPDATE SET body = 'upserted by alice' RETURNING id, body;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_alice;
PREPARE seen AS SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
EXECUTE seen;
ALTER TABLE gate NO FORCE ROW LEVEL SECURITY;
EXECUTE seen;
ALTER TABLE gate FORCE ROW LEVEL SECURITY;
EXECUTE seen;
\c
SET ROLE rb_pc_alice;
PREPARE seen AS SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_f;
EXECUTE seen;
ALTER TABLE gate_f NO FORCE ROW LEVEL SECURITY;
EXECUTE seen;
ALTER TABLE gate_f FORCE ROW LEVEL SECURITY;
EXECUTE seen;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_bob;
PREPARE seen AS SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
EXECUTE seen;
RESET ROLE;
ALTER POLICY bob_all ON gate USING (team <> 'gray');
SET ROLE rb_pc_bob;
EXECUTE seen;
RESET ROLE;
ALTER POLICY bob_all ON gate USING (true);
SET ROLE rb_pc_bob;
EXECUTE seen;
\c
SET ROLE rb_pc_bob;
PREPARE seen AS SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_f;
EXECUTE seen;
RESET ROLE;
ALTER POLICY bob_all ON gate_f USING (team <> 'gray');
SET ROLE rb_pc_bob;
EXECUTE seen;
RESET ROLE;
ALTER POLICY bob_all ON gate_f USING (true);
SET ROLE rb_pc_bob;
EXECUTE seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_f;
\c
SET ROLE rb_pc_alice \; CREATE POLICY by_schema ON gate FOR SELECT TO rb_pc_carol USING (public.gate.team = 'blue');
\c
SET ROLE rb_pc_alice \; CREATE POLICY by_schema ON gate_main FOR SELECT TO rb_pc_carol USING (public.gate_main.team = 'blue');
\c
SET ROLE rb_pc_alice \; CREATE POLICY by_schema ON gate_f FOR SELECT TO rb_pc_carol USING (public.gate_f.team = 'blue');
\c
SET ROLE rb_pc_alice \; CREATE POLICY by_database ON gate FOR SELECT TO rb_pc_carol USING (rb_policy_changes.public.gate.id = 1);
\c
SET ROLE rb_pc_alice \; CREATE POLICY by_database ON gate_main FOR SELECT TO rb_pc_carol USING (rb_policy_changes.public.gate_main.id = 1);
\c
SET ROLE rb_pc_alice \; CREATE POLICY by_database ON gate_f FOR SELECT TO rb_pc_carol USING (rb_policy_changes.public.gate_f.id = 1);
\c
SET ROLE rb_pc_alice \; CREATE POLICY checked ON gate AS RESTRICTIVE FOR INSERT WITH CHECK (gate.body <> 'no');
\c
SET ROLE rb_pc_alice \; CREATE POLICY checked ON gate_main AS RESTRICTIVE FOR INSERT WITH CHECK (gate_main.body <> 'no');
\c
SET ROLE rb_pc_alice \; CREATE POLICY checked ON gate_f AS RESTRICTIVE FOR INSERT WITH CHECK (gate_f.body <> 'no');
\c
SET ROLE rb_pc_alice \; CREATE POLICY open_teams ON gate FOR SELECT TO rb_pc_carol USING (EXISTS (SELECT 1 FROM (VALUES ('red', true), ('blue', false)) gate(name, open) WHERE gate.name = team AND gate.open));
\c
SET ROLE rb_pc_alice \; CREATE POLICY open_teams ON gate_main FOR SELECT TO rb_pc_carol USING (EXISTS (SELECT 1 FROM (VALUES ('red', true), ('blue', false)) gate_main(name, open) WHERE gate_main.name = team AND gate_main.open));
\c
SET ROLE rb_pc_alice \; CREATE POLICY open_teams ON gate_f FOR SELECT TO rb_pc_carol USING (EXISTS (SELECT 1 FROM (VALUES ('red', true), ('blue', false)) gate_f(name, open) WHERE gate_f.name = team AND gate_f.open));
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_main;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_bob;
INSERT INTO gate VALUES (30, 'rb_pc_bob', 'red', 'no');
\c
SET ROLE rb_pc_bob;
INSERT INTO gate_main VALUES (30, 'rb_pc_bob', 'red', 'no');
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_f;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_bob;
INSERT INTO gate VALUES (40, 'rb_pc_bob', 'red', 'no');
\c
SET ROLE rb_pc_bob;
INSERT INTO gate_f VALUES (40, 'rb_pc_bob', 'red', 'no');
\c
SET ROLE rb_pc_alice \; ALTER POLICY by_schema ON gate USING (gate.team = 'red' AND NOT gate.id = 1);
\c
SET ROLE rb_pc_alice \; ALTER POLICY by_schema ON gate_main USING (gate_main.team = 'red' AND NOT gate_main.id = 1);
\c
SET ROLE rb_pc_alice \; ALTER POLICY by_schema ON gate_f USING (gate_f.team = 'red' AND NOT gate_f.id = 1);
\c
SET ROLE rb_pc_alice \; ALTER POLICY by_schema ON gate RENAME TO by_team;
\c
SET ROLE rb_pc_alice \; ALTER POLICY by_schema ON gate_main RENAME TO by_team;
\c
SET ROLE rb_pc_alice \; ALTER POLICY by_schema ON gate_f RENAME TO by_team;
\c
SET ROLE rb_pc_alice \; DROP POLICY by_schema ON gate;
\c
SET ROLE rb_pc_alice \; DROP POLICY by_schema ON gate_main;
\c
SET ROLE rb_pc_alice \; DROP POLICY by_schema ON gate_f;
\c
SET ROLE rb_pc_alice \; ALTER POLICY checked ON gate TO rb_pc_carol WITH CHECK (body <> 'yes');
\c
SET ROLE rb_pc_alice \; ALTER POLICY checked ON gate_main TO rb_pc_carol WITH CHECK (body <> 'yes');
\c
SET ROLE rb_pc_alice \; ALTER POLICY checked ON gate_f TO rb_pc_carol WITH CHECK (body <> 'yes');
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_main;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_bob;
INSERT INTO gate VALUES (50, 'rb_pc_bob', 'red', 'no') RETURNING id;
\c
SET ROLE rb_pc_bob;
INSERT INTO gate_main VALUES (50, 'rb_pc_bob', 'red', 'no') RETURNING id;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_pc_carol;
INSERT INTO gate VALUES (51, 'rb_pc_carol', 'red', 'yes');
\c
SET ROLE rb_pc_carol;
INSERT INTO gate_main VALUES (51, 'rb_pc_carol', 'red', 'yes');
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_f;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_bob;
INSERT INTO gate VALUES (60, 'rb_pc_bob', 'red', 'no') RETURNING id;
\c
SET ROLE rb_pc_bob;
INSERT INTO gate_f VALUES (60, 'rb_pc_bob', 'red', 'no') RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_pc_carol;
INSERT INTO gate VALUES (61, 'rb_pc_carol', 'red', 'yes');
\c
SET ROLE rb_pc_carol;
INSERT INTO gate_f VALUES (61, 'rb_pc_carol', 'red', 'yes');
\c
SET ROLE rb_pc_alice \; DROP POLICY by_team ON gate;
\c
SET ROLE rb_pc_alice \; DROP POLICY by_team ON gate_main;
\c
SET ROLE rb_pc_alice \; DROP POLICY by_team ON gate_f;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('later', 'f');
\o
\c
SET rowbranch.branch = 'later';
SET ROLE rb_pc_bob;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SET ROLE rb_pc_bob;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_f;
\c
SET rowbranch.branch = 'later';
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate;
\c
SET ROLE rb_pc_carol;
SELECT string_agg(id || ':' || owner || ':' || coalesce(body, ''), ' ' ORDER BY id) FROM gate_f;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_policy_changes;
DROP OWNED BY rb_pc_alice, rb_pc_bob, rb_pc_carol;
DROP ROLE rb_pc_alice, rb_pc_bob, rb_pc_carol;
