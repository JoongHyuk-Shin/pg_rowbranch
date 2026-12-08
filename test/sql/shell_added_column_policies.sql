\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_added_policies;
DROP ROLE IF EXISTS rb_ap_bob;
CREATE DATABASE rb_added_policies;
CREATE ROLE rb_ap_bob;
\c rb_added_policies :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE allowed (v int);
INSERT INTO allowed SELECT generate_series(4, 899);
GRANT SELECT ON allowed TO rb_ap_bob;
CREATE FUNCTION five() RETURNS int LANGUAGE plpgsql VOLATILE AS 'BEGIN RETURN 5; END';
CREATE TYPE colour AS ENUM ('red', 'blue');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE enabled_again (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO enabled_again SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON enabled_again TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE enabled_again_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO enabled_again_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON enabled_again_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE enabled_again_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO enabled_again_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON enabled_again_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('enabled_again');
\o
\c
ALTER TABLE enabled_again ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE enabled_again_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE enabled_again_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE enabled_again ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE enabled_again_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE enabled_again_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON enabled_again USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON enabled_again_main USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON enabled_again_f USING (zebra > 3) WITH CHECK (zebra < 900);
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('enabled_again');
SELECT rowbranch.enable('enabled_again');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE gap_enabled_again (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO gap_enabled_again SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON gap_enabled_again TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE gap_enabled_again_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO gap_enabled_again_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON gap_enabled_again_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE gap_enabled_again_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO gap_enabled_again_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON gap_enabled_again_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('gap_enabled_again');
\o
\c
ALTER TABLE gap_enabled_again ADD COLUMN gone int;
\c
ALTER TABLE gap_enabled_again_main ADD COLUMN gone int;
\c
ALTER TABLE gap_enabled_again_f ADD COLUMN gone int;
\c
ALTER TABLE gap_enabled_again ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE gap_enabled_again_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE gap_enabled_again_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE gap_enabled_again DROP COLUMN gone;
\c
ALTER TABLE gap_enabled_again_main DROP COLUMN gone;
\c
ALTER TABLE gap_enabled_again_f DROP COLUMN gone;
\c
ALTER TABLE gap_enabled_again ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE gap_enabled_again_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE gap_enabled_again_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON gap_enabled_again USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON gap_enabled_again_main USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON gap_enabled_again_f USING (zebra > 3) WITH CHECK (zebra < 900);
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('gap_enabled_again');
SELECT rowbranch.enable('gap_enabled_again');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE added (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO added SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON added TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE added_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO added_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON added_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE added_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO added_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON added_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('added');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE after_gap (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO after_gap SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON after_gap TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE after_gap_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO after_gap_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON after_gap_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE after_gap_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO after_gap_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON after_gap_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('after_gap');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE after_drop (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO after_drop SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON after_drop TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE after_drop_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO after_drop_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON after_drop_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE after_drop_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO after_drop_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON after_drop_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('after_drop');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE volatile (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO volatile SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON volatile TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE volatile_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO volatile_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON volatile_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE volatile_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO volatile_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON volatile_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('volatile');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE with_subquery (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO with_subquery SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON with_subquery TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE with_subquery_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO with_subquery_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON with_subquery_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE with_subquery_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO with_subquery_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON with_subquery_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('with_subquery');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE restrictive (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO restrictive SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON restrictive TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE restrictive_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO restrictive_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON restrictive_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE restrictive_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO restrictive_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON restrictive_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('restrictive');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE retyped (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO retyped SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON retyped TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE retyped_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO retyped_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON retyped_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE retyped_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO retyped_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON retyped_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('retyped');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE renamed (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO renamed SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON renamed TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE renamed_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO renamed_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON renamed_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE renamed_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO renamed_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON renamed_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('renamed');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE generated (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO generated SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON generated TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE generated_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO generated_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON generated_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE generated_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO generated_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON generated_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('generated');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE per_command (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO per_command SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON per_command TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE per_command_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO per_command_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON per_command_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE per_command_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO per_command_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON per_command_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('per_command');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE bob_owned (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO bob_owned SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON bob_owned TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE bob_owned_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO bob_owned_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON bob_owned_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE bob_owned_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO bob_owned_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON bob_owned_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('bob_owned');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE virtual (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO virtual SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON virtual TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE virtual_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO virtual_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON virtual_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE virtual_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO virtual_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON virtual_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('virtual');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE altered (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO altered SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON altered TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE altered_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO altered_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON altered_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE altered_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO altered_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON altered_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('altered');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE column_grants (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO column_grants SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON column_grants TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE column_grants_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO column_grants_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON column_grants_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE column_grants_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO column_grants_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON column_grants_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('column_grants');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shifted (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO shifted SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON shifted TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shifted_main (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO shifted_main SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON shifted_main TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shifted_f (id int PRIMARY KEY, a int, b text, c int);
INSERT INTO shifted_f SELECT k, k, 'b' || k, k FROM generate_series(1, 30) k;
GRANT SELECT, INSERT, UPDATE, DELETE ON shifted_f TO rb_ap_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shifted');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
ALTER TABLE enabled_again ADD COLUMN yak text DEFAULT 'y';
\c
ALTER TABLE enabled_again_main ADD COLUMN yak text DEFAULT 'y';
\c
ALTER TABLE enabled_again_f ADD COLUMN yak text DEFAULT 'y';
\c
CREATE POLICY r ON enabled_again AS RESTRICTIVE FOR UPDATE USING (yak = 'y');
\c
CREATE POLICY r ON enabled_again_main AS RESTRICTIVE FOR UPDATE USING (yak = 'y');
\c
CREATE POLICY r ON enabled_again_f AS RESTRICTIVE FOR UPDATE USING (yak = 'y');
\c
ALTER TABLE added ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE added_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE added_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE added ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE added_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE added_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON added USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON added_main USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON added_f USING (zebra > 3) WITH CHECK (zebra < 900);
\c
ALTER TABLE after_gap ADD COLUMN gone int;
\c
ALTER TABLE after_gap_main ADD COLUMN gone int;
\c
ALTER TABLE after_gap_f ADD COLUMN gone int;
\c
ALTER TABLE after_gap ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE after_gap_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE after_gap_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE after_gap DROP COLUMN gone;
\c
ALTER TABLE after_gap_main DROP COLUMN gone;
\c
ALTER TABLE after_gap_f DROP COLUMN gone;
\c
ALTER TABLE after_gap ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE after_gap_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE after_gap_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON after_gap USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON after_gap_main USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON after_gap_f USING (zebra > 3) WITH CHECK (zebra < 900);
\c
ALTER TABLE after_drop DROP COLUMN a;
\c
ALTER TABLE after_drop_main DROP COLUMN a;
\c
ALTER TABLE after_drop_f DROP COLUMN a;
\c
ALTER TABLE after_drop ADD COLUMN a int DEFAULT 1;
\c
ALTER TABLE after_drop_main ADD COLUMN a int DEFAULT 1;
\c
ALTER TABLE after_drop_f ADD COLUMN a int DEFAULT 1;
\c
ALTER TABLE after_drop ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE after_drop_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE after_drop_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE after_drop ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE after_drop_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE after_drop_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON after_drop USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON after_drop_main USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON after_drop_f USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY r ON after_drop AS RESTRICTIVE USING (b IS DISTINCT FROM 'b29' AND a IS NOT NULL AND c IS DISTINCT FROM 24);
\c
CREATE POLICY r ON after_drop_main AS RESTRICTIVE USING (b IS DISTINCT FROM 'b29' AND a IS NOT NULL AND c IS DISTINCT FROM 24);
\c
CREATE POLICY r ON after_drop_f AS RESTRICTIVE USING (b IS DISTINCT FROM 'b29' AND a IS NOT NULL AND c IS DISTINCT FROM 24);
\c
ALTER TABLE volatile ADD COLUMN zebra int DEFAULT five();
\c
ALTER TABLE volatile_main ADD COLUMN zebra int DEFAULT five();
\c
ALTER TABLE volatile_f ADD COLUMN zebra int DEFAULT five();
\c
ALTER TABLE volatile ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE volatile_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE volatile_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON volatile USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON volatile_main USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON volatile_f USING (zebra > 3) WITH CHECK (zebra < 900);
\c
ALTER TABLE with_subquery ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE with_subquery_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE with_subquery_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE with_subquery ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE with_subquery_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE with_subquery_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON with_subquery USING (EXISTS (SELECT 1 FROM allowed WHERE v = zebra)) WITH CHECK (zebra IN (SELECT v FROM allowed));
\c
CREATE POLICY p ON with_subquery_main USING (EXISTS (SELECT 1 FROM allowed WHERE v = zebra)) WITH CHECK (zebra IN (SELECT v FROM allowed));
\c
CREATE POLICY p ON with_subquery_f USING (EXISTS (SELECT 1 FROM allowed WHERE v = zebra)) WITH CHECK (zebra IN (SELECT v FROM allowed));
\c
ALTER TABLE restrictive ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE restrictive_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE restrictive_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE restrictive ADD COLUMN yak text DEFAULT 'y';
\c
ALTER TABLE restrictive_main ADD COLUMN yak text DEFAULT 'y';
\c
ALTER TABLE restrictive_f ADD COLUMN yak text DEFAULT 'y';
\c
ALTER TABLE restrictive ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE restrictive_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE restrictive_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON restrictive USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON restrictive_main USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON restrictive_f USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY r ON restrictive AS RESTRICTIVE FOR UPDATE USING (yak = 'y' AND zebra < 800) WITH CHECK (yak <> 'n');
\c
CREATE POLICY r ON restrictive_main AS RESTRICTIVE FOR UPDATE USING (yak = 'y' AND zebra < 800) WITH CHECK (yak <> 'n');
\c
CREATE POLICY r ON restrictive_f AS RESTRICTIVE FOR UPDATE USING (yak = 'y' AND zebra < 800) WITH CHECK (yak <> 'n');
\c
CREATE POLICY d ON restrictive AS RESTRICTIVE FOR DELETE USING (yak = 'y' AND id <> 12);
\c
CREATE POLICY d ON restrictive_main AS RESTRICTIVE FOR DELETE USING (yak = 'y' AND id <> 12);
\c
CREATE POLICY d ON restrictive_f AS RESTRICTIVE FOR DELETE USING (yak = 'y' AND id <> 12);
\c
ALTER TABLE retyped ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE retyped_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE retyped_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE retyped ALTER COLUMN zebra TYPE bigint;
\c
ALTER TABLE retyped_main ALTER COLUMN zebra TYPE bigint;
\c
ALTER TABLE retyped_f ALTER COLUMN zebra TYPE bigint;
\c
ALTER TABLE retyped ALTER COLUMN c TYPE text;
\c
ALTER TABLE retyped_main ALTER COLUMN c TYPE text;
\c
ALTER TABLE retyped_f ALTER COLUMN c TYPE text;
\c
ALTER TABLE retyped ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE retyped_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE retyped_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON retyped USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON retyped_main USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON retyped_f USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY r ON retyped AS RESTRICTIVE USING (c <> 'no');
\c
CREATE POLICY r ON retyped_main AS RESTRICTIVE USING (c <> 'no');
\c
CREATE POLICY r ON retyped_f AS RESTRICTIVE USING (c <> 'no');
\c
ALTER TABLE renamed ADD COLUMN horse int DEFAULT 5;
\c
ALTER TABLE renamed_main ADD COLUMN horse int DEFAULT 5;
\c
ALTER TABLE renamed_f ADD COLUMN horse int DEFAULT 5;
\c
ALTER TABLE renamed ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE renamed_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE renamed_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON renamed USING (horse > 3) WITH CHECK (horse < 900);
\c
CREATE POLICY p ON renamed_main USING (horse > 3) WITH CHECK (horse < 900);
\c
CREATE POLICY p ON renamed_f USING (horse > 3) WITH CHECK (horse < 900);
\c
ALTER TABLE renamed RENAME COLUMN horse TO zebra;
\c
ALTER TABLE renamed_main RENAME COLUMN horse TO zebra;
\c
ALTER TABLE renamed_f RENAME COLUMN horse TO zebra;
\c
ALTER TABLE generated ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE generated_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE generated_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE generated ADD COLUMN twice int GENERATED ALWAYS AS (zebra * 2) STORED;
\c
ALTER TABLE generated_main ADD COLUMN twice int GENERATED ALWAYS AS (zebra * 2) STORED;
\c
ALTER TABLE generated_f ADD COLUMN twice int GENERATED ALWAYS AS (zebra * 2) STORED;
\c
ALTER TABLE generated ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE generated_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE generated_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON generated USING (twice > 6) WITH CHECK (twice < 1800);
\c
CREATE POLICY p ON generated_main USING (twice > 6) WITH CHECK (twice < 1800);
\c
CREATE POLICY p ON generated_f USING (twice > 6) WITH CHECK (twice < 1800);
\c
ALTER TABLE per_command ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE per_command_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE per_command_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE per_command ADD COLUMN mark colour NOT NULL DEFAULT 'red';
\c
ALTER TABLE per_command_main ADD COLUMN mark colour NOT NULL DEFAULT 'red';
\c
ALTER TABLE per_command_f ADD COLUMN mark colour NOT NULL DEFAULT 'red';
\c
ALTER TABLE per_command ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE per_command_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE per_command_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY s ON per_command FOR SELECT USING (zebra > 3);
\c
CREATE POLICY s ON per_command_main FOR SELECT USING (zebra > 3);
\c
CREATE POLICY s ON per_command_f FOR SELECT USING (zebra > 3);
\c
CREATE POLICY i ON per_command FOR INSERT WITH CHECK (zebra < 900 AND mark = 'red');
\c
CREATE POLICY i ON per_command_main FOR INSERT WITH CHECK (zebra < 900 AND mark = 'red');
\c
CREATE POLICY i ON per_command_f FOR INSERT WITH CHECK (zebra < 900 AND mark = 'red');
\c
CREATE POLICY u ON per_command FOR UPDATE USING (mark = 'red') WITH CHECK (zebra < 900);
\c
CREATE POLICY u ON per_command_main FOR UPDATE USING (mark = 'red') WITH CHECK (zebra < 900);
\c
CREATE POLICY u ON per_command_f FOR UPDATE USING (mark = 'red') WITH CHECK (zebra < 900);
\c
CREATE POLICY d ON per_command FOR DELETE USING (id <> 12 AND mark = 'red');
\c
CREATE POLICY d ON per_command_main FOR DELETE USING (id <> 12 AND mark = 'red');
\c
CREATE POLICY d ON per_command_f FOR DELETE USING (id <> 12 AND mark = 'red');
\c
ALTER TABLE bob_owned OWNER TO rb_ap_bob;
\c
ALTER TABLE bob_owned_main OWNER TO rb_ap_bob;
\c
ALTER TABLE bob_owned_f OWNER TO rb_ap_bob;
\c
ALTER TABLE bob_owned ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE bob_owned_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE bob_owned_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE bob_owned ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE bob_owned_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE bob_owned_f ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE bob_owned FORCE ROW LEVEL SECURITY;
\c
ALTER TABLE bob_owned_main FORCE ROW LEVEL SECURITY;
\c
ALTER TABLE bob_owned_f FORCE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON bob_owned USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON bob_owned_main USING (zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON bob_owned_f USING (zebra > 3) WITH CHECK (zebra < 900);
\c
ALTER TABLE shifted DROP COLUMN a;
\c
ALTER TABLE shifted_main DROP COLUMN a;
\c
ALTER TABLE shifted_f DROP COLUMN a;
\c
ALTER TABLE shifted ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE shifted_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE shifted_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE shifted ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE shifted_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE shifted_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON shifted USING (c > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON shifted_main USING (c > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON shifted_f USING (c > 3) WITH CHECK (zebra < 900);
\c
ALTER TABLE virtual ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE virtual_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE virtual_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE virtual ADD COLUMN twice int GENERATED ALWAYS AS (zebra * 2) VIRTUAL;
\c
ALTER TABLE virtual_main ADD COLUMN twice int GENERATED ALWAYS AS (zebra * 2) VIRTUAL;
\c
ALTER TABLE virtual_f ADD COLUMN twice int GENERATED ALWAYS AS (zebra * 2) VIRTUAL;
\c
ALTER TABLE virtual ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE virtual_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE virtual_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON virtual USING (twice > 6) WITH CHECK (twice < 1800);
\c
CREATE POLICY p ON virtual_main USING (twice > 6) WITH CHECK (twice < 1800);
\c
CREATE POLICY p ON virtual_f USING (twice > 6) WITH CHECK (twice < 1800);
\c
ALTER TABLE altered ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE altered_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE altered_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON altered USING (a > 3) WITH CHECK (a < 900);
\c
CREATE POLICY p ON altered_main USING (a > 3) WITH CHECK (a < 900);
\c
CREATE POLICY p ON altered_f USING (a > 3) WITH CHECK (a < 900);
\c
ALTER TABLE altered ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE altered_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE altered_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE altered ADD COLUMN yak text DEFAULT 'y';
\c
ALTER TABLE altered_main ADD COLUMN yak text DEFAULT 'y';
\c
ALTER TABLE altered_f ADD COLUMN yak text DEFAULT 'y';
\c
CREATE POLICY r ON altered AS RESTRICTIVE USING (yak = 'n');
\c
CREATE POLICY r ON altered_main AS RESTRICTIVE USING (yak = 'n');
\c
CREATE POLICY r ON altered_f AS RESTRICTIVE USING (yak = 'n');
\c
ALTER POLICY p ON altered USING (zebra > 3) WITH CHECK (zebra < 900);
\c
ALTER POLICY p ON altered_main USING (zebra > 3) WITH CHECK (zebra < 900);
\c
ALTER POLICY p ON altered_f USING (zebra > 3) WITH CHECK (zebra < 900);
\c
ALTER TABLE altered DROP COLUMN yak;
\c
ALTER TABLE altered_main DROP COLUMN yak;
\c
ALTER TABLE altered_f DROP COLUMN yak;
\c
ALTER TABLE altered DROP COLUMN yak CASCADE;
\c
ALTER TABLE altered_main DROP COLUMN yak CASCADE;
\c
ALTER TABLE altered_f DROP COLUMN yak CASCADE;
\c
ALTER TABLE column_grants ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE column_grants_main ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE column_grants_f ADD COLUMN zebra int DEFAULT 5;
\c
ALTER TABLE column_grants ADD COLUMN hidden int DEFAULT 5;
\c
ALTER TABLE column_grants_main ADD COLUMN hidden int DEFAULT 5;
\c
ALTER TABLE column_grants_f ADD COLUMN hidden int DEFAULT 5;
\c
ALTER TABLE column_grants ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE column_grants_main ENABLE ROW LEVEL SECURITY;
\c
ALTER TABLE column_grants_f ENABLE ROW LEVEL SECURITY;
\c
CREATE POLICY p ON column_grants USING (hidden > 3 AND zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON column_grants_main USING (hidden > 3 AND zebra > 3) WITH CHECK (zebra < 900);
\c
CREATE POLICY p ON column_grants_f USING (hidden > 3 AND zebra > 3) WITH CHECK (zebra < 900);
\c
REVOKE SELECT, INSERT, UPDATE ON column_grants FROM rb_ap_bob;
\c
REVOKE SELECT, INSERT, UPDATE ON column_grants_main FROM rb_ap_bob;
\c
REVOKE SELECT, INSERT, UPDATE ON column_grants_f FROM rb_ap_bob;
\c
GRANT SELECT (id, a, b, c, zebra), INSERT (id, a, b, c, zebra), UPDATE (id, a, b, c, zebra) ON column_grants TO rb_ap_bob;
\c
GRANT SELECT (id, a, b, c, zebra), INSERT (id, a, b, c, zebra), UPDATE (id, a, b, c, zebra) ON column_grants_main TO rb_ap_bob;
\c
GRANT SELECT (id, a, b, c, zebra), INSERT (id, a, b, c, zebra), UPDATE (id, a, b, c, zebra) ON column_grants_f TO rb_ap_bob;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE enabled_again SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE enabled_again SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE enabled_again SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE enabled_again SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE enabled_again SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE enabled_again SET c = t2.id FROM enabled_again t2 WHERE t2.id = enabled_again.id + 1 AND enabled_again.id = 9 AND t2.zebra > 3 RETURNING enabled_again.id, enabled_again.c, t2.zebra;
\echo -- 7
UPDATE enabled_again x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE enabled_again SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE enabled_again SET b = (SELECT max(b) FROM enabled_again WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE enabled_again SET b = 'sub' WHERE id IN (SELECT id FROM enabled_again WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM enabled_again WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM enabled_again WHERE id = 13;
\echo -- 13
DELETE FROM enabled_again USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM enabled_again WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE enabled_again SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO enabled_again (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO enabled_again (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO enabled_again (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO enabled_again (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO enabled_again (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO enabled_again (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = enabled_again.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO enabled_again x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO enabled_again x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO enabled_again x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO enabled_again x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM enabled_again WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM enabled_again WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM enabled_again WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE enabled_again SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM enabled_again;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE enabled_again_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE enabled_again_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE enabled_again_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE enabled_again_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE enabled_again_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE enabled_again_main SET c = t2.id FROM enabled_again_main t2 WHERE t2.id = enabled_again_main.id + 1 AND enabled_again_main.id = 9 AND t2.zebra > 3 RETURNING enabled_again_main.id, enabled_again_main.c, t2.zebra;
\echo -- 7
UPDATE enabled_again_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE enabled_again_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE enabled_again_main SET b = (SELECT max(b) FROM enabled_again_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE enabled_again_main SET b = 'sub' WHERE id IN (SELECT id FROM enabled_again_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM enabled_again_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM enabled_again_main WHERE id = 13;
\echo -- 13
DELETE FROM enabled_again_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM enabled_again_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE enabled_again_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO enabled_again_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO enabled_again_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO enabled_again_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO enabled_again_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO enabled_again_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO enabled_again_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = enabled_again_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO enabled_again_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO enabled_again_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO enabled_again_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO enabled_again_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM enabled_again_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM enabled_again_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM enabled_again_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE enabled_again_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM enabled_again_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM enabled_again r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM enabled_again_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE enabled_again SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE enabled_again SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE enabled_again SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE enabled_again SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE enabled_again SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE enabled_again SET c = t2.id FROM enabled_again t2 WHERE t2.id = enabled_again.id + 1 AND enabled_again.id = 9 AND t2.zebra > 3 RETURNING enabled_again.id, enabled_again.c, t2.zebra;
\echo -- 7
UPDATE enabled_again x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE enabled_again SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE enabled_again SET b = (SELECT max(b) FROM enabled_again WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE enabled_again SET b = 'sub' WHERE id IN (SELECT id FROM enabled_again WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM enabled_again WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM enabled_again WHERE id = 13;
\echo -- 13
DELETE FROM enabled_again USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM enabled_again WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE enabled_again SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO enabled_again (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO enabled_again (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO enabled_again (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO enabled_again (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO enabled_again (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO enabled_again (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = enabled_again.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO enabled_again x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO enabled_again x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO enabled_again x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO enabled_again x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM enabled_again WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM enabled_again WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM enabled_again WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE enabled_again SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM enabled_again;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE enabled_again_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE enabled_again_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE enabled_again_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE enabled_again_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE enabled_again_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE enabled_again_f SET c = t2.id FROM enabled_again_f t2 WHERE t2.id = enabled_again_f.id + 1 AND enabled_again_f.id = 9 AND t2.zebra > 3 RETURNING enabled_again_f.id, enabled_again_f.c, t2.zebra;
\echo -- 7
UPDATE enabled_again_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE enabled_again_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE enabled_again_f SET b = (SELECT max(b) FROM enabled_again_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE enabled_again_f SET b = 'sub' WHERE id IN (SELECT id FROM enabled_again_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM enabled_again_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM enabled_again_f WHERE id = 13;
\echo -- 13
DELETE FROM enabled_again_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM enabled_again_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE enabled_again_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO enabled_again_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO enabled_again_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO enabled_again_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO enabled_again_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO enabled_again_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO enabled_again_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = enabled_again_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO enabled_again_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO enabled_again_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO enabled_again_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO enabled_again_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM enabled_again_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM enabled_again_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM enabled_again_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE enabled_again_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM enabled_again_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM enabled_again r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM enabled_again_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE gap_enabled_again SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE gap_enabled_again SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE gap_enabled_again SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE gap_enabled_again SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE gap_enabled_again SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE gap_enabled_again SET c = t2.id FROM gap_enabled_again t2 WHERE t2.id = gap_enabled_again.id + 1 AND gap_enabled_again.id = 9 AND t2.zebra > 3 RETURNING gap_enabled_again.id, gap_enabled_again.c, t2.zebra;
\echo -- 7
UPDATE gap_enabled_again x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE gap_enabled_again SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE gap_enabled_again SET b = (SELECT max(b) FROM gap_enabled_again WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE gap_enabled_again SET b = 'sub' WHERE id IN (SELECT id FROM gap_enabled_again WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM gap_enabled_again WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM gap_enabled_again WHERE id = 13;
\echo -- 13
DELETE FROM gap_enabled_again USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM gap_enabled_again WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE gap_enabled_again SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO gap_enabled_again (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO gap_enabled_again (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO gap_enabled_again (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO gap_enabled_again (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO gap_enabled_again (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO gap_enabled_again (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = gap_enabled_again.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO gap_enabled_again x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO gap_enabled_again x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO gap_enabled_again x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO gap_enabled_again x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM gap_enabled_again WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM gap_enabled_again WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM gap_enabled_again WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE gap_enabled_again SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM gap_enabled_again;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE gap_enabled_again_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE gap_enabled_again_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE gap_enabled_again_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE gap_enabled_again_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE gap_enabled_again_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE gap_enabled_again_main SET c = t2.id FROM gap_enabled_again_main t2 WHERE t2.id = gap_enabled_again_main.id + 1 AND gap_enabled_again_main.id = 9 AND t2.zebra > 3 RETURNING gap_enabled_again_main.id, gap_enabled_again_main.c, t2.zebra;
\echo -- 7
UPDATE gap_enabled_again_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE gap_enabled_again_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE gap_enabled_again_main SET b = (SELECT max(b) FROM gap_enabled_again_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE gap_enabled_again_main SET b = 'sub' WHERE id IN (SELECT id FROM gap_enabled_again_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM gap_enabled_again_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM gap_enabled_again_main WHERE id = 13;
\echo -- 13
DELETE FROM gap_enabled_again_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM gap_enabled_again_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE gap_enabled_again_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO gap_enabled_again_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO gap_enabled_again_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO gap_enabled_again_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO gap_enabled_again_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO gap_enabled_again_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO gap_enabled_again_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = gap_enabled_again_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO gap_enabled_again_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO gap_enabled_again_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO gap_enabled_again_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO gap_enabled_again_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM gap_enabled_again_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM gap_enabled_again_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM gap_enabled_again_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE gap_enabled_again_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM gap_enabled_again_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM gap_enabled_again r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM gap_enabled_again_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE gap_enabled_again SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE gap_enabled_again SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE gap_enabled_again SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE gap_enabled_again SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE gap_enabled_again SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE gap_enabled_again SET c = t2.id FROM gap_enabled_again t2 WHERE t2.id = gap_enabled_again.id + 1 AND gap_enabled_again.id = 9 AND t2.zebra > 3 RETURNING gap_enabled_again.id, gap_enabled_again.c, t2.zebra;
\echo -- 7
UPDATE gap_enabled_again x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE gap_enabled_again SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE gap_enabled_again SET b = (SELECT max(b) FROM gap_enabled_again WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE gap_enabled_again SET b = 'sub' WHERE id IN (SELECT id FROM gap_enabled_again WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM gap_enabled_again WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM gap_enabled_again WHERE id = 13;
\echo -- 13
DELETE FROM gap_enabled_again USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM gap_enabled_again WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE gap_enabled_again SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO gap_enabled_again (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO gap_enabled_again (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO gap_enabled_again (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO gap_enabled_again (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO gap_enabled_again (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO gap_enabled_again (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = gap_enabled_again.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO gap_enabled_again x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO gap_enabled_again x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO gap_enabled_again x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO gap_enabled_again x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM gap_enabled_again WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM gap_enabled_again WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM gap_enabled_again WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE gap_enabled_again SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM gap_enabled_again;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE gap_enabled_again_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE gap_enabled_again_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE gap_enabled_again_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE gap_enabled_again_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE gap_enabled_again_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE gap_enabled_again_f SET c = t2.id FROM gap_enabled_again_f t2 WHERE t2.id = gap_enabled_again_f.id + 1 AND gap_enabled_again_f.id = 9 AND t2.zebra > 3 RETURNING gap_enabled_again_f.id, gap_enabled_again_f.c, t2.zebra;
\echo -- 7
UPDATE gap_enabled_again_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE gap_enabled_again_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE gap_enabled_again_f SET b = (SELECT max(b) FROM gap_enabled_again_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE gap_enabled_again_f SET b = 'sub' WHERE id IN (SELECT id FROM gap_enabled_again_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM gap_enabled_again_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM gap_enabled_again_f WHERE id = 13;
\echo -- 13
DELETE FROM gap_enabled_again_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM gap_enabled_again_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE gap_enabled_again_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO gap_enabled_again_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO gap_enabled_again_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO gap_enabled_again_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO gap_enabled_again_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO gap_enabled_again_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO gap_enabled_again_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = gap_enabled_again_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO gap_enabled_again_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO gap_enabled_again_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO gap_enabled_again_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO gap_enabled_again_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM gap_enabled_again_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM gap_enabled_again_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM gap_enabled_again_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE gap_enabled_again_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM gap_enabled_again_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM gap_enabled_again r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM gap_enabled_again_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE added SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE added SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE added SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE added SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE added SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE added SET c = t2.id FROM added t2 WHERE t2.id = added.id + 1 AND added.id = 9 AND t2.zebra > 3 RETURNING added.id, added.c, t2.zebra;
\echo -- 7
UPDATE added x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE added SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE added SET b = (SELECT max(b) FROM added WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE added SET b = 'sub' WHERE id IN (SELECT id FROM added WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM added WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM added WHERE id = 13;
\echo -- 13
DELETE FROM added USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM added WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE added SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO added (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO added (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO added (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO added (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO added (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO added (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = added.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO added x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO added x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO added x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO added x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM added WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM added WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM added WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE added SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM added;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE added_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE added_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE added_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE added_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE added_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE added_main SET c = t2.id FROM added_main t2 WHERE t2.id = added_main.id + 1 AND added_main.id = 9 AND t2.zebra > 3 RETURNING added_main.id, added_main.c, t2.zebra;
\echo -- 7
UPDATE added_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE added_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE added_main SET b = (SELECT max(b) FROM added_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE added_main SET b = 'sub' WHERE id IN (SELECT id FROM added_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM added_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM added_main WHERE id = 13;
\echo -- 13
DELETE FROM added_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM added_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE added_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO added_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO added_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO added_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO added_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO added_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO added_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = added_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO added_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO added_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO added_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO added_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM added_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM added_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM added_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE added_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM added_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM added r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM added_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE added SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE added SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE added SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE added SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE added SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE added SET c = t2.id FROM added t2 WHERE t2.id = added.id + 1 AND added.id = 9 AND t2.zebra > 3 RETURNING added.id, added.c, t2.zebra;
\echo -- 7
UPDATE added x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE added SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE added SET b = (SELECT max(b) FROM added WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE added SET b = 'sub' WHERE id IN (SELECT id FROM added WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM added WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM added WHERE id = 13;
\echo -- 13
DELETE FROM added USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM added WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE added SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO added (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO added (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO added (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO added (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO added (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO added (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = added.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO added x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO added x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO added x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO added x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM added WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM added WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM added WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE added SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM added;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE added_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE added_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE added_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE added_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE added_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE added_f SET c = t2.id FROM added_f t2 WHERE t2.id = added_f.id + 1 AND added_f.id = 9 AND t2.zebra > 3 RETURNING added_f.id, added_f.c, t2.zebra;
\echo -- 7
UPDATE added_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE added_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE added_f SET b = (SELECT max(b) FROM added_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE added_f SET b = 'sub' WHERE id IN (SELECT id FROM added_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM added_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM added_f WHERE id = 13;
\echo -- 13
DELETE FROM added_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM added_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE added_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO added_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO added_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO added_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO added_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO added_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO added_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = added_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO added_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO added_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO added_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO added_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM added_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM added_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM added_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE added_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM added_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM added r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM added_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_gap SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE after_gap SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE after_gap SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE after_gap SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE after_gap SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE after_gap SET c = t2.id FROM after_gap t2 WHERE t2.id = after_gap.id + 1 AND after_gap.id = 9 AND t2.zebra > 3 RETURNING after_gap.id, after_gap.c, t2.zebra;
\echo -- 7
UPDATE after_gap x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE after_gap SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE after_gap SET b = (SELECT max(b) FROM after_gap WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE after_gap SET b = 'sub' WHERE id IN (SELECT id FROM after_gap WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM after_gap WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM after_gap WHERE id = 13;
\echo -- 13
DELETE FROM after_gap USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM after_gap WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE after_gap SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO after_gap (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO after_gap (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO after_gap (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO after_gap (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO after_gap (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO after_gap (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = after_gap.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO after_gap x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO after_gap x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO after_gap x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO after_gap x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM after_gap WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM after_gap WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM after_gap WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE after_gap SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM after_gap;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_gap_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE after_gap_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE after_gap_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE after_gap_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE after_gap_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE after_gap_main SET c = t2.id FROM after_gap_main t2 WHERE t2.id = after_gap_main.id + 1 AND after_gap_main.id = 9 AND t2.zebra > 3 RETURNING after_gap_main.id, after_gap_main.c, t2.zebra;
\echo -- 7
UPDATE after_gap_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE after_gap_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE after_gap_main SET b = (SELECT max(b) FROM after_gap_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE after_gap_main SET b = 'sub' WHERE id IN (SELECT id FROM after_gap_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM after_gap_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM after_gap_main WHERE id = 13;
\echo -- 13
DELETE FROM after_gap_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM after_gap_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE after_gap_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO after_gap_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO after_gap_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO after_gap_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO after_gap_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO after_gap_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO after_gap_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = after_gap_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO after_gap_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO after_gap_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO after_gap_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO after_gap_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM after_gap_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM after_gap_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM after_gap_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE after_gap_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM after_gap_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_gap r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_gap_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_gap SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE after_gap SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE after_gap SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE after_gap SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE after_gap SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE after_gap SET c = t2.id FROM after_gap t2 WHERE t2.id = after_gap.id + 1 AND after_gap.id = 9 AND t2.zebra > 3 RETURNING after_gap.id, after_gap.c, t2.zebra;
\echo -- 7
UPDATE after_gap x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE after_gap SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE after_gap SET b = (SELECT max(b) FROM after_gap WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE after_gap SET b = 'sub' WHERE id IN (SELECT id FROM after_gap WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM after_gap WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM after_gap WHERE id = 13;
\echo -- 13
DELETE FROM after_gap USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM after_gap WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE after_gap SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO after_gap (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO after_gap (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO after_gap (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO after_gap (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO after_gap (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO after_gap (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = after_gap.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO after_gap x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO after_gap x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO after_gap x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO after_gap x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM after_gap WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM after_gap WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM after_gap WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE after_gap SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM after_gap;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_gap_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE after_gap_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE after_gap_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE after_gap_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE after_gap_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE after_gap_f SET c = t2.id FROM after_gap_f t2 WHERE t2.id = after_gap_f.id + 1 AND after_gap_f.id = 9 AND t2.zebra > 3 RETURNING after_gap_f.id, after_gap_f.c, t2.zebra;
\echo -- 7
UPDATE after_gap_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE after_gap_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE after_gap_f SET b = (SELECT max(b) FROM after_gap_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE after_gap_f SET b = 'sub' WHERE id IN (SELECT id FROM after_gap_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM after_gap_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM after_gap_f WHERE id = 13;
\echo -- 13
DELETE FROM after_gap_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM after_gap_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE after_gap_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO after_gap_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO after_gap_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO after_gap_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO after_gap_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO after_gap_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO after_gap_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = after_gap_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO after_gap_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO after_gap_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO after_gap_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO after_gap_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM after_gap_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM after_gap_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM after_gap_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE after_gap_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM after_gap_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_gap r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_gap_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_drop SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE after_drop SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE after_drop SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE after_drop SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE after_drop SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE after_drop SET c = t2.id FROM after_drop t2 WHERE t2.id = after_drop.id + 1 AND after_drop.id = 9 AND t2.zebra > 3 RETURNING after_drop.id, after_drop.c, t2.zebra;
\echo -- 7
UPDATE after_drop x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE after_drop SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE after_drop SET b = (SELECT max(b) FROM after_drop WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE after_drop SET b = 'sub' WHERE id IN (SELECT id FROM after_drop WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM after_drop WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM after_drop WHERE id = 13;
\echo -- 13
DELETE FROM after_drop USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM after_drop WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE after_drop SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO after_drop (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO after_drop (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO after_drop (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO after_drop (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO after_drop (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO after_drop (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = after_drop.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO after_drop x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO after_drop x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO after_drop x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO after_drop x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM after_drop WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM after_drop WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM after_drop WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE after_drop SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM after_drop;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_drop_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE after_drop_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE after_drop_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE after_drop_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE after_drop_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE after_drop_main SET c = t2.id FROM after_drop_main t2 WHERE t2.id = after_drop_main.id + 1 AND after_drop_main.id = 9 AND t2.zebra > 3 RETURNING after_drop_main.id, after_drop_main.c, t2.zebra;
\echo -- 7
UPDATE after_drop_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE after_drop_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE after_drop_main SET b = (SELECT max(b) FROM after_drop_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE after_drop_main SET b = 'sub' WHERE id IN (SELECT id FROM after_drop_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM after_drop_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM after_drop_main WHERE id = 13;
\echo -- 13
DELETE FROM after_drop_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM after_drop_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE after_drop_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO after_drop_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO after_drop_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO after_drop_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO after_drop_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO after_drop_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO after_drop_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = after_drop_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO after_drop_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO after_drop_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO after_drop_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO after_drop_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM after_drop_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM after_drop_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM after_drop_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE after_drop_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM after_drop_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_drop r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_drop_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_drop SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE after_drop SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE after_drop SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE after_drop SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE after_drop SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE after_drop SET c = t2.id FROM after_drop t2 WHERE t2.id = after_drop.id + 1 AND after_drop.id = 9 AND t2.zebra > 3 RETURNING after_drop.id, after_drop.c, t2.zebra;
\echo -- 7
UPDATE after_drop x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE after_drop SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE after_drop SET b = (SELECT max(b) FROM after_drop WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE after_drop SET b = 'sub' WHERE id IN (SELECT id FROM after_drop WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM after_drop WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM after_drop WHERE id = 13;
\echo -- 13
DELETE FROM after_drop USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM after_drop WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE after_drop SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO after_drop (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO after_drop (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO after_drop (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO after_drop (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO after_drop (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO after_drop (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = after_drop.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO after_drop x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO after_drop x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO after_drop x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO after_drop x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM after_drop WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM after_drop WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM after_drop WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE after_drop SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM after_drop;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_drop_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE after_drop_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE after_drop_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE after_drop_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE after_drop_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE after_drop_f SET c = t2.id FROM after_drop_f t2 WHERE t2.id = after_drop_f.id + 1 AND after_drop_f.id = 9 AND t2.zebra > 3 RETURNING after_drop_f.id, after_drop_f.c, t2.zebra;
\echo -- 7
UPDATE after_drop_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE after_drop_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE after_drop_f SET b = (SELECT max(b) FROM after_drop_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE after_drop_f SET b = 'sub' WHERE id IN (SELECT id FROM after_drop_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM after_drop_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM after_drop_f WHERE id = 13;
\echo -- 13
DELETE FROM after_drop_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM after_drop_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE after_drop_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO after_drop_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO after_drop_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO after_drop_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO after_drop_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO after_drop_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO after_drop_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = after_drop_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO after_drop_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO after_drop_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO after_drop_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO after_drop_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM after_drop_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM after_drop_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM after_drop_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE after_drop_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM after_drop_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_drop r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_drop_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE volatile SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE volatile SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE volatile SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE volatile SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE volatile SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE volatile SET c = t2.id FROM volatile t2 WHERE t2.id = volatile.id + 1 AND volatile.id = 9 AND t2.zebra > 3 RETURNING volatile.id, volatile.c, t2.zebra;
\echo -- 7
UPDATE volatile x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE volatile SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE volatile SET b = (SELECT max(b) FROM volatile WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE volatile SET b = 'sub' WHERE id IN (SELECT id FROM volatile WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM volatile WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM volatile WHERE id = 13;
\echo -- 13
DELETE FROM volatile USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM volatile WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE volatile SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO volatile (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO volatile (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO volatile (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO volatile (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO volatile (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO volatile (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = volatile.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO volatile x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO volatile x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO volatile x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO volatile x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM volatile WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM volatile WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM volatile WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE volatile SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM volatile;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE volatile_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE volatile_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE volatile_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE volatile_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE volatile_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE volatile_main SET c = t2.id FROM volatile_main t2 WHERE t2.id = volatile_main.id + 1 AND volatile_main.id = 9 AND t2.zebra > 3 RETURNING volatile_main.id, volatile_main.c, t2.zebra;
\echo -- 7
UPDATE volatile_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE volatile_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE volatile_main SET b = (SELECT max(b) FROM volatile_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE volatile_main SET b = 'sub' WHERE id IN (SELECT id FROM volatile_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM volatile_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM volatile_main WHERE id = 13;
\echo -- 13
DELETE FROM volatile_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM volatile_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE volatile_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO volatile_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO volatile_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO volatile_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO volatile_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO volatile_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO volatile_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = volatile_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO volatile_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO volatile_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO volatile_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO volatile_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM volatile_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM volatile_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM volatile_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE volatile_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM volatile_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM volatile r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM volatile_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE volatile SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE volatile SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE volatile SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE volatile SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE volatile SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE volatile SET c = t2.id FROM volatile t2 WHERE t2.id = volatile.id + 1 AND volatile.id = 9 AND t2.zebra > 3 RETURNING volatile.id, volatile.c, t2.zebra;
\echo -- 7
UPDATE volatile x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE volatile SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE volatile SET b = (SELECT max(b) FROM volatile WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE volatile SET b = 'sub' WHERE id IN (SELECT id FROM volatile WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM volatile WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM volatile WHERE id = 13;
\echo -- 13
DELETE FROM volatile USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM volatile WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE volatile SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO volatile (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO volatile (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO volatile (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO volatile (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO volatile (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO volatile (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = volatile.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO volatile x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO volatile x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO volatile x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO volatile x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM volatile WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM volatile WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM volatile WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE volatile SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM volatile;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE volatile_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE volatile_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE volatile_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE volatile_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE volatile_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE volatile_f SET c = t2.id FROM volatile_f t2 WHERE t2.id = volatile_f.id + 1 AND volatile_f.id = 9 AND t2.zebra > 3 RETURNING volatile_f.id, volatile_f.c, t2.zebra;
\echo -- 7
UPDATE volatile_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE volatile_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE volatile_f SET b = (SELECT max(b) FROM volatile_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE volatile_f SET b = 'sub' WHERE id IN (SELECT id FROM volatile_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM volatile_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM volatile_f WHERE id = 13;
\echo -- 13
DELETE FROM volatile_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM volatile_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE volatile_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO volatile_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO volatile_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO volatile_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO volatile_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO volatile_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO volatile_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = volatile_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO volatile_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO volatile_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO volatile_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO volatile_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM volatile_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM volatile_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM volatile_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE volatile_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM volatile_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM volatile r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM volatile_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE with_subquery SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE with_subquery SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE with_subquery SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE with_subquery SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE with_subquery SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE with_subquery SET c = t2.id FROM with_subquery t2 WHERE t2.id = with_subquery.id + 1 AND with_subquery.id = 9 AND t2.zebra > 3 RETURNING with_subquery.id, with_subquery.c, t2.zebra;
\echo -- 7
UPDATE with_subquery x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE with_subquery SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE with_subquery SET b = (SELECT max(b) FROM with_subquery WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE with_subquery SET b = 'sub' WHERE id IN (SELECT id FROM with_subquery WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM with_subquery WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM with_subquery WHERE id = 13;
\echo -- 13
DELETE FROM with_subquery USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM with_subquery WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE with_subquery SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO with_subquery (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO with_subquery (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO with_subquery (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO with_subquery (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO with_subquery (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO with_subquery (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = with_subquery.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO with_subquery x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO with_subquery x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO with_subquery x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO with_subquery x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM with_subquery WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM with_subquery WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM with_subquery WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE with_subquery SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM with_subquery;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE with_subquery_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE with_subquery_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE with_subquery_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE with_subquery_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE with_subquery_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE with_subquery_main SET c = t2.id FROM with_subquery_main t2 WHERE t2.id = with_subquery_main.id + 1 AND with_subquery_main.id = 9 AND t2.zebra > 3 RETURNING with_subquery_main.id, with_subquery_main.c, t2.zebra;
\echo -- 7
UPDATE with_subquery_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE with_subquery_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE with_subquery_main SET b = (SELECT max(b) FROM with_subquery_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE with_subquery_main SET b = 'sub' WHERE id IN (SELECT id FROM with_subquery_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM with_subquery_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM with_subquery_main WHERE id = 13;
\echo -- 13
DELETE FROM with_subquery_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM with_subquery_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE with_subquery_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO with_subquery_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO with_subquery_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO with_subquery_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO with_subquery_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO with_subquery_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO with_subquery_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = with_subquery_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO with_subquery_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO with_subquery_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO with_subquery_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO with_subquery_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM with_subquery_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM with_subquery_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM with_subquery_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE with_subquery_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM with_subquery_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM with_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM with_subquery_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE with_subquery SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE with_subquery SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE with_subquery SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE with_subquery SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE with_subquery SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE with_subquery SET c = t2.id FROM with_subquery t2 WHERE t2.id = with_subquery.id + 1 AND with_subquery.id = 9 AND t2.zebra > 3 RETURNING with_subquery.id, with_subquery.c, t2.zebra;
\echo -- 7
UPDATE with_subquery x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE with_subquery SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE with_subquery SET b = (SELECT max(b) FROM with_subquery WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE with_subquery SET b = 'sub' WHERE id IN (SELECT id FROM with_subquery WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM with_subquery WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM with_subquery WHERE id = 13;
\echo -- 13
DELETE FROM with_subquery USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM with_subquery WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE with_subquery SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO with_subquery (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO with_subquery (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO with_subquery (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO with_subquery (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO with_subquery (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO with_subquery (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = with_subquery.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO with_subquery x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO with_subquery x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO with_subquery x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO with_subquery x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM with_subquery WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM with_subquery WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM with_subquery WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE with_subquery SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM with_subquery;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE with_subquery_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE with_subquery_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE with_subquery_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE with_subquery_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE with_subquery_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE with_subquery_f SET c = t2.id FROM with_subquery_f t2 WHERE t2.id = with_subquery_f.id + 1 AND with_subquery_f.id = 9 AND t2.zebra > 3 RETURNING with_subquery_f.id, with_subquery_f.c, t2.zebra;
\echo -- 7
UPDATE with_subquery_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE with_subquery_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE with_subquery_f SET b = (SELECT max(b) FROM with_subquery_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE with_subquery_f SET b = 'sub' WHERE id IN (SELECT id FROM with_subquery_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM with_subquery_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM with_subquery_f WHERE id = 13;
\echo -- 13
DELETE FROM with_subquery_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM with_subquery_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE with_subquery_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO with_subquery_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO with_subquery_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO with_subquery_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO with_subquery_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO with_subquery_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO with_subquery_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = with_subquery_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO with_subquery_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO with_subquery_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO with_subquery_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO with_subquery_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM with_subquery_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM with_subquery_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM with_subquery_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE with_subquery_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM with_subquery_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM with_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM with_subquery_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE restrictive SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE restrictive SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE restrictive SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE restrictive SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE restrictive SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE restrictive SET c = t2.id FROM restrictive t2 WHERE t2.id = restrictive.id + 1 AND restrictive.id = 9 AND t2.zebra > 3 RETURNING restrictive.id, restrictive.c, t2.zebra;
\echo -- 7
UPDATE restrictive x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE restrictive SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE restrictive SET b = (SELECT max(b) FROM restrictive WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE restrictive SET b = 'sub' WHERE id IN (SELECT id FROM restrictive WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM restrictive WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM restrictive WHERE id = 13;
\echo -- 13
DELETE FROM restrictive USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM restrictive WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE restrictive SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO restrictive (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO restrictive (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO restrictive (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO restrictive (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO restrictive (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO restrictive (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = restrictive.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO restrictive x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO restrictive x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO restrictive x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO restrictive x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM restrictive WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM restrictive WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM restrictive WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE restrictive SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM restrictive;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE restrictive_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE restrictive_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE restrictive_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE restrictive_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE restrictive_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE restrictive_main SET c = t2.id FROM restrictive_main t2 WHERE t2.id = restrictive_main.id + 1 AND restrictive_main.id = 9 AND t2.zebra > 3 RETURNING restrictive_main.id, restrictive_main.c, t2.zebra;
\echo -- 7
UPDATE restrictive_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE restrictive_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE restrictive_main SET b = (SELECT max(b) FROM restrictive_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE restrictive_main SET b = 'sub' WHERE id IN (SELECT id FROM restrictive_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM restrictive_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM restrictive_main WHERE id = 13;
\echo -- 13
DELETE FROM restrictive_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM restrictive_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE restrictive_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO restrictive_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO restrictive_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO restrictive_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO restrictive_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO restrictive_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO restrictive_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = restrictive_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO restrictive_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO restrictive_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO restrictive_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO restrictive_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM restrictive_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM restrictive_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM restrictive_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE restrictive_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM restrictive_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM restrictive r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM restrictive_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE restrictive SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE restrictive SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE restrictive SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE restrictive SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE restrictive SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE restrictive SET c = t2.id FROM restrictive t2 WHERE t2.id = restrictive.id + 1 AND restrictive.id = 9 AND t2.zebra > 3 RETURNING restrictive.id, restrictive.c, t2.zebra;
\echo -- 7
UPDATE restrictive x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE restrictive SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE restrictive SET b = (SELECT max(b) FROM restrictive WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE restrictive SET b = 'sub' WHERE id IN (SELECT id FROM restrictive WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM restrictive WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM restrictive WHERE id = 13;
\echo -- 13
DELETE FROM restrictive USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM restrictive WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE restrictive SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO restrictive (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO restrictive (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO restrictive (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO restrictive (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO restrictive (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO restrictive (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = restrictive.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO restrictive x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO restrictive x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO restrictive x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO restrictive x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM restrictive WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM restrictive WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM restrictive WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE restrictive SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM restrictive;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE restrictive_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE restrictive_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE restrictive_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE restrictive_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE restrictive_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE restrictive_f SET c = t2.id FROM restrictive_f t2 WHERE t2.id = restrictive_f.id + 1 AND restrictive_f.id = 9 AND t2.zebra > 3 RETURNING restrictive_f.id, restrictive_f.c, t2.zebra;
\echo -- 7
UPDATE restrictive_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE restrictive_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE restrictive_f SET b = (SELECT max(b) FROM restrictive_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE restrictive_f SET b = 'sub' WHERE id IN (SELECT id FROM restrictive_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM restrictive_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM restrictive_f WHERE id = 13;
\echo -- 13
DELETE FROM restrictive_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM restrictive_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE restrictive_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO restrictive_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO restrictive_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO restrictive_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO restrictive_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO restrictive_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO restrictive_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = restrictive_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO restrictive_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO restrictive_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO restrictive_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO restrictive_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM restrictive_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM restrictive_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM restrictive_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE restrictive_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM restrictive_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM restrictive r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM restrictive_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE retyped SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE retyped SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE retyped SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE retyped SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE retyped SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE retyped SET c = t2.id FROM retyped t2 WHERE t2.id = retyped.id + 1 AND retyped.id = 9 AND t2.zebra > 3 RETURNING retyped.id, retyped.c, t2.zebra;
\echo -- 7
UPDATE retyped x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE retyped SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE retyped SET b = (SELECT max(b) FROM retyped WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE retyped SET b = 'sub' WHERE id IN (SELECT id FROM retyped WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM retyped WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM retyped WHERE id = 13;
\echo -- 13
DELETE FROM retyped USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM retyped WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE retyped SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO retyped (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO retyped (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO retyped (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO retyped (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO retyped (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO retyped (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = retyped.zebra + excluded.zebra RETURNING id, zebra;
\echo -- 22
MERGE INTO retyped x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra;
\echo -- 23
MERGE INTO retyped x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO retyped x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO retyped x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM retyped WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM retyped WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM retyped WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE retyped SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM retyped;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE retyped_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE retyped_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE retyped_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE retyped_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE retyped_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE retyped_main SET c = t2.id FROM retyped_main t2 WHERE t2.id = retyped_main.id + 1 AND retyped_main.id = 9 AND t2.zebra > 3 RETURNING retyped_main.id, retyped_main.c, t2.zebra;
\echo -- 7
UPDATE retyped_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE retyped_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE retyped_main SET b = (SELECT max(b) FROM retyped_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE retyped_main SET b = 'sub' WHERE id IN (SELECT id FROM retyped_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM retyped_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM retyped_main WHERE id = 13;
\echo -- 13
DELETE FROM retyped_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM retyped_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE retyped_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO retyped_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO retyped_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO retyped_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO retyped_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO retyped_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO retyped_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = retyped_main.zebra + excluded.zebra RETURNING id, zebra;
\echo -- 22
MERGE INTO retyped_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra;
\echo -- 23
MERGE INTO retyped_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO retyped_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO retyped_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM retyped_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM retyped_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM retyped_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE retyped_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM retyped_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM retyped r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM retyped_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE retyped SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE retyped SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE retyped SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE retyped SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE retyped SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE retyped SET c = t2.id FROM retyped t2 WHERE t2.id = retyped.id + 1 AND retyped.id = 9 AND t2.zebra > 3 RETURNING retyped.id, retyped.c, t2.zebra;
\echo -- 7
UPDATE retyped x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE retyped SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE retyped SET b = (SELECT max(b) FROM retyped WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE retyped SET b = 'sub' WHERE id IN (SELECT id FROM retyped WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM retyped WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM retyped WHERE id = 13;
\echo -- 13
DELETE FROM retyped USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM retyped WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE retyped SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO retyped (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO retyped (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO retyped (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO retyped (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO retyped (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO retyped (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = retyped.zebra + excluded.zebra RETURNING id, zebra;
\echo -- 22
MERGE INTO retyped x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra;
\echo -- 23
MERGE INTO retyped x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO retyped x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO retyped x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM retyped WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM retyped WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM retyped WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE retyped SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM retyped;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE retyped_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE retyped_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE retyped_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE retyped_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE retyped_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE retyped_f SET c = t2.id FROM retyped_f t2 WHERE t2.id = retyped_f.id + 1 AND retyped_f.id = 9 AND t2.zebra > 3 RETURNING retyped_f.id, retyped_f.c, t2.zebra;
\echo -- 7
UPDATE retyped_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE retyped_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE retyped_f SET b = (SELECT max(b) FROM retyped_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE retyped_f SET b = 'sub' WHERE id IN (SELECT id FROM retyped_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM retyped_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM retyped_f WHERE id = 13;
\echo -- 13
DELETE FROM retyped_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM retyped_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE retyped_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO retyped_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO retyped_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO retyped_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO retyped_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO retyped_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO retyped_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = retyped_f.zebra + excluded.zebra RETURNING id, zebra;
\echo -- 22
MERGE INTO retyped_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra;
\echo -- 23
MERGE INTO retyped_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO retyped_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO retyped_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM retyped_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM retyped_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM retyped_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE retyped_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM retyped_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM retyped r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM retyped_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE renamed SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE renamed SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE renamed SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE renamed SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE renamed SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE renamed SET c = t2.id FROM renamed t2 WHERE t2.id = renamed.id + 1 AND renamed.id = 9 AND t2.zebra > 3 RETURNING renamed.id, renamed.c, t2.zebra;
\echo -- 7
UPDATE renamed x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE renamed SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE renamed SET b = (SELECT max(b) FROM renamed WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE renamed SET b = 'sub' WHERE id IN (SELECT id FROM renamed WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM renamed WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM renamed WHERE id = 13;
\echo -- 13
DELETE FROM renamed USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM renamed WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE renamed SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO renamed (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO renamed (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO renamed (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO renamed (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO renamed (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO renamed (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = renamed.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO renamed x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO renamed x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO renamed x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO renamed x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM renamed WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM renamed WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM renamed WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE renamed SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM renamed;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE renamed_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE renamed_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE renamed_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE renamed_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE renamed_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE renamed_main SET c = t2.id FROM renamed_main t2 WHERE t2.id = renamed_main.id + 1 AND renamed_main.id = 9 AND t2.zebra > 3 RETURNING renamed_main.id, renamed_main.c, t2.zebra;
\echo -- 7
UPDATE renamed_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE renamed_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE renamed_main SET b = (SELECT max(b) FROM renamed_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE renamed_main SET b = 'sub' WHERE id IN (SELECT id FROM renamed_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM renamed_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM renamed_main WHERE id = 13;
\echo -- 13
DELETE FROM renamed_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM renamed_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE renamed_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO renamed_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO renamed_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO renamed_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO renamed_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO renamed_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO renamed_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = renamed_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO renamed_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO renamed_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO renamed_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO renamed_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM renamed_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM renamed_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM renamed_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE renamed_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM renamed_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM renamed r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM renamed_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE renamed SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE renamed SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE renamed SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE renamed SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE renamed SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE renamed SET c = t2.id FROM renamed t2 WHERE t2.id = renamed.id + 1 AND renamed.id = 9 AND t2.zebra > 3 RETURNING renamed.id, renamed.c, t2.zebra;
\echo -- 7
UPDATE renamed x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE renamed SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE renamed SET b = (SELECT max(b) FROM renamed WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE renamed SET b = 'sub' WHERE id IN (SELECT id FROM renamed WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM renamed WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM renamed WHERE id = 13;
\echo -- 13
DELETE FROM renamed USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM renamed WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE renamed SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO renamed (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO renamed (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO renamed (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO renamed (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO renamed (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO renamed (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = renamed.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO renamed x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO renamed x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO renamed x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO renamed x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM renamed WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM renamed WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM renamed WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE renamed SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM renamed;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE renamed_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE renamed_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE renamed_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE renamed_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE renamed_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE renamed_f SET c = t2.id FROM renamed_f t2 WHERE t2.id = renamed_f.id + 1 AND renamed_f.id = 9 AND t2.zebra > 3 RETURNING renamed_f.id, renamed_f.c, t2.zebra;
\echo -- 7
UPDATE renamed_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE renamed_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE renamed_f SET b = (SELECT max(b) FROM renamed_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE renamed_f SET b = 'sub' WHERE id IN (SELECT id FROM renamed_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM renamed_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM renamed_f WHERE id = 13;
\echo -- 13
DELETE FROM renamed_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM renamed_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE renamed_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO renamed_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO renamed_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO renamed_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO renamed_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO renamed_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO renamed_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = renamed_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO renamed_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO renamed_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO renamed_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO renamed_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM renamed_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM renamed_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM renamed_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE renamed_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM renamed_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM renamed r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM renamed_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE generated SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE generated SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE generated SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE generated SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE generated SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE generated SET c = t2.id FROM generated t2 WHERE t2.id = generated.id + 1 AND generated.id = 9 AND t2.zebra > 3 RETURNING generated.id, generated.c, t2.zebra;
\echo -- 7
UPDATE generated x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE generated SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE generated SET b = (SELECT max(b) FROM generated WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE generated SET b = 'sub' WHERE id IN (SELECT id FROM generated WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM generated WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM generated WHERE id = 13;
\echo -- 13
DELETE FROM generated USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM generated WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE generated SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO generated (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO generated (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO generated (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO generated (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO generated (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO generated (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = generated.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO generated x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO generated x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO generated x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO generated x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM generated WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM generated WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM generated WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE generated SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM generated;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE generated_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE generated_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE generated_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE generated_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE generated_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE generated_main SET c = t2.id FROM generated_main t2 WHERE t2.id = generated_main.id + 1 AND generated_main.id = 9 AND t2.zebra > 3 RETURNING generated_main.id, generated_main.c, t2.zebra;
\echo -- 7
UPDATE generated_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE generated_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE generated_main SET b = (SELECT max(b) FROM generated_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE generated_main SET b = 'sub' WHERE id IN (SELECT id FROM generated_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM generated_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM generated_main WHERE id = 13;
\echo -- 13
DELETE FROM generated_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM generated_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE generated_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO generated_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO generated_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO generated_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO generated_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO generated_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO generated_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = generated_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO generated_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO generated_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO generated_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO generated_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM generated_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM generated_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM generated_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE generated_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM generated_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM generated r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM generated_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE generated SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE generated SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE generated SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE generated SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE generated SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE generated SET c = t2.id FROM generated t2 WHERE t2.id = generated.id + 1 AND generated.id = 9 AND t2.zebra > 3 RETURNING generated.id, generated.c, t2.zebra;
\echo -- 7
UPDATE generated x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE generated SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE generated SET b = (SELECT max(b) FROM generated WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE generated SET b = 'sub' WHERE id IN (SELECT id FROM generated WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM generated WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM generated WHERE id = 13;
\echo -- 13
DELETE FROM generated USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM generated WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE generated SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO generated (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO generated (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO generated (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO generated (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO generated (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO generated (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = generated.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO generated x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO generated x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO generated x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO generated x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM generated WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM generated WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM generated WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE generated SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM generated;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE generated_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE generated_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE generated_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE generated_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE generated_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE generated_f SET c = t2.id FROM generated_f t2 WHERE t2.id = generated_f.id + 1 AND generated_f.id = 9 AND t2.zebra > 3 RETURNING generated_f.id, generated_f.c, t2.zebra;
\echo -- 7
UPDATE generated_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE generated_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE generated_f SET b = (SELECT max(b) FROM generated_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE generated_f SET b = 'sub' WHERE id IN (SELECT id FROM generated_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM generated_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM generated_f WHERE id = 13;
\echo -- 13
DELETE FROM generated_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM generated_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE generated_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO generated_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO generated_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO generated_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO generated_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO generated_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO generated_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = generated_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO generated_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO generated_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO generated_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO generated_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM generated_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM generated_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM generated_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE generated_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM generated_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM generated r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM generated_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE per_command SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE per_command SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE per_command SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE per_command SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE per_command SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE per_command SET c = t2.id FROM per_command t2 WHERE t2.id = per_command.id + 1 AND per_command.id = 9 AND t2.zebra > 3 RETURNING per_command.id, per_command.c, t2.zebra;
\echo -- 7
UPDATE per_command x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE per_command SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE per_command SET b = (SELECT max(b) FROM per_command WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE per_command SET b = 'sub' WHERE id IN (SELECT id FROM per_command WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM per_command WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM per_command WHERE id = 13;
\echo -- 13
DELETE FROM per_command USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM per_command WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE per_command SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO per_command (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO per_command (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO per_command (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO per_command (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO per_command (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO per_command (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = per_command.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO per_command x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO per_command x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO per_command x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO per_command x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM per_command WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM per_command WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM per_command WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE per_command SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM per_command;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE per_command_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE per_command_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE per_command_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE per_command_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE per_command_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE per_command_main SET c = t2.id FROM per_command_main t2 WHERE t2.id = per_command_main.id + 1 AND per_command_main.id = 9 AND t2.zebra > 3 RETURNING per_command_main.id, per_command_main.c, t2.zebra;
\echo -- 7
UPDATE per_command_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE per_command_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE per_command_main SET b = (SELECT max(b) FROM per_command_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE per_command_main SET b = 'sub' WHERE id IN (SELECT id FROM per_command_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM per_command_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM per_command_main WHERE id = 13;
\echo -- 13
DELETE FROM per_command_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM per_command_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE per_command_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO per_command_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO per_command_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO per_command_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO per_command_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO per_command_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO per_command_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = per_command_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO per_command_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO per_command_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO per_command_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO per_command_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM per_command_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM per_command_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM per_command_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE per_command_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM per_command_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM per_command r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM per_command_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE per_command SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE per_command SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE per_command SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE per_command SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE per_command SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE per_command SET c = t2.id FROM per_command t2 WHERE t2.id = per_command.id + 1 AND per_command.id = 9 AND t2.zebra > 3 RETURNING per_command.id, per_command.c, t2.zebra;
\echo -- 7
UPDATE per_command x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE per_command SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE per_command SET b = (SELECT max(b) FROM per_command WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE per_command SET b = 'sub' WHERE id IN (SELECT id FROM per_command WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM per_command WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM per_command WHERE id = 13;
\echo -- 13
DELETE FROM per_command USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM per_command WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE per_command SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO per_command (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO per_command (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO per_command (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO per_command (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO per_command (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO per_command (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = per_command.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO per_command x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO per_command x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO per_command x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO per_command x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM per_command WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM per_command WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM per_command WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE per_command SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM per_command;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE per_command_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE per_command_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE per_command_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE per_command_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE per_command_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE per_command_f SET c = t2.id FROM per_command_f t2 WHERE t2.id = per_command_f.id + 1 AND per_command_f.id = 9 AND t2.zebra > 3 RETURNING per_command_f.id, per_command_f.c, t2.zebra;
\echo -- 7
UPDATE per_command_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE per_command_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE per_command_f SET b = (SELECT max(b) FROM per_command_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE per_command_f SET b = 'sub' WHERE id IN (SELECT id FROM per_command_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM per_command_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM per_command_f WHERE id = 13;
\echo -- 13
DELETE FROM per_command_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM per_command_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE per_command_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO per_command_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO per_command_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO per_command_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO per_command_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO per_command_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO per_command_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = per_command_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO per_command_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO per_command_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO per_command_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO per_command_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM per_command_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM per_command_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM per_command_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE per_command_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM per_command_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM per_command r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM per_command_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE bob_owned SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE bob_owned SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE bob_owned SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE bob_owned SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE bob_owned SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE bob_owned SET c = t2.id FROM bob_owned t2 WHERE t2.id = bob_owned.id + 1 AND bob_owned.id = 9 AND t2.zebra > 3 RETURNING bob_owned.id, bob_owned.c, t2.zebra;
\echo -- 7
UPDATE bob_owned x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE bob_owned SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE bob_owned SET b = (SELECT max(b) FROM bob_owned WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE bob_owned SET b = 'sub' WHERE id IN (SELECT id FROM bob_owned WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM bob_owned WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM bob_owned WHERE id = 13;
\echo -- 13
DELETE FROM bob_owned USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM bob_owned WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE bob_owned SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO bob_owned (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO bob_owned (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO bob_owned (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO bob_owned (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO bob_owned (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO bob_owned (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = bob_owned.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO bob_owned x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO bob_owned x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO bob_owned x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO bob_owned x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM bob_owned WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM bob_owned WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM bob_owned WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE bob_owned SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM bob_owned;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE bob_owned_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE bob_owned_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE bob_owned_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE bob_owned_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE bob_owned_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE bob_owned_main SET c = t2.id FROM bob_owned_main t2 WHERE t2.id = bob_owned_main.id + 1 AND bob_owned_main.id = 9 AND t2.zebra > 3 RETURNING bob_owned_main.id, bob_owned_main.c, t2.zebra;
\echo -- 7
UPDATE bob_owned_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE bob_owned_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE bob_owned_main SET b = (SELECT max(b) FROM bob_owned_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE bob_owned_main SET b = 'sub' WHERE id IN (SELECT id FROM bob_owned_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM bob_owned_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM bob_owned_main WHERE id = 13;
\echo -- 13
DELETE FROM bob_owned_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM bob_owned_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE bob_owned_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO bob_owned_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO bob_owned_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO bob_owned_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO bob_owned_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO bob_owned_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO bob_owned_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = bob_owned_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO bob_owned_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO bob_owned_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO bob_owned_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO bob_owned_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM bob_owned_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM bob_owned_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM bob_owned_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE bob_owned_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM bob_owned_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM bob_owned r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM bob_owned_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE bob_owned SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE bob_owned SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE bob_owned SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE bob_owned SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE bob_owned SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE bob_owned SET c = t2.id FROM bob_owned t2 WHERE t2.id = bob_owned.id + 1 AND bob_owned.id = 9 AND t2.zebra > 3 RETURNING bob_owned.id, bob_owned.c, t2.zebra;
\echo -- 7
UPDATE bob_owned x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE bob_owned SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE bob_owned SET b = (SELECT max(b) FROM bob_owned WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE bob_owned SET b = 'sub' WHERE id IN (SELECT id FROM bob_owned WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM bob_owned WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM bob_owned WHERE id = 13;
\echo -- 13
DELETE FROM bob_owned USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM bob_owned WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE bob_owned SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO bob_owned (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO bob_owned (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO bob_owned (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO bob_owned (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO bob_owned (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO bob_owned (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = bob_owned.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO bob_owned x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO bob_owned x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO bob_owned x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO bob_owned x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM bob_owned WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM bob_owned WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM bob_owned WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE bob_owned SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM bob_owned;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE bob_owned_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE bob_owned_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE bob_owned_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE bob_owned_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE bob_owned_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE bob_owned_f SET c = t2.id FROM bob_owned_f t2 WHERE t2.id = bob_owned_f.id + 1 AND bob_owned_f.id = 9 AND t2.zebra > 3 RETURNING bob_owned_f.id, bob_owned_f.c, t2.zebra;
\echo -- 7
UPDATE bob_owned_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE bob_owned_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE bob_owned_f SET b = (SELECT max(b) FROM bob_owned_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE bob_owned_f SET b = 'sub' WHERE id IN (SELECT id FROM bob_owned_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM bob_owned_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM bob_owned_f WHERE id = 13;
\echo -- 13
DELETE FROM bob_owned_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM bob_owned_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE bob_owned_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO bob_owned_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO bob_owned_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO bob_owned_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO bob_owned_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO bob_owned_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO bob_owned_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = bob_owned_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO bob_owned_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO bob_owned_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO bob_owned_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO bob_owned_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM bob_owned_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM bob_owned_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM bob_owned_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE bob_owned_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM bob_owned_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM bob_owned r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM bob_owned_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE virtual SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE virtual SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE virtual SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE virtual SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE virtual SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE virtual SET c = t2.id FROM virtual t2 WHERE t2.id = virtual.id + 1 AND virtual.id = 9 AND t2.zebra > 3 RETURNING virtual.id, virtual.c, t2.zebra;
\echo -- 7
UPDATE virtual x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE virtual SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE virtual SET b = (SELECT max(b) FROM virtual WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE virtual SET b = 'sub' WHERE id IN (SELECT id FROM virtual WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM virtual WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM virtual WHERE id = 13;
\echo -- 13
DELETE FROM virtual USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM virtual WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE virtual SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO virtual (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO virtual (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO virtual (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO virtual (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO virtual (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO virtual (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = virtual.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO virtual x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO virtual x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO virtual x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO virtual x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM virtual WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM virtual WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM virtual WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE virtual SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM virtual;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE virtual_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE virtual_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE virtual_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE virtual_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE virtual_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE virtual_main SET c = t2.id FROM virtual_main t2 WHERE t2.id = virtual_main.id + 1 AND virtual_main.id = 9 AND t2.zebra > 3 RETURNING virtual_main.id, virtual_main.c, t2.zebra;
\echo -- 7
UPDATE virtual_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE virtual_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE virtual_main SET b = (SELECT max(b) FROM virtual_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE virtual_main SET b = 'sub' WHERE id IN (SELECT id FROM virtual_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM virtual_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM virtual_main WHERE id = 13;
\echo -- 13
DELETE FROM virtual_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM virtual_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE virtual_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO virtual_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO virtual_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO virtual_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO virtual_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO virtual_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO virtual_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = virtual_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO virtual_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO virtual_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO virtual_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO virtual_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM virtual_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM virtual_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM virtual_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE virtual_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM virtual_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM virtual r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM virtual_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE virtual SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE virtual SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE virtual SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE virtual SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE virtual SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE virtual SET c = t2.id FROM virtual t2 WHERE t2.id = virtual.id + 1 AND virtual.id = 9 AND t2.zebra > 3 RETURNING virtual.id, virtual.c, t2.zebra;
\echo -- 7
UPDATE virtual x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE virtual SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE virtual SET b = (SELECT max(b) FROM virtual WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE virtual SET b = 'sub' WHERE id IN (SELECT id FROM virtual WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM virtual WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM virtual WHERE id = 13;
\echo -- 13
DELETE FROM virtual USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM virtual WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE virtual SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO virtual (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO virtual (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO virtual (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO virtual (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO virtual (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO virtual (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = virtual.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO virtual x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO virtual x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO virtual x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO virtual x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM virtual WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM virtual WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM virtual WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE virtual SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM virtual;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE virtual_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE virtual_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE virtual_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE virtual_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE virtual_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE virtual_f SET c = t2.id FROM virtual_f t2 WHERE t2.id = virtual_f.id + 1 AND virtual_f.id = 9 AND t2.zebra > 3 RETURNING virtual_f.id, virtual_f.c, t2.zebra;
\echo -- 7
UPDATE virtual_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE virtual_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE virtual_f SET b = (SELECT max(b) FROM virtual_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE virtual_f SET b = 'sub' WHERE id IN (SELECT id FROM virtual_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM virtual_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM virtual_f WHERE id = 13;
\echo -- 13
DELETE FROM virtual_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM virtual_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE virtual_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO virtual_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO virtual_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO virtual_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO virtual_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO virtual_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO virtual_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = virtual_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO virtual_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO virtual_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO virtual_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO virtual_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM virtual_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM virtual_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM virtual_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE virtual_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM virtual_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM virtual r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM virtual_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE altered SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE altered SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE altered SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE altered SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE altered SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE altered SET c = t2.id FROM altered t2 WHERE t2.id = altered.id + 1 AND altered.id = 9 AND t2.zebra > 3 RETURNING altered.id, altered.c, t2.zebra;
\echo -- 7
UPDATE altered x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE altered SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE altered SET b = (SELECT max(b) FROM altered WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE altered SET b = 'sub' WHERE id IN (SELECT id FROM altered WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM altered WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM altered WHERE id = 13;
\echo -- 13
DELETE FROM altered USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM altered WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE altered SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO altered (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO altered (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO altered (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO altered (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO altered (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO altered (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = altered.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO altered x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO altered x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO altered x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO altered x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM altered WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM altered WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM altered WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE altered SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM altered;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE altered_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE altered_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE altered_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE altered_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE altered_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE altered_main SET c = t2.id FROM altered_main t2 WHERE t2.id = altered_main.id + 1 AND altered_main.id = 9 AND t2.zebra > 3 RETURNING altered_main.id, altered_main.c, t2.zebra;
\echo -- 7
UPDATE altered_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE altered_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE altered_main SET b = (SELECT max(b) FROM altered_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE altered_main SET b = 'sub' WHERE id IN (SELECT id FROM altered_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM altered_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM altered_main WHERE id = 13;
\echo -- 13
DELETE FROM altered_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM altered_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE altered_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO altered_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO altered_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO altered_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO altered_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO altered_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO altered_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = altered_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO altered_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO altered_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO altered_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO altered_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM altered_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM altered_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM altered_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE altered_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM altered_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM altered r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM altered_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE altered SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE altered SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE altered SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE altered SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE altered SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE altered SET c = t2.id FROM altered t2 WHERE t2.id = altered.id + 1 AND altered.id = 9 AND t2.zebra > 3 RETURNING altered.id, altered.c, t2.zebra;
\echo -- 7
UPDATE altered x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE altered SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE altered SET b = (SELECT max(b) FROM altered WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE altered SET b = 'sub' WHERE id IN (SELECT id FROM altered WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM altered WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM altered WHERE id = 13;
\echo -- 13
DELETE FROM altered USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM altered WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE altered SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO altered (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO altered (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO altered (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO altered (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO altered (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO altered (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = altered.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO altered x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO altered x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO altered x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO altered x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM altered WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM altered WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM altered WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE altered SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM altered;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE altered_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE altered_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE altered_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE altered_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE altered_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE altered_f SET c = t2.id FROM altered_f t2 WHERE t2.id = altered_f.id + 1 AND altered_f.id = 9 AND t2.zebra > 3 RETURNING altered_f.id, altered_f.c, t2.zebra;
\echo -- 7
UPDATE altered_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE altered_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE altered_f SET b = (SELECT max(b) FROM altered_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE altered_f SET b = 'sub' WHERE id IN (SELECT id FROM altered_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM altered_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM altered_f WHERE id = 13;
\echo -- 13
DELETE FROM altered_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM altered_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE altered_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO altered_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO altered_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO altered_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO altered_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO altered_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO altered_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = altered_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO altered_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO altered_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO altered_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO altered_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM altered_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM altered_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM altered_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE altered_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM altered_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM altered r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM altered_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE column_grants SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE column_grants SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE column_grants SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE column_grants SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE column_grants SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE column_grants SET c = t2.id FROM column_grants t2 WHERE t2.id = column_grants.id + 1 AND column_grants.id = 9 AND t2.zebra > 3 RETURNING column_grants.id, column_grants.c, t2.zebra;
\echo -- 7
UPDATE column_grants x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE column_grants SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE column_grants SET b = (SELECT max(b) FROM column_grants WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE column_grants SET b = 'sub' WHERE id IN (SELECT id FROM column_grants WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM column_grants WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM column_grants WHERE id = 13;
\echo -- 13
DELETE FROM column_grants USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM column_grants WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE column_grants SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO column_grants (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO column_grants (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO column_grants (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO column_grants (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO column_grants (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO column_grants (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = column_grants.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO column_grants x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO column_grants x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO column_grants x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO column_grants x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM column_grants WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM column_grants WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM column_grants WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE column_grants SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM column_grants;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE column_grants_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE column_grants_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE column_grants_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE column_grants_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE column_grants_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE column_grants_main SET c = t2.id FROM column_grants_main t2 WHERE t2.id = column_grants_main.id + 1 AND column_grants_main.id = 9 AND t2.zebra > 3 RETURNING column_grants_main.id, column_grants_main.c, t2.zebra;
\echo -- 7
UPDATE column_grants_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE column_grants_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE column_grants_main SET b = (SELECT max(b) FROM column_grants_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE column_grants_main SET b = 'sub' WHERE id IN (SELECT id FROM column_grants_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM column_grants_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM column_grants_main WHERE id = 13;
\echo -- 13
DELETE FROM column_grants_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM column_grants_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE column_grants_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO column_grants_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO column_grants_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO column_grants_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO column_grants_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO column_grants_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO column_grants_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = column_grants_main.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO column_grants_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO column_grants_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO column_grants_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO column_grants_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM column_grants_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM column_grants_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM column_grants_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE column_grants_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM column_grants_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM column_grants r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM column_grants_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE column_grants SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE column_grants SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE column_grants SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE column_grants SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE column_grants SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE column_grants SET c = t2.id FROM column_grants t2 WHERE t2.id = column_grants.id + 1 AND column_grants.id = 9 AND t2.zebra > 3 RETURNING column_grants.id, column_grants.c, t2.zebra;
\echo -- 7
UPDATE column_grants x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE column_grants SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE column_grants SET b = (SELECT max(b) FROM column_grants WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE column_grants SET b = 'sub' WHERE id IN (SELECT id FROM column_grants WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM column_grants WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM column_grants WHERE id = 13;
\echo -- 13
DELETE FROM column_grants USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM column_grants WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE column_grants SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO column_grants (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO column_grants (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO column_grants (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO column_grants (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO column_grants (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO column_grants (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = column_grants.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO column_grants x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO column_grants x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO column_grants x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO column_grants x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM column_grants WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM column_grants WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM column_grants WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE column_grants SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM column_grants;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE column_grants_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 2
UPDATE column_grants_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE column_grants_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE column_grants_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE column_grants_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE column_grants_f SET c = t2.id FROM column_grants_f t2 WHERE t2.id = column_grants_f.id + 1 AND column_grants_f.id = 9 AND t2.zebra > 3 RETURNING column_grants_f.id, column_grants_f.c, t2.zebra;
\echo -- 7
UPDATE column_grants_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE column_grants_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE column_grants_f SET b = (SELECT max(b) FROM column_grants_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE column_grants_f SET b = 'sub' WHERE id IN (SELECT id FROM column_grants_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM column_grants_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM column_grants_f WHERE id = 13;
\echo -- 13
DELETE FROM column_grants_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM column_grants_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE column_grants_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO column_grants_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO column_grants_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO column_grants_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO column_grants_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO column_grants_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO column_grants_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = column_grants_f.zebra + excluded.zebra RETURNING id, zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 22
MERGE INTO column_grants_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 23
MERGE INTO column_grants_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO column_grants_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO column_grants_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM column_grants_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM column_grants_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM column_grants_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE column_grants_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM column_grants_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM column_grants r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM column_grants_f r;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE shifted SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra;
\echo -- 2
UPDATE shifted SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE shifted SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE shifted SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE shifted SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE shifted SET c = t2.id FROM shifted t2 WHERE t2.id = shifted.id + 1 AND shifted.id = 9 AND t2.zebra > 3 RETURNING shifted.id, shifted.c, t2.zebra;
\echo -- 7
UPDATE shifted x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE shifted SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE shifted SET b = (SELECT max(b) FROM shifted WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE shifted SET b = 'sub' WHERE id IN (SELECT id FROM shifted WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM shifted WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM shifted WHERE id = 13;
\echo -- 13
DELETE FROM shifted USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM shifted WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE shifted SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO shifted (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO shifted (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO shifted (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO shifted (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO shifted (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO shifted (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = shifted.zebra + excluded.zebra RETURNING id, zebra;
\echo -- 22
MERGE INTO shifted x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra;
\echo -- 23
MERGE INTO shifted x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO shifted x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO shifted x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM shifted WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM shifted WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM shifted WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE shifted SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM shifted;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE shifted_main SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra;
\echo -- 2
UPDATE shifted_main SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE shifted_main SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE shifted_main SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE shifted_main SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE shifted_main SET c = t2.id FROM shifted_main t2 WHERE t2.id = shifted_main.id + 1 AND shifted_main.id = 9 AND t2.zebra > 3 RETURNING shifted_main.id, shifted_main.c, t2.zebra;
\echo -- 7
UPDATE shifted_main x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE shifted_main SET id = id + 1000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE shifted_main SET b = (SELECT max(b) FROM shifted_main WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE shifted_main SET b = 'sub' WHERE id IN (SELECT id FROM shifted_main WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM shifted_main WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM shifted_main WHERE id = 13;
\echo -- 13
DELETE FROM shifted_main USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM shifted_main WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE shifted_main SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO shifted_main (id, zebra) VALUES (1000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO shifted_main (id, zebra) VALUES (1000 + 21, 1000);
\echo -- 18
INSERT INTO shifted_main (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO shifted_main (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO shifted_main (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO shifted_main (id, zebra) VALUES (1000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = shifted_main.zebra + excluded.zebra RETURNING id, zebra;
\echo -- 22
MERGE INTO shifted_main x USING (VALUES (19), (20), (1000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra;
\echo -- 23
MERGE INTO shifted_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO shifted_main x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO shifted_main x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM shifted_main WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM shifted_main WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM shifted_main WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE shifted_main SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM shifted_main;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM shifted r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM shifted_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE shifted SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra;
\echo -- 2
UPDATE shifted SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE shifted SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE shifted SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE shifted SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE shifted SET c = t2.id FROM shifted t2 WHERE t2.id = shifted.id + 1 AND shifted.id = 9 AND t2.zebra > 3 RETURNING shifted.id, shifted.c, t2.zebra;
\echo -- 7
UPDATE shifted x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE shifted SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE shifted SET b = (SELECT max(b) FROM shifted WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE shifted SET b = 'sub' WHERE id IN (SELECT id FROM shifted WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM shifted WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM shifted WHERE id = 13;
\echo -- 13
DELETE FROM shifted USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM shifted WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE shifted SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO shifted (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO shifted (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO shifted (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO shifted (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO shifted (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO shifted (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = shifted.zebra + excluded.zebra RETURNING id, zebra;
\echo -- 22
MERGE INTO shifted x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra;
\echo -- 23
MERGE INTO shifted x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO shifted x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO shifted x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM shifted WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM shifted WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM shifted WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE shifted SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM shifted;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE shifted_f SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra;
\echo -- 2
UPDATE shifted_f SET zebra = 2 WHERE id = 5;
\echo -- 3
UPDATE shifted_f SET zebra = 1000 WHERE id = 5;
\echo -- 4
UPDATE shifted_f SET zebra = 2 + id WHERE id BETWEEN 1 AND 6 AND zebra > 5 RETURNING id;
\echo -- 5
UPDATE shifted_f SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 7 AND 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 6
UPDATE shifted_f SET c = t2.id FROM shifted_f t2 WHERE t2.id = shifted_f.id + 1 AND shifted_f.id = 9 AND t2.zebra > 3 RETURNING shifted_f.id, shifted_f.c, t2.zebra;
\echo -- 7
UPDATE shifted_f x SET b = 'alias' FROM allowed w WHERE w.v = x.zebra AND x.id = 10 RETURNING x.id, w.v;
\echo -- 8
UPDATE shifted_f SET id = id + 2000 WHERE id = 11 RETURNING id, zebra;
\echo -- 9
UPDATE shifted_f SET b = (SELECT max(b) FROM shifted_f WHERE zebra > 3 AND id < 3) WHERE id = 10 RETURNING b;
\echo -- 10
UPDATE shifted_f SET b = 'sub' WHERE id IN (SELECT id FROM shifted_f WHERE zebra = 5 AND id > 28) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 11
DELETE FROM shifted_f WHERE zebra = 5 AND id = 12 RETURNING id, zebra;
\echo -- 12
DELETE FROM shifted_f WHERE id = 13;
\echo -- 13
DELETE FROM shifted_f USING allowed WHERE v = zebra AND id = 14 RETURNING id, v;
\echo -- 14
WITH d AS (DELETE FROM shifted_f WHERE id = 15 RETURNING id, zebra) SELECT * FROM d;
\echo -- 15
WITH u AS (UPDATE shifted_f SET b = 'with' WHERE id = 16 RETURNING id, zebra, b) SELECT * FROM u;
\echo -- 16
INSERT INTO shifted_f (id, zebra) VALUES (2000 + 20, 6) RETURNING id, zebra;
\echo -- 17
INSERT INTO shifted_f (id, zebra) VALUES (2000 + 21, 1000);
\echo -- 18
INSERT INTO shifted_f (id, zebra) VALUES (17, 7) ON CONFLICT (id) DO UPDATE SET zebra = excluded.zebra RETURNING id, zebra;
\echo -- 19
INSERT INTO shifted_f (id, zebra) VALUES (17, 1000) ON CONFLICT (id) DO NOTHING;
\echo -- 20
INSERT INTO shifted_f (id, zebra) VALUES (17, 8) ON CONFLICT (id) DO UPDATE SET zebra = 1000;
\echo -- 21
INSERT INTO shifted_f (id, zebra) VALUES (2000 + 22, 8), (18, 9) ON CONFLICT (id) DO UPDATE SET zebra = shifted_f.zebra + excluded.zebra RETURNING id, zebra;
\echo -- 22
MERGE INTO shifted_f x USING (VALUES (19), (20), (2000 + 23)) v(k) ON x.id = v.k WHEN MATCHED AND k = 19 THEN DELETE WHEN MATCHED THEN UPDATE SET zebra = 8 WHEN NOT MATCHED THEN INSERT (id, zebra) VALUES (k, 9) RETURNING x.id, x.zebra;
\echo -- 23
MERGE INTO shifted_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET zebra = 1000;
\echo -- 24
MERGE INTO shifted_f x USING (VALUES (21)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'merged' RETURNING x.id, x.b;
\echo -- 25
MERGE INTO shifted_f x USING (VALUES (22)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 26
SELECT id, zebra FROM shifted_f WHERE id = 23 FOR UPDATE;
\echo -- 27
SELECT id, zebra FROM shifted_f WHERE zebra = 5 AND id = 24 FOR SHARE;
\echo -- 28
SELECT id FROM shifted_f WHERE id IN (25, 26) ORDER BY id FOR NO KEY UPDATE SKIP LOCKED;
\echo -- 29
PREPARE w AS UPDATE shifted_f SET c = 100 + $1 WHERE id = $1 RETURNING id, c;
\echo -- 30
EXECUTE w(27);
\echo -- 31
EXECUTE w(28);
\echo -- 32
SELECT count(*), sum(zebra) FROM shifted_f;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM shifted r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM shifted_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW enabled_again_v AS SELECT id, zebra AS stripes, b FROM enabled_again WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW enabled_again_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM enabled_again;
GRANT SELECT, INSERT, UPDATE, DELETE ON enabled_again_v, enabled_again_i TO rb_ap_bob;
CREATE FUNCTION enabled_again_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE enabled_again SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION enabled_again_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE enabled_again SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW enabled_again_main_v AS SELECT id, zebra AS stripes, b FROM enabled_again_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW enabled_again_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM enabled_again_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON enabled_again_main_v, enabled_again_main_i TO rb_ap_bob;
CREATE FUNCTION enabled_again_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE enabled_again_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION enabled_again_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE enabled_again_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW enabled_again_f_v AS SELECT id, zebra AS stripes, b FROM enabled_again_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW enabled_again_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM enabled_again_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON enabled_again_f_v, enabled_again_f_i TO rb_ap_bob;
CREATE FUNCTION enabled_again_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE enabled_again_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION enabled_again_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE enabled_again_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE enabled_again_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE enabled_again_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE enabled_again_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM enabled_again_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO enabled_again_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT enabled_again_sql(25);
\echo -- 7
SELECT enabled_again_pl(26);
\echo -- 8
SELECT enabled_again_sql(27);
\echo -- 9
SELECT enabled_again_sql(5000);
\echo -- 10
UPDATE enabled_again SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE enabled_again SET b = 'x' FROM (SELECT id AS k FROM enabled_again WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE enabled_again.id = s.k + 1 AND s.k = 24 RETURNING enabled_again.id, v;
\echo -- 12
DELETE FROM enabled_again x WHERE id = 23 AND EXISTS (SELECT 1 FROM enabled_again y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE enabled_again SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM enabled_again WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE enabled_again_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE enabled_again_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE enabled_again_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM enabled_again_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO enabled_again_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT enabled_again_main_sql(25);
\echo -- 7
SELECT enabled_again_main_pl(26);
\echo -- 8
SELECT enabled_again_main_sql(27);
\echo -- 9
SELECT enabled_again_main_sql(5000);
\echo -- 10
UPDATE enabled_again_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE enabled_again_main SET b = 'x' FROM (SELECT id AS k FROM enabled_again_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE enabled_again_main.id = s.k + 1 AND s.k = 24 RETURNING enabled_again_main.id, v;
\echo -- 12
DELETE FROM enabled_again_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM enabled_again_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE enabled_again_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM enabled_again_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM enabled_again r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM enabled_again_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE enabled_again_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE enabled_again_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE enabled_again_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM enabled_again_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO enabled_again_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT enabled_again_sql(25);
\echo -- 7
SELECT enabled_again_pl(26);
\echo -- 8
SELECT enabled_again_sql(27);
\echo -- 9
SELECT enabled_again_sql(5000);
\echo -- 10
UPDATE enabled_again SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE enabled_again SET b = 'x' FROM (SELECT id AS k FROM enabled_again WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE enabled_again.id = s.k + 1 AND s.k = 24 RETURNING enabled_again.id, v;
\echo -- 12
DELETE FROM enabled_again x WHERE id = 23 AND EXISTS (SELECT 1 FROM enabled_again y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE enabled_again SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM enabled_again WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE enabled_again_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE enabled_again_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE enabled_again_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM enabled_again_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO enabled_again_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT enabled_again_f_sql(25);
\echo -- 7
SELECT enabled_again_f_pl(26);
\echo -- 8
SELECT enabled_again_f_sql(27);
\echo -- 9
SELECT enabled_again_f_sql(5000);
\echo -- 10
UPDATE enabled_again_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE enabled_again_f SET b = 'x' FROM (SELECT id AS k FROM enabled_again_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE enabled_again_f.id = s.k + 1 AND s.k = 24 RETURNING enabled_again_f.id, v;
\echo -- 12
DELETE FROM enabled_again_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM enabled_again_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE enabled_again_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM enabled_again_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM enabled_again r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM enabled_again_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW gap_enabled_again_v AS SELECT id, zebra AS stripes, b FROM gap_enabled_again WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW gap_enabled_again_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM gap_enabled_again;
GRANT SELECT, INSERT, UPDATE, DELETE ON gap_enabled_again_v, gap_enabled_again_i TO rb_ap_bob;
CREATE FUNCTION gap_enabled_again_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE gap_enabled_again SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION gap_enabled_again_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE gap_enabled_again SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW gap_enabled_again_main_v AS SELECT id, zebra AS stripes, b FROM gap_enabled_again_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW gap_enabled_again_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM gap_enabled_again_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON gap_enabled_again_main_v, gap_enabled_again_main_i TO rb_ap_bob;
CREATE FUNCTION gap_enabled_again_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE gap_enabled_again_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION gap_enabled_again_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE gap_enabled_again_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW gap_enabled_again_f_v AS SELECT id, zebra AS stripes, b FROM gap_enabled_again_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW gap_enabled_again_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM gap_enabled_again_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON gap_enabled_again_f_v, gap_enabled_again_f_i TO rb_ap_bob;
CREATE FUNCTION gap_enabled_again_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE gap_enabled_again_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION gap_enabled_again_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE gap_enabled_again_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE gap_enabled_again_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE gap_enabled_again_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE gap_enabled_again_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM gap_enabled_again_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO gap_enabled_again_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT gap_enabled_again_sql(25);
\echo -- 7
SELECT gap_enabled_again_pl(26);
\echo -- 8
SELECT gap_enabled_again_sql(27);
\echo -- 9
SELECT gap_enabled_again_sql(5000);
\echo -- 10
UPDATE gap_enabled_again SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE gap_enabled_again SET b = 'x' FROM (SELECT id AS k FROM gap_enabled_again WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE gap_enabled_again.id = s.k + 1 AND s.k = 24 RETURNING gap_enabled_again.id, v;
\echo -- 12
DELETE FROM gap_enabled_again x WHERE id = 23 AND EXISTS (SELECT 1 FROM gap_enabled_again y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE gap_enabled_again SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM gap_enabled_again WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE gap_enabled_again_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE gap_enabled_again_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE gap_enabled_again_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM gap_enabled_again_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO gap_enabled_again_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT gap_enabled_again_main_sql(25);
\echo -- 7
SELECT gap_enabled_again_main_pl(26);
\echo -- 8
SELECT gap_enabled_again_main_sql(27);
\echo -- 9
SELECT gap_enabled_again_main_sql(5000);
\echo -- 10
UPDATE gap_enabled_again_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE gap_enabled_again_main SET b = 'x' FROM (SELECT id AS k FROM gap_enabled_again_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE gap_enabled_again_main.id = s.k + 1 AND s.k = 24 RETURNING gap_enabled_again_main.id, v;
\echo -- 12
DELETE FROM gap_enabled_again_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM gap_enabled_again_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE gap_enabled_again_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM gap_enabled_again_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM gap_enabled_again r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM gap_enabled_again_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE gap_enabled_again_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE gap_enabled_again_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE gap_enabled_again_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM gap_enabled_again_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO gap_enabled_again_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT gap_enabled_again_sql(25);
\echo -- 7
SELECT gap_enabled_again_pl(26);
\echo -- 8
SELECT gap_enabled_again_sql(27);
\echo -- 9
SELECT gap_enabled_again_sql(5000);
\echo -- 10
UPDATE gap_enabled_again SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE gap_enabled_again SET b = 'x' FROM (SELECT id AS k FROM gap_enabled_again WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE gap_enabled_again.id = s.k + 1 AND s.k = 24 RETURNING gap_enabled_again.id, v;
\echo -- 12
DELETE FROM gap_enabled_again x WHERE id = 23 AND EXISTS (SELECT 1 FROM gap_enabled_again y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE gap_enabled_again SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM gap_enabled_again WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE gap_enabled_again_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE gap_enabled_again_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE gap_enabled_again_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM gap_enabled_again_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO gap_enabled_again_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT gap_enabled_again_f_sql(25);
\echo -- 7
SELECT gap_enabled_again_f_pl(26);
\echo -- 8
SELECT gap_enabled_again_f_sql(27);
\echo -- 9
SELECT gap_enabled_again_f_sql(5000);
\echo -- 10
UPDATE gap_enabled_again_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE gap_enabled_again_f SET b = 'x' FROM (SELECT id AS k FROM gap_enabled_again_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE gap_enabled_again_f.id = s.k + 1 AND s.k = 24 RETURNING gap_enabled_again_f.id, v;
\echo -- 12
DELETE FROM gap_enabled_again_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM gap_enabled_again_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE gap_enabled_again_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM gap_enabled_again_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM gap_enabled_again r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM gap_enabled_again_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW added_v AS SELECT id, zebra AS stripes, b FROM added WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW added_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM added;
GRANT SELECT, INSERT, UPDATE, DELETE ON added_v, added_i TO rb_ap_bob;
CREATE FUNCTION added_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE added SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION added_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE added SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW added_main_v AS SELECT id, zebra AS stripes, b FROM added_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW added_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM added_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON added_main_v, added_main_i TO rb_ap_bob;
CREATE FUNCTION added_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE added_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION added_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE added_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW added_f_v AS SELECT id, zebra AS stripes, b FROM added_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW added_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM added_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON added_f_v, added_f_i TO rb_ap_bob;
CREATE FUNCTION added_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE added_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION added_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE added_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE added_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE added_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE added_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM added_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO added_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT added_sql(25);
\echo -- 7
SELECT added_pl(26);
\echo -- 8
SELECT added_sql(27);
\echo -- 9
SELECT added_sql(5000);
\echo -- 10
UPDATE added SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE added SET b = 'x' FROM (SELECT id AS k FROM added WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE added.id = s.k + 1 AND s.k = 24 RETURNING added.id, v;
\echo -- 12
DELETE FROM added x WHERE id = 23 AND EXISTS (SELECT 1 FROM added y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE added SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM added WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE added_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE added_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE added_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM added_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO added_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT added_main_sql(25);
\echo -- 7
SELECT added_main_pl(26);
\echo -- 8
SELECT added_main_sql(27);
\echo -- 9
SELECT added_main_sql(5000);
\echo -- 10
UPDATE added_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE added_main SET b = 'x' FROM (SELECT id AS k FROM added_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE added_main.id = s.k + 1 AND s.k = 24 RETURNING added_main.id, v;
\echo -- 12
DELETE FROM added_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM added_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE added_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM added_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM added r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM added_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE added_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE added_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE added_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM added_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO added_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT added_sql(25);
\echo -- 7
SELECT added_pl(26);
\echo -- 8
SELECT added_sql(27);
\echo -- 9
SELECT added_sql(5000);
\echo -- 10
UPDATE added SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE added SET b = 'x' FROM (SELECT id AS k FROM added WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE added.id = s.k + 1 AND s.k = 24 RETURNING added.id, v;
\echo -- 12
DELETE FROM added x WHERE id = 23 AND EXISTS (SELECT 1 FROM added y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE added SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM added WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE added_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE added_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE added_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM added_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO added_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT added_f_sql(25);
\echo -- 7
SELECT added_f_pl(26);
\echo -- 8
SELECT added_f_sql(27);
\echo -- 9
SELECT added_f_sql(5000);
\echo -- 10
UPDATE added_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE added_f SET b = 'x' FROM (SELECT id AS k FROM added_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE added_f.id = s.k + 1 AND s.k = 24 RETURNING added_f.id, v;
\echo -- 12
DELETE FROM added_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM added_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE added_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM added_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM added r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM added_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW after_gap_v AS SELECT id, zebra AS stripes, b FROM after_gap WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW after_gap_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM after_gap;
GRANT SELECT, INSERT, UPDATE, DELETE ON after_gap_v, after_gap_i TO rb_ap_bob;
CREATE FUNCTION after_gap_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE after_gap SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION after_gap_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE after_gap SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW after_gap_main_v AS SELECT id, zebra AS stripes, b FROM after_gap_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW after_gap_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM after_gap_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON after_gap_main_v, after_gap_main_i TO rb_ap_bob;
CREATE FUNCTION after_gap_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE after_gap_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION after_gap_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE after_gap_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW after_gap_f_v AS SELECT id, zebra AS stripes, b FROM after_gap_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW after_gap_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM after_gap_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON after_gap_f_v, after_gap_f_i TO rb_ap_bob;
CREATE FUNCTION after_gap_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE after_gap_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION after_gap_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE after_gap_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_gap_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE after_gap_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_gap_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM after_gap_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO after_gap_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT after_gap_sql(25);
\echo -- 7
SELECT after_gap_pl(26);
\echo -- 8
SELECT after_gap_sql(27);
\echo -- 9
SELECT after_gap_sql(5000);
\echo -- 10
UPDATE after_gap SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE after_gap SET b = 'x' FROM (SELECT id AS k FROM after_gap WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE after_gap.id = s.k + 1 AND s.k = 24 RETURNING after_gap.id, v;
\echo -- 12
DELETE FROM after_gap x WHERE id = 23 AND EXISTS (SELECT 1 FROM after_gap y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE after_gap SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM after_gap WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_gap_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE after_gap_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_gap_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM after_gap_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO after_gap_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT after_gap_main_sql(25);
\echo -- 7
SELECT after_gap_main_pl(26);
\echo -- 8
SELECT after_gap_main_sql(27);
\echo -- 9
SELECT after_gap_main_sql(5000);
\echo -- 10
UPDATE after_gap_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE after_gap_main SET b = 'x' FROM (SELECT id AS k FROM after_gap_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE after_gap_main.id = s.k + 1 AND s.k = 24 RETURNING after_gap_main.id, v;
\echo -- 12
DELETE FROM after_gap_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM after_gap_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE after_gap_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM after_gap_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_gap r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_gap_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_gap_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE after_gap_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_gap_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM after_gap_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO after_gap_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT after_gap_sql(25);
\echo -- 7
SELECT after_gap_pl(26);
\echo -- 8
SELECT after_gap_sql(27);
\echo -- 9
SELECT after_gap_sql(5000);
\echo -- 10
UPDATE after_gap SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE after_gap SET b = 'x' FROM (SELECT id AS k FROM after_gap WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE after_gap.id = s.k + 1 AND s.k = 24 RETURNING after_gap.id, v;
\echo -- 12
DELETE FROM after_gap x WHERE id = 23 AND EXISTS (SELECT 1 FROM after_gap y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE after_gap SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM after_gap WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_gap_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE after_gap_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_gap_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM after_gap_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO after_gap_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT after_gap_f_sql(25);
\echo -- 7
SELECT after_gap_f_pl(26);
\echo -- 8
SELECT after_gap_f_sql(27);
\echo -- 9
SELECT after_gap_f_sql(5000);
\echo -- 10
UPDATE after_gap_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE after_gap_f SET b = 'x' FROM (SELECT id AS k FROM after_gap_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE after_gap_f.id = s.k + 1 AND s.k = 24 RETURNING after_gap_f.id, v;
\echo -- 12
DELETE FROM after_gap_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM after_gap_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE after_gap_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM after_gap_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_gap r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_gap_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW after_drop_v AS SELECT id, zebra AS stripes, b FROM after_drop WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW after_drop_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM after_drop;
GRANT SELECT, INSERT, UPDATE, DELETE ON after_drop_v, after_drop_i TO rb_ap_bob;
CREATE FUNCTION after_drop_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE after_drop SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION after_drop_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE after_drop SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW after_drop_main_v AS SELECT id, zebra AS stripes, b FROM after_drop_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW after_drop_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM after_drop_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON after_drop_main_v, after_drop_main_i TO rb_ap_bob;
CREATE FUNCTION after_drop_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE after_drop_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION after_drop_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE after_drop_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW after_drop_f_v AS SELECT id, zebra AS stripes, b FROM after_drop_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW after_drop_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM after_drop_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON after_drop_f_v, after_drop_f_i TO rb_ap_bob;
CREATE FUNCTION after_drop_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE after_drop_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION after_drop_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE after_drop_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_drop_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE after_drop_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_drop_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM after_drop_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO after_drop_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT after_drop_sql(25);
\echo -- 7
SELECT after_drop_pl(26);
\echo -- 8
SELECT after_drop_sql(27);
\echo -- 9
SELECT after_drop_sql(5000);
\echo -- 10
UPDATE after_drop SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE after_drop SET b = 'x' FROM (SELECT id AS k FROM after_drop WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE after_drop.id = s.k + 1 AND s.k = 24 RETURNING after_drop.id, v;
\echo -- 12
DELETE FROM after_drop x WHERE id = 23 AND EXISTS (SELECT 1 FROM after_drop y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE after_drop SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM after_drop WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_drop_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE after_drop_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_drop_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM after_drop_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO after_drop_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT after_drop_main_sql(25);
\echo -- 7
SELECT after_drop_main_pl(26);
\echo -- 8
SELECT after_drop_main_sql(27);
\echo -- 9
SELECT after_drop_main_sql(5000);
\echo -- 10
UPDATE after_drop_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE after_drop_main SET b = 'x' FROM (SELECT id AS k FROM after_drop_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE after_drop_main.id = s.k + 1 AND s.k = 24 RETURNING after_drop_main.id, v;
\echo -- 12
DELETE FROM after_drop_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM after_drop_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE after_drop_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM after_drop_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_drop r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_drop_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_drop_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE after_drop_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_drop_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM after_drop_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO after_drop_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT after_drop_sql(25);
\echo -- 7
SELECT after_drop_pl(26);
\echo -- 8
SELECT after_drop_sql(27);
\echo -- 9
SELECT after_drop_sql(5000);
\echo -- 10
UPDATE after_drop SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE after_drop SET b = 'x' FROM (SELECT id AS k FROM after_drop WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE after_drop.id = s.k + 1 AND s.k = 24 RETURNING after_drop.id, v;
\echo -- 12
DELETE FROM after_drop x WHERE id = 23 AND EXISTS (SELECT 1 FROM after_drop y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE after_drop SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM after_drop WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE after_drop_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE after_drop_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_drop_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM after_drop_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO after_drop_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT after_drop_f_sql(25);
\echo -- 7
SELECT after_drop_f_pl(26);
\echo -- 8
SELECT after_drop_f_sql(27);
\echo -- 9
SELECT after_drop_f_sql(5000);
\echo -- 10
UPDATE after_drop_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE after_drop_f SET b = 'x' FROM (SELECT id AS k FROM after_drop_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE after_drop_f.id = s.k + 1 AND s.k = 24 RETURNING after_drop_f.id, v;
\echo -- 12
DELETE FROM after_drop_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM after_drop_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE after_drop_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM after_drop_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_drop r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_drop_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW volatile_v AS SELECT id, zebra AS stripes, b FROM volatile WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW volatile_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM volatile;
GRANT SELECT, INSERT, UPDATE, DELETE ON volatile_v, volatile_i TO rb_ap_bob;
CREATE FUNCTION volatile_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE volatile SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION volatile_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE volatile SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW volatile_main_v AS SELECT id, zebra AS stripes, b FROM volatile_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW volatile_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM volatile_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON volatile_main_v, volatile_main_i TO rb_ap_bob;
CREATE FUNCTION volatile_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE volatile_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION volatile_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE volatile_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW volatile_f_v AS SELECT id, zebra AS stripes, b FROM volatile_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW volatile_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM volatile_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON volatile_f_v, volatile_f_i TO rb_ap_bob;
CREATE FUNCTION volatile_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE volatile_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION volatile_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE volatile_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE volatile_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE volatile_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE volatile_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM volatile_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO volatile_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT volatile_sql(25);
\echo -- 7
SELECT volatile_pl(26);
\echo -- 8
SELECT volatile_sql(27);
\echo -- 9
SELECT volatile_sql(5000);
\echo -- 10
UPDATE volatile SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE volatile SET b = 'x' FROM (SELECT id AS k FROM volatile WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE volatile.id = s.k + 1 AND s.k = 24 RETURNING volatile.id, v;
\echo -- 12
DELETE FROM volatile x WHERE id = 23 AND EXISTS (SELECT 1 FROM volatile y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE volatile SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM volatile WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE volatile_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE volatile_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE volatile_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM volatile_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO volatile_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT volatile_main_sql(25);
\echo -- 7
SELECT volatile_main_pl(26);
\echo -- 8
SELECT volatile_main_sql(27);
\echo -- 9
SELECT volatile_main_sql(5000);
\echo -- 10
UPDATE volatile_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE volatile_main SET b = 'x' FROM (SELECT id AS k FROM volatile_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE volatile_main.id = s.k + 1 AND s.k = 24 RETURNING volatile_main.id, v;
\echo -- 12
DELETE FROM volatile_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM volatile_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE volatile_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM volatile_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM volatile r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM volatile_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE volatile_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE volatile_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE volatile_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM volatile_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO volatile_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT volatile_sql(25);
\echo -- 7
SELECT volatile_pl(26);
\echo -- 8
SELECT volatile_sql(27);
\echo -- 9
SELECT volatile_sql(5000);
\echo -- 10
UPDATE volatile SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE volatile SET b = 'x' FROM (SELECT id AS k FROM volatile WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE volatile.id = s.k + 1 AND s.k = 24 RETURNING volatile.id, v;
\echo -- 12
DELETE FROM volatile x WHERE id = 23 AND EXISTS (SELECT 1 FROM volatile y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE volatile SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM volatile WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE volatile_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE volatile_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE volatile_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM volatile_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO volatile_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT volatile_f_sql(25);
\echo -- 7
SELECT volatile_f_pl(26);
\echo -- 8
SELECT volatile_f_sql(27);
\echo -- 9
SELECT volatile_f_sql(5000);
\echo -- 10
UPDATE volatile_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE volatile_f SET b = 'x' FROM (SELECT id AS k FROM volatile_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE volatile_f.id = s.k + 1 AND s.k = 24 RETURNING volatile_f.id, v;
\echo -- 12
DELETE FROM volatile_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM volatile_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE volatile_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM volatile_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM volatile r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM volatile_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW with_subquery_v AS SELECT id, zebra AS stripes, b FROM with_subquery WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW with_subquery_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM with_subquery;
GRANT SELECT, INSERT, UPDATE, DELETE ON with_subquery_v, with_subquery_i TO rb_ap_bob;
CREATE FUNCTION with_subquery_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE with_subquery SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION with_subquery_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE with_subquery SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW with_subquery_main_v AS SELECT id, zebra AS stripes, b FROM with_subquery_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW with_subquery_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM with_subquery_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON with_subquery_main_v, with_subquery_main_i TO rb_ap_bob;
CREATE FUNCTION with_subquery_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE with_subquery_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION with_subquery_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE with_subquery_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW with_subquery_f_v AS SELECT id, zebra AS stripes, b FROM with_subquery_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW with_subquery_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM with_subquery_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON with_subquery_f_v, with_subquery_f_i TO rb_ap_bob;
CREATE FUNCTION with_subquery_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE with_subquery_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION with_subquery_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE with_subquery_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE with_subquery_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE with_subquery_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE with_subquery_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM with_subquery_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO with_subquery_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT with_subquery_sql(25);
\echo -- 7
SELECT with_subquery_pl(26);
\echo -- 8
SELECT with_subquery_sql(27);
\echo -- 9
SELECT with_subquery_sql(5000);
\echo -- 10
UPDATE with_subquery SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE with_subquery SET b = 'x' FROM (SELECT id AS k FROM with_subquery WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE with_subquery.id = s.k + 1 AND s.k = 24 RETURNING with_subquery.id, v;
\echo -- 12
DELETE FROM with_subquery x WHERE id = 23 AND EXISTS (SELECT 1 FROM with_subquery y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE with_subquery SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM with_subquery WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE with_subquery_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE with_subquery_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE with_subquery_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM with_subquery_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO with_subquery_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT with_subquery_main_sql(25);
\echo -- 7
SELECT with_subquery_main_pl(26);
\echo -- 8
SELECT with_subquery_main_sql(27);
\echo -- 9
SELECT with_subquery_main_sql(5000);
\echo -- 10
UPDATE with_subquery_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE with_subquery_main SET b = 'x' FROM (SELECT id AS k FROM with_subquery_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE with_subquery_main.id = s.k + 1 AND s.k = 24 RETURNING with_subquery_main.id, v;
\echo -- 12
DELETE FROM with_subquery_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM with_subquery_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE with_subquery_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM with_subquery_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM with_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM with_subquery_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE with_subquery_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE with_subquery_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE with_subquery_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM with_subquery_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO with_subquery_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT with_subquery_sql(25);
\echo -- 7
SELECT with_subquery_pl(26);
\echo -- 8
SELECT with_subquery_sql(27);
\echo -- 9
SELECT with_subquery_sql(5000);
\echo -- 10
UPDATE with_subquery SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE with_subquery SET b = 'x' FROM (SELECT id AS k FROM with_subquery WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE with_subquery.id = s.k + 1 AND s.k = 24 RETURNING with_subquery.id, v;
\echo -- 12
DELETE FROM with_subquery x WHERE id = 23 AND EXISTS (SELECT 1 FROM with_subquery y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE with_subquery SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM with_subquery WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE with_subquery_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE with_subquery_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE with_subquery_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM with_subquery_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO with_subquery_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT with_subquery_f_sql(25);
\echo -- 7
SELECT with_subquery_f_pl(26);
\echo -- 8
SELECT with_subquery_f_sql(27);
\echo -- 9
SELECT with_subquery_f_sql(5000);
\echo -- 10
UPDATE with_subquery_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE with_subquery_f SET b = 'x' FROM (SELECT id AS k FROM with_subquery_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE with_subquery_f.id = s.k + 1 AND s.k = 24 RETURNING with_subquery_f.id, v;
\echo -- 12
DELETE FROM with_subquery_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM with_subquery_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE with_subquery_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM with_subquery_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM with_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM with_subquery_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW restrictive_v AS SELECT id, zebra AS stripes, b FROM restrictive WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW restrictive_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM restrictive;
GRANT SELECT, INSERT, UPDATE, DELETE ON restrictive_v, restrictive_i TO rb_ap_bob;
CREATE FUNCTION restrictive_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE restrictive SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION restrictive_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE restrictive SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW restrictive_main_v AS SELECT id, zebra AS stripes, b FROM restrictive_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW restrictive_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM restrictive_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON restrictive_main_v, restrictive_main_i TO rb_ap_bob;
CREATE FUNCTION restrictive_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE restrictive_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION restrictive_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE restrictive_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW restrictive_f_v AS SELECT id, zebra AS stripes, b FROM restrictive_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW restrictive_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM restrictive_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON restrictive_f_v, restrictive_f_i TO rb_ap_bob;
CREATE FUNCTION restrictive_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE restrictive_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION restrictive_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE restrictive_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE restrictive_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE restrictive_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE restrictive_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM restrictive_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO restrictive_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT restrictive_sql(25);
\echo -- 7
SELECT restrictive_pl(26);
\echo -- 8
SELECT restrictive_sql(27);
\echo -- 9
SELECT restrictive_sql(5000);
\echo -- 10
UPDATE restrictive SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE restrictive SET b = 'x' FROM (SELECT id AS k FROM restrictive WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE restrictive.id = s.k + 1 AND s.k = 24 RETURNING restrictive.id, v;
\echo -- 12
DELETE FROM restrictive x WHERE id = 23 AND EXISTS (SELECT 1 FROM restrictive y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE restrictive SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM restrictive WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE restrictive_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE restrictive_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE restrictive_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM restrictive_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO restrictive_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT restrictive_main_sql(25);
\echo -- 7
SELECT restrictive_main_pl(26);
\echo -- 8
SELECT restrictive_main_sql(27);
\echo -- 9
SELECT restrictive_main_sql(5000);
\echo -- 10
UPDATE restrictive_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE restrictive_main SET b = 'x' FROM (SELECT id AS k FROM restrictive_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE restrictive_main.id = s.k + 1 AND s.k = 24 RETURNING restrictive_main.id, v;
\echo -- 12
DELETE FROM restrictive_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM restrictive_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE restrictive_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM restrictive_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM restrictive r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM restrictive_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE restrictive_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE restrictive_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE restrictive_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM restrictive_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO restrictive_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT restrictive_sql(25);
\echo -- 7
SELECT restrictive_pl(26);
\echo -- 8
SELECT restrictive_sql(27);
\echo -- 9
SELECT restrictive_sql(5000);
\echo -- 10
UPDATE restrictive SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE restrictive SET b = 'x' FROM (SELECT id AS k FROM restrictive WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE restrictive.id = s.k + 1 AND s.k = 24 RETURNING restrictive.id, v;
\echo -- 12
DELETE FROM restrictive x WHERE id = 23 AND EXISTS (SELECT 1 FROM restrictive y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE restrictive SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM restrictive WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE restrictive_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE restrictive_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE restrictive_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM restrictive_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO restrictive_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT restrictive_f_sql(25);
\echo -- 7
SELECT restrictive_f_pl(26);
\echo -- 8
SELECT restrictive_f_sql(27);
\echo -- 9
SELECT restrictive_f_sql(5000);
\echo -- 10
UPDATE restrictive_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE restrictive_f SET b = 'x' FROM (SELECT id AS k FROM restrictive_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE restrictive_f.id = s.k + 1 AND s.k = 24 RETURNING restrictive_f.id, v;
\echo -- 12
DELETE FROM restrictive_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM restrictive_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE restrictive_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM restrictive_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM restrictive r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM restrictive_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW retyped_v AS SELECT id, zebra AS stripes, b FROM retyped WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW retyped_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM retyped;
GRANT SELECT, INSERT, UPDATE, DELETE ON retyped_v, retyped_i TO rb_ap_bob;
CREATE FUNCTION retyped_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE retyped SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION retyped_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE retyped SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW retyped_main_v AS SELECT id, zebra AS stripes, b FROM retyped_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW retyped_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM retyped_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON retyped_main_v, retyped_main_i TO rb_ap_bob;
CREATE FUNCTION retyped_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE retyped_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION retyped_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE retyped_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW retyped_f_v AS SELECT id, zebra AS stripes, b FROM retyped_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW retyped_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM retyped_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON retyped_f_v, retyped_f_i TO rb_ap_bob;
CREATE FUNCTION retyped_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE retyped_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION retyped_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE retyped_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE retyped_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE retyped_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE retyped_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM retyped_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO retyped_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT retyped_sql(25);
\echo -- 7
SELECT retyped_pl(26);
\echo -- 8
SELECT retyped_sql(27);
\echo -- 9
SELECT retyped_sql(5000);
\echo -- 10
UPDATE retyped SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE retyped SET b = 'x' FROM (SELECT id AS k FROM retyped WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE retyped.id = s.k + 1 AND s.k = 24 RETURNING retyped.id, v;
\echo -- 12
DELETE FROM retyped x WHERE id = 23 AND EXISTS (SELECT 1 FROM retyped y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE retyped SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM retyped WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE retyped_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE retyped_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE retyped_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM retyped_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO retyped_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT retyped_main_sql(25);
\echo -- 7
SELECT retyped_main_pl(26);
\echo -- 8
SELECT retyped_main_sql(27);
\echo -- 9
SELECT retyped_main_sql(5000);
\echo -- 10
UPDATE retyped_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE retyped_main SET b = 'x' FROM (SELECT id AS k FROM retyped_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE retyped_main.id = s.k + 1 AND s.k = 24 RETURNING retyped_main.id, v;
\echo -- 12
DELETE FROM retyped_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM retyped_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE retyped_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM retyped_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM retyped r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM retyped_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE retyped_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE retyped_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE retyped_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM retyped_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO retyped_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT retyped_sql(25);
\echo -- 7
SELECT retyped_pl(26);
\echo -- 8
SELECT retyped_sql(27);
\echo -- 9
SELECT retyped_sql(5000);
\echo -- 10
UPDATE retyped SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE retyped SET b = 'x' FROM (SELECT id AS k FROM retyped WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE retyped.id = s.k + 1 AND s.k = 24 RETURNING retyped.id, v;
\echo -- 12
DELETE FROM retyped x WHERE id = 23 AND EXISTS (SELECT 1 FROM retyped y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE retyped SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM retyped WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE retyped_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE retyped_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE retyped_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM retyped_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO retyped_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT retyped_f_sql(25);
\echo -- 7
SELECT retyped_f_pl(26);
\echo -- 8
SELECT retyped_f_sql(27);
\echo -- 9
SELECT retyped_f_sql(5000);
\echo -- 10
UPDATE retyped_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE retyped_f SET b = 'x' FROM (SELECT id AS k FROM retyped_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE retyped_f.id = s.k + 1 AND s.k = 24 RETURNING retyped_f.id, v;
\echo -- 12
DELETE FROM retyped_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM retyped_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE retyped_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM retyped_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM retyped r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM retyped_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW renamed_v AS SELECT id, zebra AS stripes, b FROM renamed WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW renamed_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM renamed;
GRANT SELECT, INSERT, UPDATE, DELETE ON renamed_v, renamed_i TO rb_ap_bob;
CREATE FUNCTION renamed_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE renamed SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION renamed_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE renamed SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW renamed_main_v AS SELECT id, zebra AS stripes, b FROM renamed_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW renamed_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM renamed_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON renamed_main_v, renamed_main_i TO rb_ap_bob;
CREATE FUNCTION renamed_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE renamed_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION renamed_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE renamed_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW renamed_f_v AS SELECT id, zebra AS stripes, b FROM renamed_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW renamed_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM renamed_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON renamed_f_v, renamed_f_i TO rb_ap_bob;
CREATE FUNCTION renamed_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE renamed_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION renamed_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE renamed_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE renamed_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE renamed_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE renamed_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM renamed_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO renamed_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT renamed_sql(25);
\echo -- 7
SELECT renamed_pl(26);
\echo -- 8
SELECT renamed_sql(27);
\echo -- 9
SELECT renamed_sql(5000);
\echo -- 10
UPDATE renamed SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE renamed SET b = 'x' FROM (SELECT id AS k FROM renamed WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE renamed.id = s.k + 1 AND s.k = 24 RETURNING renamed.id, v;
\echo -- 12
DELETE FROM renamed x WHERE id = 23 AND EXISTS (SELECT 1 FROM renamed y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE renamed SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM renamed WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE renamed_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE renamed_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE renamed_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM renamed_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO renamed_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT renamed_main_sql(25);
\echo -- 7
SELECT renamed_main_pl(26);
\echo -- 8
SELECT renamed_main_sql(27);
\echo -- 9
SELECT renamed_main_sql(5000);
\echo -- 10
UPDATE renamed_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE renamed_main SET b = 'x' FROM (SELECT id AS k FROM renamed_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE renamed_main.id = s.k + 1 AND s.k = 24 RETURNING renamed_main.id, v;
\echo -- 12
DELETE FROM renamed_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM renamed_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE renamed_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM renamed_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM renamed r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM renamed_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE renamed_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE renamed_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE renamed_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM renamed_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO renamed_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT renamed_sql(25);
\echo -- 7
SELECT renamed_pl(26);
\echo -- 8
SELECT renamed_sql(27);
\echo -- 9
SELECT renamed_sql(5000);
\echo -- 10
UPDATE renamed SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE renamed SET b = 'x' FROM (SELECT id AS k FROM renamed WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE renamed.id = s.k + 1 AND s.k = 24 RETURNING renamed.id, v;
\echo -- 12
DELETE FROM renamed x WHERE id = 23 AND EXISTS (SELECT 1 FROM renamed y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE renamed SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM renamed WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE renamed_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE renamed_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE renamed_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM renamed_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO renamed_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT renamed_f_sql(25);
\echo -- 7
SELECT renamed_f_pl(26);
\echo -- 8
SELECT renamed_f_sql(27);
\echo -- 9
SELECT renamed_f_sql(5000);
\echo -- 10
UPDATE renamed_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE renamed_f SET b = 'x' FROM (SELECT id AS k FROM renamed_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE renamed_f.id = s.k + 1 AND s.k = 24 RETURNING renamed_f.id, v;
\echo -- 12
DELETE FROM renamed_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM renamed_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE renamed_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM renamed_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM renamed r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM renamed_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW generated_v AS SELECT id, zebra AS stripes, b FROM generated WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW generated_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM generated;
GRANT SELECT, INSERT, UPDATE, DELETE ON generated_v, generated_i TO rb_ap_bob;
CREATE FUNCTION generated_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE generated SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION generated_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE generated SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW generated_main_v AS SELECT id, zebra AS stripes, b FROM generated_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW generated_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM generated_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON generated_main_v, generated_main_i TO rb_ap_bob;
CREATE FUNCTION generated_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE generated_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION generated_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE generated_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW generated_f_v AS SELECT id, zebra AS stripes, b FROM generated_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW generated_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM generated_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON generated_f_v, generated_f_i TO rb_ap_bob;
CREATE FUNCTION generated_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE generated_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION generated_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE generated_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE generated_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE generated_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE generated_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM generated_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO generated_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT generated_sql(25);
\echo -- 7
SELECT generated_pl(26);
\echo -- 8
SELECT generated_sql(27);
\echo -- 9
SELECT generated_sql(5000);
\echo -- 10
UPDATE generated SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE generated SET b = 'x' FROM (SELECT id AS k FROM generated WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE generated.id = s.k + 1 AND s.k = 24 RETURNING generated.id, v;
\echo -- 12
DELETE FROM generated x WHERE id = 23 AND EXISTS (SELECT 1 FROM generated y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE generated SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM generated WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE generated_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE generated_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE generated_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM generated_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO generated_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT generated_main_sql(25);
\echo -- 7
SELECT generated_main_pl(26);
\echo -- 8
SELECT generated_main_sql(27);
\echo -- 9
SELECT generated_main_sql(5000);
\echo -- 10
UPDATE generated_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE generated_main SET b = 'x' FROM (SELECT id AS k FROM generated_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE generated_main.id = s.k + 1 AND s.k = 24 RETURNING generated_main.id, v;
\echo -- 12
DELETE FROM generated_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM generated_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE generated_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM generated_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM generated r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM generated_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE generated_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE generated_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE generated_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM generated_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO generated_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT generated_sql(25);
\echo -- 7
SELECT generated_pl(26);
\echo -- 8
SELECT generated_sql(27);
\echo -- 9
SELECT generated_sql(5000);
\echo -- 10
UPDATE generated SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE generated SET b = 'x' FROM (SELECT id AS k FROM generated WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE generated.id = s.k + 1 AND s.k = 24 RETURNING generated.id, v;
\echo -- 12
DELETE FROM generated x WHERE id = 23 AND EXISTS (SELECT 1 FROM generated y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE generated SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM generated WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE generated_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE generated_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE generated_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM generated_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO generated_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT generated_f_sql(25);
\echo -- 7
SELECT generated_f_pl(26);
\echo -- 8
SELECT generated_f_sql(27);
\echo -- 9
SELECT generated_f_sql(5000);
\echo -- 10
UPDATE generated_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE generated_f SET b = 'x' FROM (SELECT id AS k FROM generated_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE generated_f.id = s.k + 1 AND s.k = 24 RETURNING generated_f.id, v;
\echo -- 12
DELETE FROM generated_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM generated_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE generated_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM generated_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM generated r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM generated_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW per_command_v AS SELECT id, zebra AS stripes, b FROM per_command WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW per_command_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM per_command;
GRANT SELECT, INSERT, UPDATE, DELETE ON per_command_v, per_command_i TO rb_ap_bob;
CREATE FUNCTION per_command_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE per_command SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION per_command_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE per_command SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW per_command_main_v AS SELECT id, zebra AS stripes, b FROM per_command_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW per_command_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM per_command_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON per_command_main_v, per_command_main_i TO rb_ap_bob;
CREATE FUNCTION per_command_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE per_command_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION per_command_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE per_command_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW per_command_f_v AS SELECT id, zebra AS stripes, b FROM per_command_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW per_command_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM per_command_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON per_command_f_v, per_command_f_i TO rb_ap_bob;
CREATE FUNCTION per_command_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE per_command_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION per_command_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE per_command_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE per_command_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE per_command_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE per_command_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM per_command_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO per_command_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT per_command_sql(25);
\echo -- 7
SELECT per_command_pl(26);
\echo -- 8
SELECT per_command_sql(27);
\echo -- 9
SELECT per_command_sql(5000);
\echo -- 10
UPDATE per_command SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE per_command SET b = 'x' FROM (SELECT id AS k FROM per_command WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE per_command.id = s.k + 1 AND s.k = 24 RETURNING per_command.id, v;
\echo -- 12
DELETE FROM per_command x WHERE id = 23 AND EXISTS (SELECT 1 FROM per_command y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE per_command SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM per_command WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE per_command_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE per_command_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE per_command_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM per_command_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO per_command_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT per_command_main_sql(25);
\echo -- 7
SELECT per_command_main_pl(26);
\echo -- 8
SELECT per_command_main_sql(27);
\echo -- 9
SELECT per_command_main_sql(5000);
\echo -- 10
UPDATE per_command_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE per_command_main SET b = 'x' FROM (SELECT id AS k FROM per_command_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE per_command_main.id = s.k + 1 AND s.k = 24 RETURNING per_command_main.id, v;
\echo -- 12
DELETE FROM per_command_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM per_command_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE per_command_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM per_command_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM per_command r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM per_command_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE per_command_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE per_command_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE per_command_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM per_command_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO per_command_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT per_command_sql(25);
\echo -- 7
SELECT per_command_pl(26);
\echo -- 8
SELECT per_command_sql(27);
\echo -- 9
SELECT per_command_sql(5000);
\echo -- 10
UPDATE per_command SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE per_command SET b = 'x' FROM (SELECT id AS k FROM per_command WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE per_command.id = s.k + 1 AND s.k = 24 RETURNING per_command.id, v;
\echo -- 12
DELETE FROM per_command x WHERE id = 23 AND EXISTS (SELECT 1 FROM per_command y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE per_command SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM per_command WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE per_command_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE per_command_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE per_command_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM per_command_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO per_command_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT per_command_f_sql(25);
\echo -- 7
SELECT per_command_f_pl(26);
\echo -- 8
SELECT per_command_f_sql(27);
\echo -- 9
SELECT per_command_f_sql(5000);
\echo -- 10
UPDATE per_command_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE per_command_f SET b = 'x' FROM (SELECT id AS k FROM per_command_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE per_command_f.id = s.k + 1 AND s.k = 24 RETURNING per_command_f.id, v;
\echo -- 12
DELETE FROM per_command_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM per_command_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE per_command_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM per_command_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM per_command r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM per_command_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW bob_owned_v AS SELECT id, zebra AS stripes, b FROM bob_owned WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW bob_owned_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM bob_owned;
GRANT SELECT, INSERT, UPDATE, DELETE ON bob_owned_v, bob_owned_i TO rb_ap_bob;
CREATE FUNCTION bob_owned_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE bob_owned SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION bob_owned_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE bob_owned SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW bob_owned_main_v AS SELECT id, zebra AS stripes, b FROM bob_owned_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW bob_owned_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM bob_owned_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON bob_owned_main_v, bob_owned_main_i TO rb_ap_bob;
CREATE FUNCTION bob_owned_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE bob_owned_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION bob_owned_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE bob_owned_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW bob_owned_f_v AS SELECT id, zebra AS stripes, b FROM bob_owned_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW bob_owned_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM bob_owned_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON bob_owned_f_v, bob_owned_f_i TO rb_ap_bob;
CREATE FUNCTION bob_owned_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE bob_owned_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION bob_owned_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE bob_owned_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE bob_owned_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE bob_owned_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE bob_owned_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM bob_owned_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO bob_owned_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT bob_owned_sql(25);
\echo -- 7
SELECT bob_owned_pl(26);
\echo -- 8
SELECT bob_owned_sql(27);
\echo -- 9
SELECT bob_owned_sql(5000);
\echo -- 10
UPDATE bob_owned SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE bob_owned SET b = 'x' FROM (SELECT id AS k FROM bob_owned WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE bob_owned.id = s.k + 1 AND s.k = 24 RETURNING bob_owned.id, v;
\echo -- 12
DELETE FROM bob_owned x WHERE id = 23 AND EXISTS (SELECT 1 FROM bob_owned y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE bob_owned SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM bob_owned WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE bob_owned_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE bob_owned_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE bob_owned_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM bob_owned_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO bob_owned_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT bob_owned_main_sql(25);
\echo -- 7
SELECT bob_owned_main_pl(26);
\echo -- 8
SELECT bob_owned_main_sql(27);
\echo -- 9
SELECT bob_owned_main_sql(5000);
\echo -- 10
UPDATE bob_owned_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE bob_owned_main SET b = 'x' FROM (SELECT id AS k FROM bob_owned_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE bob_owned_main.id = s.k + 1 AND s.k = 24 RETURNING bob_owned_main.id, v;
\echo -- 12
DELETE FROM bob_owned_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM bob_owned_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE bob_owned_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM bob_owned_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM bob_owned r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM bob_owned_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE bob_owned_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE bob_owned_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE bob_owned_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM bob_owned_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO bob_owned_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT bob_owned_sql(25);
\echo -- 7
SELECT bob_owned_pl(26);
\echo -- 8
SELECT bob_owned_sql(27);
\echo -- 9
SELECT bob_owned_sql(5000);
\echo -- 10
UPDATE bob_owned SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE bob_owned SET b = 'x' FROM (SELECT id AS k FROM bob_owned WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE bob_owned.id = s.k + 1 AND s.k = 24 RETURNING bob_owned.id, v;
\echo -- 12
DELETE FROM bob_owned x WHERE id = 23 AND EXISTS (SELECT 1 FROM bob_owned y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE bob_owned SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM bob_owned WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE bob_owned_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE bob_owned_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE bob_owned_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM bob_owned_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO bob_owned_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT bob_owned_f_sql(25);
\echo -- 7
SELECT bob_owned_f_pl(26);
\echo -- 8
SELECT bob_owned_f_sql(27);
\echo -- 9
SELECT bob_owned_f_sql(5000);
\echo -- 10
UPDATE bob_owned_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE bob_owned_f SET b = 'x' FROM (SELECT id AS k FROM bob_owned_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE bob_owned_f.id = s.k + 1 AND s.k = 24 RETURNING bob_owned_f.id, v;
\echo -- 12
DELETE FROM bob_owned_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM bob_owned_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE bob_owned_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM bob_owned_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM bob_owned r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM bob_owned_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW virtual_v AS SELECT id, zebra AS stripes, b FROM virtual WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW virtual_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM virtual;
GRANT SELECT, INSERT, UPDATE, DELETE ON virtual_v, virtual_i TO rb_ap_bob;
CREATE FUNCTION virtual_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE virtual SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION virtual_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE virtual SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW virtual_main_v AS SELECT id, zebra AS stripes, b FROM virtual_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW virtual_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM virtual_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON virtual_main_v, virtual_main_i TO rb_ap_bob;
CREATE FUNCTION virtual_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE virtual_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION virtual_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE virtual_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW virtual_f_v AS SELECT id, zebra AS stripes, b FROM virtual_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW virtual_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM virtual_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON virtual_f_v, virtual_f_i TO rb_ap_bob;
CREATE FUNCTION virtual_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE virtual_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION virtual_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE virtual_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE virtual_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE virtual_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE virtual_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM virtual_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO virtual_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT virtual_sql(25);
\echo -- 7
SELECT virtual_pl(26);
\echo -- 8
SELECT virtual_sql(27);
\echo -- 9
SELECT virtual_sql(5000);
\echo -- 10
UPDATE virtual SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE virtual SET b = 'x' FROM (SELECT id AS k FROM virtual WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE virtual.id = s.k + 1 AND s.k = 24 RETURNING virtual.id, v;
\echo -- 12
DELETE FROM virtual x WHERE id = 23 AND EXISTS (SELECT 1 FROM virtual y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE virtual SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM virtual WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE virtual_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE virtual_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE virtual_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM virtual_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO virtual_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT virtual_main_sql(25);
\echo -- 7
SELECT virtual_main_pl(26);
\echo -- 8
SELECT virtual_main_sql(27);
\echo -- 9
SELECT virtual_main_sql(5000);
\echo -- 10
UPDATE virtual_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE virtual_main SET b = 'x' FROM (SELECT id AS k FROM virtual_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE virtual_main.id = s.k + 1 AND s.k = 24 RETURNING virtual_main.id, v;
\echo -- 12
DELETE FROM virtual_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM virtual_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE virtual_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM virtual_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM virtual r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM virtual_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE virtual_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE virtual_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE virtual_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM virtual_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO virtual_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT virtual_sql(25);
\echo -- 7
SELECT virtual_pl(26);
\echo -- 8
SELECT virtual_sql(27);
\echo -- 9
SELECT virtual_sql(5000);
\echo -- 10
UPDATE virtual SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE virtual SET b = 'x' FROM (SELECT id AS k FROM virtual WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE virtual.id = s.k + 1 AND s.k = 24 RETURNING virtual.id, v;
\echo -- 12
DELETE FROM virtual x WHERE id = 23 AND EXISTS (SELECT 1 FROM virtual y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE virtual SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM virtual WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE virtual_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE virtual_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE virtual_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM virtual_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO virtual_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT virtual_f_sql(25);
\echo -- 7
SELECT virtual_f_pl(26);
\echo -- 8
SELECT virtual_f_sql(27);
\echo -- 9
SELECT virtual_f_sql(5000);
\echo -- 10
UPDATE virtual_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE virtual_f SET b = 'x' FROM (SELECT id AS k FROM virtual_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE virtual_f.id = s.k + 1 AND s.k = 24 RETURNING virtual_f.id, v;
\echo -- 12
DELETE FROM virtual_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM virtual_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE virtual_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM virtual_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM virtual r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM virtual_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW altered_v AS SELECT id, zebra AS stripes, b FROM altered WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW altered_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM altered;
GRANT SELECT, INSERT, UPDATE, DELETE ON altered_v, altered_i TO rb_ap_bob;
CREATE FUNCTION altered_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE altered SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION altered_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE altered SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW altered_main_v AS SELECT id, zebra AS stripes, b FROM altered_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW altered_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM altered_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON altered_main_v, altered_main_i TO rb_ap_bob;
CREATE FUNCTION altered_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE altered_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION altered_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE altered_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW altered_f_v AS SELECT id, zebra AS stripes, b FROM altered_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW altered_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM altered_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON altered_f_v, altered_f_i TO rb_ap_bob;
CREATE FUNCTION altered_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE altered_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION altered_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE altered_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE altered_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE altered_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE altered_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM altered_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO altered_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT altered_sql(25);
\echo -- 7
SELECT altered_pl(26);
\echo -- 8
SELECT altered_sql(27);
\echo -- 9
SELECT altered_sql(5000);
\echo -- 10
UPDATE altered SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE altered SET b = 'x' FROM (SELECT id AS k FROM altered WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE altered.id = s.k + 1 AND s.k = 24 RETURNING altered.id, v;
\echo -- 12
DELETE FROM altered x WHERE id = 23 AND EXISTS (SELECT 1 FROM altered y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE altered SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM altered WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE altered_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE altered_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE altered_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM altered_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO altered_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT altered_main_sql(25);
\echo -- 7
SELECT altered_main_pl(26);
\echo -- 8
SELECT altered_main_sql(27);
\echo -- 9
SELECT altered_main_sql(5000);
\echo -- 10
UPDATE altered_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE altered_main SET b = 'x' FROM (SELECT id AS k FROM altered_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE altered_main.id = s.k + 1 AND s.k = 24 RETURNING altered_main.id, v;
\echo -- 12
DELETE FROM altered_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM altered_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE altered_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM altered_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM altered r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM altered_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE altered_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE altered_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE altered_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM altered_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO altered_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT altered_sql(25);
\echo -- 7
SELECT altered_pl(26);
\echo -- 8
SELECT altered_sql(27);
\echo -- 9
SELECT altered_sql(5000);
\echo -- 10
UPDATE altered SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE altered SET b = 'x' FROM (SELECT id AS k FROM altered WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE altered.id = s.k + 1 AND s.k = 24 RETURNING altered.id, v;
\echo -- 12
DELETE FROM altered x WHERE id = 23 AND EXISTS (SELECT 1 FROM altered y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE altered SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM altered WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE altered_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE altered_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE altered_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM altered_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO altered_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT altered_f_sql(25);
\echo -- 7
SELECT altered_f_pl(26);
\echo -- 8
SELECT altered_f_sql(27);
\echo -- 9
SELECT altered_f_sql(5000);
\echo -- 10
UPDATE altered_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE altered_f SET b = 'x' FROM (SELECT id AS k FROM altered_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE altered_f.id = s.k + 1 AND s.k = 24 RETURNING altered_f.id, v;
\echo -- 12
DELETE FROM altered_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM altered_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE altered_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM altered_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM altered r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM altered_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW column_grants_v AS SELECT id, zebra AS stripes, b FROM column_grants WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW column_grants_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM column_grants;
GRANT SELECT, INSERT, UPDATE, DELETE ON column_grants_v, column_grants_i TO rb_ap_bob;
CREATE FUNCTION column_grants_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE column_grants SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION column_grants_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE column_grants SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW column_grants_main_v AS SELECT id, zebra AS stripes, b FROM column_grants_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW column_grants_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM column_grants_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON column_grants_main_v, column_grants_main_i TO rb_ap_bob;
CREATE FUNCTION column_grants_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE column_grants_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION column_grants_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE column_grants_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW column_grants_f_v AS SELECT id, zebra AS stripes, b FROM column_grants_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW column_grants_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM column_grants_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON column_grants_f_v, column_grants_f_i TO rb_ap_bob;
CREATE FUNCTION column_grants_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE column_grants_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION column_grants_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE column_grants_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE column_grants_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE column_grants_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE column_grants_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM column_grants_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO column_grants_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT column_grants_sql(25);
\echo -- 7
SELECT column_grants_pl(26);
\echo -- 8
SELECT column_grants_sql(27);
\echo -- 9
SELECT column_grants_sql(5000);
\echo -- 10
UPDATE column_grants SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE column_grants SET b = 'x' FROM (SELECT id AS k FROM column_grants WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE column_grants.id = s.k + 1 AND s.k = 24 RETURNING column_grants.id, v;
\echo -- 12
DELETE FROM column_grants x WHERE id = 23 AND EXISTS (SELECT 1 FROM column_grants y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE column_grants SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM column_grants WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE column_grants_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE column_grants_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE column_grants_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM column_grants_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO column_grants_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT column_grants_main_sql(25);
\echo -- 7
SELECT column_grants_main_pl(26);
\echo -- 8
SELECT column_grants_main_sql(27);
\echo -- 9
SELECT column_grants_main_sql(5000);
\echo -- 10
UPDATE column_grants_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE column_grants_main SET b = 'x' FROM (SELECT id AS k FROM column_grants_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE column_grants_main.id = s.k + 1 AND s.k = 24 RETURNING column_grants_main.id, v;
\echo -- 12
DELETE FROM column_grants_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM column_grants_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE column_grants_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM column_grants_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM column_grants r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM column_grants_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE column_grants_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE column_grants_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE column_grants_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM column_grants_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO column_grants_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT column_grants_sql(25);
\echo -- 7
SELECT column_grants_pl(26);
\echo -- 8
SELECT column_grants_sql(27);
\echo -- 9
SELECT column_grants_sql(5000);
\echo -- 10
UPDATE column_grants SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE column_grants SET b = 'x' FROM (SELECT id AS k FROM column_grants WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE column_grants.id = s.k + 1 AND s.k = 24 RETURNING column_grants.id, v;
\echo -- 12
DELETE FROM column_grants x WHERE id = 23 AND EXISTS (SELECT 1 FROM column_grants y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE column_grants SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM column_grants WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE column_grants_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE column_grants_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE column_grants_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM column_grants_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO column_grants_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT column_grants_f_sql(25);
\echo -- 7
SELECT column_grants_f_pl(26);
\echo -- 8
SELECT column_grants_f_sql(27);
\echo -- 9
SELECT column_grants_f_sql(5000);
\echo -- 10
UPDATE column_grants_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE column_grants_f SET b = 'x' FROM (SELECT id AS k FROM column_grants_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE column_grants_f.id = s.k + 1 AND s.k = 24 RETURNING column_grants_f.id, v;
\echo -- 12
DELETE FROM column_grants_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM column_grants_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE column_grants_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM column_grants_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM column_grants r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM column_grants_f r;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW shifted_v AS SELECT id, zebra AS stripes, b FROM shifted WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW shifted_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM shifted;
GRANT SELECT, INSERT, UPDATE, DELETE ON shifted_v, shifted_i TO rb_ap_bob;
CREATE FUNCTION shifted_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE shifted SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION shifted_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE shifted SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW shifted_main_v AS SELECT id, zebra AS stripes, b FROM shifted_main WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW shifted_main_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM shifted_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON shifted_main_v, shifted_main_i TO rb_ap_bob;
CREATE FUNCTION shifted_main_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE shifted_main SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION shifted_main_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE shifted_main SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW shifted_f_v AS SELECT id, zebra AS stripes, b FROM shifted_f WHERE id > 0 WITH CHECK OPTION;
CREATE VIEW shifted_f_i WITH (security_invoker) AS SELECT id, zebra AS stripes, b FROM shifted_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON shifted_f_v, shifted_f_i TO rb_ap_bob;
CREATE FUNCTION shifted_f_sql(k int) RETURNS SETOF int LANGUAGE sql AS 'UPDATE shifted_f SET b = ''sql'' WHERE id = k RETURNING zebra';
CREATE FUNCTION shifted_f_pl(k int) RETURNS int LANGUAGE plpgsql AS 'DECLARE n int; BEGIN UPDATE shifted_f SET b = ''pl'' WHERE id = k; GET DIAGNOSTICS n = ROW_COUNT; RETURN n; END';
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE shifted_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE shifted_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE shifted_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM shifted_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO shifted_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT shifted_sql(25);
\echo -- 7
SELECT shifted_pl(26);
\echo -- 8
SELECT shifted_sql(27);
\echo -- 9
SELECT shifted_sql(5000);
\echo -- 10
UPDATE shifted SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE shifted SET b = 'x' FROM (SELECT id AS k FROM shifted WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE shifted.id = s.k + 1 AND s.k = 24 RETURNING shifted.id, v;
\echo -- 12
DELETE FROM shifted x WHERE id = 23 AND EXISTS (SELECT 1 FROM shifted y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE shifted SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM shifted WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE shifted_main_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE shifted_main_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE shifted_main_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM shifted_main_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO shifted_main_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT shifted_main_sql(25);
\echo -- 7
SELECT shifted_main_pl(26);
\echo -- 8
SELECT shifted_main_sql(27);
\echo -- 9
SELECT shifted_main_sql(5000);
\echo -- 10
UPDATE shifted_main SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE shifted_main SET b = 'x' FROM (SELECT id AS k FROM shifted_main WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE shifted_main.id = s.k + 1 AND s.k = 24 RETURNING shifted_main.id, v;
\echo -- 12
DELETE FROM shifted_main x WHERE id = 23 AND EXISTS (SELECT 1 FROM shifted_main y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE shifted_main SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM shifted_main WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM shifted r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM shifted_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE shifted_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE shifted_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE shifted_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM shifted_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO shifted_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT shifted_sql(25);
\echo -- 7
SELECT shifted_pl(26);
\echo -- 8
SELECT shifted_sql(27);
\echo -- 9
SELECT shifted_sql(5000);
\echo -- 10
UPDATE shifted SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE shifted SET b = 'x' FROM (SELECT id AS k FROM shifted WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE shifted.id = s.k + 1 AND s.k = 24 RETURNING shifted.id, v;
\echo -- 12
DELETE FROM shifted x WHERE id = 23 AND EXISTS (SELECT 1 FROM shifted y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE shifted SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM shifted WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET ROLE rb_ap_bob;
\echo -- 1
UPDATE shifted_f_v SET b = 'v' WHERE id = 7 RETURNING id, stripes;
\echo -- 2
UPDATE shifted_f_i SET b = 'i' WHERE id IN (7, 8) AND stripes > 3 RETURNING id, stripes \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE shifted_f_i SET stripes = 1000 WHERE id = 8;
\echo -- 4
DELETE FROM shifted_f_i WHERE id = 10 AND stripes < 900 RETURNING stripes;
\echo -- 5
INSERT INTO shifted_f_i (id, stripes) VALUES (9, 8) ON CONFLICT (id) DO UPDATE SET stripes = 9 RETURNING id, stripes;
\echo -- 6
SELECT shifted_f_sql(25);
\echo -- 7
SELECT shifted_f_pl(26);
\echo -- 8
SELECT shifted_f_sql(27);
\echo -- 9
SELECT shifted_f_sql(5000);
\echo -- 10
UPDATE shifted_f SET (b, c) = (SELECT 'row', 7) WHERE id = 24 RETURNING b, c;
\echo -- 11
UPDATE shifted_f SET b = 'x' FROM (SELECT id AS k FROM shifted_f WHERE zebra > 3) s JOIN allowed w ON w.v = s.k WHERE shifted_f.id = s.k + 1 AND s.k = 24 RETURNING shifted_f.id, v;
\echo -- 12
DELETE FROM shifted_f x WHERE id = 23 AND EXISTS (SELECT 1 FROM shifted_f y WHERE y.id = x.id + 1 AND y.zebra > 3) RETURNING id;
\echo -- 13
WITH u AS (UPDATE shifted_f SET c = 1 WHERE id = 7 RETURNING id), d AS (DELETE FROM shifted_f WHERE id = 8 RETURNING zebra) SELECT * FROM u, d;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM shifted r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM shifted_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE enabled_again SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE enabled_again_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE enabled_again SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE enabled_again_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM enabled_again WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE enabled_again SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE enabled_again SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM enabled_again WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO enabled_again x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO enabled_again x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO enabled_again (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO enabled_again (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM enabled_again WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE enabled_again SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM enabled_again_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE enabled_again_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE enabled_again_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM enabled_again_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO enabled_again_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO enabled_again_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO enabled_again_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO enabled_again_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM enabled_again_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE enabled_again_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM enabled_again r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM enabled_again_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM enabled_again WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE enabled_again SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE enabled_again SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM enabled_again WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO enabled_again x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO enabled_again x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO enabled_again (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO enabled_again (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM enabled_again WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE enabled_again SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM enabled_again_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE enabled_again_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE enabled_again_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM enabled_again_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO enabled_again_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO enabled_again_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO enabled_again_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO enabled_again_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM enabled_again_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE enabled_again_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM enabled_again r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM enabled_again_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE gap_enabled_again SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE gap_enabled_again_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE gap_enabled_again SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE gap_enabled_again_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM gap_enabled_again WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE gap_enabled_again SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE gap_enabled_again SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM gap_enabled_again WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO gap_enabled_again x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO gap_enabled_again x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO gap_enabled_again (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO gap_enabled_again (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM gap_enabled_again WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE gap_enabled_again SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM gap_enabled_again_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE gap_enabled_again_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE gap_enabled_again_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM gap_enabled_again_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO gap_enabled_again_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO gap_enabled_again_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO gap_enabled_again_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO gap_enabled_again_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM gap_enabled_again_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE gap_enabled_again_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM gap_enabled_again r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM gap_enabled_again_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM gap_enabled_again WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE gap_enabled_again SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE gap_enabled_again SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM gap_enabled_again WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO gap_enabled_again x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO gap_enabled_again x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO gap_enabled_again (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO gap_enabled_again (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM gap_enabled_again WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE gap_enabled_again SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM gap_enabled_again_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE gap_enabled_again_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE gap_enabled_again_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM gap_enabled_again_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO gap_enabled_again_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO gap_enabled_again_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO gap_enabled_again_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO gap_enabled_again_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM gap_enabled_again_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE gap_enabled_again_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM gap_enabled_again r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM gap_enabled_again_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE added SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE added_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE added SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE added_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM added WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE added SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE added SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM added WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO added x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO added x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO added (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO added (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM added WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE added SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM added_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE added_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE added_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM added_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO added_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO added_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO added_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO added_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM added_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE added_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM added r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM added_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM added WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE added SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE added SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM added WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO added x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO added x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO added (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO added (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM added WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE added SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM added_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE added_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE added_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM added_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO added_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO added_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO added_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO added_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM added_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE added_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM added r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM added_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE after_gap SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE after_gap_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE after_gap SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE after_gap_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM after_gap WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE after_gap SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_gap SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM after_gap WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO after_gap x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO after_gap x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO after_gap (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO after_gap (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM after_gap WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE after_gap SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM after_gap_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE after_gap_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_gap_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM after_gap_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO after_gap_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO after_gap_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO after_gap_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO after_gap_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM after_gap_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE after_gap_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_gap r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_gap_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM after_gap WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE after_gap SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_gap SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM after_gap WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO after_gap x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO after_gap x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO after_gap (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO after_gap (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM after_gap WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE after_gap SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM after_gap_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE after_gap_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_gap_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM after_gap_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO after_gap_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO after_gap_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO after_gap_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO after_gap_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM after_gap_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE after_gap_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_gap r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_gap_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE after_drop SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE after_drop_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE after_drop SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE after_drop_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM after_drop WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE after_drop SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_drop SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM after_drop WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO after_drop x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO after_drop x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO after_drop (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO after_drop (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM after_drop WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE after_drop SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM after_drop_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE after_drop_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_drop_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM after_drop_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO after_drop_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO after_drop_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO after_drop_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO after_drop_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM after_drop_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE after_drop_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_drop r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_drop_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM after_drop WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE after_drop SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_drop SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM after_drop WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO after_drop x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO after_drop x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO after_drop (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO after_drop (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM after_drop WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE after_drop SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM after_drop_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE after_drop_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE after_drop_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM after_drop_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO after_drop_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO after_drop_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO after_drop_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO after_drop_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM after_drop_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE after_drop_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_drop r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM after_drop_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE volatile SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE volatile_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE volatile SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE volatile_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM volatile WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE volatile SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE volatile SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM volatile WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO volatile x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO volatile x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO volatile (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO volatile (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM volatile WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE volatile SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM volatile_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE volatile_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE volatile_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM volatile_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO volatile_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO volatile_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO volatile_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO volatile_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM volatile_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE volatile_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM volatile r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM volatile_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM volatile WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE volatile SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE volatile SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM volatile WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO volatile x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO volatile x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO volatile (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO volatile (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM volatile WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE volatile SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM volatile_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE volatile_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE volatile_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM volatile_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO volatile_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO volatile_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO volatile_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO volatile_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM volatile_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE volatile_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM volatile r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM volatile_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE with_subquery SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE with_subquery_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE with_subquery SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE with_subquery_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM with_subquery WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE with_subquery SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE with_subquery SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM with_subquery WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO with_subquery x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO with_subquery x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO with_subquery (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO with_subquery (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM with_subquery WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE with_subquery SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM with_subquery_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE with_subquery_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE with_subquery_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM with_subquery_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO with_subquery_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO with_subquery_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO with_subquery_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO with_subquery_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM with_subquery_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE with_subquery_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM with_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM with_subquery_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM with_subquery WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE with_subquery SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE with_subquery SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM with_subquery WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO with_subquery x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO with_subquery x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO with_subquery (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO with_subquery (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM with_subquery WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE with_subquery SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM with_subquery_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE with_subquery_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE with_subquery_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM with_subquery_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO with_subquery_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO with_subquery_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO with_subquery_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO with_subquery_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM with_subquery_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE with_subquery_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM with_subquery r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM with_subquery_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE restrictive SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE restrictive_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE restrictive SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE restrictive_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM restrictive WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE restrictive SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE restrictive SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM restrictive WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO restrictive x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO restrictive x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO restrictive (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO restrictive (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM restrictive WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE restrictive SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM restrictive_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE restrictive_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE restrictive_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM restrictive_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO restrictive_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO restrictive_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO restrictive_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO restrictive_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM restrictive_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE restrictive_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM restrictive r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM restrictive_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM restrictive WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE restrictive SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE restrictive SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM restrictive WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO restrictive x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO restrictive x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO restrictive (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO restrictive (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM restrictive WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE restrictive SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM restrictive_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE restrictive_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE restrictive_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM restrictive_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO restrictive_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO restrictive_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO restrictive_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO restrictive_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM restrictive_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE restrictive_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM restrictive r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM restrictive_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE retyped SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE retyped_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE retyped SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE retyped_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM retyped WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE retyped SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE retyped SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM retyped WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO retyped x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO retyped x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO retyped (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO retyped (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM retyped WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE retyped SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM retyped_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE retyped_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE retyped_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM retyped_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO retyped_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO retyped_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO retyped_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO retyped_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM retyped_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE retyped_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM retyped r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM retyped_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM retyped WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE retyped SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE retyped SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM retyped WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO retyped x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO retyped x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO retyped (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO retyped (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM retyped WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE retyped SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM retyped_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE retyped_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE retyped_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM retyped_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO retyped_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO retyped_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO retyped_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO retyped_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM retyped_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE retyped_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM retyped r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM retyped_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE renamed SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE renamed_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE renamed SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE renamed_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM renamed WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE renamed SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE renamed SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM renamed WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO renamed x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO renamed x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO renamed (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO renamed (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM renamed WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE renamed SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM renamed_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE renamed_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE renamed_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM renamed_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO renamed_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO renamed_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO renamed_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO renamed_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM renamed_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE renamed_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM renamed r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM renamed_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM renamed WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE renamed SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE renamed SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM renamed WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO renamed x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO renamed x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO renamed (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO renamed (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM renamed WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE renamed SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM renamed_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE renamed_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE renamed_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM renamed_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO renamed_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO renamed_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO renamed_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO renamed_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM renamed_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE renamed_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM renamed r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM renamed_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE generated SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE generated_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE generated SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE generated_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM generated WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE generated SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE generated SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM generated WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO generated x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO generated x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO generated (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO generated (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM generated WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE generated SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM generated_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE generated_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE generated_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM generated_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO generated_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO generated_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO generated_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO generated_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM generated_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE generated_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM generated r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM generated_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM generated WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE generated SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE generated SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM generated WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO generated x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO generated x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO generated (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO generated (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM generated WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE generated SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM generated_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE generated_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE generated_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM generated_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO generated_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO generated_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO generated_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO generated_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM generated_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE generated_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM generated r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM generated_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE per_command SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE per_command_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE per_command SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE per_command_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM per_command WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE per_command SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE per_command SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM per_command WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO per_command x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO per_command x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO per_command (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO per_command (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM per_command WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE per_command SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM per_command_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE per_command_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE per_command_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM per_command_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO per_command_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO per_command_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO per_command_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO per_command_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM per_command_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE per_command_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM per_command r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM per_command_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM per_command WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE per_command SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE per_command SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM per_command WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO per_command x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO per_command x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO per_command (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO per_command (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM per_command WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE per_command SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM per_command_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE per_command_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE per_command_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM per_command_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO per_command_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO per_command_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO per_command_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO per_command_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM per_command_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE per_command_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM per_command r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM per_command_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE bob_owned SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE bob_owned_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE bob_owned SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE bob_owned_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM bob_owned WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE bob_owned SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE bob_owned SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM bob_owned WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO bob_owned x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO bob_owned x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO bob_owned (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO bob_owned (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM bob_owned WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE bob_owned SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM bob_owned_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE bob_owned_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE bob_owned_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM bob_owned_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO bob_owned_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO bob_owned_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO bob_owned_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO bob_owned_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM bob_owned_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE bob_owned_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM bob_owned r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM bob_owned_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM bob_owned WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE bob_owned SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE bob_owned SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM bob_owned WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO bob_owned x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO bob_owned x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO bob_owned (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO bob_owned (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM bob_owned WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE bob_owned SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM bob_owned_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE bob_owned_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE bob_owned_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM bob_owned_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO bob_owned_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO bob_owned_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO bob_owned_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO bob_owned_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM bob_owned_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE bob_owned_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM bob_owned r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM bob_owned_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE virtual SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE virtual_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE virtual SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE virtual_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM virtual WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE virtual SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE virtual SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM virtual WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO virtual x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO virtual x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO virtual (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO virtual (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM virtual WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE virtual SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM virtual_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE virtual_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE virtual_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM virtual_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO virtual_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO virtual_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO virtual_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO virtual_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM virtual_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE virtual_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM virtual r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM virtual_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM virtual WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE virtual SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE virtual SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM virtual WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO virtual x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO virtual x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO virtual (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO virtual (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM virtual WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE virtual SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM virtual_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE virtual_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE virtual_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM virtual_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO virtual_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO virtual_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO virtual_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO virtual_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM virtual_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE virtual_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM virtual r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM virtual_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE altered SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE altered_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE altered SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE altered_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM altered WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE altered SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE altered SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM altered WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO altered x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO altered x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO altered (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO altered (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM altered WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE altered SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM altered_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE altered_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE altered_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM altered_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO altered_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO altered_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO altered_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO altered_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM altered_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE altered_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM altered r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM altered_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM altered WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE altered SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE altered SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM altered WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO altered x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO altered x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO altered (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO altered (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM altered WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE altered SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM altered_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE altered_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE altered_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM altered_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO altered_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO altered_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO altered_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO altered_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM altered_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE altered_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM altered r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM altered_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE column_grants SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE column_grants_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE column_grants SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE column_grants_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM column_grants WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE column_grants SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE column_grants SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM column_grants WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO column_grants x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO column_grants x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO column_grants (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO column_grants (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM column_grants WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE column_grants SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM column_grants_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE column_grants_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE column_grants_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM column_grants_main WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO column_grants_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO column_grants_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO column_grants_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO column_grants_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM column_grants_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE column_grants_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM column_grants r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM column_grants_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM column_grants WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE column_grants SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE column_grants SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM column_grants WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO column_grants x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO column_grants x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO column_grants (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO column_grants (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM column_grants WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE column_grants SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM column_grants_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE column_grants_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE column_grants_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM column_grants_f WHERE id BETWEEN 2 AND 5 RETURNING id;
\echo -- 5
MERGE INTO column_grants_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO column_grants_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO column_grants_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO column_grants_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM column_grants_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE column_grants_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM column_grants r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM column_grants_f r;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE shifted SET zebra = 2 WHERE id BETWEEN 1 AND 4;
UPDATE shifted_main SET zebra = 2 WHERE id BETWEEN 1 AND 4;
SET rowbranch.branch = 'f';
UPDATE shifted SET zebra = 2 WHERE id BETWEEN 3 AND 6;
UPDATE shifted_f SET zebra = 2 WHERE id BETWEEN 3 AND 6;
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM shifted WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE shifted SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE shifted SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM shifted WHERE id BETWEEN 2 AND 5 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 5
MERGE INTO shifted x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO shifted x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO shifted (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO shifted (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM shifted WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE shifted SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM shifted_main WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE shifted_main SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE shifted_main SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM shifted_main WHERE id BETWEEN 2 AND 5 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 5
MERGE INTO shifted_main x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO shifted_main x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO shifted_main (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO shifted_main (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM shifted_main WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE shifted_main SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM shifted r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM shifted_main r;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM shifted WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE shifted SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE shifted SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM shifted WHERE id BETWEEN 2 AND 5 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 5
MERGE INTO shifted x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO shifted x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO shifted (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO shifted (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM shifted WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE shifted SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET ROLE rb_ap_bob;
\echo -- 1
SELECT id FROM shifted_f WHERE id < 8 ORDER BY id;
\echo -- 2
UPDATE shifted_f SET b = 'taken' WHERE id < 8 RETURNING id, b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 3
UPDATE shifted_f SET zebra = 8 WHERE id = 3;
\echo -- 4
DELETE FROM shifted_f WHERE id BETWEEN 2 AND 5 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\echo -- 5
MERGE INTO shifted_f x USING (VALUES (3), (7)) v(k) ON x.id = v.k WHEN MATCHED THEN UPDATE SET b = 'm' RETURNING x.id;
\echo -- 6
MERGE INTO shifted_f x USING (VALUES (4)) v(k) ON x.id = v.k WHEN MATCHED THEN DELETE;
\echo -- 7
INSERT INTO shifted_f (id, zebra) VALUES (3, 8) ON CONFLICT (id) DO UPDATE SET b = 'up';
\echo -- 8
INSERT INTO shifted_f (id, zebra) VALUES (4, 8) ON CONFLICT (id) DO NOTHING;
\echo -- 9
SELECT id FROM shifted_f WHERE id < 8 ORDER BY id FOR UPDATE;
\echo -- 10
UPDATE shifted_f SET b = b || '!' WHERE id > 25 AND zebra > 3;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(r::text, ' ' ORDER BY id) FROM shifted r;
\c
SELECT string_agg(r::text, ' ' ORDER BY id) FROM shifted_f r;
\c
SELECT 1;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_added_policies;
DROP OWNED BY rb_ap_bob;
DROP ROLE rb_ap_bob;
