\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_stored_images;
CREATE DATABASE rb_stored_images;
\c rb_stored_images :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE prices (id int PRIMARY KEY, ratio float8, label text);
INSERT INTO prices VALUES (1, 0, 'a');
SELECT rowbranch.enable('prices');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE prices SET ratio = '-0' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch='f';
UPDATE prices SET label = 'A' WHERE id = 1;
\o
\c
SELECT pk ->> 'id' FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
\o /dev/null
\set VERBOSITY default
SELECT rowbranch.merge('f');
\set VERBOSITY sqlstate
\o
\c
SELECT ratio::text, label FROM prices;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_stored_images;
