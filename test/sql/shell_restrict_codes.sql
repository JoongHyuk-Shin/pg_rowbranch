\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_restrict_codes;
CREATE DATABASE rb_restrict_codes;
\c rb_restrict_codes :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE SCHEMA twin;
CREATE SCHEMA probe;
SET search_path = public;
CREATE TABLE p (id int PRIMARY KEY, code text UNIQUE, a int, b int, UNIQUE (a, b)) \;
INSERT INTO p SELECT k, 'c' || k, k, k FROM generate_series(1, 12) k \;
CREATE TABLE k_pk (id int PRIMARY KEY, pid int REFERENCES p ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE k_un (id int PRIMARY KEY, code text REFERENCES p (code) ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE k_two (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES p (a, b) ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE k_na (id int PRIMARY KEY, pid int REFERENCES p) \;
CREATE TABLE k_def (id int PRIMARY KEY, pid int REFERENCES p ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED) \;
CREATE TABLE n_pk (id int PRIMARY KEY, pid int REFERENCES p ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE n_un (id int PRIMARY KEY, code text REFERENCES p (code) ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE n_two (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES p (a, b) ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE n_na (id int PRIMARY KEY, pid int REFERENCES p) \;
INSERT INTO k_pk VALUES (1, 1) \; INSERT INTO k_un VALUES (1, 'c2') \; INSERT INTO k_two VALUES (1, 3, 3) \; INSERT INTO k_na VALUES (1, 4) \;
INSERT INTO n_pk VALUES (1, 5) \; INSERT INTO n_un VALUES (1, 'c6') \; INSERT INTO n_two VALUES (1, 7, 7) \; INSERT INTO n_na VALUES (1, 8) \;
INSERT INTO k_def VALUES (1, 9) \;
CREATE TABLE n_cas (id int PRIMARY KEY, pid int REFERENCES p ON DELETE CASCADE ON UPDATE CASCADE) \;
INSERT INTO n_cas VALUES (1, 10) \;
CREATE TABLE s (id int PRIMARY KEY, code text UNIQUE, a int, b int, UNIQUE (a, b)) \;
INSERT INTO s SELECT k, 'c' || k, k, k FROM generate_series(1, 6) k \;
CREATE TABLE u_pk (id int PRIMARY KEY, sid int REFERENCES s ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE u_un (id int PRIMARY KEY, code text REFERENCES s (code) ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE u_two (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES s (a, b) ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE u_na (id int PRIMARY KEY, sid int REFERENCES s) \;
INSERT INTO u_pk VALUES (1, 1) \; INSERT INTO u_un VALUES (1, 'c2') \; INSERT INTO u_two VALUES (1, 3, 3) \; INSERT INTO u_na VALUES (1, 4) \;
CREATE TABLE r (id int PRIMARY KEY, note text) \;
INSERT INTO r SELECT k, 'r' FROM generate_series(1, 8) k \;
CREATE TABLE r_cas (id int PRIMARY KEY, rid int REFERENCES r ON DELETE CASCADE ON UPDATE CASCADE) \;
CREATE TABLE r_nul (id int PRIMARY KEY, rid int REFERENCES r ON DELETE SET NULL ON UPDATE SET NULL) \;
CREATE TABLE r_dfl (id int PRIMARY KEY, rid int DEFAULT 8 REFERENCES r ON DELETE SET DEFAULT ON UPDATE SET DEFAULT) \;
CREATE TABLE r_res (id int PRIMARY KEY, rid int REFERENCES r ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE r_na (id int PRIMARY KEY, rid int REFERENCES r) \;
INSERT INTO r_cas VALUES (1, 1) \; INSERT INTO r_nul VALUES (1, 2) \; INSERT INTO r_dfl VALUES (1, 3) \;
INSERT INTO r_res VALUES (1, 4) \; INSERT INTO r_na VALUES (1, 5);
SET search_path = twin;
CREATE TABLE p (id int PRIMARY KEY, code text UNIQUE, a int, b int, UNIQUE (a, b)) \;
INSERT INTO p SELECT k, 'c' || k, k, k FROM generate_series(1, 12) k \;
CREATE TABLE k_pk (id int PRIMARY KEY, pid int REFERENCES p ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE k_un (id int PRIMARY KEY, code text REFERENCES p (code) ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE k_two (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES p (a, b) ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE k_na (id int PRIMARY KEY, pid int REFERENCES p) \;
CREATE TABLE k_def (id int PRIMARY KEY, pid int REFERENCES p ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED) \;
CREATE TABLE n_pk (id int PRIMARY KEY, pid int REFERENCES p ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE n_un (id int PRIMARY KEY, code text REFERENCES p (code) ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE n_two (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES p (a, b) ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE n_na (id int PRIMARY KEY, pid int REFERENCES p) \;
INSERT INTO k_pk VALUES (1, 1) \; INSERT INTO k_un VALUES (1, 'c2') \; INSERT INTO k_two VALUES (1, 3, 3) \; INSERT INTO k_na VALUES (1, 4) \;
INSERT INTO n_pk VALUES (1, 5) \; INSERT INTO n_un VALUES (1, 'c6') \; INSERT INTO n_two VALUES (1, 7, 7) \; INSERT INTO n_na VALUES (1, 8) \;
INSERT INTO k_def VALUES (1, 9) \;
CREATE TABLE n_cas (id int PRIMARY KEY, pid int REFERENCES p ON DELETE CASCADE ON UPDATE CASCADE) \;
INSERT INTO n_cas VALUES (1, 10) \;
CREATE TABLE s (id int PRIMARY KEY, code text UNIQUE, a int, b int, UNIQUE (a, b)) \;
INSERT INTO s SELECT k, 'c' || k, k, k FROM generate_series(1, 6) k \;
CREATE TABLE u_pk (id int PRIMARY KEY, sid int REFERENCES s ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE u_un (id int PRIMARY KEY, code text REFERENCES s (code) ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE u_two (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES s (a, b) ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE u_na (id int PRIMARY KEY, sid int REFERENCES s) \;
INSERT INTO u_pk VALUES (1, 1) \; INSERT INTO u_un VALUES (1, 'c2') \; INSERT INTO u_two VALUES (1, 3, 3) \; INSERT INTO u_na VALUES (1, 4) \;
CREATE TABLE r (id int PRIMARY KEY, note text) \;
INSERT INTO r SELECT k, 'r' FROM generate_series(1, 8) k \;
CREATE TABLE r_cas (id int PRIMARY KEY, rid int REFERENCES r ON DELETE CASCADE ON UPDATE CASCADE) \;
CREATE TABLE r_nul (id int PRIMARY KEY, rid int REFERENCES r ON DELETE SET NULL ON UPDATE SET NULL) \;
CREATE TABLE r_dfl (id int PRIMARY KEY, rid int DEFAULT 8 REFERENCES r ON DELETE SET DEFAULT ON UPDATE SET DEFAULT) \;
CREATE TABLE r_res (id int PRIMARY KEY, rid int REFERENCES r ON DELETE RESTRICT ON UPDATE RESTRICT) \;
CREATE TABLE r_na (id int PRIMARY KEY, rid int REFERENCES r) \;
INSERT INTO r_cas VALUES (1, 1) \; INSERT INTO r_nul VALUES (1, 2) \; INSERT INTO r_dfl VALUES (1, 3) \;
INSERT INTO r_res VALUES (1, 4) \; INSERT INTO r_na VALUES (1, 5);
SET search_path = public;
SELECT rowbranch.enable(t) FROM unnest(string_to_array('p k_pk k_un k_two k_na k_def u_pk u_un u_two u_na r r_cas r_nul r_dfl r_res r_na', ' ')::regclass[]) t;
SELECT rowbranch.create_branch('f');
CREATE FUNCTION probe.refusal(v_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v_state text; v_message text; v_detail text; v_hint text; v_schema text; v_table text; v_column text; v_type text; v_constraint text;
BEGIN
  EXECUTE v_sql;
  RETURN 'no error';
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_message = MESSAGE_TEXT, v_detail = PG_EXCEPTION_DETAIL, v_hint = PG_EXCEPTION_HINT,
    v_schema = SCHEMA_NAME, v_table = TABLE_NAME, v_column = COLUMN_NAME, v_type = PG_DATATYPE_NAME, v_constraint = CONSTRAINT_NAME;
  RETURN concat_ws(' | ', v_state, v_message, 'detail: ' || v_detail, 'hint: ' || v_hint, 'schema: ' || v_schema, 'table: ' || v_table,
                   'column: ' || v_column, 'type: ' || v_type, 'constraint: ' || v_constraint);
END $f$;
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 1$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 1$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 1$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE p SET id = 101 WHERE id = 1$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET id = 101 WHERE id = 1$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET id = 101 WHERE id = 1$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 2$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 2$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 2$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE p SET code = 'x2' WHERE id = 2$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET code = 'x2' WHERE id = 2$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET code = 'x2' WHERE id = 2$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 3$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 3$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 3$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE p SET b = 33 WHERE id = 3$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET b = 33 WHERE id = 3$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET b = 33 WHERE id = 3$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 4$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 4$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 4$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE p SET id = 104 WHERE id = 4$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET id = 104 WHERE id = 4$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET id = 104 WHERE id = 4$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 9$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 9$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 9$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE p SET id = 105 WHERE id = 5$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET id = 105 WHERE id = 5$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET id = 105 WHERE id = 5$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 5$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 5$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 5$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 6$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 6$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 6$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE p SET code = 'x6' WHERE id = 6$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET code = 'x6' WHERE id = 6$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET code = 'x6' WHERE id = 6$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 7$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 7$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 7$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE p SET a = 77 WHERE id = 7$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET a = 77 WHERE id = 7$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET a = 77 WHERE id = 7$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 8$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 8$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 8$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE p SET id = 108 WHERE id = 8$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET id = 108 WHERE id = 8$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET id = 108 WHERE id = 8$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM s WHERE id = 1$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM s WHERE id = 1$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM s WHERE id = 1$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE s SET id = 101 WHERE id = 1$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE s SET id = 101 WHERE id = 1$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE s SET id = 101 WHERE id = 1$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM s WHERE id = 2$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM s WHERE id = 2$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM s WHERE id = 2$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE s SET code = 'x2' WHERE id = 2$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE s SET code = 'x2' WHERE id = 2$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE s SET code = 'x2' WHERE id = 2$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM s WHERE id = 3$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM s WHERE id = 3$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM s WHERE id = 3$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE s SET b = 33 WHERE id = 3$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE s SET b = 33 WHERE id = 3$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE s SET b = 33 WHERE id = 3$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM s WHERE id = 4$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM s WHERE id = 4$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM s WHERE id = 4$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE s SET id = 104 WHERE id = 4$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE s SET id = 104 WHERE id = 4$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE s SET id = 104 WHERE id = 4$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM r WHERE id = 4$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM r WHERE id = 4$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM r WHERE id = 4$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$UPDATE r SET id = 104 WHERE id = 4$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE r SET id = 104 WHERE id = 4$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE r SET id = 104 WHERE id = 4$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM r WHERE id = 5$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM r WHERE id = 5$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM r WHERE id = 5$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT probe.refusal($s$DELETE FROM r WHERE id IN (1, 2, 3, 4)$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM r WHERE id IN (1, 2, 3, 4)$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM r WHERE id IN (1, 2, 3, 4)$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 10$s$);
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET id = 110 WHERE id = 10$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$DELETE FROM p WHERE id = 10$s$);
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT probe.refusal($s$UPDATE p SET id = 110 WHERE id = 10$s$);
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SET search_path = twin;
DELETE FROM r WHERE id IN (1, 2, 3);
UPDATE r SET id = 6 WHERE id = 6;
\o
\c
SET rowbranch.branch = 'main';
SET search_path = twin;
SELECT (SELECT string_agg(id::text, ',' ORDER BY id) FROM r), (SELECT string_agg(id || ':' || rid, ',' ORDER BY id) FROM r_cas),
             (SELECT string_agg(id || ':' || coalesce(rid::text, '-'), ',' ORDER BY id) FROM r_nul), (SELECT string_agg(id || ':' || rid, ',' ORDER BY id) FROM r_dfl);
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET search_path = public;
DELETE FROM r WHERE id IN (1, 2, 3);
UPDATE r SET id = 6 WHERE id = 6;
\o
\c
SET rowbranch.branch = 'f';
SET search_path = public;
SELECT (SELECT string_agg(id::text, ',' ORDER BY id) FROM r), (SELECT string_agg(id || ':' || rid, ',' ORDER BY id) FROM r_cas),
             (SELECT string_agg(id || ':' || coalesce(rid::text, '-'), ',' ORDER BY id) FROM r_nul), (SELECT string_agg(id || ':' || rid, ',' ORDER BY id) FROM r_dfl);
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SET search_path = public;
DELETE FROM r WHERE id IN (1, 2, 3);
UPDATE r SET id = 6 WHERE id = 6;
\o
\c
SET rowbranch.branch = 'main';
SET search_path = public;
SELECT (SELECT string_agg(id::text, ',' ORDER BY id) FROM r), (SELECT string_agg(id || ':' || rid, ',' ORDER BY id) FROM r_cas),
             (SELECT string_agg(id || ':' || coalesce(rid::text, '-'), ',' ORDER BY id) FROM r_nul), (SELECT string_agg(id || ':' || rid, ',' ORDER BY id) FROM r_dfl);
\c
SELECT string_agg(id || code || a || b, ',' ORDER BY id) FROM p;
\c
SELECT string_agg(id || code || a || b, ',' ORDER BY id) FROM twin.p;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || code || a || b, ',' ORDER BY id) FROM p;
\c
SELECT string_agg(id || code || a || b, ',' ORDER BY id) FROM twin.p;
\c
SET rowbranch.branch = 'f';
SELECT probe.refusal($s$DELETE FROM p WHERE id = 1$s$);
\c
SELECT replace(probe.refusal($s$DELETE FROM twin.p WHERE id = 1$s$), 'schema: twin', 'schema: public');
\c
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'f';
DELETE FROM p WHERE id = 1;
\echo :LAST_ERROR_SQLSTATE
\c
DELETE FROM twin.p WHERE id = 1;
\echo :LAST_ERROR_SQLSTATE
\set SHOW_CONTEXT errors
\set VERBOSITY sqlstate
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_restrict_codes;
