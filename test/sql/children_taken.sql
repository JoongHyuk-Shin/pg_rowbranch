\set VERBOSITY terse
CREATE SCHEMA quay;
SET search_path = quay;
\echo == a key that the session deferred is asked about before the merge of another table
CREATE TABLE pier (id integer PRIMARY KEY, number integer UNIQUE);
CREATE TABLE boat (id integer PRIMARY KEY, pier integer CONSTRAINT boat_pier_fkey REFERENCES pier (number) DEFERRABLE, note text);
CREATE TABLE buoy (id integer PRIMARY KEY, note text);
INSERT INTO pier VALUES (1, 10), (3, 30);
INSERT INTO boat VALUES (1, NULL, 'made');
INSERT INTO buoy VALUES (1, 'made');
SELECT rowbranch.enable('pier'), rowbranch.enable('boat'), rowbranch.enable('buoy'), rowbranch.create_branch('bay');
SET rowbranch.branch = 'bay';
UPDATE buoy SET note = 'bay';
RESET rowbranch.branch;
BEGIN;
SET CONSTRAINTS ALL DEFERRED;
INSERT INTO boat VALUES (7, 77, 'of no pier');
SELECT rowbranch.merge('bay');
ROLLBACK;
SELECT rowbranch.merge('bay');


\echo == a key of a table to itself is asked about
CREATE TABLE root (id integer PRIMARY KEY, code integer UNIQUE, up integer REFERENCES root (code));
INSERT INTO root VALUES (1, 10), (3, 30), (5, 50);
SELECT rowbranch.enable('root'), rowbranch.create_branch('tree');
SET rowbranch.branch = 'tree';
UPDATE root SET up = 10 WHERE id = 5;
RESET rowbranch.branch;
UPDATE root SET code = 11 WHERE id = 1;
UPDATE root SET code = 10 WHERE id = 3;
SELECT rowbranch.merge('tree');

\echo == the parent had the value when the two sides last had it in common
SET rowbranch.branch = 'bay';
UPDATE pier SET number = 12 WHERE id = 1;
UPDATE pier SET number = 10 WHERE id = 3;
UPDATE boat SET pier = 10;
RESET rowbranch.branch;
SELECT rowbranch.merge_from('bay');
DELETE FROM boat;
SET rowbranch.branch = 'bay';
UPDATE boat SET pier = NULL;
UPDATE pier SET number = 31 WHERE id = 3;
UPDATE pier SET number = 10 WHERE id = 1;
UPDATE boat SET pier = 10, note = 'bay';
RESET rowbranch.branch;
SELECT rowbranch.resolve('bay', 'boat', '{"id": 1}', 'theirs');
SELECT rowbranch.merge('bay');
SELECT boat.id, pier.id AS pier FROM boat JOIN pier ON number = pier;

\echo == a generated reference is asked about
CREATE TABLE dial (id integer PRIMARY KEY, spot integer UNIQUE);
CREATE TABLE hand (id integer PRIMARY KEY, turns integer, spot integer GENERATED ALWAYS AS (turns % 10) STORED REFERENCES dial (spot));
INSERT INTO dial VALUES (1, 1), (2, 2), (3, 3);
INSERT INTO hand VALUES (1, 1);
SELECT rowbranch.enable('dial'), rowbranch.enable('hand'), rowbranch.create_branch('clock');
SET rowbranch.branch = 'clock';
UPDATE hand SET turns = 12;
RESET rowbranch.branch;
UPDATE hand SET turns = 3;
UPDATE dial SET spot = 9 WHERE id = 2;
UPDATE dial SET spot = 2 WHERE id = 1;
SELECT rowbranch.resolve('clock', 'hand', '{"id": 1}', 'theirs');

SELECT count(rowbranch.drop_branch(name)) FROM rowbranch.branches() WHERE name IN ('port', 'inn', 'bay', 'tree', 'sea', 'creek', 'clock');
SELECT count(rowbranch.disable(relid)) FROM rowbranch.enabled WHERE relid IN (SELECT oid FROM pg_class WHERE relnamespace = 'quay'::regnamespace);
RESET search_path;
SET client_min_messages = warning;
DROP SCHEMA quay CASCADE;
RESET client_min_messages;
\set VERBOSITY default
