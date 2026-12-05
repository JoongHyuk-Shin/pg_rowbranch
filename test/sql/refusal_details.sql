\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
CREATE FUNCTION told(statement text, name text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  message text;
  detail text;
BEGIN
  EXECUTE statement;
  RETURN 'no error';
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS message = MESSAGE_TEXT, detail = PG_EXCEPTION_DETAIL;
  RETURN replace(message || ' / ' || detail, name, 'STORAGE');
END
$f$;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE blind;
CREATE ROLE by_note;
CREATE ROLE reader;
CREATE ROLE by_column;
CREATE TABLE shop (id int PRIMARY KEY, code text UNIQUE, note text);
INSERT INTO shop SELECT k, 'c' || k, 'n' || k FROM generate_series(1, 12) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE RESTRICT ON UPDATE RESTRICT);
INSERT INTO shop_kids VALUES (1, 3), (2, 7), (3, 11);
CREATE TABLE shop_bin (id int PRIMARY KEY, note text);
INSERT INTO shop_bin SELECT k, 'n' || k FROM generate_series(1, 6) k;
CREATE TABLE shop_refs (id int PRIMARY KEY, bid int REFERENCES shop_bin);
INSERT INTO shop_refs VALUES (1, 2), (2, 4);
CREATE TABLE twin (id int PRIMARY KEY, code text UNIQUE, note text);
INSERT INTO twin SELECT k, 'c' || k, 'n' || k FROM generate_series(1, 12) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int REFERENCES twin ON DELETE RESTRICT ON UPDATE RESTRICT);
INSERT INTO twin_kids VALUES (1, 3), (2, 7), (3, 11);
CREATE TABLE twin_bin (id int PRIMARY KEY, note text);
INSERT INTO twin_bin SELECT k, 'n' || k FROM generate_series(1, 6) k;
CREATE TABLE twin_refs (id int PRIMARY KEY, bid int REFERENCES twin_bin);
INSERT INTO twin_refs VALUES (1, 2), (2, 4);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_kids');
SELECT rowbranch.enable('shop_bin');
SELECT rowbranch.enable('shop_refs');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
GRANT DELETE ON shop TO blind;
GRANT DELETE, UPDATE (id), SELECT (note) ON shop TO by_note;
GRANT SELECT, DELETE, UPDATE ON shop TO reader;
GRANT DELETE, UPDATE (id), SELECT (id) ON shop TO by_column;
GRANT DELETE ON shop_bin TO blind;
GRANT DELETE, UPDATE (id), SELECT (note) ON shop_bin TO by_note;
GRANT SELECT, DELETE, UPDATE ON shop_bin TO reader;
GRANT DELETE ON twin TO blind;
GRANT DELETE, UPDATE (id), SELECT (note) ON twin TO by_note;
GRANT SELECT, DELETE, UPDATE ON twin TO reader;
GRANT DELETE, UPDATE (id), SELECT (id) ON twin TO by_column;
GRANT DELETE ON twin_bin TO blind;
GRANT DELETE, UPDATE (id), SELECT (note) ON twin_bin TO by_note;
GRANT SELECT, DELETE, UPDATE ON twin_bin TO reader;
\o
\c
\set VERBOSITY default
SET ROLE blind; DELETE FROM twin;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE blind; DELETE FROM shop;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE by_note; DELETE FROM twin WHERE note = 'n3';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE by_note; DELETE FROM shop WHERE note = 'n3';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE by_note; UPDATE twin SET id = 93 WHERE note = 'n7';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE by_note; UPDATE shop SET id = 93 WHERE note = 'n7';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE reader; DELETE FROM twin WHERE id = 3;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE reader; DELETE FROM shop WHERE id = 3;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE reader; UPDATE twin SET id = 97 WHERE id = 7;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE reader; UPDATE shop SET id = 97 WHERE id = 7;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE by_column; DELETE FROM twin WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE by_column; DELETE FROM shop WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE by_column; UPDATE twin SET id = 91 WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE by_column; UPDATE shop SET id = 91 WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE blind; DELETE FROM twin_bin;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE blind; DELETE FROM shop_bin;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE by_note; DELETE FROM twin_bin WHERE note = 'n2';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE by_note; DELETE FROM shop_bin WHERE note = 'n2';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE by_note; UPDATE twin_bin SET id = 95 WHERE note = 'n4';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE by_note; UPDATE shop_bin SET id = 95 WHERE note = 'n4';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE reader; DELETE FROM twin_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE reader; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE reader; UPDATE twin_bin SET id = 94 WHERE id = 4;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET ROLE reader; UPDATE shop_bin SET id = 94 WHERE id = 4;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE blind; DELETE FROM twin;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE blind; DELETE FROM shop;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE by_note; DELETE FROM twin WHERE note = 'n3';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE by_note; DELETE FROM shop WHERE note = 'n3';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE by_note; UPDATE twin SET id = 93 WHERE note = 'n7';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE by_note; UPDATE shop SET id = 93 WHERE note = 'n7';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE reader; DELETE FROM twin WHERE id = 3;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE reader; DELETE FROM shop WHERE id = 3;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE reader; UPDATE twin SET id = 97 WHERE id = 7;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE reader; UPDATE shop SET id = 97 WHERE id = 7;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE by_column; DELETE FROM twin WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE by_column; DELETE FROM shop WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE by_column; UPDATE twin SET id = 91 WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE by_column; UPDATE shop SET id = 91 WHERE id = 11;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE blind; DELETE FROM twin_bin;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE blind; DELETE FROM shop_bin;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE by_note; DELETE FROM twin_bin WHERE note = 'n2';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE by_note; DELETE FROM shop_bin WHERE note = 'n2';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE by_note; UPDATE twin_bin SET id = 95 WHERE note = 'n4';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE by_note; UPDATE shop_bin SET id = 95 WHERE note = 'n4';
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE reader; DELETE FROM twin_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE reader; DELETE FROM shop_bin WHERE id = 2;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE reader; UPDATE twin_bin SET id = 94 WHERE id = 4;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SET ROLE reader; UPDATE shop_bin SET id = 94 WHERE id = 4;
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
SELECT (array_agg(c.relname::text ORDER BY c.relname))[1] AS s1, (array_agg(c.relname::text ORDER BY c.relname))[2] AS s2, (array_agg(c.relname::text ORDER BY c.relname))[3] AS s3, (array_agg(c.relname::text ORDER BY c.relname))[4] AS s4, (array_agg(c.relname::text ORDER BY c.relname))[5] AS s5, (array_agg(c.relname::text ORDER BY c.relname))[6] AS s6, (array_agg(c.relname::text ORDER BY c.relname))[7] AS s7, (array_agg(c.relname::text ORDER BY c.relname))[8] AS s8 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'rowbranch' AND c.relkind = 'r' AND c.relname ~ '^(data|base)_[0-9]+$' \gset
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (100, :'s1', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO shop (id, code, note) VALUES (100, :'s1', 'x');
\o
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO twin (id, code, note) VALUES (101, %L, ''x'')', :'s1'), :'s1');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO shop (id, code, note) VALUES (101, %L, ''x'')', :'s1'), :'s1');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 100;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM shop WHERE id = 100;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (102, :'s1', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, note) VALUES (102, :'s1', 'x');
\o
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO twin (id, code, note) VALUES (103, %L, ''x'')', :'s1'), :'s1');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO shop (id, code, note) VALUES (103, %L, ''x'')', :'s1'), :'s1');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 102;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 102;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (104, :'s2', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO shop (id, code, note) VALUES (104, :'s2', 'x');
\o
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO twin (id, code, note) VALUES (105, %L, ''x'')', :'s2'), :'s2');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO shop (id, code, note) VALUES (105, %L, ''x'')', :'s2'), :'s2');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 104;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM shop WHERE id = 104;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (106, :'s2', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, note) VALUES (106, :'s2', 'x');
\o
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO twin (id, code, note) VALUES (107, %L, ''x'')', :'s2'), :'s2');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO shop (id, code, note) VALUES (107, %L, ''x'')', :'s2'), :'s2');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 106;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 106;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (108, :'s3', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO shop (id, code, note) VALUES (108, :'s3', 'x');
\o
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO twin (id, code, note) VALUES (109, %L, ''x'')', :'s3'), :'s3');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO shop (id, code, note) VALUES (109, %L, ''x'')', :'s3'), :'s3');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 108;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM shop WHERE id = 108;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (110, :'s3', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, note) VALUES (110, :'s3', 'x');
\o
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO twin (id, code, note) VALUES (111, %L, ''x'')', :'s3'), :'s3');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO shop (id, code, note) VALUES (111, %L, ''x'')', :'s3'), :'s3');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 110;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 110;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (112, :'s4', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO shop (id, code, note) VALUES (112, :'s4', 'x');
\o
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO twin (id, code, note) VALUES (113, %L, ''x'')', :'s4'), :'s4');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO shop (id, code, note) VALUES (113, %L, ''x'')', :'s4'), :'s4');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 112;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM shop WHERE id = 112;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (114, :'s4', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, note) VALUES (114, :'s4', 'x');
\o
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO twin (id, code, note) VALUES (115, %L, ''x'')', :'s4'), :'s4');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO shop (id, code, note) VALUES (115, %L, ''x'')', :'s4'), :'s4');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 114;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 114;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (116, :'s5', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO shop (id, code, note) VALUES (116, :'s5', 'x');
\o
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO twin (id, code, note) VALUES (117, %L, ''x'')', :'s5'), :'s5');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO shop (id, code, note) VALUES (117, %L, ''x'')', :'s5'), :'s5');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 116;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM shop WHERE id = 116;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (118, :'s5', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, note) VALUES (118, :'s5', 'x');
\o
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO twin (id, code, note) VALUES (119, %L, ''x'')', :'s5'), :'s5');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO shop (id, code, note) VALUES (119, %L, ''x'')', :'s5'), :'s5');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 118;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 118;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (120, :'s6', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO shop (id, code, note) VALUES (120, :'s6', 'x');
\o
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO twin (id, code, note) VALUES (121, %L, ''x'')', :'s6'), :'s6');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO shop (id, code, note) VALUES (121, %L, ''x'')', :'s6'), :'s6');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 120;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM shop WHERE id = 120;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (122, :'s6', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, note) VALUES (122, :'s6', 'x');
\o
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO twin (id, code, note) VALUES (123, %L, ''x'')', :'s6'), :'s6');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO shop (id, code, note) VALUES (123, %L, ''x'')', :'s6'), :'s6');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 122;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 122;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (124, :'s7', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO shop (id, code, note) VALUES (124, :'s7', 'x');
\o
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO twin (id, code, note) VALUES (125, %L, ''x'')', :'s7'), :'s7');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO shop (id, code, note) VALUES (125, %L, ''x'')', :'s7'), :'s7');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 124;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM shop WHERE id = 124;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (126, :'s7', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, note) VALUES (126, :'s7', 'x');
\o
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO twin (id, code, note) VALUES (127, %L, ''x'')', :'s7'), :'s7');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO shop (id, code, note) VALUES (127, %L, ''x'')', :'s7'), :'s7');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 126;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 126;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (128, :'s8', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO shop (id, code, note) VALUES (128, :'s8', 'x');
\o
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO twin (id, code, note) VALUES (129, %L, ''x'')', :'s8'), :'s8');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SELECT told(format('INSERT INTO shop (id, code, note) VALUES (129, %L, ''x'')', :'s8'), :'s8');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 128;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM shop WHERE id = 128;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO twin (id, code, note) VALUES (130, :'s8', 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, note) VALUES (130, :'s8', 'x');
\o
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO twin (id, code, note) VALUES (131, %L, ''x'')', :'s8'), :'s8');
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f'; SELECT told(format('INSERT INTO shop (id, code, note) VALUES (131, %L, ''x'')', :'s8'), :'s8');
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM twin WHERE id = 130;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 130;
\o
\c
SET client_min_messages = warning;
SELECT id, code, note FROM twin ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, code, note FROM shop ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, code, note FROM twin ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, code, note FROM shop ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_kids, twin_bin, twin_refs, shop, shop_kids, shop_bin, shop_refs;
DROP FUNCTION told(text, text);
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY blind, by_note, reader, by_column;
DROP ROLE blind, by_note, reader, by_column;
