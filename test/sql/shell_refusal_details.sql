\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_refusal_details;
\c
DROP ROLE IF EXISTS rb_rd_blind;
CREATE ROLE rb_rd_blind;
\c
DROP ROLE IF EXISTS rb_rd_by_note;
CREATE ROLE rb_rd_by_note;
\c
DROP ROLE IF EXISTS rb_rd_reader;
CREATE ROLE rb_rd_reader;
\c
DROP ROLE IF EXISTS rb_rd_by_column;
CREATE ROLE rb_rd_by_column;
\c
DROP ROLE IF EXISTS rb_rd_ins;
CREATE ROLE rb_rd_ins;
\c
DROP ROLE IF EXISTS rb_rd_ins_reader;
CREATE ROLE rb_rd_ins_reader;
\c
CREATE DATABASE rb_refusal_details;
\c rb_refusal_details :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE SCHEMA twin;
GRANT USAGE ON SCHEMA twin TO PUBLIC;
SET search_path = public;
CREATE TABLE shop (id int PRIMARY KEY, code text UNIQUE, note text CHECK (note IS DISTINCT FROM 'bad')) \;
INSERT INTO shop SELECT k, 'c' || k, 'n' || k FROM generate_series(1, 12) k \;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE RESTRICT ON UPDATE RESTRICT) \;
INSERT INTO shop_kids VALUES (1, 3), (2, 7), (3, 11) \;
CREATE TABLE shop_bin (id int PRIMARY KEY, note text) \;
INSERT INTO shop_bin SELECT k, 'n' || k FROM generate_series(1, 6) k \;
CREATE TABLE shop_refs (id int PRIMARY KEY, bid int REFERENCES shop_bin) \;
INSERT INTO shop_refs VALUES (1, 2), (2, 4) \;
CREATE TABLE kid (id int PRIMARY KEY, bid int REFERENCES shop_bin) \;
CREATE TABLE kd (id int PRIMARY KEY, bid int REFERENCES shop_bin DEFERRABLE INITIALLY DEFERRED) \;
CREATE TABLE q (id int PRIMARY KEY, note text) \;
INSERT INTO q SELECT k, 'q' || k FROM generate_series(1, 6) k \;
CREATE TABLE qd (id int PRIMARY KEY, qid int REFERENCES q DEFERRABLE INITIALLY DEFERRED) \;
INSERT INTO qd VALUES (1, 3) \;
CREATE TABLE r (id int PRIMARY KEY, note text) \;
INSERT INTO r SELECT k, 'r' || k FROM generate_series(1, 6) k \;
CREATE TABLE r_cas (id int PRIMARY KEY, rid int REFERENCES r ON DELETE CASCADE) \;
CREATE TABLE r_na (id int PRIMARY KEY, rid int REFERENCES r) \;
INSERT INTO r_cas VALUES (1, 1) \; INSERT INTO r_na VALUES (1, 5) \;
CREATE TABLE g (id int PRIMARY KEY, note text) \;
INSERT INTO g SELECT k, 'g' || k FROM generate_series(1, 6) k \;
CREATE TABLE gc (id int PRIMARY KEY, gid int) \;
CREATE TABLE pp (id int PRIMARY KEY, code text UNIQUE) \;
INSERT INTO pp SELECT k, 'p' || k FROM generate_series(1, 6) k \;
CREATE TABLE ek (id int PRIMARY KEY, ppid int REFERENCES pp, code text REFERENCES pp (code)) \;
INSERT INTO ek VALUES (1, 4, NULL) \;
CREATE TABLE pp2 (id int PRIMARY KEY, note text) \;
INSERT INTO pp2 SELECT k, 'p' || k FROM generate_series(1, 6) k \;
CREATE TABLE ek2 (id int PRIMARY KEY, ppid int) \;
INSERT INTO ek2 VALUES (1, 5) \;
CREATE TABLE ex (id int PRIMARY KEY, code text, EXCLUDE USING btree (code WITH =)) \;
CREATE FUNCTION wipe_as_reader() RETURNS void LANGUAGE sql SECURITY DEFINER AS 'DELETE FROM r' \;
CREATE FUNCTION wipe_as_blind() RETURNS void LANGUAGE sql SECURITY DEFINER AS 'DELETE FROM r';
SET search_path = twin;
CREATE TABLE shop (id int PRIMARY KEY, code text UNIQUE, note text CHECK (note IS DISTINCT FROM 'bad')) \;
INSERT INTO shop SELECT k, 'c' || k, 'n' || k FROM generate_series(1, 12) k \;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE RESTRICT ON UPDATE RESTRICT) \;
INSERT INTO shop_kids VALUES (1, 3), (2, 7), (3, 11) \;
CREATE TABLE shop_bin (id int PRIMARY KEY, note text) \;
INSERT INTO shop_bin SELECT k, 'n' || k FROM generate_series(1, 6) k \;
CREATE TABLE shop_refs (id int PRIMARY KEY, bid int REFERENCES shop_bin) \;
INSERT INTO shop_refs VALUES (1, 2), (2, 4) \;
CREATE TABLE kid (id int PRIMARY KEY, bid int REFERENCES shop_bin) \;
CREATE TABLE kd (id int PRIMARY KEY, bid int REFERENCES shop_bin DEFERRABLE INITIALLY DEFERRED) \;
CREATE TABLE q (id int PRIMARY KEY, note text) \;
INSERT INTO q SELECT k, 'q' || k FROM generate_series(1, 6) k \;
CREATE TABLE qd (id int PRIMARY KEY, qid int REFERENCES q DEFERRABLE INITIALLY DEFERRED) \;
INSERT INTO qd VALUES (1, 3) \;
CREATE TABLE r (id int PRIMARY KEY, note text) \;
INSERT INTO r SELECT k, 'r' || k FROM generate_series(1, 6) k \;
CREATE TABLE r_cas (id int PRIMARY KEY, rid int REFERENCES r ON DELETE CASCADE) \;
CREATE TABLE r_na (id int PRIMARY KEY, rid int REFERENCES r) \;
INSERT INTO r_cas VALUES (1, 1) \; INSERT INTO r_na VALUES (1, 5) \;
CREATE TABLE g (id int PRIMARY KEY, note text) \;
INSERT INTO g SELECT k, 'g' || k FROM generate_series(1, 6) k \;
CREATE TABLE gc (id int PRIMARY KEY, gid int) \;
CREATE TABLE pp (id int PRIMARY KEY, code text UNIQUE) \;
INSERT INTO pp SELECT k, 'p' || k FROM generate_series(1, 6) k \;
CREATE TABLE ek (id int PRIMARY KEY, ppid int REFERENCES pp, code text REFERENCES pp (code)) \;
INSERT INTO ek VALUES (1, 4, NULL) \;
CREATE TABLE pp2 (id int PRIMARY KEY, note text) \;
INSERT INTO pp2 SELECT k, 'p' || k FROM generate_series(1, 6) k \;
CREATE TABLE ek2 (id int PRIMARY KEY, ppid int) \;
INSERT INTO ek2 VALUES (1, 5) \;
CREATE TABLE ex (id int PRIMARY KEY, code text, EXCLUDE USING btree (code WITH =)) \;
CREATE FUNCTION wipe_as_reader() RETURNS void LANGUAGE sql SECURITY DEFINER AS 'DELETE FROM r' \;
CREATE FUNCTION wipe_as_blind() RETURNS void LANGUAGE sql SECURITY DEFINER AS 'DELETE FROM r';
ALTER FUNCTION twin.wipe_as_reader() SET search_path = twin;
ALTER FUNCTION twin.wipe_as_blind() SET search_path = twin;
SET search_path = public;
SELECT rowbranch.enable(t) FROM unnest(string_to_array('shop shop_kids shop_bin shop_refs kid kd q qd r r_cas r_na g ek ek2 ex', ' ')::regclass[]) t;
ALTER TABLE gc ADD FOREIGN KEY (gid) REFERENCES g \;
INSERT INTO gc VALUES (1, 2) \;
ALTER TABLE ek2 ADD FOREIGN KEY (ppid) REFERENCES pp2 ON DELETE RESTRICT \;
ALTER FUNCTION wipe_as_reader() OWNER TO rb_rd_reader \;
ALTER FUNCTION wipe_as_blind() OWNER TO rb_rd_blind \;
GRANT DELETE ON shop, shop_bin, q, r, g, pp, pp2 TO rb_rd_blind \;
GRANT DELETE, UPDATE (id), SELECT (note) ON shop, shop_bin TO rb_rd_by_note \;
GRANT SELECT, DELETE, UPDATE ON shop, shop_bin, q, r, g, pp, pp2 TO rb_rd_reader \;
GRANT DELETE, UPDATE (id), SELECT (id) ON shop TO rb_rd_by_column \;
GRANT INSERT ON kid, kd, gc, ek, ek2 TO rb_rd_ins, rb_rd_ins_reader \;
GRANT SELECT (bid) ON kid, kd TO rb_rd_ins_reader \;
GRANT SELECT (gid) ON gc TO rb_rd_ins_reader \;
GRANT SELECT (ppid) ON ek2 TO rb_rd_ins_reader;
SET search_path = twin;
ALTER TABLE gc ADD FOREIGN KEY (gid) REFERENCES g \;
INSERT INTO gc VALUES (1, 2) \;
ALTER TABLE ek2 ADD FOREIGN KEY (ppid) REFERENCES pp2 ON DELETE RESTRICT \;
ALTER FUNCTION wipe_as_reader() OWNER TO rb_rd_reader \;
ALTER FUNCTION wipe_as_blind() OWNER TO rb_rd_blind \;
GRANT DELETE ON shop, shop_bin, q, r, g, pp, pp2 TO rb_rd_blind \;
GRANT DELETE, UPDATE (id), SELECT (note) ON shop, shop_bin TO rb_rd_by_note \;
GRANT SELECT, DELETE, UPDATE ON shop, shop_bin, q, r, g, pp, pp2 TO rb_rd_reader \;
GRANT DELETE, UPDATE (id), SELECT (id) ON shop TO rb_rd_by_column \;
GRANT INSERT ON kid, kd, gc, ek, ek2 TO rb_rd_ins, rb_rd_ins_reader \;
GRANT SELECT (bid) ON kid, kd TO rb_rd_ins_reader \;
GRANT SELECT (gid) ON gc TO rb_rd_ins_reader \;
GRANT SELECT (ppid) ON ek2 TO rb_rd_ins_reader;
SET search_path = public;
SELECT rowbranch.create_branch('f');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SELECT c.relname AS shop_data FROM rowbranch.enabled e JOIN pg_class c ON c.oid = e.data_rel WHERE e.user_rel = 'shop'::regclass \gset
\c
SELECT c.relname AS shop_base FROM rowbranch.enabled e JOIN pg_class c ON c.oid = e.base_rel WHERE e.user_rel = 'shop'::regclass \gset
\c
SELECT c.relname AS ek_data FROM rowbranch.enabled e JOIN pg_class c ON c.oid = e.data_rel WHERE e.user_rel = 'ek'::regclass \gset
\c
SELECT c.relname AS ex_data FROM rowbranch.enabled e JOIN pg_class c ON c.oid = e.data_rel WHERE e.user_rel = 'ex'::regclass \gset
\c
CREATE FUNCTION rd_said(statement text, path text, branch text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE message text; detail text;
BEGIN
  PERFORM set_config('search_path', path, true);
  PERFORM set_config('rowbranch.branch', branch, true);
  BEGIN
    EXECUTE statement;
    RETURN 'no error';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS message = MESSAGE_TEXT, detail = PG_EXCEPTION_DETAIL;
    RETURN regexp_replace('ERROR:  ' || message || coalesce(' DETAIL:  ' || nullif(detail, ''), ''), '\(rb_branch, code\)=\([0-9]*, ', '(code)=(', 'g');
  END;
END $$;
\c
\set VERBOSITY default
SET ROLE rb_rd_blind \; DELETE FROM shop;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_blind \; DELETE FROM shop;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; DELETE FROM shop;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; DELETE FROM shop;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_by_note \; DELETE FROM shop WHERE note = 'n3';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_by_note \; DELETE FROM shop WHERE note = 'n3';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_by_note \; DELETE FROM shop WHERE note = 'n3';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_by_note \; DELETE FROM shop WHERE note = 'n3';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_by_note \; UPDATE shop SET id = 93 WHERE note = 'n7';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_by_note \; UPDATE shop SET id = 93 WHERE note = 'n7';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_by_note \; UPDATE shop SET id = 93 WHERE note = 'n7';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_by_note \; UPDATE shop SET id = 93 WHERE note = 'n7';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_reader \; DELETE FROM shop WHERE id = 3;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_reader \; DELETE FROM shop WHERE id = 3;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM shop WHERE id = 3;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM shop WHERE id = 3;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_reader \; UPDATE shop SET id = 97 WHERE id = 7;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_reader \; UPDATE shop SET id = 97 WHERE id = 7;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; UPDATE shop SET id = 97 WHERE id = 7;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; UPDATE shop SET id = 97 WHERE id = 7;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_by_column \; DELETE FROM shop WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_by_column \; DELETE FROM shop WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_by_column \; DELETE FROM shop WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_by_column \; DELETE FROM shop WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_by_column \; UPDATE shop SET id = 91 WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_by_column \; UPDATE shop SET id = 91 WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_by_column \; UPDATE shop SET id = 91 WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_by_column \; UPDATE shop SET id = 91 WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_blind \; DELETE FROM shop_bin;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_blind \; DELETE FROM shop_bin;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; DELETE FROM shop_bin;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; DELETE FROM shop_bin;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_by_note \; DELETE FROM shop_bin WHERE note = 'n2';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_by_note \; DELETE FROM shop_bin WHERE note = 'n2';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_by_note \; DELETE FROM shop_bin WHERE note = 'n2';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_by_note \; DELETE FROM shop_bin WHERE note = 'n2';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_by_note \; UPDATE shop_bin SET id = 95 WHERE note = 'n4';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_by_note \; UPDATE shop_bin SET id = 95 WHERE note = 'n4';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_by_note \; UPDATE shop_bin SET id = 95 WHERE note = 'n4';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_by_note \; UPDATE shop_bin SET id = 95 WHERE note = 'n4';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_reader \; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_reader \; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_reader \; UPDATE shop_bin SET id = 94 WHERE id = 4;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_reader \; UPDATE shop_bin SET id = 94 WHERE id = 4;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; UPDATE shop_bin SET id = 94 WHERE id = 4;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; UPDATE shop_bin SET id = 94 WHERE id = 4;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_ins \; INSERT INTO kid VALUES (1, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_ins \; INSERT INTO kid VALUES (1, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins \; INSERT INTO kid VALUES (1, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins \; INSERT INTO kid VALUES (1, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_ins_reader \; INSERT INTO kid VALUES (1, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_ins_reader \; INSERT INTO kid VALUES (1, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins_reader \; INSERT INTO kid VALUES (1, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins_reader \; INSERT INTO kid VALUES (1, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_ins \; BEGIN \; INSERT INTO kd VALUES (1, 99) \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_ins \; BEGIN \; INSERT INTO kd VALUES (1, 99) \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins \; BEGIN \; INSERT INTO kd VALUES (1, 99) \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins \; BEGIN \; INSERT INTO kd VALUES (1, 99) \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_ins_reader \; BEGIN \; INSERT INTO kd VALUES (1, 99) \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_ins_reader \; BEGIN \; INSERT INTO kd VALUES (1, 99) \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins_reader \; BEGIN \; INSERT INTO kd VALUES (1, 99) \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins_reader \; BEGIN \; INSERT INTO kd VALUES (1, 99) \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE :"boot" \; BEGIN \; SET ROLE rb_rd_ins \; INSERT INTO kd VALUES (1, 99) \; RESET ROLE \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE :"boot" \; BEGIN \; SET ROLE rb_rd_ins \; INSERT INTO kd VALUES (1, 99) \; RESET ROLE \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; BEGIN \; SET ROLE rb_rd_ins \; INSERT INTO kd VALUES (1, 99) \; RESET ROLE \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; BEGIN \; SET ROLE rb_rd_ins \; INSERT INTO kd VALUES (1, 99) \; RESET ROLE \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_blind \; BEGIN \; DELETE FROM q \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_blind \; BEGIN \; DELETE FROM q \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; BEGIN \; DELETE FROM q \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; BEGIN \; DELETE FROM q \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_reader \; BEGIN \; DELETE FROM q WHERE id = 3 \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_reader \; BEGIN \; DELETE FROM q WHERE id = 3 \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; BEGIN \; DELETE FROM q WHERE id = 3 \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; BEGIN \; DELETE FROM q WHERE id = 3 \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE :"boot" \; BEGIN \; SET ROLE rb_rd_blind \; DELETE FROM q \; RESET ROLE \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE :"boot" \; BEGIN \; SET ROLE rb_rd_blind \; DELETE FROM q \; RESET ROLE \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; BEGIN \; SET ROLE rb_rd_blind \; DELETE FROM q \; RESET ROLE \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; BEGIN \; SET ROLE rb_rd_blind \; DELETE FROM q \; RESET ROLE \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE :"boot" \; BEGIN \; DELETE FROM q WHERE id = 3 \; SET ROLE rb_rd_blind \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE :"boot" \; BEGIN \; DELETE FROM q WHERE id = 3 \; SET ROLE rb_rd_blind \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; BEGIN \; DELETE FROM q WHERE id = 3 \; SET ROLE rb_rd_blind \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; BEGIN \; DELETE FROM q WHERE id = 3 \; SET ROLE rb_rd_blind \; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_blind \; DELETE FROM r;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_blind \; DELETE FROM r;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; DELETE FROM r;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; DELETE FROM r;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_reader \; DELETE FROM r WHERE id = 5;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_reader \; DELETE FROM r WHERE id = 5;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM r WHERE id = 5;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM r WHERE id = 5;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_blind \; SELECT wipe_as_reader();
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_blind \; SELECT wipe_as_reader();
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; SELECT wipe_as_reader();
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; SELECT wipe_as_reader();
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_reader \; SELECT wipe_as_blind();
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_reader \; SELECT wipe_as_blind();
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; SELECT wipe_as_blind();
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; SELECT wipe_as_blind();
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_blind \; DELETE FROM g;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_blind \; DELETE FROM g;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; DELETE FROM g;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; DELETE FROM g;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_reader \; DELETE FROM g WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_reader \; DELETE FROM g WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM g WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM g WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_ins \; INSERT INTO gc VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_ins \; INSERT INTO gc VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins \; INSERT INTO gc VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins \; INSERT INTO gc VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_ins_reader \; INSERT INTO gc VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_ins_reader \; INSERT INTO gc VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins_reader \; INSERT INTO gc VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins_reader \; INSERT INTO gc VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_blind \; DELETE FROM pp;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_blind \; DELETE FROM pp;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; DELETE FROM pp;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; DELETE FROM pp;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_reader \; DELETE FROM pp WHERE id = 4;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_reader \; DELETE FROM pp WHERE id = 4;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM pp WHERE id = 4;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM pp WHERE id = 4;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_ins \; INSERT INTO ek VALUES (3, 99, NULL);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_ins \; INSERT INTO ek VALUES (3, 99, NULL);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins \; INSERT INTO ek VALUES (3, 99, NULL);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins \; INSERT INTO ek VALUES (3, 99, NULL);
\set VERBOSITY sqlstate
\c
SELECT enabled = plain AND plain LIKE 'ERROR:%' AS same FROM (SELECT rd_said(format('INSERT INTO ek VALUES (2, 1, %L)', :'ek_data'), 'public', 'main') AS enabled, rd_said(format('INSERT INTO ek VALUES (2, 1, %L)', :'ek_data'), 'twin', 'main') AS plain) s;
\c
SELECT enabled = plain AND plain LIKE 'ERROR:%' AS same FROM (SELECT rd_said(format('INSERT INTO ek VALUES (2, 1, %L)', :'ek_data'), 'public', 'f') AS enabled, rd_said(format('INSERT INTO ek VALUES (2, 1, %L)', :'ek_data'), 'twin', 'f') AS plain) s;
\c
\set VERBOSITY default
SET ROLE rb_rd_blind \; DELETE FROM pp2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_blind \; DELETE FROM pp2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; DELETE FROM pp2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_blind \; DELETE FROM pp2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_reader \; DELETE FROM pp2 WHERE id = 5;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_reader \; DELETE FROM pp2 WHERE id = 5;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM pp2 WHERE id = 5;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM pp2 WHERE id = 5;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_ins \; INSERT INTO ek2 VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_ins \; INSERT INTO ek2 VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins \; INSERT INTO ek2 VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins \; INSERT INTO ek2 VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_ins_reader \; INSERT INTO ek2 VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_ins_reader \; INSERT INTO ek2 VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins_reader \; INSERT INTO ek2 VALUES (9, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins_reader \; INSERT INTO ek2 VALUES (9, 99);
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin.shop VALUES (100, :'shop_data', 'x');
SET ROLE :"boot" \; INSERT INTO shop VALUES (100, :'shop_data', 'x');
\o
\c
SELECT enabled = plain AND plain LIKE 'ERROR:%' AS same FROM (SELECT rd_said(format('INSERT INTO shop VALUES (101, %L, ''x'')', :'shop_data'), 'public', 'main') AS enabled, rd_said(format('INSERT INTO shop VALUES (101, %L, ''x'')', :'shop_data'), 'twin', 'main') AS plain) s;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin.shop WHERE id = 100;
SET ROLE :"boot" \; DELETE FROM shop WHERE id = 100;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin.shop VALUES (102, :'shop_data', 'x');
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; INSERT INTO shop VALUES (102, :'shop_data', 'x');
\o
\c
SELECT enabled = plain AND plain LIKE 'ERROR:%' AS same FROM (SELECT rd_said(format('INSERT INTO shop VALUES (103, %L, ''x'')', :'shop_data'), 'public', 'f') AS enabled, rd_said(format('INSERT INTO shop VALUES (103, %L, ''x'')', :'shop_data'), 'twin', 'f') AS plain) s;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin.shop WHERE id = 102;
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; DELETE FROM shop WHERE id = 102;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin.shop VALUES (104, :'shop_base', 'x');
SET ROLE :"boot" \; INSERT INTO shop VALUES (104, :'shop_base', 'x');
\o
\c
SELECT enabled = plain AND plain LIKE 'ERROR:%' AS same FROM (SELECT rd_said(format('INSERT INTO shop VALUES (105, %L, ''x'')', :'shop_base'), 'public', 'main') AS enabled, rd_said(format('INSERT INTO shop VALUES (105, %L, ''x'')', :'shop_base'), 'twin', 'main') AS plain) s;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin.shop WHERE id = 104;
SET ROLE :"boot" \; DELETE FROM shop WHERE id = 104;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin.shop VALUES (106, :'shop_base', 'x');
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; INSERT INTO shop VALUES (106, :'shop_base', 'x');
\o
\c
SELECT enabled = plain AND plain LIKE 'ERROR:%' AS same FROM (SELECT rd_said(format('INSERT INTO shop VALUES (107, %L, ''x'')', :'shop_base'), 'public', 'f') AS enabled, rd_said(format('INSERT INTO shop VALUES (107, %L, ''x'')', :'shop_base'), 'twin', 'f') AS plain) s;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin.shop WHERE id = 106;
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; DELETE FROM shop WHERE id = 106;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin.ex VALUES (108, :'ex_data');
SET ROLE :"boot" \; INSERT INTO ex VALUES (108, :'ex_data');
\o
\c
SELECT enabled = plain AND plain LIKE 'ERROR:%' AS same FROM (SELECT rd_said(format('INSERT INTO ex VALUES (109, %L)', :'ex_data'), 'public', 'main') AS enabled, rd_said(format('INSERT INTO ex VALUES (109, %L)', :'ex_data'), 'twin', 'main') AS plain) s;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin.ex WHERE id = 108;
SET ROLE :"boot" \; DELETE FROM ex WHERE id = 108;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin.ex VALUES (110, :'ex_data');
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; INSERT INTO ex VALUES (110, :'ex_data');
\o
\c
SELECT enabled = plain AND plain LIKE 'ERROR:%' AS same FROM (SELECT rd_said(format('INSERT INTO ex VALUES (111, %L)', :'ex_data'), 'public', 'f') AS enabled, rd_said(format('INSERT INTO ex VALUES (111, %L)', :'ex_data'), 'twin', 'f') AS plain) s;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin.ex WHERE id = 110;
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; DELETE FROM ex WHERE id = 110;
\o
\c
SELECT rd_said(format('INSERT INTO shop VALUES (300, %L, ''bad'')', :'shop_data'), 'public', 'main') LIKE '%DETAIL:  Failing row contains (300, ' || :'shop_data' || ', bad, %' AS kept;
\c
SELECT rd_said(format('INSERT INTO shop VALUES (300, %L, ''bad'')', :'shop_data'), 'public', 'f') LIKE '%DETAIL:  Failing row contains (300, ' || :'shop_data' || ', bad, %' AS kept;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE shop_bin ENABLE ROW LEVEL SECURITY;
CREATE POLICY everything ON shop_bin USING (true);
ALTER TABLE twin.shop_bin ENABLE ROW LEVEL SECURITY;
CREATE POLICY everything ON twin.shop_bin USING (true);
ALTER TABLE kid ENABLE ROW LEVEL SECURITY;
CREATE POLICY everything ON kid USING (true) WITH CHECK (true);
ALTER TABLE twin.kid ENABLE ROW LEVEL SECURITY;
CREATE POLICY everything ON twin.kid USING (true) WITH CHECK (true);
\o
\c
\set VERBOSITY default
SET ROLE rb_rd_reader \; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_reader \; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_reader \; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE :"boot" \; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE :"boot" \; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE rb_rd_ins_reader \; INSERT INTO kid VALUES (2, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE rb_rd_ins_reader \; INSERT INTO kid VALUES (2, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins_reader \; INSERT INTO kid VALUES (2, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE rb_rd_ins_reader \; INSERT INTO kid VALUES (2, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE :"boot" \; INSERT INTO kid VALUES (2, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET ROLE :"boot" \; INSERT INTO kid VALUES (2, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; INSERT INTO kid VALUES (2, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET search_path = twin \; SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; INSERT INTO kid VALUES (2, 99);
\set VERBOSITY sqlstate
\c
SET ROLE :"boot" \; SELECT * FROM shop ORDER BY 1;
\c
SELECT * FROM twin.shop ORDER BY 1;
\c
SET ROLE :"boot" \; SELECT * FROM shop_bin ORDER BY 1;
\c
SELECT * FROM twin.shop_bin ORDER BY 1;
\c
SET ROLE :"boot" \; SELECT * FROM q ORDER BY 1;
\c
SELECT * FROM twin.q ORDER BY 1;
\c
SET ROLE :"boot" \; SELECT * FROM r ORDER BY 1;
\c
SELECT * FROM twin.r ORDER BY 1;
\c
SET ROLE :"boot" \; SELECT * FROM g ORDER BY 1;
\c
SELECT * FROM twin.g ORDER BY 1;
\c
SET ROLE :"boot" \; SELECT * FROM pp ORDER BY 1;
\c
SELECT * FROM twin.pp ORDER BY 1;
\c
SET ROLE :"boot" \; SELECT * FROM pp2 ORDER BY 1;
\c
SELECT * FROM twin.pp2 ORDER BY 1;
\c
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; SELECT * FROM shop ORDER BY 1;
\c
SELECT * FROM twin.shop ORDER BY 1;
\c
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; SELECT * FROM shop_bin ORDER BY 1;
\c
SELECT * FROM twin.shop_bin ORDER BY 1;
\c
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; SELECT * FROM q ORDER BY 1;
\c
SELECT * FROM twin.q ORDER BY 1;
\c
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; SELECT * FROM r ORDER BY 1;
\c
SELECT * FROM twin.r ORDER BY 1;
\c
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; SELECT * FROM g ORDER BY 1;
\c
SELECT * FROM twin.g ORDER BY 1;
\c
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; SELECT * FROM pp ORDER BY 1;
\c
SELECT * FROM twin.pp ORDER BY 1;
\c
SET rowbranch.branch = 'f' \; SET ROLE :"boot" \; SELECT * FROM pp2 ORDER BY 1;
\c
SELECT * FROM twin.pp2 ORDER BY 1;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_refusal_details;
DROP OWNED BY rb_rd_blind, rb_rd_by_note, rb_rd_reader, rb_rd_by_column, rb_rd_ins, rb_rd_ins_reader;
DROP ROLE rb_rd_blind, rb_rd_by_note, rb_rd_reader, rb_rd_by_column, rb_rd_ins, rb_rd_ins_reader;
