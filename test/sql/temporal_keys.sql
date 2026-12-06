\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
\o /dev/null
CREATE DATABASE shape1;
\o
\c shape1 :"boot"
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE shop (id int, room int4range, during daterange, who text, PRIMARY KEY (room, during WITHOUT OVERLAPS));
INSERT INTO shop VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-01,2026-02-01)', 'b');
CREATE TABLE twin (id int, room int4range, during daterange, who text, PRIMARY KEY (room, during WITHOUT OVERLAPS));
INSERT INTO twin VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-01,2026-02-01)', 'b');
CREATE TABLE fork (id int, room int4range, during daterange, who text, PRIMARY KEY (room, during WITHOUT OVERLAPS));
INSERT INTO fork VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-01,2026-02-01)', 'b');
\o
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO twin VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x');
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO shop VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x');
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO twin VALUES (4, '[1,2)', '[2026-02-01,2026-03-01)', 'c');
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO shop VALUES (4, '[1,2)', '[2026-02-01,2026-03-01)', 'c');
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE twin SET during = '[2026-01-10,2026-02-10)' WHERE who = 'b';
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE shop SET during = '[2026-01-10,2026-02-10)' WHERE who = 'b';
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE twin SET during = '[2026-01-20,2026-02-20)' WHERE who = 'a';
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE shop SET during = '[2026-01-20,2026-02-20)' WHERE who = 'a';
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO twin VALUES (5, '[1,2)', '[2026-02-10,2026-03-05)', 'e') ON CONFLICT DO NOTHING;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO shop VALUES (5, '[1,2)', '[2026-02-10,2026-03-05)', 'e') ON CONFLICT DO NOTHING;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
DELETE FROM twin WHERE who = 'c' RETURNING who;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
DELETE FROM shop WHERE who = 'c' RETURNING who;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO twin VALUES (6, '[1,2)', '[2026-02-01,2026-03-01)', 'd') ON CONFLICT DO NOTHING;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO shop VALUES (6, '[1,2)', '[2026-02-01,2026-03-01)', 'd') ON CONFLICT DO NOTHING;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO twin VALUES (7, '[1,2)', 'empty', 'm');
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO shop VALUES (7, '[1,2)', 'empty', 'm');
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE twin SET room = '[2,3)' WHERE who = 'a';
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE shop SET room = '[2,3)' WHERE who = 'a';
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SELECT id, room, during, who FROM twin ORDER BY id;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SELECT id, room, during, who FROM shop ORDER BY id;
\c :"testdb" :"boot"
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
\o /dev/null
CREATE DATABASE shape2;
\o
\c shape2 :"boot"
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE shop (id int PRIMARY KEY, room int4range, during daterange, who text, UNIQUE (room, during WITHOUT OVERLAPS));
INSERT INTO shop VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-01,2026-02-01)', 'b');
CREATE TABLE twin (id int PRIMARY KEY, room int4range, during daterange, who text, UNIQUE (room, during WITHOUT OVERLAPS));
INSERT INTO twin VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-01,2026-02-01)', 'b');
CREATE TABLE fork (id int PRIMARY KEY, room int4range, during daterange, who text, UNIQUE (room, during WITHOUT OVERLAPS));
INSERT INTO fork VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-01,2026-02-01)', 'b');
\o
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
\o
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO twin VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x');
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO shop VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x');
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO twin VALUES (4, '[1,2)', '[2026-02-01,2026-03-01)', 'c');
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO shop VALUES (4, '[1,2)', '[2026-02-01,2026-03-01)', 'c');
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE twin SET during = '[2026-01-10,2026-02-10)' WHERE who = 'b';
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE shop SET during = '[2026-01-10,2026-02-10)' WHERE who = 'b';
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE twin SET during = '[2026-01-20,2026-02-20)' WHERE who = 'a';
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE shop SET during = '[2026-01-20,2026-02-20)' WHERE who = 'a';
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO twin VALUES (5, '[1,2)', '[2026-02-10,2026-03-05)', 'e') ON CONFLICT DO NOTHING;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO shop VALUES (5, '[1,2)', '[2026-02-10,2026-03-05)', 'e') ON CONFLICT DO NOTHING;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
DELETE FROM twin WHERE who = 'c' RETURNING who;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
DELETE FROM shop WHERE who = 'c' RETURNING who;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO twin VALUES (6, '[1,2)', '[2026-02-01,2026-03-01)', 'd') ON CONFLICT DO NOTHING;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO shop VALUES (6, '[1,2)', '[2026-02-01,2026-03-01)', 'd') ON CONFLICT DO NOTHING;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO twin VALUES (7, '[1,2)', 'empty', 'm');
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
INSERT INTO shop VALUES (7, '[1,2)', 'empty', 'm');
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE twin SET room = '[2,3)' WHERE who = 'a';
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
UPDATE shop SET room = '[2,3)' WHERE who = 'a';
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SELECT id, room, during, who FROM twin ORDER BY id;
\c
SET datestyle = 'ISO, MDY';
SET client_min_messages = warning;
SELECT id, room, during, who FROM shop ORDER BY id;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE shape1;
DROP DATABASE shape2;
