\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE par (id int PRIMARY KEY, v text);
CREATE TABLE kid (extra int) INHERITS (par);
INSERT INTO par VALUES (1, 'p');
INSERT INTO kid VALUES (2, 'k', 9);
CREATE TABLE top (id int PRIMARY KEY, v text);
CREATE TABLE sub (id int PRIMARY KEY, v text, extra int);
ALTER TABLE sub INHERIT top;
INSERT INTO sub VALUES (3, 's', 1);
CREATE TABLE lone (id int PRIMARY KEY, v text);
INSERT INTO lone VALUES (1, 'l');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('par');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('sub');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
SELECT relname, relkind FROM pg_class WHERE oid IN ('par'::regclass, 'kid'::regclass, 'top'::regclass, 'sub'::regclass) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT * FROM par ORDER BY id;
\c
SET client_min_messages = warning;
SELECT * FROM kid;
\c
SET client_min_messages = warning;
SELECT * FROM top;
\c
SET client_min_messages = warning;
SELECT * FROM sub;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('lone');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch(NULL);
\o
\c
SET client_min_messages = warning;
SELECT name, parent FROM rowbranch.branches() ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO lone VALUES (2, 'f');
\o
\c
SET client_min_messages = warning;
SELECT id FROM lone ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id FROM lone ORDER BY id;
\c
SET client_min_messages = warning;
SELECT name, parent FROM rowbranch.branches() ORDER BY 1;
\c
SET client_min_messages = warning;
DROP TABLE par, kid, top, sub, lone;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
