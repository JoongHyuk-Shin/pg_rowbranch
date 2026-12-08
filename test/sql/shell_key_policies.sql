\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_key_policies;
DROP ROLE IF EXISTS rb_kp_bob;
DROP ROLE IF EXISTS rb_kp_ann;
DROP ROLE IF EXISTS rb_kp_owner;
CREATE DATABASE rb_key_policies;
CREATE ROLE rb_kp_bob;
CREATE ROLE rb_kp_ann;
CREATE ROLE rb_kp_owner;
\c rb_key_policies :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE seen (line text);
CREATE TABLE allowed (owner text);
INSERT INTO allowed VALUES ('rb_kp_bob');
GRANT SELECT ON allowed TO PUBLIC;
CREATE FUNCTION see(line text) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER VOLATILE COST 0.0001 AS $$ BEGIN INSERT INTO seen VALUES (line); RETURN true; END $$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE own (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO own SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON own TO rb_kp_bob, rb_kp_ann;
ALTER TABLE own ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON own USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; CREATE FUNCTION own_mv(k int) RETURNS SETOF int LANGUAGE plpgsql AS 'BEGIN RETURN QUERY UPDATE own SET id = id + 4000 WHERE id = k RETURNING id; END' \; CREATE FUNCTION own_mvd(k int) RETURNS SETOF int LANGUAGE plpgsql SECURITY DEFINER AS 'BEGIN RETURN QUERY UPDATE own SET id = id + 4100 WHERE id = k RETURNING id; END' \; GRANT EXECUTE ON FUNCTION own_mv(int), own_mvd(int) TO rb_kp_bob \; CREATE VIEW own_v AS SELECT * FROM own \; CREATE VIEW own_vi WITH (security_invoker) AS SELECT * FROM own \; GRANT SELECT, UPDATE, INSERT ON own_v, own_vi TO rb_kp_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE own_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO own_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON own_main TO rb_kp_bob, rb_kp_ann;
ALTER TABLE own_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON own_main USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; CREATE FUNCTION own_main_mv(k int) RETURNS SETOF int LANGUAGE plpgsql AS 'BEGIN RETURN QUERY UPDATE own_main SET id = id + 4000 WHERE id = k RETURNING id; END' \; CREATE FUNCTION own_main_mvd(k int) RETURNS SETOF int LANGUAGE plpgsql SECURITY DEFINER AS 'BEGIN RETURN QUERY UPDATE own_main SET id = id + 4100 WHERE id = k RETURNING id; END' \; GRANT EXECUTE ON FUNCTION own_main_mv(int), own_main_mvd(int) TO rb_kp_bob \; CREATE VIEW own_main_v AS SELECT * FROM own_main \; CREATE VIEW own_main_vi WITH (security_invoker) AS SELECT * FROM own_main \; GRANT SELECT, UPDATE, INSERT ON own_main_v, own_main_vi TO rb_kp_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE own_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO own_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON own_f TO rb_kp_bob, rb_kp_ann;
ALTER TABLE own_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON own_f USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; CREATE FUNCTION own_f_mv(k int) RETURNS SETOF int LANGUAGE plpgsql AS 'BEGIN RETURN QUERY UPDATE own_f SET id = id + 4000 WHERE id = k RETURNING id; END' \; CREATE FUNCTION own_f_mvd(k int) RETURNS SETOF int LANGUAGE plpgsql SECURITY DEFINER AS 'BEGIN RETURN QUERY UPDATE own_f SET id = id + 4100 WHERE id = k RETURNING id; END' \; GRANT EXECUTE ON FUNCTION own_f_mv(int), own_f_mvd(int) TO rb_kp_bob \; CREATE VIEW own_f_v AS SELECT * FROM own_f \; CREATE VIEW own_f_vi WITH (security_invoker) AS SELECT * FROM own_f \; GRANT SELECT, UPDATE, INSERT ON own_f_v, own_f_vi TO rb_kp_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('own');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE own_subquery (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO own_subquery SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON own_subquery TO rb_kp_bob, rb_kp_ann;
CREATE FUNCTION own_subquery_mv(k int) RETURNS SETOF int LANGUAGE plpgsql AS 'BEGIN RETURN QUERY UPDATE own_subquery SET id = id + 4000 WHERE id = k RETURNING id; END' \; CREATE FUNCTION own_subquery_mvd(k int) RETURNS SETOF int LANGUAGE plpgsql SECURITY DEFINER AS 'BEGIN RETURN QUERY UPDATE own_subquery SET id = id + 4100 WHERE id = k RETURNING id; END' \; GRANT EXECUTE ON FUNCTION own_subquery_mv(int), own_subquery_mvd(int) TO rb_kp_bob \; CREATE VIEW own_subquery_v AS SELECT * FROM own_subquery \; CREATE VIEW own_subquery_vi WITH (security_invoker) AS SELECT * FROM own_subquery \; GRANT SELECT, UPDATE, INSERT ON own_subquery_v, own_subquery_vi TO rb_kp_bob \; ALTER TABLE own_subquery ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON own_subquery USING (owner IN (SELECT a.owner FROM allowed a)) WITH CHECK (EXISTS (SELECT 1 FROM allowed a WHERE a.owner = own_subquery.owner) AND id < 1000);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE own_subquery_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO own_subquery_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON own_subquery_main TO rb_kp_bob, rb_kp_ann;
CREATE FUNCTION own_subquery_main_mv(k int) RETURNS SETOF int LANGUAGE plpgsql AS 'BEGIN RETURN QUERY UPDATE own_subquery_main SET id = id + 4000 WHERE id = k RETURNING id; END' \; CREATE FUNCTION own_subquery_main_mvd(k int) RETURNS SETOF int LANGUAGE plpgsql SECURITY DEFINER AS 'BEGIN RETURN QUERY UPDATE own_subquery_main SET id = id + 4100 WHERE id = k RETURNING id; END' \; GRANT EXECUTE ON FUNCTION own_subquery_main_mv(int), own_subquery_main_mvd(int) TO rb_kp_bob \; CREATE VIEW own_subquery_main_v AS SELECT * FROM own_subquery_main \; CREATE VIEW own_subquery_main_vi WITH (security_invoker) AS SELECT * FROM own_subquery_main \; GRANT SELECT, UPDATE, INSERT ON own_subquery_main_v, own_subquery_main_vi TO rb_kp_bob \; ALTER TABLE own_subquery_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON own_subquery_main USING (owner IN (SELECT a.owner FROM allowed a)) WITH CHECK (EXISTS (SELECT 1 FROM allowed a WHERE a.owner = own_subquery_main.owner) AND id < 1000);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE own_subquery_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO own_subquery_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON own_subquery_f TO rb_kp_bob, rb_kp_ann;
CREATE FUNCTION own_subquery_f_mv(k int) RETURNS SETOF int LANGUAGE plpgsql AS 'BEGIN RETURN QUERY UPDATE own_subquery_f SET id = id + 4000 WHERE id = k RETURNING id; END' \; CREATE FUNCTION own_subquery_f_mvd(k int) RETURNS SETOF int LANGUAGE plpgsql SECURITY DEFINER AS 'BEGIN RETURN QUERY UPDATE own_subquery_f SET id = id + 4100 WHERE id = k RETURNING id; END' \; GRANT EXECUTE ON FUNCTION own_subquery_f_mv(int), own_subquery_f_mvd(int) TO rb_kp_bob \; CREATE VIEW own_subquery_f_v AS SELECT * FROM own_subquery_f \; CREATE VIEW own_subquery_f_vi WITH (security_invoker) AS SELECT * FROM own_subquery_f \; GRANT SELECT, UPDATE, INSERT ON own_subquery_f_v, own_subquery_f_vi TO rb_kp_bob \; ALTER TABLE own_subquery_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON own_subquery_f USING (owner IN (SELECT a.owner FROM allowed a)) WITH CHECK (EXISTS (SELECT 1 FROM allowed a WHERE a.owner = own_subquery_f.owner) AND id < 1000);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('own_subquery');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE per_command (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO per_command SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON per_command TO rb_kp_bob, rb_kp_ann;
ALTER TABLE per_command ENABLE ROW LEVEL SECURITY \; CREATE POLICY s ON per_command FOR SELECT USING (n <> 5) \; CREATE POLICY i ON per_command FOR INSERT WITH CHECK (false) \; CREATE POLICY u ON per_command FOR UPDATE USING (owner = current_user) WITH CHECK (id < 1000 AND note <> 'bad') \; CREATE POLICY d ON per_command FOR DELETE USING (false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE per_command_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO per_command_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON per_command_main TO rb_kp_bob, rb_kp_ann;
ALTER TABLE per_command_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY s ON per_command_main FOR SELECT USING (n <> 5) \; CREATE POLICY i ON per_command_main FOR INSERT WITH CHECK (false) \; CREATE POLICY u ON per_command_main FOR UPDATE USING (owner = current_user) WITH CHECK (id < 1000 AND note <> 'bad') \; CREATE POLICY d ON per_command_main FOR DELETE USING (false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE per_command_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO per_command_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON per_command_f TO rb_kp_bob, rb_kp_ann;
ALTER TABLE per_command_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY s ON per_command_f FOR SELECT USING (n <> 5) \; CREATE POLICY i ON per_command_f FOR INSERT WITH CHECK (false) \; CREATE POLICY u ON per_command_f FOR UPDATE USING (owner = current_user) WITH CHECK (id < 1000 AND note <> 'bad') \; CREATE POLICY d ON per_command_f FOR DELETE USING (false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('per_command');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE update_stricter (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO update_stricter SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON update_stricter TO rb_kp_bob, rb_kp_ann;
ALTER TABLE update_stricter ENABLE ROW LEVEL SECURITY \; CREATE POLICY s ON update_stricter FOR SELECT USING (true) \; CREATE POLICY i ON update_stricter FOR INSERT WITH CHECK (true) \; CREATE POLICY u ON update_stricter FOR UPDATE USING (owner = current_user) WITH CHECK (id < 500);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE update_stricter_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO update_stricter_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON update_stricter_main TO rb_kp_bob, rb_kp_ann;
ALTER TABLE update_stricter_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY s ON update_stricter_main FOR SELECT USING (true) \; CREATE POLICY i ON update_stricter_main FOR INSERT WITH CHECK (true) \; CREATE POLICY u ON update_stricter_main FOR UPDATE USING (owner = current_user) WITH CHECK (id < 500);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE update_stricter_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO update_stricter_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON update_stricter_f TO rb_kp_bob, rb_kp_ann;
ALTER TABLE update_stricter_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY s ON update_stricter_f FOR SELECT USING (true) \; CREATE POLICY i ON update_stricter_f FOR INSERT WITH CHECK (true) \; CREATE POLICY u ON update_stricter_f FOR UPDATE USING (owner = current_user) WITH CHECK (id < 500);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('update_stricter');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE restrictive (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO restrictive SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON restrictive TO rb_kp_bob, rb_kp_ann;
ALTER TABLE restrictive ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON restrictive USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; CREATE POLICY r ON restrictive AS RESTRICTIVE USING (n <> 5) WITH CHECK (note <> 'bad') \; CREATE POLICY ru ON restrictive AS RESTRICTIVE FOR UPDATE USING (n <> 7) WITH CHECK (n < 900);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE restrictive_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO restrictive_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON restrictive_main TO rb_kp_bob, rb_kp_ann;
ALTER TABLE restrictive_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON restrictive_main USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; CREATE POLICY r ON restrictive_main AS RESTRICTIVE USING (n <> 5) WITH CHECK (note <> 'bad') \; CREATE POLICY ru ON restrictive_main AS RESTRICTIVE FOR UPDATE USING (n <> 7) WITH CHECK (n < 900);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE restrictive_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO restrictive_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON restrictive_f TO rb_kp_bob, rb_kp_ann;
ALTER TABLE restrictive_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON restrictive_f USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; CREATE POLICY r ON restrictive_f AS RESTRICTIVE USING (n <> 5) WITH CHECK (note <> 'bad') \; CREATE POLICY ru ON restrictive_f AS RESTRICTIVE FOR UPDATE USING (n <> 7) WITH CHECK (n < 900);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('restrictive');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE forced (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO forced SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON forced TO rb_kp_bob, rb_kp_ann;
ALTER TABLE forced OWNER TO rb_kp_owner \; ALTER TABLE forced ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON forced USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; CREATE POLICY o ON forced TO rb_kp_owner USING (n < 20) WITH CHECK (n < 900) \; ALTER TABLE forced FORCE ROW LEVEL SECURITY;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE forced_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO forced_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON forced_main TO rb_kp_bob, rb_kp_ann;
ALTER TABLE forced_main OWNER TO rb_kp_owner \; ALTER TABLE forced_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON forced_main USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; CREATE POLICY o ON forced_main TO rb_kp_owner USING (n < 20) WITH CHECK (n < 900) \; ALTER TABLE forced_main FORCE ROW LEVEL SECURITY;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE forced_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO forced_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON forced_f TO rb_kp_bob, rb_kp_ann;
ALTER TABLE forced_f OWNER TO rb_kp_owner \; ALTER TABLE forced_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON forced_f USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; CREATE POLICY o ON forced_f TO rb_kp_owner USING (n < 20) WITH CHECK (n < 900) \; ALTER TABLE forced_f FORCE ROW LEVEL SECURITY;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('forced');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE uniques (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO uniques SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON uniques TO rb_kp_bob, rb_kp_ann;
ALTER TABLE uniques ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON uniques USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; ALTER TABLE uniques ADD UNIQUE (n);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE uniques_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO uniques_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON uniques_main TO rb_kp_bob, rb_kp_ann;
ALTER TABLE uniques_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON uniques_main USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; ALTER TABLE uniques_main ADD UNIQUE (n);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE uniques_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO uniques_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON uniques_f TO rb_kp_bob, rb_kp_ann;
ALTER TABLE uniques_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON uniques_f USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; ALTER TABLE uniques_f ADD UNIQUE (n);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('uniques');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE statement_trigger (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO statement_trigger SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON statement_trigger TO rb_kp_bob, rb_kp_ann;
CREATE FUNCTION statement_trigger_st() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NULL; END' \; CREATE TRIGGER a AFTER UPDATE ON statement_trigger FOR EACH STATEMENT EXECUTE FUNCTION statement_trigger_st() \; ALTER TABLE statement_trigger ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON statement_trigger USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE statement_trigger_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO statement_trigger_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON statement_trigger_main TO rb_kp_bob, rb_kp_ann;
CREATE FUNCTION statement_trigger_main_st() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NULL; END' \; CREATE TRIGGER a AFTER UPDATE ON statement_trigger_main FOR EACH STATEMENT EXECUTE FUNCTION statement_trigger_main_st() \; ALTER TABLE statement_trigger_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON statement_trigger_main USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE statement_trigger_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO statement_trigger_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON statement_trigger_f TO rb_kp_bob, rb_kp_ann;
CREATE FUNCTION statement_trigger_f_st() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NULL; END' \; CREATE TRIGGER a AFTER UPDATE ON statement_trigger_f FOR EACH STATEMENT EXECUTE FUNCTION statement_trigger_f_st() \; ALTER TABLE statement_trigger_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON statement_trigger_f USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('statement_trigger');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE row_trigger (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO row_trigger SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON row_trigger TO rb_kp_bob, rb_kp_ann;
CREATE FUNCTION row_trigger_rt() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN IF OLD.note = ''n9'' THEN NEW.owner := ''other''; ELSIF OLD.note = ''n10'' THEN NEW.note := ''x''; END IF; RETURN NEW; END' \; CREATE TRIGGER b BEFORE UPDATE ON row_trigger FOR EACH ROW EXECUTE FUNCTION row_trigger_rt() \; ALTER TABLE row_trigger ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON row_trigger USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE row_trigger_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO row_trigger_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON row_trigger_main TO rb_kp_bob, rb_kp_ann;
CREATE FUNCTION row_trigger_main_rt() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN IF OLD.note = ''n9'' THEN NEW.owner := ''other''; ELSIF OLD.note = ''n10'' THEN NEW.note := ''x''; END IF; RETURN NEW; END' \; CREATE TRIGGER b BEFORE UPDATE ON row_trigger_main FOR EACH ROW EXECUTE FUNCTION row_trigger_main_rt() \; ALTER TABLE row_trigger_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON row_trigger_main USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE row_trigger_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO row_trigger_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON row_trigger_f TO rb_kp_bob, rb_kp_ann;
CREATE FUNCTION row_trigger_f_rt() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN IF OLD.note = ''n9'' THEN NEW.owner := ''other''; ELSIF OLD.note = ''n10'' THEN NEW.note := ''x''; END IF; RETURN NEW; END' \; CREATE TRIGGER b BEFORE UPDATE ON row_trigger_f FOR EACH ROW EXECUTE FUNCTION row_trigger_f_rt() \; ALTER TABLE row_trigger_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON row_trigger_f USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('row_trigger');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE generated (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO generated SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON generated TO rb_kp_bob, rb_kp_ann;
ALTER TABLE generated ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON generated USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; ALTER TABLE generated ADD COLUMN twice int GENERATED ALWAYS AS (n * 2) STORED \; ALTER TABLE generated ADD COLUMN flagged boolean \; ALTER POLICY p ON generated USING (owner = current_user AND twice < 100) WITH CHECK (id < 1000 AND twice < 100);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE generated_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO generated_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON generated_main TO rb_kp_bob, rb_kp_ann;
ALTER TABLE generated_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON generated_main USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; ALTER TABLE generated_main ADD COLUMN twice int GENERATED ALWAYS AS (n * 2) STORED \; ALTER TABLE generated_main ADD COLUMN flagged boolean \; ALTER POLICY p ON generated_main USING (owner = current_user AND twice < 100) WITH CHECK (id < 1000 AND twice < 100);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE generated_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO generated_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON generated_f TO rb_kp_bob, rb_kp_ann;
ALTER TABLE generated_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON generated_f USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; ALTER TABLE generated_f ADD COLUMN twice int GENERATED ALWAYS AS (n * 2) STORED \; ALTER TABLE generated_f ADD COLUMN flagged boolean \; ALTER POLICY p ON generated_f USING (owner = current_user AND twice < 100) WITH CHECK (id < 1000 AND twice < 100);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('generated');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE column_grants (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO column_grants SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON column_grants TO rb_kp_bob, rb_kp_ann;
ALTER TABLE column_grants ENABLE ROW LEVEL SECURITY \; CREATE POLICY s ON column_grants FOR SELECT USING (owner = current_user) \; CREATE POLICY u ON column_grants FOR UPDATE USING (owner = current_user) WITH CHECK (owner = current_user) \; REVOKE ALL ON column_grants FROM rb_kp_bob, rb_kp_ann \; GRANT SELECT (id, owner), UPDATE (id) ON column_grants TO rb_kp_bob \; GRANT UPDATE (id) ON column_grants TO rb_kp_ann \; UPDATE column_grants SET owner = 'rb_kp_ann' WHERE id = 31;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE column_grants_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO column_grants_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON column_grants_main TO rb_kp_bob, rb_kp_ann;
ALTER TABLE column_grants_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY s ON column_grants_main FOR SELECT USING (owner = current_user) \; CREATE POLICY u ON column_grants_main FOR UPDATE USING (owner = current_user) WITH CHECK (owner = current_user) \; REVOKE ALL ON column_grants_main FROM rb_kp_bob, rb_kp_ann \; GRANT SELECT (id, owner), UPDATE (id) ON column_grants_main TO rb_kp_bob \; GRANT UPDATE (id) ON column_grants_main TO rb_kp_ann \; UPDATE column_grants_main SET owner = 'rb_kp_ann' WHERE id = 31;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE column_grants_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO column_grants_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON column_grants_f TO rb_kp_bob, rb_kp_ann;
ALTER TABLE column_grants_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY s ON column_grants_f FOR SELECT USING (owner = current_user) \; CREATE POLICY u ON column_grants_f FOR UPDATE USING (owner = current_user) WITH CHECK (owner = current_user) \; REVOKE ALL ON column_grants_f FROM rb_kp_bob, rb_kp_ann \; GRANT SELECT (id, owner), UPDATE (id) ON column_grants_f TO rb_kp_bob \; GRANT UPDATE (id) ON column_grants_f TO rb_kp_ann \; UPDATE column_grants_f SET owner = 'rb_kp_ann' WHERE id = 31;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('column_grants');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE no_policy (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO no_policy SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON no_policy TO rb_kp_bob, rb_kp_ann;
ALTER TABLE no_policy ENABLE ROW LEVEL SECURITY;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE no_policy_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO no_policy_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON no_policy_main TO rb_kp_bob, rb_kp_ann;
ALTER TABLE no_policy_main ENABLE ROW LEVEL SECURITY;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE no_policy_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO no_policy_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON no_policy_f TO rb_kp_bob, rb_kp_ann;
ALTER TABLE no_policy_f ENABLE ROW LEVEL SECURITY;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('no_policy');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE parent (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO parent SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON parent TO rb_kp_bob, rb_kp_ann;
ALTER TABLE parent ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON parent USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; CREATE TABLE parent_kids (kid int PRIMARY KEY, pid int REFERENCES parent ON UPDATE CASCADE) \; INSERT INTO parent_kids SELECT k, k FROM generate_series(1, 40) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE parent_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO parent_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON parent_main TO rb_kp_bob, rb_kp_ann;
ALTER TABLE parent_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON parent_main USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; CREATE TABLE parent_main_kids (kid int PRIMARY KEY, pid int REFERENCES parent_main ON UPDATE CASCADE) \; INSERT INTO parent_main_kids SELECT k, k FROM generate_series(1, 40) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE parent_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO parent_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON parent_f TO rb_kp_bob, rb_kp_ann;
ALTER TABLE parent_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON parent_f USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000) \; CREATE TABLE parent_f_kids (kid int PRIMARY KEY, pid int REFERENCES parent_f ON UPDATE CASCADE) \; INSERT INTO parent_f_kids SELECT k, k FROM generate_series(1, 40) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('parent');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('parent_kids');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE composite (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO composite SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON composite TO rb_kp_bob, rb_kp_ann;
ALTER TABLE composite DROP CONSTRAINT composite_pkey \; ALTER TABLE composite ADD PRIMARY KEY (id, owner) \; ALTER TABLE composite ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON composite USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE composite_main (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO composite_main SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON composite_main TO rb_kp_bob, rb_kp_ann;
ALTER TABLE composite_main DROP CONSTRAINT composite_main_pkey \; ALTER TABLE composite_main ADD PRIMARY KEY (id, owner) \; ALTER TABLE composite_main ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON composite_main USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE composite_f (id int PRIMARY KEY, owner text, note text, n int);
INSERT INTO composite_f SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON composite_f TO rb_kp_bob, rb_kp_ann;
ALTER TABLE composite_f DROP CONSTRAINT composite_f_pkey \; ALTER TABLE composite_f ADD PRIMARY KEY (id, owner) \; ALTER TABLE composite_f ENABLE ROW LEVEL SECURITY \; CREATE POLICY p ON composite_f USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('composite');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE own SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE own_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE own SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE own_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE own_subquery SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE own_subquery_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE own_subquery SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE own_subquery_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE per_command SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE per_command_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE per_command SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE per_command_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE update_stricter SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE update_stricter_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE update_stricter SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE update_stricter_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE restrictive SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE restrictive_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE restrictive SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE restrictive_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE forced SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE forced_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE forced SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE forced_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE uniques SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE uniques_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE uniques SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE uniques_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE statement_trigger SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE statement_trigger_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE statement_trigger SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE statement_trigger_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE row_trigger SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE row_trigger_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE row_trigger SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE row_trigger_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE generated SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE generated_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE generated SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE generated_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE column_grants SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE column_grants_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE column_grants SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE column_grants_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE no_policy SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE no_policy_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE no_policy SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE no_policy_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE parent SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE parent_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE parent SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE parent_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE composite SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE composite_main SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE composite SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE composite_f SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56;
\o
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE own t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM own) UPDATE own SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE own SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE own SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE own SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE own SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE own SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE own SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE own SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE own SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE own SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE own SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE own SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE own SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE own SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE own SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE own SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE own SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE own SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE own SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE own s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE own s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE own s SET id = s.id + 450 FROM own b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE own SET id = (SELECT max(id) + 600 FROM own) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE own SET id = 651 WHERE id = (SELECT min(id) FROM own WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE own SET id = 652 WHERE id IN (SELECT id FROM own WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE own SET id = id + 1 WHERE id IN (SELECT id FROM own WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE own SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE own SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE own SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE own SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE own SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE own SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE own SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO own t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO own t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO own (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE own_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM own_main) UPDATE own_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE own_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE own_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE own_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE own_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE own_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE own_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE own_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE own_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE own_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE own_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE own_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE own_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE own_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE own_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE own_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE own_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE own_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE own_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE own_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE own_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE own_main s SET id = s.id + 450 FROM own_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE own_main SET id = (SELECT max(id) + 600 FROM own_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE own_main SET id = 651 WHERE id = (SELECT min(id) FROM own_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE own_main SET id = 652 WHERE id IN (SELECT id FROM own_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE own_main SET id = id + 1 WHERE id IN (SELECT id FROM own_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE own_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE own_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE own_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE own_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE own_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE own_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE own_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO own_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO own_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO own_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE own t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM own) UPDATE own SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE own SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE own SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE own SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE own SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE own SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE own SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE own SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE own SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE own SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE own SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE own SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE own SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE own SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE own SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE own SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE own SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE own SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE own SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE own s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE own s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE own s SET id = s.id + 450 FROM own b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE own SET id = (SELECT max(id) + 600 FROM own) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE own SET id = 651 WHERE id = (SELECT min(id) FROM own WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE own SET id = 652 WHERE id IN (SELECT id FROM own WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE own SET id = id + 1 WHERE id IN (SELECT id FROM own WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE own SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE own SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE own SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE own SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE own SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE own SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE own SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO own t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO own t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO own (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE own_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM own_f) UPDATE own_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE own_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE own_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE own_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE own_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE own_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE own_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE own_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE own_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE own_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE own_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE own_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE own_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE own_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE own_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE own_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE own_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE own_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE own_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE own_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE own_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE own_f s SET id = s.id + 450 FROM own_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE own_f SET id = (SELECT max(id) + 600 FROM own_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE own_f SET id = 651 WHERE id = (SELECT min(id) FROM own_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE own_f SET id = 652 WHERE id IN (SELECT id FROM own_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE own_f SET id = id + 1 WHERE id IN (SELECT id FROM own_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE own_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE own_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE own_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE own_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE own_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE own_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE own_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO own_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO own_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO own_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE own_subquery t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM own_subquery) UPDATE own_subquery SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE own_subquery SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE own_subquery SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE own_subquery SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE own_subquery SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE own_subquery SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE own_subquery SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE own_subquery SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE own_subquery SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE own_subquery SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE own_subquery SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE own_subquery SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE own_subquery SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE own_subquery SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE own_subquery SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE own_subquery SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE own_subquery SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE own_subquery SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE own_subquery SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE own_subquery s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE own_subquery s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE own_subquery s SET id = s.id + 450 FROM own_subquery b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE own_subquery SET id = (SELECT max(id) + 600 FROM own_subquery) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE own_subquery SET id = 651 WHERE id = (SELECT min(id) FROM own_subquery WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE own_subquery SET id = 652 WHERE id IN (SELECT id FROM own_subquery WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE own_subquery SET id = id + 1 WHERE id IN (SELECT id FROM own_subquery WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE own_subquery SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE own_subquery SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE own_subquery SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE own_subquery SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE own_subquery SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE own_subquery SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE own_subquery SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO own_subquery t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO own_subquery t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO own_subquery (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE own_subquery_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM own_subquery_main) UPDATE own_subquery_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE own_subquery_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE own_subquery_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE own_subquery_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE own_subquery_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE own_subquery_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE own_subquery_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE own_subquery_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE own_subquery_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE own_subquery_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE own_subquery_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE own_subquery_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE own_subquery_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE own_subquery_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE own_subquery_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE own_subquery_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE own_subquery_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE own_subquery_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE own_subquery_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE own_subquery_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE own_subquery_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE own_subquery_main s SET id = s.id + 450 FROM own_subquery_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE own_subquery_main SET id = (SELECT max(id) + 600 FROM own_subquery_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE own_subquery_main SET id = 651 WHERE id = (SELECT min(id) FROM own_subquery_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE own_subquery_main SET id = 652 WHERE id IN (SELECT id FROM own_subquery_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE own_subquery_main SET id = id + 1 WHERE id IN (SELECT id FROM own_subquery_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE own_subquery_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE own_subquery_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE own_subquery_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE own_subquery_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE own_subquery_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE own_subquery_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE own_subquery_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO own_subquery_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO own_subquery_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO own_subquery_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE own_subquery t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM own_subquery) UPDATE own_subquery SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE own_subquery SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE own_subquery SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE own_subquery SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE own_subquery SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE own_subquery SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE own_subquery SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE own_subquery SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE own_subquery SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE own_subquery SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE own_subquery SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE own_subquery SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE own_subquery SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE own_subquery SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE own_subquery SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE own_subquery SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE own_subquery SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE own_subquery SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE own_subquery SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE own_subquery s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE own_subquery s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE own_subquery s SET id = s.id + 450 FROM own_subquery b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE own_subquery SET id = (SELECT max(id) + 600 FROM own_subquery) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE own_subquery SET id = 651 WHERE id = (SELECT min(id) FROM own_subquery WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE own_subquery SET id = 652 WHERE id IN (SELECT id FROM own_subquery WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE own_subquery SET id = id + 1 WHERE id IN (SELECT id FROM own_subquery WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE own_subquery SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE own_subquery SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE own_subquery SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE own_subquery SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE own_subquery SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE own_subquery SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE own_subquery SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO own_subquery t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO own_subquery t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO own_subquery (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE own_subquery_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM own_subquery_f) UPDATE own_subquery_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE own_subquery_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE own_subquery_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE own_subquery_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE own_subquery_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE own_subquery_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE own_subquery_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE own_subquery_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE own_subquery_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE own_subquery_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE own_subquery_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE own_subquery_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE own_subquery_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE own_subquery_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE own_subquery_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE own_subquery_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE own_subquery_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE own_subquery_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE own_subquery_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE own_subquery_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE own_subquery_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE own_subquery_f s SET id = s.id + 450 FROM own_subquery_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE own_subquery_f SET id = (SELECT max(id) + 600 FROM own_subquery_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE own_subquery_f SET id = 651 WHERE id = (SELECT min(id) FROM own_subquery_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE own_subquery_f SET id = 652 WHERE id IN (SELECT id FROM own_subquery_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE own_subquery_f SET id = id + 1 WHERE id IN (SELECT id FROM own_subquery_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE own_subquery_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE own_subquery_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE own_subquery_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE own_subquery_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE own_subquery_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE own_subquery_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE own_subquery_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO own_subquery_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO own_subquery_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO own_subquery_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE per_command t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM per_command) UPDATE per_command SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE per_command SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE per_command SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE per_command SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE per_command SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE per_command SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE per_command SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE per_command SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE per_command SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE per_command SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE per_command SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE per_command SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE per_command SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE per_command SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE per_command SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE per_command SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE per_command SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE per_command SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE per_command SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE per_command s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE per_command s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE per_command s SET id = s.id + 450 FROM per_command b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE per_command SET id = (SELECT max(id) + 600 FROM per_command) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE per_command SET id = 651 WHERE id = (SELECT min(id) FROM per_command WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE per_command SET id = 652 WHERE id IN (SELECT id FROM per_command WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE per_command SET id = id + 1 WHERE id IN (SELECT id FROM per_command WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE per_command SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE per_command SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE per_command SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE per_command SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE per_command SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE per_command SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE per_command SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO per_command t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO per_command t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO per_command (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE per_command_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM per_command_main) UPDATE per_command_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE per_command_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE per_command_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE per_command_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE per_command_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE per_command_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE per_command_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE per_command_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE per_command_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE per_command_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE per_command_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE per_command_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE per_command_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE per_command_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE per_command_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE per_command_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE per_command_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE per_command_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE per_command_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE per_command_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE per_command_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE per_command_main s SET id = s.id + 450 FROM per_command_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE per_command_main SET id = (SELECT max(id) + 600 FROM per_command_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE per_command_main SET id = 651 WHERE id = (SELECT min(id) FROM per_command_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE per_command_main SET id = 652 WHERE id IN (SELECT id FROM per_command_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE per_command_main SET id = id + 1 WHERE id IN (SELECT id FROM per_command_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE per_command_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE per_command_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE per_command_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE per_command_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE per_command_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE per_command_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE per_command_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO per_command_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO per_command_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO per_command_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM per_command r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM per_command_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE per_command t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM per_command) UPDATE per_command SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE per_command SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE per_command SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE per_command SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE per_command SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE per_command SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE per_command SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE per_command SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE per_command SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE per_command SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE per_command SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE per_command SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE per_command SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE per_command SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE per_command SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE per_command SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE per_command SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE per_command SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE per_command SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE per_command s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE per_command s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE per_command s SET id = s.id + 450 FROM per_command b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE per_command SET id = (SELECT max(id) + 600 FROM per_command) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE per_command SET id = 651 WHERE id = (SELECT min(id) FROM per_command WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE per_command SET id = 652 WHERE id IN (SELECT id FROM per_command WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE per_command SET id = id + 1 WHERE id IN (SELECT id FROM per_command WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE per_command SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE per_command SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE per_command SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE per_command SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE per_command SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE per_command SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE per_command SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO per_command t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO per_command t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO per_command (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE per_command_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM per_command_f) UPDATE per_command_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE per_command_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE per_command_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE per_command_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE per_command_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE per_command_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE per_command_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE per_command_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE per_command_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE per_command_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE per_command_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE per_command_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE per_command_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE per_command_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE per_command_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE per_command_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE per_command_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE per_command_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE per_command_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE per_command_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE per_command_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE per_command_f s SET id = s.id + 450 FROM per_command_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE per_command_f SET id = (SELECT max(id) + 600 FROM per_command_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE per_command_f SET id = 651 WHERE id = (SELECT min(id) FROM per_command_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE per_command_f SET id = 652 WHERE id IN (SELECT id FROM per_command_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE per_command_f SET id = id + 1 WHERE id IN (SELECT id FROM per_command_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE per_command_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE per_command_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE per_command_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE per_command_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE per_command_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE per_command_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE per_command_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO per_command_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO per_command_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO per_command_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM per_command r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM per_command_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE update_stricter t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM update_stricter) UPDATE update_stricter SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE update_stricter SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE update_stricter SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE update_stricter SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE update_stricter SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE update_stricter SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE update_stricter SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE update_stricter SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE update_stricter SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE update_stricter SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE update_stricter SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE update_stricter SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE update_stricter SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE update_stricter SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE update_stricter SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE update_stricter SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE update_stricter SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE update_stricter SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE update_stricter SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE update_stricter s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE update_stricter s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE update_stricter s SET id = s.id + 450 FROM update_stricter b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE update_stricter SET id = (SELECT max(id) + 600 FROM update_stricter) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE update_stricter SET id = 651 WHERE id = (SELECT min(id) FROM update_stricter WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE update_stricter SET id = 652 WHERE id IN (SELECT id FROM update_stricter WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE update_stricter SET id = id + 1 WHERE id IN (SELECT id FROM update_stricter WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE update_stricter SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE update_stricter SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE update_stricter SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE update_stricter SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE update_stricter SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE update_stricter SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE update_stricter SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO update_stricter t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO update_stricter t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO update_stricter (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE update_stricter_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM update_stricter_main) UPDATE update_stricter_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE update_stricter_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE update_stricter_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE update_stricter_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE update_stricter_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE update_stricter_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE update_stricter_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE update_stricter_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE update_stricter_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE update_stricter_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE update_stricter_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE update_stricter_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE update_stricter_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE update_stricter_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE update_stricter_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE update_stricter_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE update_stricter_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE update_stricter_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE update_stricter_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE update_stricter_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE update_stricter_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE update_stricter_main s SET id = s.id + 450 FROM update_stricter_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE update_stricter_main SET id = (SELECT max(id) + 600 FROM update_stricter_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE update_stricter_main SET id = 651 WHERE id = (SELECT min(id) FROM update_stricter_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE update_stricter_main SET id = 652 WHERE id IN (SELECT id FROM update_stricter_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE update_stricter_main SET id = id + 1 WHERE id IN (SELECT id FROM update_stricter_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE update_stricter_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE update_stricter_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE update_stricter_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE update_stricter_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE update_stricter_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE update_stricter_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE update_stricter_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO update_stricter_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO update_stricter_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO update_stricter_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM update_stricter r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM update_stricter_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE update_stricter t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM update_stricter) UPDATE update_stricter SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE update_stricter SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE update_stricter SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE update_stricter SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE update_stricter SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE update_stricter SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE update_stricter SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE update_stricter SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE update_stricter SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE update_stricter SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE update_stricter SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE update_stricter SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE update_stricter SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE update_stricter SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE update_stricter SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE update_stricter SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE update_stricter SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE update_stricter SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE update_stricter SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE update_stricter s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE update_stricter s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE update_stricter s SET id = s.id + 450 FROM update_stricter b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE update_stricter SET id = (SELECT max(id) + 600 FROM update_stricter) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE update_stricter SET id = 651 WHERE id = (SELECT min(id) FROM update_stricter WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE update_stricter SET id = 652 WHERE id IN (SELECT id FROM update_stricter WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE update_stricter SET id = id + 1 WHERE id IN (SELECT id FROM update_stricter WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE update_stricter SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE update_stricter SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE update_stricter SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE update_stricter SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE update_stricter SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE update_stricter SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE update_stricter SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO update_stricter t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO update_stricter t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO update_stricter (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE update_stricter_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM update_stricter_f) UPDATE update_stricter_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE update_stricter_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE update_stricter_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE update_stricter_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE update_stricter_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE update_stricter_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE update_stricter_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE update_stricter_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE update_stricter_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE update_stricter_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE update_stricter_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE update_stricter_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE update_stricter_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE update_stricter_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE update_stricter_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE update_stricter_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE update_stricter_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE update_stricter_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE update_stricter_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE update_stricter_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE update_stricter_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE update_stricter_f s SET id = s.id + 450 FROM update_stricter_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE update_stricter_f SET id = (SELECT max(id) + 600 FROM update_stricter_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE update_stricter_f SET id = 651 WHERE id = (SELECT min(id) FROM update_stricter_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE update_stricter_f SET id = 652 WHERE id IN (SELECT id FROM update_stricter_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE update_stricter_f SET id = id + 1 WHERE id IN (SELECT id FROM update_stricter_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE update_stricter_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE update_stricter_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE update_stricter_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE update_stricter_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE update_stricter_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE update_stricter_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE update_stricter_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO update_stricter_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO update_stricter_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO update_stricter_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM update_stricter r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM update_stricter_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE restrictive t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM restrictive) UPDATE restrictive SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE restrictive SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE restrictive SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE restrictive SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE restrictive SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE restrictive SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE restrictive SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE restrictive SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE restrictive SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE restrictive SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE restrictive SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE restrictive SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE restrictive SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE restrictive SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE restrictive SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE restrictive SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE restrictive SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE restrictive SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE restrictive SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE restrictive s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE restrictive s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE restrictive s SET id = s.id + 450 FROM restrictive b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE restrictive SET id = (SELECT max(id) + 600 FROM restrictive) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE restrictive SET id = 651 WHERE id = (SELECT min(id) FROM restrictive WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE restrictive SET id = 652 WHERE id IN (SELECT id FROM restrictive WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE restrictive SET id = id + 1 WHERE id IN (SELECT id FROM restrictive WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE restrictive SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE restrictive SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE restrictive SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE restrictive SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE restrictive SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE restrictive SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE restrictive SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO restrictive t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO restrictive t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO restrictive (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE restrictive_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM restrictive_main) UPDATE restrictive_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE restrictive_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE restrictive_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE restrictive_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE restrictive_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE restrictive_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE restrictive_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE restrictive_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE restrictive_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE restrictive_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE restrictive_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE restrictive_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE restrictive_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE restrictive_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE restrictive_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE restrictive_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE restrictive_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE restrictive_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE restrictive_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE restrictive_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE restrictive_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE restrictive_main s SET id = s.id + 450 FROM restrictive_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE restrictive_main SET id = (SELECT max(id) + 600 FROM restrictive_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE restrictive_main SET id = 651 WHERE id = (SELECT min(id) FROM restrictive_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE restrictive_main SET id = 652 WHERE id IN (SELECT id FROM restrictive_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE restrictive_main SET id = id + 1 WHERE id IN (SELECT id FROM restrictive_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE restrictive_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE restrictive_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE restrictive_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE restrictive_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE restrictive_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE restrictive_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE restrictive_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO restrictive_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO restrictive_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO restrictive_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM restrictive r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM restrictive_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE restrictive t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM restrictive) UPDATE restrictive SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE restrictive SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE restrictive SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE restrictive SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE restrictive SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE restrictive SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE restrictive SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE restrictive SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE restrictive SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE restrictive SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE restrictive SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE restrictive SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE restrictive SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE restrictive SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE restrictive SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE restrictive SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE restrictive SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE restrictive SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE restrictive SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE restrictive s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE restrictive s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE restrictive s SET id = s.id + 450 FROM restrictive b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE restrictive SET id = (SELECT max(id) + 600 FROM restrictive) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE restrictive SET id = 651 WHERE id = (SELECT min(id) FROM restrictive WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE restrictive SET id = 652 WHERE id IN (SELECT id FROM restrictive WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE restrictive SET id = id + 1 WHERE id IN (SELECT id FROM restrictive WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE restrictive SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE restrictive SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE restrictive SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE restrictive SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE restrictive SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE restrictive SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE restrictive SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO restrictive t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO restrictive t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO restrictive (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE restrictive_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM restrictive_f) UPDATE restrictive_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE restrictive_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE restrictive_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE restrictive_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE restrictive_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE restrictive_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE restrictive_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE restrictive_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE restrictive_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE restrictive_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE restrictive_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE restrictive_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE restrictive_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE restrictive_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE restrictive_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE restrictive_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE restrictive_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE restrictive_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE restrictive_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE restrictive_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE restrictive_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE restrictive_f s SET id = s.id + 450 FROM restrictive_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE restrictive_f SET id = (SELECT max(id) + 600 FROM restrictive_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE restrictive_f SET id = 651 WHERE id = (SELECT min(id) FROM restrictive_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE restrictive_f SET id = 652 WHERE id IN (SELECT id FROM restrictive_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE restrictive_f SET id = id + 1 WHERE id IN (SELECT id FROM restrictive_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE restrictive_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE restrictive_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE restrictive_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE restrictive_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE restrictive_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE restrictive_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE restrictive_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO restrictive_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO restrictive_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO restrictive_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM restrictive r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM restrictive_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE forced t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM forced) UPDATE forced SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE forced SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE forced SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE forced SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE forced SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE forced SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE forced SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE forced SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE forced SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE forced SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE forced SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE forced SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE forced SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE forced SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE forced SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE forced SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE forced SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE forced SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE forced SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE forced s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE forced s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE forced s SET id = s.id + 450 FROM forced b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE forced SET id = (SELECT max(id) + 600 FROM forced) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE forced SET id = 651 WHERE id = (SELECT min(id) FROM forced WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE forced SET id = 652 WHERE id IN (SELECT id FROM forced WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE forced SET id = id + 1 WHERE id IN (SELECT id FROM forced WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE forced SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE forced SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE forced SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE forced SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE forced SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE forced SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE forced SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO forced t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO forced t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO forced (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE forced_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM forced_main) UPDATE forced_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE forced_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE forced_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE forced_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE forced_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE forced_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE forced_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE forced_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE forced_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE forced_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE forced_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE forced_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE forced_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE forced_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE forced_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE forced_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE forced_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE forced_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE forced_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE forced_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE forced_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE forced_main s SET id = s.id + 450 FROM forced_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE forced_main SET id = (SELECT max(id) + 600 FROM forced_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE forced_main SET id = 651 WHERE id = (SELECT min(id) FROM forced_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE forced_main SET id = 652 WHERE id IN (SELECT id FROM forced_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE forced_main SET id = id + 1 WHERE id IN (SELECT id FROM forced_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE forced_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE forced_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE forced_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE forced_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE forced_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE forced_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE forced_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO forced_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO forced_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO forced_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE forced t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM forced) UPDATE forced SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE forced SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE forced SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE forced SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE forced SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE forced SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE forced SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE forced SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE forced SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE forced SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE forced SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE forced SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE forced SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE forced SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE forced SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE forced SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE forced SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE forced SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE forced SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE forced s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE forced s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE forced s SET id = s.id + 450 FROM forced b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE forced SET id = (SELECT max(id) + 600 FROM forced) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE forced SET id = 651 WHERE id = (SELECT min(id) FROM forced WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE forced SET id = 652 WHERE id IN (SELECT id FROM forced WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE forced SET id = id + 1 WHERE id IN (SELECT id FROM forced WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE forced SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE forced SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE forced SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE forced SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE forced SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE forced SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE forced SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO forced t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO forced t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO forced (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE forced_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM forced_f) UPDATE forced_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE forced_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE forced_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE forced_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE forced_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE forced_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE forced_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE forced_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE forced_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE forced_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE forced_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE forced_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE forced_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE forced_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE forced_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE forced_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE forced_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE forced_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE forced_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE forced_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE forced_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE forced_f s SET id = s.id + 450 FROM forced_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE forced_f SET id = (SELECT max(id) + 600 FROM forced_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE forced_f SET id = 651 WHERE id = (SELECT min(id) FROM forced_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE forced_f SET id = 652 WHERE id IN (SELECT id FROM forced_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE forced_f SET id = id + 1 WHERE id IN (SELECT id FROM forced_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE forced_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE forced_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE forced_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE forced_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE forced_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE forced_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE forced_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO forced_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO forced_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO forced_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE uniques t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM uniques) UPDATE uniques SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE uniques SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE uniques SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE uniques SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE uniques SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE uniques SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE uniques SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE uniques SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE uniques SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE uniques SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE uniques SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE uniques SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE uniques SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE uniques SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE uniques SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE uniques SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE uniques SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE uniques SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE uniques SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE uniques s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE uniques s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE uniques s SET id = s.id + 450 FROM uniques b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE uniques SET id = (SELECT max(id) + 600 FROM uniques) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE uniques SET id = 651 WHERE id = (SELECT min(id) FROM uniques WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE uniques SET id = 652 WHERE id IN (SELECT id FROM uniques WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE uniques SET id = id + 1 WHERE id IN (SELECT id FROM uniques WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE uniques SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE uniques SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE uniques SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE uniques SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE uniques SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE uniques SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE uniques SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO uniques t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO uniques t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO uniques (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE uniques_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM uniques_main) UPDATE uniques_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE uniques_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE uniques_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE uniques_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE uniques_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE uniques_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE uniques_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE uniques_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE uniques_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE uniques_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE uniques_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE uniques_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE uniques_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE uniques_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE uniques_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE uniques_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE uniques_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE uniques_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE uniques_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE uniques_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE uniques_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE uniques_main s SET id = s.id + 450 FROM uniques_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE uniques_main SET id = (SELECT max(id) + 600 FROM uniques_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE uniques_main SET id = 651 WHERE id = (SELECT min(id) FROM uniques_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE uniques_main SET id = 652 WHERE id IN (SELECT id FROM uniques_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE uniques_main SET id = id + 1 WHERE id IN (SELECT id FROM uniques_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE uniques_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE uniques_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE uniques_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE uniques_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE uniques_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE uniques_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE uniques_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO uniques_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO uniques_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO uniques_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM uniques r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM uniques_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE uniques t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM uniques) UPDATE uniques SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE uniques SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE uniques SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE uniques SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE uniques SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE uniques SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE uniques SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE uniques SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE uniques SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE uniques SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE uniques SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE uniques SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE uniques SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE uniques SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE uniques SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE uniques SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE uniques SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE uniques SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE uniques SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE uniques s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE uniques s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE uniques s SET id = s.id + 450 FROM uniques b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE uniques SET id = (SELECT max(id) + 600 FROM uniques) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE uniques SET id = 651 WHERE id = (SELECT min(id) FROM uniques WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE uniques SET id = 652 WHERE id IN (SELECT id FROM uniques WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE uniques SET id = id + 1 WHERE id IN (SELECT id FROM uniques WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE uniques SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE uniques SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE uniques SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE uniques SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE uniques SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE uniques SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE uniques SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO uniques t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO uniques t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO uniques (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE uniques_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM uniques_f) UPDATE uniques_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE uniques_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE uniques_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE uniques_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE uniques_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE uniques_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE uniques_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE uniques_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE uniques_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE uniques_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE uniques_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE uniques_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE uniques_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE uniques_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE uniques_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE uniques_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE uniques_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE uniques_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE uniques_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE uniques_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE uniques_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE uniques_f s SET id = s.id + 450 FROM uniques_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE uniques_f SET id = (SELECT max(id) + 600 FROM uniques_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE uniques_f SET id = 651 WHERE id = (SELECT min(id) FROM uniques_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE uniques_f SET id = 652 WHERE id IN (SELECT id FROM uniques_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE uniques_f SET id = id + 1 WHERE id IN (SELECT id FROM uniques_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE uniques_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE uniques_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE uniques_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE uniques_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE uniques_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE uniques_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE uniques_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO uniques_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO uniques_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO uniques_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM uniques r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM uniques_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE statement_trigger t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM statement_trigger) UPDATE statement_trigger SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE statement_trigger SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE statement_trigger SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE statement_trigger SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE statement_trigger SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE statement_trigger SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE statement_trigger SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE statement_trigger SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE statement_trigger SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE statement_trigger SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE statement_trigger SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE statement_trigger SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE statement_trigger SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE statement_trigger SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE statement_trigger SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE statement_trigger SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE statement_trigger SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE statement_trigger SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE statement_trigger SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE statement_trigger s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE statement_trigger s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE statement_trigger s SET id = s.id + 450 FROM statement_trigger b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE statement_trigger SET id = (SELECT max(id) + 600 FROM statement_trigger) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE statement_trigger SET id = 651 WHERE id = (SELECT min(id) FROM statement_trigger WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE statement_trigger SET id = 652 WHERE id IN (SELECT id FROM statement_trigger WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE statement_trigger SET id = id + 1 WHERE id IN (SELECT id FROM statement_trigger WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE statement_trigger SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE statement_trigger SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE statement_trigger SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE statement_trigger SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE statement_trigger SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE statement_trigger SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE statement_trigger SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO statement_trigger t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO statement_trigger t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO statement_trigger (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE statement_trigger_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM statement_trigger_main) UPDATE statement_trigger_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE statement_trigger_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE statement_trigger_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE statement_trigger_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE statement_trigger_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE statement_trigger_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE statement_trigger_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE statement_trigger_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE statement_trigger_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE statement_trigger_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE statement_trigger_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE statement_trigger_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE statement_trigger_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE statement_trigger_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE statement_trigger_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE statement_trigger_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE statement_trigger_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE statement_trigger_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE statement_trigger_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE statement_trigger_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE statement_trigger_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE statement_trigger_main s SET id = s.id + 450 FROM statement_trigger_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE statement_trigger_main SET id = (SELECT max(id) + 600 FROM statement_trigger_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE statement_trigger_main SET id = 651 WHERE id = (SELECT min(id) FROM statement_trigger_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE statement_trigger_main SET id = 652 WHERE id IN (SELECT id FROM statement_trigger_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE statement_trigger_main SET id = id + 1 WHERE id IN (SELECT id FROM statement_trigger_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE statement_trigger_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE statement_trigger_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE statement_trigger_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE statement_trigger_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE statement_trigger_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE statement_trigger_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE statement_trigger_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO statement_trigger_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO statement_trigger_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO statement_trigger_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM statement_trigger r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM statement_trigger_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE statement_trigger t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM statement_trigger) UPDATE statement_trigger SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE statement_trigger SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE statement_trigger SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE statement_trigger SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE statement_trigger SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE statement_trigger SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE statement_trigger SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE statement_trigger SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE statement_trigger SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE statement_trigger SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE statement_trigger SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE statement_trigger SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE statement_trigger SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE statement_trigger SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE statement_trigger SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE statement_trigger SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE statement_trigger SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE statement_trigger SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE statement_trigger SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE statement_trigger s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE statement_trigger s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE statement_trigger s SET id = s.id + 450 FROM statement_trigger b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE statement_trigger SET id = (SELECT max(id) + 600 FROM statement_trigger) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE statement_trigger SET id = 651 WHERE id = (SELECT min(id) FROM statement_trigger WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE statement_trigger SET id = 652 WHERE id IN (SELECT id FROM statement_trigger WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE statement_trigger SET id = id + 1 WHERE id IN (SELECT id FROM statement_trigger WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE statement_trigger SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE statement_trigger SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE statement_trigger SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE statement_trigger SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE statement_trigger SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE statement_trigger SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE statement_trigger SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO statement_trigger t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO statement_trigger t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO statement_trigger (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE statement_trigger_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM statement_trigger_f) UPDATE statement_trigger_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE statement_trigger_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE statement_trigger_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE statement_trigger_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE statement_trigger_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE statement_trigger_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE statement_trigger_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE statement_trigger_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE statement_trigger_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE statement_trigger_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE statement_trigger_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE statement_trigger_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE statement_trigger_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE statement_trigger_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE statement_trigger_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE statement_trigger_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE statement_trigger_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE statement_trigger_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE statement_trigger_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE statement_trigger_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE statement_trigger_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE statement_trigger_f s SET id = s.id + 450 FROM statement_trigger_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE statement_trigger_f SET id = (SELECT max(id) + 600 FROM statement_trigger_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE statement_trigger_f SET id = 651 WHERE id = (SELECT min(id) FROM statement_trigger_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE statement_trigger_f SET id = 652 WHERE id IN (SELECT id FROM statement_trigger_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE statement_trigger_f SET id = id + 1 WHERE id IN (SELECT id FROM statement_trigger_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE statement_trigger_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE statement_trigger_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE statement_trigger_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE statement_trigger_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE statement_trigger_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE statement_trigger_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE statement_trigger_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO statement_trigger_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO statement_trigger_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO statement_trigger_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM statement_trigger r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM statement_trigger_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE row_trigger t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM row_trigger) UPDATE row_trigger SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE row_trigger SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE row_trigger SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE row_trigger SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE row_trigger SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE row_trigger SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE row_trigger SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE row_trigger SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE row_trigger SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE row_trigger SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE row_trigger SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE row_trigger SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE row_trigger SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE row_trigger SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE row_trigger SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE row_trigger SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE row_trigger SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE row_trigger SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE row_trigger SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE row_trigger s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE row_trigger s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE row_trigger s SET id = s.id + 450 FROM row_trigger b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE row_trigger SET id = (SELECT max(id) + 600 FROM row_trigger) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE row_trigger SET id = 651 WHERE id = (SELECT min(id) FROM row_trigger WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE row_trigger SET id = 652 WHERE id IN (SELECT id FROM row_trigger WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE row_trigger SET id = id + 1 WHERE id IN (SELECT id FROM row_trigger WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE row_trigger SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE row_trigger SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE row_trigger SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE row_trigger SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE row_trigger SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE row_trigger SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE row_trigger SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO row_trigger t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO row_trigger t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO row_trigger (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE row_trigger_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM row_trigger_main) UPDATE row_trigger_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE row_trigger_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE row_trigger_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE row_trigger_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE row_trigger_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE row_trigger_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE row_trigger_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE row_trigger_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE row_trigger_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE row_trigger_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE row_trigger_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE row_trigger_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE row_trigger_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE row_trigger_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE row_trigger_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE row_trigger_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE row_trigger_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE row_trigger_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE row_trigger_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE row_trigger_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE row_trigger_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE row_trigger_main s SET id = s.id + 450 FROM row_trigger_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE row_trigger_main SET id = (SELECT max(id) + 600 FROM row_trigger_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE row_trigger_main SET id = 651 WHERE id = (SELECT min(id) FROM row_trigger_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE row_trigger_main SET id = 652 WHERE id IN (SELECT id FROM row_trigger_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE row_trigger_main SET id = id + 1 WHERE id IN (SELECT id FROM row_trigger_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE row_trigger_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE row_trigger_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE row_trigger_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE row_trigger_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE row_trigger_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE row_trigger_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE row_trigger_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO row_trigger_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO row_trigger_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO row_trigger_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM row_trigger r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM row_trigger_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE row_trigger t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM row_trigger) UPDATE row_trigger SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE row_trigger SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE row_trigger SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE row_trigger SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE row_trigger SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE row_trigger SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE row_trigger SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE row_trigger SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE row_trigger SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE row_trigger SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE row_trigger SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE row_trigger SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE row_trigger SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE row_trigger SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE row_trigger SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE row_trigger SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE row_trigger SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE row_trigger SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE row_trigger SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE row_trigger s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE row_trigger s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE row_trigger s SET id = s.id + 450 FROM row_trigger b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE row_trigger SET id = (SELECT max(id) + 600 FROM row_trigger) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE row_trigger SET id = 651 WHERE id = (SELECT min(id) FROM row_trigger WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE row_trigger SET id = 652 WHERE id IN (SELECT id FROM row_trigger WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE row_trigger SET id = id + 1 WHERE id IN (SELECT id FROM row_trigger WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE row_trigger SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE row_trigger SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE row_trigger SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE row_trigger SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE row_trigger SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE row_trigger SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE row_trigger SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO row_trigger t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO row_trigger t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO row_trigger (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE row_trigger_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM row_trigger_f) UPDATE row_trigger_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE row_trigger_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE row_trigger_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE row_trigger_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE row_trigger_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE row_trigger_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE row_trigger_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE row_trigger_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE row_trigger_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE row_trigger_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE row_trigger_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE row_trigger_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE row_trigger_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE row_trigger_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE row_trigger_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE row_trigger_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE row_trigger_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE row_trigger_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE row_trigger_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE row_trigger_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE row_trigger_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE row_trigger_f s SET id = s.id + 450 FROM row_trigger_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE row_trigger_f SET id = (SELECT max(id) + 600 FROM row_trigger_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE row_trigger_f SET id = 651 WHERE id = (SELECT min(id) FROM row_trigger_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE row_trigger_f SET id = 652 WHERE id IN (SELECT id FROM row_trigger_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE row_trigger_f SET id = id + 1 WHERE id IN (SELECT id FROM row_trigger_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE row_trigger_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE row_trigger_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE row_trigger_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE row_trigger_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE row_trigger_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE row_trigger_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE row_trigger_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO row_trigger_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO row_trigger_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO row_trigger_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM row_trigger r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM row_trigger_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE generated t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM generated) UPDATE generated SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE generated SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE generated SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE generated SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE generated SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE generated SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE generated SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE generated SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE generated SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE generated SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE generated SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE generated SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE generated SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE generated SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE generated SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE generated SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE generated SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE generated SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE generated SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE generated s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE generated s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE generated s SET id = s.id + 450 FROM generated b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE generated SET id = (SELECT max(id) + 600 FROM generated) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE generated SET id = 651 WHERE id = (SELECT min(id) FROM generated WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE generated SET id = 652 WHERE id IN (SELECT id FROM generated WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE generated SET id = id + 1 WHERE id IN (SELECT id FROM generated WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE generated SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE generated SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE generated SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE generated SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE generated SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE generated SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE generated SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO generated t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO generated t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO generated (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE generated_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM generated_main) UPDATE generated_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE generated_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE generated_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE generated_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE generated_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE generated_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE generated_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE generated_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE generated_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE generated_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE generated_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE generated_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE generated_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE generated_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE generated_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE generated_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE generated_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE generated_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE generated_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE generated_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE generated_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE generated_main s SET id = s.id + 450 FROM generated_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE generated_main SET id = (SELECT max(id) + 600 FROM generated_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE generated_main SET id = 651 WHERE id = (SELECT min(id) FROM generated_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE generated_main SET id = 652 WHERE id IN (SELECT id FROM generated_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE generated_main SET id = id + 1 WHERE id IN (SELECT id FROM generated_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE generated_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE generated_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE generated_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE generated_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE generated_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE generated_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE generated_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO generated_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO generated_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO generated_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM generated r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM generated_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE generated t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM generated) UPDATE generated SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE generated SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE generated SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE generated SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE generated SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE generated SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE generated SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE generated SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE generated SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE generated SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE generated SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE generated SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE generated SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE generated SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE generated SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE generated SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE generated SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE generated SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE generated SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE generated s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE generated s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE generated s SET id = s.id + 450 FROM generated b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE generated SET id = (SELECT max(id) + 600 FROM generated) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE generated SET id = 651 WHERE id = (SELECT min(id) FROM generated WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE generated SET id = 652 WHERE id IN (SELECT id FROM generated WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE generated SET id = id + 1 WHERE id IN (SELECT id FROM generated WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE generated SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE generated SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE generated SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE generated SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE generated SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE generated SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE generated SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO generated t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO generated t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO generated (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE generated_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM generated_f) UPDATE generated_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE generated_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE generated_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE generated_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE generated_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE generated_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE generated_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE generated_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE generated_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE generated_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE generated_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE generated_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE generated_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE generated_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE generated_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE generated_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE generated_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE generated_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE generated_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE generated_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE generated_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE generated_f s SET id = s.id + 450 FROM generated_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE generated_f SET id = (SELECT max(id) + 600 FROM generated_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE generated_f SET id = 651 WHERE id = (SELECT min(id) FROM generated_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE generated_f SET id = 652 WHERE id IN (SELECT id FROM generated_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE generated_f SET id = id + 1 WHERE id IN (SELECT id FROM generated_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE generated_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE generated_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE generated_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE generated_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE generated_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE generated_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE generated_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO generated_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO generated_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO generated_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM generated r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM generated_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE column_grants t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM column_grants) UPDATE column_grants SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE column_grants SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE column_grants SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE column_grants SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE column_grants SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE column_grants SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE column_grants SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE column_grants SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE column_grants SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE column_grants SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE column_grants SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE column_grants SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE column_grants SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE column_grants SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE column_grants SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE column_grants SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE column_grants SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE column_grants SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE column_grants SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id;
\echo -- 21
UPDATE column_grants s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE column_grants s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE column_grants s SET id = s.id + 450 FROM column_grants b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE column_grants SET id = (SELECT max(id) + 600 FROM column_grants) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE column_grants SET id = 651 WHERE id = (SELECT min(id) FROM column_grants WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE column_grants SET id = 652 WHERE id IN (SELECT id FROM column_grants WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE column_grants SET id = id + 1 WHERE id IN (SELECT id FROM column_grants WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE column_grants SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE column_grants SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE column_grants SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE column_grants SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE column_grants SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE column_grants SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE column_grants SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO column_grants t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO column_grants t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO column_grants (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE column_grants_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM column_grants_main) UPDATE column_grants_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE column_grants_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE column_grants_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE column_grants_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE column_grants_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE column_grants_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE column_grants_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE column_grants_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE column_grants_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE column_grants_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE column_grants_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE column_grants_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE column_grants_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE column_grants_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE column_grants_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE column_grants_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE column_grants_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE column_grants_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE column_grants_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id;
\echo -- 21
UPDATE column_grants_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE column_grants_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE column_grants_main s SET id = s.id + 450 FROM column_grants_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE column_grants_main SET id = (SELECT max(id) + 600 FROM column_grants_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE column_grants_main SET id = 651 WHERE id = (SELECT min(id) FROM column_grants_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE column_grants_main SET id = 652 WHERE id IN (SELECT id FROM column_grants_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE column_grants_main SET id = id + 1 WHERE id IN (SELECT id FROM column_grants_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE column_grants_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE column_grants_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE column_grants_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE column_grants_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE column_grants_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE column_grants_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE column_grants_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO column_grants_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO column_grants_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO column_grants_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM column_grants r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM column_grants_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE column_grants t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM column_grants) UPDATE column_grants SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE column_grants SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE column_grants SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE column_grants SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE column_grants SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE column_grants SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE column_grants SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE column_grants SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE column_grants SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE column_grants SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE column_grants SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE column_grants SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE column_grants SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE column_grants SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE column_grants SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE column_grants SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE column_grants SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE column_grants SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE column_grants SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id;
\echo -- 21
UPDATE column_grants s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE column_grants s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE column_grants s SET id = s.id + 450 FROM column_grants b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE column_grants SET id = (SELECT max(id) + 600 FROM column_grants) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE column_grants SET id = 651 WHERE id = (SELECT min(id) FROM column_grants WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE column_grants SET id = 652 WHERE id IN (SELECT id FROM column_grants WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE column_grants SET id = id + 1 WHERE id IN (SELECT id FROM column_grants WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE column_grants SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE column_grants SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE column_grants SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE column_grants SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE column_grants SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE column_grants SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE column_grants SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO column_grants t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO column_grants t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO column_grants (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE column_grants_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM column_grants_f) UPDATE column_grants_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE column_grants_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE column_grants_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE column_grants_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE column_grants_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE column_grants_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE column_grants_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE column_grants_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE column_grants_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE column_grants_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE column_grants_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE column_grants_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE column_grants_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE column_grants_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE column_grants_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE column_grants_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE column_grants_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE column_grants_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE column_grants_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id;
\echo -- 21
UPDATE column_grants_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE column_grants_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE column_grants_f s SET id = s.id + 450 FROM column_grants_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE column_grants_f SET id = (SELECT max(id) + 600 FROM column_grants_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE column_grants_f SET id = 651 WHERE id = (SELECT min(id) FROM column_grants_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE column_grants_f SET id = 652 WHERE id IN (SELECT id FROM column_grants_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE column_grants_f SET id = id + 1 WHERE id IN (SELECT id FROM column_grants_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE column_grants_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE column_grants_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE column_grants_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE column_grants_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE column_grants_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE column_grants_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE column_grants_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO column_grants_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO column_grants_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO column_grants_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM column_grants r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM column_grants_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE no_policy t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM no_policy) UPDATE no_policy SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE no_policy SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE no_policy SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE no_policy SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE no_policy SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE no_policy SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE no_policy SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE no_policy SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE no_policy SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE no_policy SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE no_policy SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE no_policy SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE no_policy SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE no_policy SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE no_policy SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE no_policy SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE no_policy SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE no_policy SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE no_policy SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id;
\echo -- 21
UPDATE no_policy s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE no_policy s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE no_policy s SET id = s.id + 450 FROM no_policy b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE no_policy SET id = (SELECT max(id) + 600 FROM no_policy) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE no_policy SET id = 651 WHERE id = (SELECT min(id) FROM no_policy WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE no_policy SET id = 652 WHERE id IN (SELECT id FROM no_policy WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE no_policy SET id = id + 1 WHERE id IN (SELECT id FROM no_policy WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE no_policy SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE no_policy SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE no_policy SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE no_policy SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE no_policy SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE no_policy SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE no_policy SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO no_policy t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO no_policy t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO no_policy (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE no_policy_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM no_policy_main) UPDATE no_policy_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE no_policy_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE no_policy_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE no_policy_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE no_policy_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE no_policy_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE no_policy_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE no_policy_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE no_policy_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE no_policy_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE no_policy_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE no_policy_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE no_policy_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE no_policy_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE no_policy_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE no_policy_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE no_policy_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE no_policy_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE no_policy_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id;
\echo -- 21
UPDATE no_policy_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE no_policy_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE no_policy_main s SET id = s.id + 450 FROM no_policy_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE no_policy_main SET id = (SELECT max(id) + 600 FROM no_policy_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE no_policy_main SET id = 651 WHERE id = (SELECT min(id) FROM no_policy_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE no_policy_main SET id = 652 WHERE id IN (SELECT id FROM no_policy_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE no_policy_main SET id = id + 1 WHERE id IN (SELECT id FROM no_policy_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE no_policy_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE no_policy_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE no_policy_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE no_policy_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE no_policy_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE no_policy_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE no_policy_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO no_policy_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO no_policy_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO no_policy_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM no_policy r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM no_policy_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE no_policy t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM no_policy) UPDATE no_policy SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE no_policy SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE no_policy SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE no_policy SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE no_policy SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE no_policy SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE no_policy SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE no_policy SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE no_policy SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE no_policy SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE no_policy SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE no_policy SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE no_policy SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE no_policy SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE no_policy SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE no_policy SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE no_policy SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE no_policy SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE no_policy SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id;
\echo -- 21
UPDATE no_policy s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE no_policy s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE no_policy s SET id = s.id + 450 FROM no_policy b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE no_policy SET id = (SELECT max(id) + 600 FROM no_policy) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE no_policy SET id = 651 WHERE id = (SELECT min(id) FROM no_policy WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE no_policy SET id = 652 WHERE id IN (SELECT id FROM no_policy WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE no_policy SET id = id + 1 WHERE id IN (SELECT id FROM no_policy WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE no_policy SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE no_policy SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE no_policy SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE no_policy SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE no_policy SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE no_policy SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE no_policy SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO no_policy t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO no_policy t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO no_policy (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE no_policy_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM no_policy_f) UPDATE no_policy_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE no_policy_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE no_policy_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE no_policy_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE no_policy_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE no_policy_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE no_policy_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE no_policy_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE no_policy_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE no_policy_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE no_policy_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE no_policy_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE no_policy_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE no_policy_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE no_policy_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE no_policy_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE no_policy_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE no_policy_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE no_policy_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id;
\echo -- 21
UPDATE no_policy_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE no_policy_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE no_policy_f s SET id = s.id + 450 FROM no_policy_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE no_policy_f SET id = (SELECT max(id) + 600 FROM no_policy_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE no_policy_f SET id = 651 WHERE id = (SELECT min(id) FROM no_policy_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE no_policy_f SET id = 652 WHERE id IN (SELECT id FROM no_policy_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE no_policy_f SET id = id + 1 WHERE id IN (SELECT id FROM no_policy_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE no_policy_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE no_policy_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE no_policy_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE no_policy_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE no_policy_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE no_policy_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE no_policy_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO no_policy_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO no_policy_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO no_policy_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM no_policy r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM no_policy_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE parent t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM parent) UPDATE parent SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE parent SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE parent SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE parent SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE parent SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE parent SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE parent SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE parent SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE parent SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE parent SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE parent SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE parent SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE parent SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE parent SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE parent SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE parent SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE parent SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE parent SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE parent SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE parent s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE parent s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE parent s SET id = s.id + 450 FROM parent b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE parent SET id = (SELECT max(id) + 600 FROM parent) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE parent SET id = 651 WHERE id = (SELECT min(id) FROM parent WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE parent SET id = 652 WHERE id IN (SELECT id FROM parent WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE parent SET id = id + 1 WHERE id IN (SELECT id FROM parent WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE parent SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE parent SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE parent SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE parent SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE parent SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE parent SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE parent SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO parent t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO parent t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO parent (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE parent_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM parent_main) UPDATE parent_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE parent_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE parent_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE parent_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE parent_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE parent_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE parent_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE parent_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE parent_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE parent_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE parent_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE parent_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE parent_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE parent_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE parent_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE parent_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE parent_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE parent_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE parent_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE parent_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE parent_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE parent_main s SET id = s.id + 450 FROM parent_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE parent_main SET id = (SELECT max(id) + 600 FROM parent_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE parent_main SET id = 651 WHERE id = (SELECT min(id) FROM parent_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE parent_main SET id = 652 WHERE id IN (SELECT id FROM parent_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE parent_main SET id = id + 1 WHERE id IN (SELECT id FROM parent_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE parent_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE parent_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE parent_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE parent_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE parent_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE parent_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE parent_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO parent_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO parent_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO parent_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM parent r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM parent_main r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM parent_kids r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM parent_main_kids r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE parent t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM parent) UPDATE parent SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE parent SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE parent SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE parent SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE parent SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE parent SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE parent SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE parent SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE parent SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE parent SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE parent SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE parent SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE parent SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE parent SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE parent SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE parent SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE parent SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE parent SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE parent SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE parent s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE parent s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE parent s SET id = s.id + 450 FROM parent b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE parent SET id = (SELECT max(id) + 600 FROM parent) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE parent SET id = 651 WHERE id = (SELECT min(id) FROM parent WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE parent SET id = 652 WHERE id IN (SELECT id FROM parent WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE parent SET id = id + 1 WHERE id IN (SELECT id FROM parent WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE parent SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE parent SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE parent SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE parent SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE parent SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE parent SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE parent SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO parent t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO parent t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO parent (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE parent_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM parent_f) UPDATE parent_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE parent_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE parent_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE parent_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE parent_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE parent_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE parent_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE parent_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE parent_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE parent_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE parent_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE parent_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE parent_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE parent_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE parent_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE parent_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE parent_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE parent_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE parent_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE parent_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE parent_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE parent_f s SET id = s.id + 450 FROM parent_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE parent_f SET id = (SELECT max(id) + 600 FROM parent_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE parent_f SET id = 651 WHERE id = (SELECT min(id) FROM parent_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE parent_f SET id = 652 WHERE id IN (SELECT id FROM parent_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE parent_f SET id = id + 1 WHERE id IN (SELECT id FROM parent_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE parent_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE parent_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE parent_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE parent_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE parent_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE parent_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE parent_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO parent_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO parent_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO parent_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM parent r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM parent_f r;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM parent_kids r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM parent_f_kids r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE composite t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM composite) UPDATE composite SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE composite SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE composite SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE composite SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE composite SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE composite SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE composite SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE composite SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE composite SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE composite SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE composite SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE composite SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE composite SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE composite SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE composite SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE composite SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE composite SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE composite SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE composite SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE composite s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE composite s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE composite s SET id = s.id + 450 FROM composite b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE composite SET id = (SELECT max(id) + 600 FROM composite) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE composite SET id = 651 WHERE id = (SELECT min(id) FROM composite WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE composite SET id = 652 WHERE id IN (SELECT id FROM composite WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE composite SET id = id + 1 WHERE id IN (SELECT id FROM composite WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE composite SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE composite SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE composite SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE composite SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE composite SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE composite SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE composite SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO composite t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO composite t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO composite (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE composite_main t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM composite_main) UPDATE composite_main SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE composite_main SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE composite_main SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE composite_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE composite_main SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE composite_main SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE composite_main SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE composite_main SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE composite_main SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE composite_main SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE composite_main SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE composite_main SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE composite_main SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE composite_main SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE composite_main SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE composite_main SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE composite_main SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE composite_main SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE composite_main SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE composite_main s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE composite_main s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE composite_main s SET id = s.id + 450 FROM composite_main b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE composite_main SET id = (SELECT max(id) + 600 FROM composite_main) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE composite_main SET id = 651 WHERE id = (SELECT min(id) FROM composite_main WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE composite_main SET id = 652 WHERE id IN (SELECT id FROM composite_main WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE composite_main SET id = id + 1 WHERE id IN (SELECT id FROM composite_main WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE composite_main SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE composite_main SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE composite_main SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE composite_main SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE composite_main SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE composite_main SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE composite_main SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO composite_main t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO composite_main t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO composite_main (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM composite r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM composite_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE composite t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM composite) UPDATE composite SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE composite SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE composite SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE composite SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE composite SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE composite SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE composite SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE composite SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE composite SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE composite SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE composite SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE composite SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE composite SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE composite SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE composite SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE composite SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE composite SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE composite SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE composite SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE composite s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE composite s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE composite s SET id = s.id + 450 FROM composite b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE composite SET id = (SELECT max(id) + 600 FROM composite) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE composite SET id = 651 WHERE id = (SELECT min(id) FROM composite WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE composite SET id = 652 WHERE id IN (SELECT id FROM composite WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE composite SET id = id + 1 WHERE id IN (SELECT id FROM composite WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE composite SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE composite SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE composite SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE composite SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE composite SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE composite SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE composite SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO composite t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO composite t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO composite (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
WITH q(k) AS (VALUES (41), (42)) UPDATE composite_f t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id;
\echo -- 2
WITH q AS (SELECT id FROM composite_f) UPDATE composite_f SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id;
\echo -- 3
UPDATE composite_f SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id;
\echo -- 4
UPDATE composite_f SET id = 801, n = 5 WHERE id = 47;
\echo -- 5
UPDATE composite_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\echo -- 6
UPDATE composite_f SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id;
\echo -- 7
UPDATE composite_f SET id = NULL, owner = 'other' WHERE id = 51;
\echo -- 8
UPDATE composite_f SET id = NULL WHERE id = 52;
\echo -- 9
UPDATE composite_f SET id = NULL WHERE id = 53;
\echo -- 10
UPDATE composite_f SET id = 14, owner = 'other' WHERE id = 55;
\echo -- 11
UPDATE composite_f SET id = 14 WHERE id = 56;
\echo -- 12
UPDATE composite_f SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *;
\echo -- 13
UPDATE composite_f SET id = 108 WHERE id = 8 RETURNING id;
\echo -- 14
UPDATE composite_f SET id = 110 WHERE note = 'n10' RETURNING id;
\echo -- 15
UPDATE composite_f SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner;
\echo -- 16
UPDATE composite_f SET id = 103 WHERE id = 3 RETURNING id, owner, note;
\echo -- 17
UPDATE composite_f SET id = 2000 WHERE id = 7;
\echo -- 18
UPDATE composite_f SET id = 14 WHERE id = 13;
\echo -- 19
UPDATE composite_f SET id = 116, owner = 'other' WHERE id = 15;
\echo -- 20
UPDATE composite_f SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 21
UPDATE composite_f s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id;
\echo -- 22
UPDATE composite_f s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k;
\echo -- 23
UPDATE composite_f s SET id = s.id + 450 FROM composite_f b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id;
\echo -- 24
UPDATE composite_f SET id = (SELECT max(id) + 600 FROM composite_f) WHERE id = 1 RETURNING id;
\echo -- 25
UPDATE composite_f SET id = 651 WHERE id = (SELECT min(id) FROM composite_f WHERE note <> 'n1') RETURNING id;
\echo -- 26
UPDATE composite_f SET id = 652 WHERE id IN (SELECT id FROM composite_f WHERE note = 'n26') RETURNING id;
\echo -- 27
UPDATE composite_f SET id = id + 1 WHERE id IN (SELECT id FROM composite_f WHERE id = 27 FOR UPDATE) RETURNING id;
\echo -- 28
UPDATE composite_f SET note = 'bad', id = 700 WHERE id = 29 RETURNING id;
\echo -- 29
UPDATE composite_f SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note;
\echo -- 30
UPDATE composite_f SET id = DEFAULT WHERE id IN (32, 33);
\echo -- 31
UPDATE composite_f SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id;
\echo -- 32
UPDATE composite_f SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note;
\echo -- 33
WITH m AS (UPDATE composite_f SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m;
\echo -- 34
WITH m AS (UPDATE composite_f SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m;
\echo -- 35
MERGE INTO composite_f t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800;
\echo -- 36
MERGE INTO composite_f t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820;
\echo -- 37
INSERT INTO composite_f (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM composite r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM composite_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_ann;
\echo -- 1
UPDATE column_grants SET id = 9031;
\echo -- 2
UPDATE column_grants SET id = 9032 WHERE false;
\echo -- 3
UPDATE column_grants SET id = id + 1;
\echo -- 4
UPDATE column_grants SET id = 9033 WHERE id = 31;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_ann;
\echo -- 1
UPDATE column_grants_main SET id = 9031;
\echo -- 2
UPDATE column_grants_main SET id = 9032 WHERE false;
\echo -- 3
UPDATE column_grants_main SET id = id + 1;
\echo -- 4
UPDATE column_grants_main SET id = 9033 WHERE id = 31;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM column_grants r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM column_grants_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_ann;
\echo -- 1
UPDATE column_grants SET id = 9031;
\echo -- 2
UPDATE column_grants SET id = 9032 WHERE false;
\echo -- 3
UPDATE column_grants SET id = id + 1;
\echo -- 4
UPDATE column_grants SET id = 9033 WHERE id = 31;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_ann;
\echo -- 1
UPDATE column_grants_f SET id = 9031;
\echo -- 2
UPDATE column_grants_f SET id = 9032 WHERE false;
\echo -- 3
UPDATE column_grants_f SET id = id + 1;
\echo -- 4
UPDATE column_grants_f SET id = 9033 WHERE id = 31;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM column_grants r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM column_grants_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE own SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM own WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM own;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE own SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE own SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE own SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE own_main SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM own_main WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM own_main;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE own_main SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE own_main SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE own_main SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE own SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM own WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM own;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE own SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE own SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE own SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE own_f SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM own_f WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM own_f;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE own_f SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE own_f SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE own_f SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE own_subquery SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM own_subquery WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM own_subquery;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE own_subquery SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE own_subquery SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE own_subquery SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE own_subquery_main SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM own_subquery_main WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM own_subquery_main;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE own_subquery_main SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE own_subquery_main SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE own_subquery_main SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE own_subquery SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM own_subquery WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM own_subquery;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE own_subquery SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE own_subquery SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE own_subquery SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE own_subquery_f SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM own_subquery_f WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM own_subquery_f;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE own_subquery_f SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE own_subquery_f SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE own_subquery_f SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE per_command SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM per_command WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM per_command;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE per_command SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE per_command SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE per_command SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE per_command_main SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM per_command_main WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM per_command_main;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE per_command_main SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE per_command_main SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE per_command_main SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM per_command r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM per_command_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE per_command SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM per_command WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM per_command;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE per_command SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE per_command SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE per_command SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE per_command_f SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM per_command_f WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM per_command_f;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE per_command_f SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE per_command_f SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE per_command_f SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM per_command r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM per_command_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE statement_trigger SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM statement_trigger WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM statement_trigger;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE statement_trigger SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE statement_trigger SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE statement_trigger SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE statement_trigger_main SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM statement_trigger_main WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM statement_trigger_main;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE statement_trigger_main SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE statement_trigger_main SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE statement_trigger_main SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM statement_trigger r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM statement_trigger_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE statement_trigger SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM statement_trigger WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM statement_trigger;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE statement_trigger SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE statement_trigger SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE statement_trigger SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE statement_trigger_f SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM statement_trigger_f WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM statement_trigger_f;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE statement_trigger_f SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE statement_trigger_f SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE statement_trigger_f SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM statement_trigger r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM statement_trigger_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE restrictive SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM restrictive WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM restrictive;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE restrictive SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE restrictive SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE restrictive SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE restrictive_main SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM restrictive_main WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM restrictive_main;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE restrictive_main SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE restrictive_main SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE restrictive_main SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM restrictive r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM restrictive_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE restrictive SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM restrictive WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM restrictive;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE restrictive SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE restrictive SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE restrictive SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE restrictive_f SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM restrictive_f WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM restrictive_f;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE restrictive_f SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE restrictive_f SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE restrictive_f SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM restrictive r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM restrictive_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE forced SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM forced WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM forced;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE forced SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE forced SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE forced SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE forced_main SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM forced_main WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM forced_main;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE forced_main SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE forced_main SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE forced_main SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE forced SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM forced WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM forced;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE forced SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE forced SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE forced SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE forced_f SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM forced_f WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM forced_f;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE forced_f SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE forced_f SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE forced_f SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE uniques SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM uniques WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM uniques;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE uniques SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE uniques SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE uniques SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE uniques_main SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM uniques_main WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM uniques_main;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE uniques_main SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE uniques_main SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE uniques_main SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM uniques r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM uniques_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE uniques SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM uniques WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM uniques;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE uniques SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE uniques SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE uniques SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE uniques_f SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM uniques_f WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM uniques_f;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE uniques_f SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE uniques_f SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE uniques_f SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM uniques r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM uniques_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE composite SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM composite WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM composite;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE composite SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE composite SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE composite SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE composite_main SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM composite_main WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM composite_main;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE composite_main SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE composite_main SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE composite_main SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM composite r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM composite_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE composite SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM composite WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM composite;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE composite SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE composite SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE composite SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
DO $$ BEGIN UPDATE composite_f SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END $$;
\echo -- 2
CREATE TEMP VIEW own_rows AS SELECT * FROM composite_f WHERE n >= 0;
\echo -- 3
UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 4
UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id;
\echo -- 5
CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM composite_f;
\echo -- 6
UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id;
\echo -- 7
PREPARE moved AS UPDATE composite_f SET id = id + 400, owner = current_user WHERE id = $1 RETURNING id, owner;
\echo -- 8
EXECUTE moved(6);
\echo -- 9
EXECUTE moved(57);
\echo -- 10
SET row_security = off;
\echo -- 11
UPDATE composite_f SET id = 778 WHERE id = 10 RETURNING id;
\echo -- 12
UPDATE composite_f SET id = 778 WHERE id = 59 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM composite r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM composite_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
UPDATE own_v SET id = id + 5000 WHERE id IN (6, 7) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_v SET id = 5100, owner = 'rb_kp_bob' WHERE id = 10 RETURNING id, owner;
\echo -- 3
UPDATE own_vi SET id = id + 630 WHERE id IN (8, 15) RETURNING id;
\echo -- 4
UPDATE own_vi SET id = 5300, owner = 'rb_kp_bob' WHERE id = 12 RETURNING id;
\echo -- 5
SELECT own_mv(14);
\echo -- 6
SELECT own_mv(13);
\echo -- 7
SELECT own_mvd(16);
\echo -- 8
SELECT own_mvd(58);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
UPDATE own_main_v SET id = id + 5000 WHERE id IN (6, 7) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_main_v SET id = 5100, owner = 'rb_kp_bob' WHERE id = 10 RETURNING id, owner;
\echo -- 3
UPDATE own_main_vi SET id = id + 630 WHERE id IN (8, 15) RETURNING id;
\echo -- 4
UPDATE own_main_vi SET id = 5300, owner = 'rb_kp_bob' WHERE id = 12 RETURNING id;
\echo -- 5
SELECT own_main_mv(14);
\echo -- 6
SELECT own_main_mv(13);
\echo -- 7
SELECT own_main_mvd(16);
\echo -- 8
SELECT own_main_mvd(58);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
UPDATE own_v SET id = id + 5000 WHERE id IN (6, 7) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_v SET id = 5100, owner = 'rb_kp_bob' WHERE id = 10 RETURNING id, owner;
\echo -- 3
UPDATE own_vi SET id = id + 630 WHERE id IN (8, 15) RETURNING id;
\echo -- 4
UPDATE own_vi SET id = 5300, owner = 'rb_kp_bob' WHERE id = 12 RETURNING id;
\echo -- 5
SELECT own_mv(14);
\echo -- 6
SELECT own_mv(13);
\echo -- 7
SELECT own_mvd(16);
\echo -- 8
SELECT own_mvd(58);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
UPDATE own_f_v SET id = id + 5000 WHERE id IN (6, 7) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_f_v SET id = 5100, owner = 'rb_kp_bob' WHERE id = 10 RETURNING id, owner;
\echo -- 3
UPDATE own_f_vi SET id = id + 630 WHERE id IN (8, 15) RETURNING id;
\echo -- 4
UPDATE own_f_vi SET id = 5300, owner = 'rb_kp_bob' WHERE id = 12 RETURNING id;
\echo -- 5
SELECT own_f_mv(14);
\echo -- 6
SELECT own_f_mv(13);
\echo -- 7
SELECT own_f_mvd(16);
\echo -- 8
SELECT own_f_mvd(58);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
\echo -- 1
PREPARE moved AS UPDATE own SET id = id + 860, owner = 'rb_kp_bob' WHERE id = $1 RETURNING id, owner;
\echo -- 2
EXECUTE moved(18);
\echo -- 3
SET ROLE rb_kp_bob;
\echo -- 4
EXECUTE moved(20);
\echo -- 5
EXECUTE moved(59);
\echo -- 6
SET ROLE :"boot";
\echo -- 7
EXECUTE moved(22);
\echo -- 8
SET ROLE rb_kp_bob;
\echo -- 9
EXECUTE moved(24);
\echo -- 10
EXECUTE moved(55);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE :"boot";
\echo -- 1
PREPARE moved AS UPDATE own_main SET id = id + 860, owner = 'rb_kp_bob' WHERE id = $1 RETURNING id, owner;
\echo -- 2
EXECUTE moved(18);
\echo -- 3
SET ROLE rb_kp_bob;
\echo -- 4
EXECUTE moved(20);
\echo -- 5
EXECUTE moved(59);
\echo -- 6
SET ROLE :"boot";
\echo -- 7
EXECUTE moved(22);
\echo -- 8
SET ROLE rb_kp_bob;
\echo -- 9
EXECUTE moved(24);
\echo -- 10
EXECUTE moved(55);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
\echo -- 1
PREPARE moved AS UPDATE own SET id = id + 860, owner = 'rb_kp_bob' WHERE id = $1 RETURNING id, owner;
\echo -- 2
EXECUTE moved(18);
\echo -- 3
SET ROLE rb_kp_bob;
\echo -- 4
EXECUTE moved(20);
\echo -- 5
EXECUTE moved(59);
\echo -- 6
SET ROLE :"boot";
\echo -- 7
EXECUTE moved(22);
\echo -- 8
SET ROLE rb_kp_bob;
\echo -- 9
EXECUTE moved(24);
\echo -- 10
EXECUTE moved(55);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE :"boot";
\echo -- 1
PREPARE moved AS UPDATE own_f SET id = id + 860, owner = 'rb_kp_bob' WHERE id = $1 RETURNING id, owner;
\echo -- 2
EXECUTE moved(18);
\echo -- 3
SET ROLE rb_kp_bob;
\echo -- 4
EXECUTE moved(20);
\echo -- 5
EXECUTE moved(59);
\echo -- 6
SET ROLE :"boot";
\echo -- 7
EXECUTE moved(22);
\echo -- 8
SET ROLE rb_kp_bob;
\echo -- 9
EXECUTE moved(24);
\echo -- 10
EXECUTE moved(55);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
\echo -- 1
UPDATE own SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE :"boot";
\echo -- 1
UPDATE own_main SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_main SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
\echo -- 1
UPDATE own SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE :"boot";
\echo -- 1
UPDATE own_f SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_f SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_bob;
\echo -- 1
UPDATE own_subquery_v SET id = id + 5000 WHERE id IN (6, 7) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_subquery_v SET id = 5100, owner = 'rb_kp_bob' WHERE id = 10 RETURNING id, owner;
\echo -- 3
UPDATE own_subquery_vi SET id = id + 630 WHERE id IN (8, 15) RETURNING id;
\echo -- 4
UPDATE own_subquery_vi SET id = 5300, owner = 'rb_kp_bob' WHERE id = 12 RETURNING id;
\echo -- 5
SELECT own_subquery_mv(14);
\echo -- 6
SELECT own_subquery_mv(13);
\echo -- 7
SELECT own_subquery_mvd(16);
\echo -- 8
SELECT own_subquery_mvd(58);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
UPDATE own_subquery_main_v SET id = id + 5000 WHERE id IN (6, 7) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_subquery_main_v SET id = 5100, owner = 'rb_kp_bob' WHERE id = 10 RETURNING id, owner;
\echo -- 3
UPDATE own_subquery_main_vi SET id = id + 630 WHERE id IN (8, 15) RETURNING id;
\echo -- 4
UPDATE own_subquery_main_vi SET id = 5300, owner = 'rb_kp_bob' WHERE id = 12 RETURNING id;
\echo -- 5
SELECT own_subquery_main_mv(14);
\echo -- 6
SELECT own_subquery_main_mv(13);
\echo -- 7
SELECT own_subquery_main_mvd(16);
\echo -- 8
SELECT own_subquery_main_mvd(58);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_bob;
\echo -- 1
UPDATE own_subquery_v SET id = id + 5000 WHERE id IN (6, 7) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_subquery_v SET id = 5100, owner = 'rb_kp_bob' WHERE id = 10 RETURNING id, owner;
\echo -- 3
UPDATE own_subquery_vi SET id = id + 630 WHERE id IN (8, 15) RETURNING id;
\echo -- 4
UPDATE own_subquery_vi SET id = 5300, owner = 'rb_kp_bob' WHERE id = 12 RETURNING id;
\echo -- 5
SELECT own_subquery_mv(14);
\echo -- 6
SELECT own_subquery_mv(13);
\echo -- 7
SELECT own_subquery_mvd(16);
\echo -- 8
SELECT own_subquery_mvd(58);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_bob;
\echo -- 1
UPDATE own_subquery_f_v SET id = id + 5000 WHERE id IN (6, 7) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_subquery_f_v SET id = 5100, owner = 'rb_kp_bob' WHERE id = 10 RETURNING id, owner;
\echo -- 3
UPDATE own_subquery_f_vi SET id = id + 630 WHERE id IN (8, 15) RETURNING id;
\echo -- 4
UPDATE own_subquery_f_vi SET id = 5300, owner = 'rb_kp_bob' WHERE id = 12 RETURNING id;
\echo -- 5
SELECT own_subquery_f_mv(14);
\echo -- 6
SELECT own_subquery_f_mv(13);
\echo -- 7
SELECT own_subquery_f_mvd(16);
\echo -- 8
SELECT own_subquery_f_mvd(58);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
\echo -- 1
PREPARE moved AS UPDATE own_subquery SET id = id + 860, owner = 'rb_kp_bob' WHERE id = $1 RETURNING id, owner;
\echo -- 2
EXECUTE moved(18);
\echo -- 3
SET ROLE rb_kp_bob;
\echo -- 4
EXECUTE moved(20);
\echo -- 5
EXECUTE moved(59);
\echo -- 6
SET ROLE :"boot";
\echo -- 7
EXECUTE moved(22);
\echo -- 8
SET ROLE rb_kp_bob;
\echo -- 9
EXECUTE moved(24);
\echo -- 10
EXECUTE moved(55);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE :"boot";
\echo -- 1
PREPARE moved AS UPDATE own_subquery_main SET id = id + 860, owner = 'rb_kp_bob' WHERE id = $1 RETURNING id, owner;
\echo -- 2
EXECUTE moved(18);
\echo -- 3
SET ROLE rb_kp_bob;
\echo -- 4
EXECUTE moved(20);
\echo -- 5
EXECUTE moved(59);
\echo -- 6
SET ROLE :"boot";
\echo -- 7
EXECUTE moved(22);
\echo -- 8
SET ROLE rb_kp_bob;
\echo -- 9
EXECUTE moved(24);
\echo -- 10
EXECUTE moved(55);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
\echo -- 1
PREPARE moved AS UPDATE own_subquery SET id = id + 860, owner = 'rb_kp_bob' WHERE id = $1 RETURNING id, owner;
\echo -- 2
EXECUTE moved(18);
\echo -- 3
SET ROLE rb_kp_bob;
\echo -- 4
EXECUTE moved(20);
\echo -- 5
EXECUTE moved(59);
\echo -- 6
SET ROLE :"boot";
\echo -- 7
EXECUTE moved(22);
\echo -- 8
SET ROLE rb_kp_bob;
\echo -- 9
EXECUTE moved(24);
\echo -- 10
EXECUTE moved(55);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE :"boot";
\echo -- 1
PREPARE moved AS UPDATE own_subquery_f SET id = id + 860, owner = 'rb_kp_bob' WHERE id = $1 RETURNING id, owner;
\echo -- 2
EXECUTE moved(18);
\echo -- 3
SET ROLE rb_kp_bob;
\echo -- 4
EXECUTE moved(20);
\echo -- 5
EXECUTE moved(59);
\echo -- 6
SET ROLE :"boot";
\echo -- 7
EXECUTE moved(22);
\echo -- 8
SET ROLE rb_kp_bob;
\echo -- 9
EXECUTE moved(24);
\echo -- 10
EXECUTE moved(55);
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
\echo -- 1
UPDATE own_subquery SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_subquery SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE :"boot";
\echo -- 1
UPDATE own_subquery_main SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_subquery_main SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
\echo -- 1
UPDATE own_subquery SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_subquery SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE :"boot";
\echo -- 1
UPDATE own_subquery_f SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE own_subquery_f SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM own_subquery_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
\echo -- 1
UPDATE forced SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE forced SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE :"boot";
\echo -- 1
UPDATE forced_main SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE forced_main SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
\echo -- 1
UPDATE forced SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE forced SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE :"boot";
\echo -- 1
UPDATE forced_f SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE forced_f SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced_f r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_kp_owner;
\echo -- 1
UPDATE forced SET id = id + 2500 WHERE id IN (12, 38) RETURNING id, owner;
\echo -- 2
UPDATE forced SET id = id + 2500 WHERE id IN (26, 36) RETURNING id, owner;
\echo -- 3
UPDATE forced SET id = id + 2600, n = 950 WHERE id = 14 RETURNING id, owner;
\echo -- 4
UPDATE forced SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_owner;
\echo -- 1
UPDATE forced_main SET id = id + 2500 WHERE id IN (12, 38) RETURNING id, owner;
\echo -- 2
UPDATE forced_main SET id = id + 2500 WHERE id IN (26, 36) RETURNING id, owner;
\echo -- 3
UPDATE forced_main SET id = id + 2600, n = 950 WHERE id = 14 RETURNING id, owner;
\echo -- 4
UPDATE forced_main SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced_main r;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_kp_owner;
\echo -- 1
UPDATE forced SET id = id + 2500 WHERE id IN (12, 38) RETURNING id, owner;
\echo -- 2
UPDATE forced SET id = id + 2500 WHERE id IN (26, 36) RETURNING id, owner;
\echo -- 3
UPDATE forced SET id = id + 2600, n = 950 WHERE id = 14 RETURNING id, owner;
\echo -- 4
UPDATE forced SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE seen;
\o
\c
SET ROLE rb_kp_owner;
\echo -- 1
UPDATE forced_f SET id = id + 2500 WHERE id IN (12, 38) RETURNING id, owner;
\echo -- 2
UPDATE forced_f SET id = id + 2500 WHERE id IN (26, 36) RETURNING id, owner;
\echo -- 3
UPDATE forced_f SET id = id + 2600, n = 950 WHERE id = 14 RETURNING id, owner;
\echo -- 4
UPDATE forced_f SET id = 500 / (id - 48) WHERE id = 48 RETURNING id;
\c
SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced r;
\c
SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM forced_f r;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_key_policies;
DROP OWNED BY rb_kp_bob, rb_kp_ann, rb_kp_owner;
DROP ROLE rb_kp_bob, rb_kp_ann, rb_kp_owner;
