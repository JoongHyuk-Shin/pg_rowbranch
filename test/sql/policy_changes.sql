\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE ROLE alice;
CREATE ROLE bob;
CREATE ROLE carol;
CREATE TABLE gate (id int PRIMARY KEY, owner text NOT NULL, team text, hidden boolean NOT NULL DEFAULT false, body text);
INSERT INTO gate VALUES (1, 'bob', 'red', false, 'b1'), (2, 'bob', 'red', true, 'b2'), (3, 'carol', 'blue', false, 'c1'), (4, 'carol', 'red', false, 'c2'), (5, 'alice', 'blue', false, 'a1');
ALTER TABLE gate OWNER TO alice;
ALTER TABLE gate ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON gate USING (owner = current_user);
GRANT SELECT, INSERT, UPDATE, DELETE ON gate TO bob, carol;
CREATE TABLE gate_m (id int PRIMARY KEY, owner text NOT NULL, team text, hidden boolean NOT NULL DEFAULT false, body text);
INSERT INTO gate_m VALUES (1, 'bob', 'red', false, 'b1'), (2, 'bob', 'red', true, 'b2'), (3, 'carol', 'blue', false, 'c1'), (4, 'carol', 'red', false, 'c2'), (5, 'alice', 'blue', false, 'a1');
ALTER TABLE gate_m OWNER TO alice;
ALTER TABLE gate_m ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON gate_m USING (owner = current_user);
GRANT SELECT, INSERT, UPDATE, DELETE ON gate_m TO bob, carol;
CREATE TABLE gate_f_plain (id int PRIMARY KEY, owner text NOT NULL, team text, hidden boolean NOT NULL DEFAULT false, body text);
INSERT INTO gate_f_plain VALUES (1, 'bob', 'red', false, 'b1'), (2, 'bob', 'red', true, 'b2'), (3, 'carol', 'blue', false, 'c1'), (4, 'carol', 'red', false, 'c2'), (5, 'alice', 'blue', false, 'a1');
ALTER TABLE gate_f_plain OWNER TO alice;
ALTER TABLE gate_f_plain ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON gate_f_plain USING (owner = current_user);
GRANT SELECT, INSERT, UPDATE, DELETE ON gate_f_plain TO bob, carol;
CREATE TABLE gate_m_plain (id int PRIMARY KEY, owner text NOT NULL, team text, hidden boolean NOT NULL DEFAULT false, body text);
INSERT INTO gate_m_plain VALUES (1, 'bob', 'red', false, 'b1'), (2, 'bob', 'red', true, 'b2'), (3, 'carol', 'blue', false, 'c1'), (4, 'carol', 'red', false, 'c2'), (5, 'alice', 'blue', false, 'a1');
ALTER TABLE gate_m_plain OWNER TO alice;
ALTER TABLE gate_m_plain ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON gate_m_plain USING (owner = current_user);
GRANT SELECT, INSERT, UPDATE, DELETE ON gate_m_plain TO bob, carol;
CREATE TABLE gate_start (id int PRIMARY KEY, owner text NOT NULL, team text, hidden boolean NOT NULL DEFAULT false, body text);
INSERT INTO gate_start VALUES (1, 'bob', 'red', false, 'b1'), (2, 'bob', 'red', true, 'b2'), (3, 'carol', 'blue', false, 'c1'), (4, 'carol', 'red', false, 'c2'), (5, 'alice', 'blue', false, 'a1');
ALTER TABLE gate_start OWNER TO alice;
ALTER TABLE gate_start ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON gate_start USING (owner = current_user);
GRANT SELECT, INSERT, UPDATE, DELETE ON gate_start TO bob, carol;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('gate');
SELECT rowbranch.enable('gate_m');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY own ON gate_f_plain USING (owner = current_user OR team = 'blue');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER POLICY own ON gate USING (owner = current_user OR team = 'blue');
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_f_plain SET body = 'y' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; UPDATE gate SET body = 'y' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_f_plain SET team = 'green' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; UPDATE gate SET team = 'green' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY own ON gate_f_plain WITH CHECK (owner = current_user AND body <> 'no');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER POLICY own ON gate WITH CHECK (owner = current_user AND body <> 'no');
\c
SET client_min_messages = warning;
SET ROLE bob; INSERT INTO gate_f_plain VALUES (12, 'bob', 'red', false, 'no');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; INSERT INTO gate VALUES (12, 'bob', 'red', false, 'no');
\c
SET client_min_messages = warning;
SET ROLE bob; INSERT INTO gate_f_plain VALUES (12, 'bob', 'red', false, 'yes') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; INSERT INTO gate VALUES (12, 'bob', 'red', false, 'yes') RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_f_plain SET body = 'z' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; UPDATE gate SET body = 'z' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE bob; INSERT INTO gate_f_plain VALUES (1, 'bob', 'red', false, 'again') ON CONFLICT (id) DO UPDATE SET body = 'no';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; INSERT INTO gate VALUES (1, 'bob', 'red', false, 'again') ON CONFLICT (id) DO UPDATE SET body = 'no';
\c
SET client_min_messages = warning;
SET ROLE bob; ALTER POLICY own ON gate_f_plain USING (true);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; ALTER POLICY own ON gate USING (true);
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY own ON gate_f_plain RENAME TO mine;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER POLICY own ON gate RENAME TO mine;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY own ON gate_f_plain USING (true);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER POLICY own ON gate USING (true);
\c
SET client_min_messages = warning;
SET ROLE alice; CREATE POLICY mine ON gate_f_plain USING (true);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; CREATE POLICY mine ON gate USING (true);
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY mine ON gate_f_plain TO carol;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER POLICY mine ON gate TO carol;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE carol; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE carol; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE carol; INSERT INTO gate_f_plain VALUES (13, 'carol', 'red', false, 'no');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE carol; INSERT INTO gate VALUES (13, 'carol', 'red', false, 'no');
\c
SET client_min_messages = warning;
SET ROLE carol; UPDATE gate_f_plain SET body = 'c3' WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE carol; UPDATE gate SET body = 'c3' WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY mine ON gate_f_plain TO PUBLIC USING (owner = current_user);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER POLICY mine ON gate TO PUBLIC USING (owner = current_user);
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_f_plain SET body = 'no' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; UPDATE gate SET body = 'no' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY mine ON gate_f_plain_missing USING (true);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER POLICY mine ON gate_missing USING (true);
\c
SET client_min_messages = warning;
SET ROLE bob; ALTER TABLE gate_f_plain FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; ALTER TABLE gate FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_f_plain FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER TABLE gate FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; UPDATE gate_f_plain SET body = 'z' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; UPDATE gate SET body = 'z' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; INSERT INTO gate_f_plain VALUES (14, 'bob', 'red', false, 'forced');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; INSERT INTO gate VALUES (14, 'bob', 'red', false, 'forced');
\c
SET client_min_messages = warning;
SET ROLE alice; INSERT INTO gate_f_plain VALUES (14, 'alice', 'red', false, 'forced') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; INSERT INTO gate VALUES (14, 'alice', 'red', false, 'forced') RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; DELETE FROM gate_f_plain WHERE id IN (1, 14) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; DELETE FROM gate WHERE id IN (1, 14) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; INSERT INTO gate_f_plain VALUES (5, 'alice', 'blue', false, 'no') ON CONFLICT (id) DO UPDATE SET body = 'no';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; INSERT INTO gate VALUES (5, 'alice', 'blue', false, 'no') ON CONFLICT (id) DO UPDATE SET body = 'no';
\c
SET client_min_messages = warning;
SELECT id, owner, team, hidden, body FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, owner, team, hidden, body FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_f_plain DISABLE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER TABLE gate DISABLE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_f_plain ENABLE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER TABLE gate ENABLE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_f_plain NO FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER TABLE gate NO FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; UPDATE gate_f_plain SET body = 'a2' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; UPDATE gate SET body = 'a2' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_f_plain FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER TABLE gate FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; CREATE POLICY named ON gate_f_plain FOR SELECT USING (gate_f_plain.team = 'red' AND NOT gate_f_plain.hidden);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; CREATE POLICY named ON gate FOR SELECT USING (gate.team = 'red' AND NOT gate.hidden);
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY named ON gate_f_plain USING (gate_f_plain.team = 'blue');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE alice; ALTER POLICY named ON gate USING (gate.team = 'blue');
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_f_plain SET body = 'b9' WHERE id IN (2, 3) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE bob; UPDATE gate SET body = 'b9' WHERE id IN (2, 3) RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, owner, team, hidden, body FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, owner, team, hidden, body FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY own ON gate_m_plain USING (owner = current_user OR team = 'blue');
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY own ON gate_m USING (owner = current_user OR team = 'blue');
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_m_plain SET body = 'y' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_m SET body = 'y' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_m_plain SET team = 'green' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_m SET team = 'green' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY own ON gate_m_plain WITH CHECK (owner = current_user AND body <> 'no');
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY own ON gate_m WITH CHECK (owner = current_user AND body <> 'no');
\c
SET client_min_messages = warning;
SET ROLE bob; INSERT INTO gate_m_plain VALUES (12, 'bob', 'red', false, 'no');
\c
SET client_min_messages = warning;
SET ROLE bob; INSERT INTO gate_m VALUES (12, 'bob', 'red', false, 'no');
\c
SET client_min_messages = warning;
SET ROLE bob; INSERT INTO gate_m_plain VALUES (12, 'bob', 'red', false, 'yes') RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE bob; INSERT INTO gate_m VALUES (12, 'bob', 'red', false, 'yes') RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_m_plain SET body = 'z' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_m SET body = 'z' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE bob; INSERT INTO gate_m_plain VALUES (1, 'bob', 'red', false, 'again') ON CONFLICT (id) DO UPDATE SET body = 'no';
\c
SET client_min_messages = warning;
SET ROLE bob; INSERT INTO gate_m VALUES (1, 'bob', 'red', false, 'again') ON CONFLICT (id) DO UPDATE SET body = 'no';
\c
SET client_min_messages = warning;
SET ROLE bob; ALTER POLICY own ON gate_m_plain USING (true);
\c
SET client_min_messages = warning;
SET ROLE bob; ALTER POLICY own ON gate_m USING (true);
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY own ON gate_m_plain RENAME TO mine;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY own ON gate_m RENAME TO mine;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY own ON gate_m_plain USING (true);
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY own ON gate_m USING (true);
\c
SET client_min_messages = warning;
SET ROLE alice; CREATE POLICY mine ON gate_m_plain USING (true);
\c
SET client_min_messages = warning;
SET ROLE alice; CREATE POLICY mine ON gate_m USING (true);
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY mine ON gate_m_plain TO carol;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY mine ON gate_m TO carol;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE carol; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE carol; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE carol; INSERT INTO gate_m_plain VALUES (13, 'carol', 'red', false, 'no');
\c
SET client_min_messages = warning;
SET ROLE carol; INSERT INTO gate_m VALUES (13, 'carol', 'red', false, 'no');
\c
SET client_min_messages = warning;
SET ROLE carol; UPDATE gate_m_plain SET body = 'c3' WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE carol; UPDATE gate_m SET body = 'c3' WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY mine ON gate_m_plain TO PUBLIC USING (owner = current_user);
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY mine ON gate_m TO PUBLIC USING (owner = current_user);
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_m_plain SET body = 'no' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_m SET body = 'no' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY mine ON gate_m_plain_missing USING (true);
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY mine ON gate_m_missing USING (true);
\c
SET client_min_messages = warning;
SET ROLE bob; ALTER TABLE gate_m_plain FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE bob; ALTER TABLE gate_m FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_m_plain FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_m FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; UPDATE gate_m_plain SET body = 'z' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; UPDATE gate_m SET body = 'z' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; INSERT INTO gate_m_plain VALUES (14, 'bob', 'red', false, 'forced');
\c
SET client_min_messages = warning;
SET ROLE alice; INSERT INTO gate_m VALUES (14, 'bob', 'red', false, 'forced');
\c
SET client_min_messages = warning;
SET ROLE alice; INSERT INTO gate_m_plain VALUES (14, 'alice', 'red', false, 'forced') RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; INSERT INTO gate_m VALUES (14, 'alice', 'red', false, 'forced') RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; DELETE FROM gate_m_plain WHERE id IN (1, 14) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; DELETE FROM gate_m WHERE id IN (1, 14) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; INSERT INTO gate_m_plain VALUES (5, 'alice', 'blue', false, 'no') ON CONFLICT (id) DO UPDATE SET body = 'no';
\c
SET client_min_messages = warning;
SET ROLE alice; INSERT INTO gate_m VALUES (5, 'alice', 'blue', false, 'no') ON CONFLICT (id) DO UPDATE SET body = 'no';
\c
SET client_min_messages = warning;
SELECT id, owner, team, hidden, body FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, owner, team, hidden, body FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_m_plain DISABLE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_m DISABLE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_m_plain ENABLE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_m ENABLE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_m_plain NO FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_m NO FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; UPDATE gate_m_plain SET body = 'a2' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; UPDATE gate_m SET body = 'a2' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_m_plain FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER TABLE gate_m FORCE ROW LEVEL SECURITY;
\c
SET client_min_messages = warning;
SET ROLE alice; CREATE POLICY named ON gate_m_plain FOR SELECT USING (gate_m_plain.team = 'red' AND NOT gate_m_plain.hidden);
\c
SET client_min_messages = warning;
SET ROLE alice; CREATE POLICY named ON gate_m FOR SELECT USING (gate_m.team = 'red' AND NOT gate_m.hidden);
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY named ON gate_m_plain USING (gate_m_plain.team = 'blue');
\c
SET client_min_messages = warning;
SET ROLE alice; ALTER POLICY named ON gate_m USING (gate_m.team = 'blue');
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_m_plain SET body = 'b9' WHERE id IN (2, 3) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE bob; UPDATE gate_m SET body = 'b9' WHERE id IN (2, 3) RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, owner, team, hidden, body FROM gate_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, owner, team, hidden, body FROM gate_m ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(cur.id, was.id), CASE WHEN was.id IS NULL THEN 'insert' WHEN cur.id IS NULL THEN 'delete' ELSE 'update' END FROM gate_f_plain cur FULL JOIN gate_start was ON cur.id = was.id WHERE cur.id IS NULL OR was.id IS NULL OR to_jsonb(cur) IS DISTINCT FROM to_jsonb(was) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM gate_f_plain r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'gate'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('later', 'f');
\o
\c
SET client_min_messages = warning;
SET ROLE bob; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'later';
SET ROLE bob; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE carol; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'later';
SET ROLE carol; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE alice; SELECT id FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'later';
SET ROLE alice; SELECT id FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SET ROLE bob; INSERT INTO gate_f_plain VALUES (20, 'bob', 'red', false, 'no');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'later';
SET ROLE bob; INSERT INTO gate VALUES (20, 'bob', 'red', false, 'no');
\c
SET client_min_messages = warning;
SET ROLE alice; INSERT INTO gate_f_plain VALUES (21, 'carol', 'red', false, 'x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'later';
SET ROLE alice; INSERT INTO gate VALUES (21, 'carol', 'red', false, 'x');
\c
SET client_min_messages = warning;
SELECT id, owner, team, hidden, body FROM gate_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'later';
SELECT id, owner, team, hidden, body FROM gate ORDER BY id;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM gate r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE gate_f_plain, gate_m_plain, gate_start, gate, gate_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY alice, bob, carol;
DROP ROLE alice, bob, carol;
