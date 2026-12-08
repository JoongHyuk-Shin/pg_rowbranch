\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
\o /dev/null
DROP DATABASE IF EXISTS rb_cascade;
DROP ROLE IF EXISTS rb_cascade_owner, rb_cascade_writer;
CREATE DATABASE rb_cascade;
CREATE ROLE rb_cascade_owner;
CREATE ROLE rb_cascade_writer;
\o
\c rb_cascade :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE SCHEMA app AUTHORIZATION rb_cascade_owner;
GRANT USAGE ON SCHEMA rowbranch TO rb_cascade_owner;
GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO rb_cascade_owner;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET ROLE rb_cascade_owner;
SET search_path = app;
CREATE TABLE owners (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE pets (id int PRIMARY KEY, owner_id int REFERENCES owners ON DELETE CASCADE, name text NOT NULL);
CREATE TABLE seen (who text, path text, pet int);
CREATE FUNCTION note_pet() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
        INSERT INTO seen VALUES (current_user, current_setting('search_path'), OLD.id); RETURN OLD; END $$;
CREATE TRIGGER note BEFORE DELETE ON pets FOR EACH ROW EXECUTE FUNCTION note_pet();
INSERT INTO owners VALUES (1, 'a'), (2, 'b'), (3, 'c'), (4, 'd');
INSERT INTO pets VALUES (10, 1, 'p10'), (11, 1, 'p11'), (20, 2, 'p20'), (30, 3, 'p30');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SELECT rowbranch.enable('owners');
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
DELETE FROM owners WHERE id = 3;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
DELETE FROM owners WHERE id = 4;
SELECT count(*) FROM owners;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SELECT rowbranch.enable('pets');
SELECT rowbranch.create_branch('f');
\o
\c
\set QUIET off
SET search_path = 'app';
SET rowbranch.branch = 'main';
DELETE FROM owners WHERE id = 1;
\set QUIET on
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM pets;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(who || '/' || path || '/' || pet, ' ' ORDER BY pet) FROM seen;
\c
SET search_path = 'app';
SET rowbranch.branch = 'f';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM pets;
\c
SET search_path = 'app';
SET rowbranch.branch = 'f';
SET search_path = app, public;
DELETE FROM owners WHERE id = 2 RETURNING id;
SELECT path FROM seen WHERE pet = 20;
\c
SET search_path = 'app';
SELECT string_agg(tbl::text || (pk ->> 'id') || op, ' ' ORDER BY tbl::text, pk ->> 'id') FROM rowbranch.diff('f');
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT count(*) FROM pets WHERE id = 20;
\c
SET search_path = 'app';
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM owners WHERE id = 3;
ROLLBACK;
SELECT count(*) FROM pets WHERE id = 30;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE TABLE nodes (id int PRIMARY KEY, up int REFERENCES nodes ON DELETE CASCADE);
INSERT INTO nodes VALUES (1, NULL), (2, 1), (3, 2), (4, 1), (5, NULL);
SELECT rowbranch.enable('nodes');
SELECT rowbranch.create_branch('t');
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 't';
DELETE FROM nodes WHERE id = 1;
SELECT string_agg(id::text, ' ' ORDER BY id) FROM nodes;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT count(*) FROM nodes;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SELECT rowbranch.drop_branch('t');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE TABLE ma (a int, b int, note text, PRIMARY KEY (a, b));
CREATE TABLE mb (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES ma ON DELETE CASCADE);
CREATE TABLE mc (id int PRIMARY KEY, mb_id int REFERENCES mb);
CREATE FUNCTION touch() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NULL; END $$;
CREATE TRIGGER touch AFTER DELETE ON ma FOR EACH STATEMENT EXECUTE FUNCTION touch();
INSERT INTO ma VALUES (1, 1, 'x'), (1, 2, 'y'), (2, 1, 'z');
INSERT INTO mb VALUES (100, 1, 1), (101, 1, 2), (102, 2, 1), (103, 1, NULL);
INSERT INTO mc VALUES (1000, 102);
SELECT rowbranch.enable('ma');
SELECT rowbranch.enable('mb');
SELECT rowbranch.enable('mc');
SELECT rowbranch.create_branch('m');
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
DELETE FROM ma WHERE a = 1;
SELECT string_agg(id::text, ' ' ORDER BY id) FROM mb;
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
DELETE FROM ma WHERE a = 2;
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
SELECT count(*) FROM ma;
\c
SET search_path = 'app';
SELECT rowbranch.merge('m');
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM mb;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE TABLE da (id int PRIMARY KEY);
CREATE TABLE db (id int PRIMARY KEY, da_id int REFERENCES da ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED);
INSERT INTO da VALUES (1), (2);
INSERT INTO db VALUES (10, 1), (20, 2);
SELECT rowbranch.drop_branch('m');
SELECT rowbranch.enable('da');
SELECT rowbranch.enable('db');
SELECT rowbranch.create_branch('d');
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'd';
BEGIN;
DELETE FROM da WHERE id = 1;
SELECT string_agg(id::text, ' ' ORDER BY id) FROM db;
COMMIT;
\c
SET search_path = 'app';
SET rowbranch.branch = 'd';
BEGIN;
INSERT INTO db VALUES (30, 9);
SELECT count(*) FROM db;
ROLLBACK;
\c
SET search_path = 'app';
SET rowbranch.branch = 'd';
BEGIN;
INSERT INTO db VALUES (30, 9);
COMMIT;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT count(*) FROM db;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SELECT rowbranch.drop_branch('d');
CREATE TABLE sa (id int PRIMARY KEY);
CREATE TABLE sb (id int PRIMARY KEY, sa_id int REFERENCES sa ON DELETE SET NULL ON UPDATE CASCADE);
INSERT INTO sa VALUES (1), (2), (3);
INSERT INTO sb VALUES (10, 1), (20, 2), (30, 3);
SELECT rowbranch.enable('sa');
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
DELETE FROM sa WHERE id = 1;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
UPDATE sa SET id = 9 WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SELECT rowbranch.enable('sb');
SELECT rowbranch.create_branch('s');
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 's';
UPDATE sa SET id = id + 1;
SELECT string_agg(id || ':' || sa_id, ' ' ORDER BY id) FROM sb;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE TABLE ta (id int PRIMARY KEY);
CREATE TABLE tb (id int PRIMARY KEY, ta_id int REFERENCES ta ON DELETE SET NULL ON UPDATE CASCADE DEFERRABLE INITIALLY DEFERRED);
INSERT INTO ta VALUES (1), (2);
INSERT INTO tb VALUES (10, 1), (20, 2);
SELECT rowbranch.drop_branch('s');
SELECT rowbranch.enable('ta');
SELECT rowbranch.enable('tb');
SELECT rowbranch.create_branch('t');
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 't';
BEGIN;
DELETE FROM ta WHERE id = 1;
UPDATE ta SET id = 5 WHERE id = 2;
SELECT string_agg(id || ':' || coalesce(ta_id::text, '-'), ' ' ORDER BY id) FROM tb;
COMMIT;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE TABLE ua (a int, b int, PRIMARY KEY (a, b));
CREATE TABLE ub (id int PRIMARY KEY, a int DEFAULT 9, b int DEFAULT 9, FOREIGN KEY (a, b) REFERENCES ua ON DELETE SET DEFAULT ON UPDATE CASCADE);
INSERT INTO ua VALUES (1, 1), (1, 2), (9, 9);
INSERT INTO ub VALUES (100, 1, 1), (101, 1, 2), (102, NULL, 2);
SELECT rowbranch.drop_branch('t');
SELECT rowbranch.enable('ua');
SELECT rowbranch.enable('ub');
SELECT rowbranch.create_branch('u');
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
UPDATE ua SET b = 3 WHERE b = 2;
SELECT string_agg(id || ':' || coalesce(a::text, '-') || ',' || b, ' ' ORDER BY id) FROM ub;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
DELETE FROM ua WHERE a = 1 AND b = 1 RETURNING WITH (OLD AS o) o.b;
SELECT string_agg(id || ':' || a || ',' || b, ' ' ORDER BY id) FROM ub WHERE a IS NOT NULL;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
DELETE FROM ua WHERE a = 9;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SELECT rowbranch.drop_branch('u');
CREATE TABLE wa (id int PRIMARY KEY);
INSERT INTO wa SELECT generate_series(1, 9);
CREATE TABLE wk (id int PRIMARY KEY, a int REFERENCES wa);
INSERT INTO wk VALUES (10, 1), (20, 2), (21, 2), (40, 4), (50, 5), (60, 6);
CREATE TABLE wn (id int PRIMARY KEY, a int REFERENCES wa ON DELETE SET NULL);
INSERT INTO wn VALUES (30, 3), (31, 3);
CREATE TABLE wc (id int PRIMARY KEY, a int REFERENCES wa ON DELETE CASCADE);
INSERT INTO wc VALUES (70, 7), (71, 7), (80, 8), (81, 8);
CREATE TABLE wg (id int PRIMARY KEY, c int REFERENCES wc);
INSERT INTO wg VALUES (710, 71);
CREATE TABLE wo (id int PRIMARY KEY);
INSERT INTO wo VALUES (1), (2), (3);
CREATE TABLE ws (id int PRIMARY KEY, a int REFERENCES wa);
INSERT INTO ws VALUES (1, 9), (2, 9), (101, 9), (102, 9);
CREATE TABLE wlog (branch text, line text);
CREATE FUNCTION seen_by() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
        INSERT INTO wlog SELECT current_setting('rowbranch.branch'), string_agg(a::text, ' ' ORDER BY a) FROM wk; RETURN NULL; END $$;
CREATE TRIGGER seen AFTER DELETE ON wo FOR EACH STATEMENT EXECUTE FUNCTION seen_by();
CREATE FUNCTION let_go() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
        UPDATE ws SET a = NULL WHERE id = OLD.id + 100; RETURN OLD; END $$;
CREATE TRIGGER let_go BEFORE DELETE ON ws FOR EACH ROW EXECUTE FUNCTION let_go();
CREATE FUNCTION gone_rows() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
        INSERT INTO wlog SELECT current_setting('rowbranch.branch'), string_agg(id::text, ' ' ORDER BY id) FROM gone; RETURN NULL; END $$;
CREATE TRIGGER gone AFTER DELETE ON ws REFERENCING OLD TABLE AS gone FOR EACH STATEMENT EXECUTE FUNCTION gone_rows();
CREATE FUNCTION note_write() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO wlog VALUES ('none', '9'); RETURN NULL; END $$;
CREATE TABLE wt (id int PRIMARY KEY, a int REFERENCES wa);
INSERT INTO wt VALUES (1, 9);
CREATE TRIGGER noted BEFORE INSERT OR DELETE ON wt FOR EACH STATEMENT EXECUTE FUNCTION note_write();
CREATE TABLE wx (id int PRIMARY KEY);
CREATE FUNCTION two_parts() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
        WITH d AS (DELETE FROM wt WHERE id = -NEW.id) DELETE FROM wo WHERE id = -NEW.id; RETURN NEW; END $$;
CREATE TRIGGER two_parts BEFORE INSERT ON wx FOR EACH ROW EXECUTE FUNCTION two_parts();
CREATE TABLE wy (id int PRIMARY KEY);
INSERT INTO wy VALUES (1);
CREATE FUNCTION copy_in() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
        EXECUTE format('COPY (SELECT 500, NULL) TO %1$L', current_setting('data_directory') || '/rb_cascade_copy');
        EXECUTE format('COPY wt FROM %1$L', current_setting('data_directory') || '/rb_cascade_copy'); RETURN NULL; END $$;
CREATE TRIGGER copy_in AFTER DELETE ON wy FOR EACH STATEMENT EXECUTE FUNCTION copy_in();
SELECT rowbranch.enable(t::regclass) FROM unnest(ARRAY['wa', 'wk', 'wn', 'wc', 'wg', 'wo', 'ws', 'wt', 'wx', 'wy']) t;
SELECT rowbranch.create_branch('u');
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM wk WHERE a = 1 RETURNING id) DELETE FROM wa WHERE id = 1 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM wa;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM wk WHERE id = 20) DELETE FROM wa WHERE id = 2;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
WITH p AS (DELETE FROM wa WHERE id = 2) DELETE FROM wk WHERE id = 20;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM wn WHERE id = 30 RETURNING id) DELETE FROM wa WHERE id = 3 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM wn;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
WITH p AS (DELETE FROM wa WHERE id = 4), k AS (DELETE FROM wk WHERE a = 4) SELECT 'done';
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM wk;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO wa VALUES (90)) INSERT INTO wk VALUES (900, 90) RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM wa;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
WITH u AS (UPDATE wk SET a = 91 WHERE a = 5) UPDATE wa SET id = 91 WHERE id = 5 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM wk;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM wc WHERE id = 70) DELETE FROM wa WHERE id = 7;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM wk WHERE a = 2) DELETE FROM wo WHERE id = 1;
SELECT line FROM wlog WHERE branch = 'main';
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
DELETE FROM wlog;
WITH d AS (DELETE FROM ws WHERE id IN (1, 2)) DELETE FROM wo WHERE id = 2;
SELECT string_agg(line, '/') FROM wlog WHERE line !~ '9';
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM ws;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM wt WHERE id = 1), i AS (INSERT INTO wt VALUES (3, 2)) DELETE FROM wk WHERE a = 6 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM wt;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM wt WHERE id = 3) DELETE FROM wy WHERE id = 1 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM wt;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
INSERT INTO wx VALUES (1), (2);
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM wx;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
WITH d AS (DELETE FROM wk WHERE a = 1 RETURNING id) DELETE FROM wa WHERE id = 1 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM wa;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
WITH d AS (DELETE FROM wk WHERE id = 20) DELETE FROM wa WHERE id = 2;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
WITH p AS (DELETE FROM wa WHERE id = 2) DELETE FROM wk WHERE id = 20;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
WITH d AS (DELETE FROM wn WHERE id = 30 RETURNING id) DELETE FROM wa WHERE id = 3 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM wn;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
WITH p AS (DELETE FROM wa WHERE id = 4), k AS (DELETE FROM wk WHERE a = 4) SELECT 'done';
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM wk;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
WITH i AS (INSERT INTO wa VALUES (90)) INSERT INTO wk VALUES (900, 90) RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM wa;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
WITH u AS (UPDATE wk SET a = 91 WHERE a = 5) UPDATE wa SET id = 91 WHERE id = 5 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM wk;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
WITH d AS (DELETE FROM wc WHERE id = 70) DELETE FROM wa WHERE id = 7;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
WITH d AS (DELETE FROM wk WHERE a = 2) DELETE FROM wo WHERE id = 1;
SELECT line FROM wlog WHERE branch = 'u';
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
DELETE FROM wlog;
WITH d AS (DELETE FROM ws WHERE id IN (1, 2)) DELETE FROM wo WHERE id = 2;
SELECT string_agg(line, '/') FROM wlog WHERE line !~ '9';
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM ws;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
WITH d AS (DELETE FROM wt WHERE id = 1), i AS (INSERT INTO wt VALUES (3, 2)) DELETE FROM wk WHERE a = 6 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM wt;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
WITH d AS (DELETE FROM wt WHERE id = 3) DELETE FROM wy WHERE id = 1 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
SELECT string_agg(id || ':' || coalesce(a::text, '-'), ' ' ORDER BY id) FROM wt;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
INSERT INTO wx VALUES (1), (2);
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM wx;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM wc WHERE id = 80) DELETE FROM wa WHERE id = 8;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM wc;
\c
SET search_path = 'app';
SET rowbranch.branch = 'u';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM wc;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SELECT rowbranch.drop_branch('u');
CREATE TABLE teams (id int PRIMARY KEY, code int NOT NULL UNIQUE);
CREATE TABLE members (id int PRIMARY KEY, team_id int REFERENCES teams ON DELETE CASCADE, team_code int REFERENCES teams (code));
INSERT INTO teams SELECT k, k * 10 FROM generate_series(1, 6) k;
INSERT INTO members VALUES (10, 1, 10), (20, 2, 20), (30, 3, 40);
CREATE FUNCTION tidy() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
        DELETE FROM members WHERE team_code NOT IN (SELECT code FROM teams); RETURN NULL; END $$;
CREATE TRIGGER tidy AFTER DELETE ON teams FOR EACH STATEMENT EXECUTE FUNCTION tidy();
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SET ROLE rb_cascade_owner;
CREATE FUNCTION is_owner() RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN RETURN current_user = 'rb_cascade_owner'; END $$;
CREATE DOMAIN card_id AS int CHECK (is_owner());
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SET ROLE rb_cascade_owner;
CREATE TABLE tenants_n (id int PRIMARY KEY);
CREATE TABLE users_n (id int PRIMARY KEY, tenant_id int REFERENCES tenants_n ON DELETE CASCADE);
CREATE TABLE cards_n (id card_id PRIMARY KEY, user_id int REFERENCES users_n ON DELETE CASCADE);
CREATE TABLE posts_n (id int PRIMARY KEY, tenant_id int REFERENCES tenants_n ON DELETE CASCADE,
          card int CONSTRAINT "by %s's_n" REFERENCES cards_n );
INSERT INTO tenants_n VALUES (1), (2), (3);
INSERT INTO users_n VALUES (10, 1), (20, 2), (30, 3);
INSERT INTO cards_n VALUES (10, 10), (20, 20), (30, 30);
INSERT INTO posts_n VALUES (100, 1, 10), (200, 2, 20), (300, 1, 30);
GRANT SELECT, DELETE ON tenants_n TO rb_cascade_writer;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SET ROLE rb_cascade_owner;
CREATE TABLE tenants_d (id int PRIMARY KEY);
CREATE TABLE users_d (id int PRIMARY KEY, tenant_id int REFERENCES tenants_d ON DELETE CASCADE);
CREATE TABLE cards_d (id card_id PRIMARY KEY, user_id int REFERENCES users_d ON DELETE CASCADE);
CREATE TABLE posts_d (id int PRIMARY KEY, tenant_id int REFERENCES tenants_d ON DELETE CASCADE,
          card int CONSTRAINT "by %s's_d" REFERENCES cards_d DEFERRABLE);
INSERT INTO tenants_d VALUES (1), (2), (3);
INSERT INTO users_d VALUES (10, 1), (20, 2), (30, 3);
INSERT INTO cards_d VALUES (10, 10), (20, 20), (30, 30);
INSERT INTO posts_d VALUES (100, 1, 10), (200, 2, 20), (300, 1, 30);
GRANT SELECT, DELETE ON tenants_d TO rb_cascade_writer;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SET ROLE rb_cascade_owner;
CREATE TABLE tenants_r (id int PRIMARY KEY);
CREATE TABLE users_r (id int PRIMARY KEY, tenant_id int REFERENCES tenants_r ON DELETE CASCADE);
CREATE TABLE cards_r (id card_id PRIMARY KEY, user_id int REFERENCES users_r ON DELETE CASCADE);
CREATE TABLE posts_r (id int PRIMARY KEY, tenant_id int REFERENCES tenants_r ON DELETE CASCADE,
          card int CONSTRAINT "by %s's_r" REFERENCES cards_r ON DELETE RESTRICT);
INSERT INTO tenants_r VALUES (1), (2), (3);
INSERT INTO users_r VALUES (10, 1), (20, 2), (30, 3);
INSERT INTO cards_r VALUES (10, 10), (20, 20), (30, 30);
INSERT INTO posts_r VALUES (100, 1, 10), (200, 2, 20), (300, 1, 30);
GRANT SELECT, DELETE ON tenants_r TO rb_cascade_writer;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE TABLE zones_n (id int PRIMARY KEY);
CREATE TABLE desks_n (id int PRIMARY KEY, a int REFERENCES zones_n ON UPDATE CASCADE,
          b int REFERENCES zones_n ON UPDATE CASCADE, UNIQUE (a, b));
CREATE TABLE lamps_n (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES desks_n (a, b) ON UPDATE NO ACTION);
INSERT INTO zones_n VALUES (2), (3);
INSERT INTO desks_n VALUES (1, 2, 2), (2, 3, 3);
INSERT INTO lamps_n VALUES (1, 2, 2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE TABLE zones_r (id int PRIMARY KEY);
CREATE TABLE desks_r (id int PRIMARY KEY, a int REFERENCES zones_r ON UPDATE CASCADE,
          b int REFERENCES zones_r ON UPDATE CASCADE, UNIQUE (a, b));
CREATE TABLE lamps_r (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES desks_r (a, b) ON UPDATE RESTRICT);
INSERT INTO zones_r VALUES (2), (3);
INSERT INTO desks_r VALUES (1, 2, 2), (2, 3, 3);
INSERT INTO lamps_r VALUES (1, 2, 2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE TABLE halls_before (id int PRIMARY KEY, code int UNIQUE);
CREATE TABLE seats_before (id int PRIMARY KEY, hall_id int, hall_code int);
INSERT INTO halls_before VALUES (1, 10), (2, 20);
INSERT INTO seats_before VALUES (100, 1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
ALTER TABLE seats_before ADD CONSTRAINT z_code FOREIGN KEY (hall_code) REFERENCES halls_before (code);
ALTER TABLE seats_before ADD CONSTRAINT a_id FOREIGN KEY (hall_id) REFERENCES halls_before ON DELETE CASCADE;
SELECT rowbranch.enable('halls_before');
SELECT rowbranch.enable('seats_before');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE TABLE halls_after (id int PRIMARY KEY, code int UNIQUE);
CREATE TABLE seats_after (id int PRIMARY KEY, hall_id int, hall_code int);
INSERT INTO halls_after VALUES (1, 10), (2, 20);
INSERT INTO seats_after VALUES (100, 1, 10);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SELECT rowbranch.enable('halls_after');
SELECT rowbranch.enable('seats_after');
ALTER TABLE seats_after ADD CONSTRAINT z_code FOREIGN KEY (hall_code) REFERENCES halls_after (code);
ALTER TABLE seats_after ADD CONSTRAINT a_id FOREIGN KEY (hall_id) REFERENCES halls_after ON DELETE CASCADE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
GRANT USAGE ON SCHEMA app TO rb_cascade_writer;
SET ROLE rb_cascade_owner;
CREATE TABLE caught (what text);
CREATE FUNCTION poke() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
        DELETE FROM users_n WHERE id = 20;
        RETURN OLD;
      EXCEPTION WHEN foreign_key_violation THEN
        INSERT INTO caught VALUES (SQLERRM);
        RETURN OLD;
      END $$;
CREATE TRIGGER poke BEFORE DELETE ON users_n FOR EACH ROW WHEN (OLD.id = 10) EXECUTE FUNCTION poke();
RESET ROLE;
SELECT rowbranch.enable(t::regclass) FROM unnest(ARRAY['teams', 'members', 'zones_n', 'desks_n', 'lamps_n', 'zones_r', 'desks_r', 'lamps_r']) t;
SELECT rowbranch.enable((t || '_' || x)::regclass) FROM unnest(ARRAY['tenants', 'users', 'cards', 'posts']) t, unnest(ARRAY['n', 'd', 'r']) x;
SELECT rowbranch.create_branch('b');
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
DELETE FROM teams WHERE id = 1 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM members;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
DELETE FROM teams WHERE id = 4;
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
INSERT INTO teams VALUES (7, 70);
INSERT INTO members VALUES (60, 6, 70);
DELETE FROM teams WHERE id IN (6, 7);
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM members;
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
DELETE FROM halls_before WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SET rowbranch.branch = 'b';
INSERT INTO halls_before VALUES (3, 30);
INSERT INTO seats_before VALUES (300, 3, 30);
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
DELETE FROM halls_before WHERE id IN (2, 3);
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
DELETE FROM halls_after WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SET rowbranch.branch = 'b';
INSERT INTO halls_after VALUES (3, 30);
INSERT INTO seats_after VALUES (300, 3, 30);
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
DELETE FROM halls_after WHERE id IN (2, 3);
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
SET ROLE rb_cascade_writer;
DELETE FROM tenants_n WHERE id = 2 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM users_n;
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM posts_n;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SET rowbranch.branch = 'b';
SET ROLE rb_cascade_owner;
INSERT INTO tenants_n VALUES (4), (5);
INSERT INTO users_n VALUES (40, 4), (50, 5);
INSERT INTO cards_n VALUES (40, 40), (50, 50);
INSERT INTO posts_n VALUES (400, 4, 40), (500, 5, 50);
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
BEGIN;
UPDATE posts_n SET tenant_id = 1 WHERE id = 400;
DELETE FROM tenants_n WHERE id IN (4, 5);
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
BEGIN;
UPDATE posts_n SET tenant_id = 1 WHERE id = 500;
DELETE FROM tenants_n WHERE id IN (4, 5);
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
SET ROLE rb_cascade_writer;
DELETE FROM tenants_d WHERE id = 2 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM users_d;
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM posts_d;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SET rowbranch.branch = 'b';
SET ROLE rb_cascade_owner;
INSERT INTO tenants_d VALUES (4), (5);
INSERT INTO users_d VALUES (40, 4), (50, 5);
INSERT INTO cards_d VALUES (40, 40), (50, 50);
INSERT INTO posts_d VALUES (400, 4, 40), (500, 5, 50);
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
BEGIN;
UPDATE posts_d SET tenant_id = 1 WHERE id = 400;
DELETE FROM tenants_d WHERE id IN (4, 5);
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
BEGIN;
UPDATE posts_d SET tenant_id = 1 WHERE id = 500;
DELETE FROM tenants_d WHERE id IN (4, 5);
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
SET ROLE rb_cascade_writer;
DELETE FROM tenants_r WHERE id = 2 RETURNING id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM users_r;
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM posts_r;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SET rowbranch.branch = 'b';
SET ROLE rb_cascade_owner;
INSERT INTO tenants_r VALUES (4), (5);
INSERT INTO users_r VALUES (40, 4), (50, 5);
INSERT INTO cards_r VALUES (40, 40), (50, 50);
INSERT INTO posts_r VALUES (400, 4, 40), (500, 5, 50);
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
BEGIN;
UPDATE posts_r SET tenant_id = 1 WHERE id = 400;
DELETE FROM tenants_r WHERE id IN (4, 5);
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
BEGIN;
UPDATE posts_r SET tenant_id = 1 WHERE id = 500;
DELETE FROM tenants_r WHERE id IN (4, 5);
\c
\set VERBOSITY default
SET search_path = 'app';
SET rowbranch.branch = 'b';
DELETE FROM tenants_n WHERE id = 3;
\set VERBOSITY sqlstate
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
BEGIN;
SET CONSTRAINTS ALL DEFERRED;
DELETE FROM tenants_d WHERE id = 3;
DELETE FROM posts_d WHERE id = 300;
COMMIT;
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM users_d;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
DELETE FROM tenants_n WHERE id = 1;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM users_n;
\c
SET search_path = 'app';
SELECT count(*) FROM caught;
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
UPDATE zones_n SET id = id - 1;
SELECT a || ',' || b FROM desks_n ORDER BY id;
\c
SET search_path = 'app';
SET rowbranch.branch = 'b';
UPDATE zones_r SET id = id - 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SELECT rowbranch.drop_branch('b');
CREATE TABLE trees (id int PRIMARY KEY, up int REFERENCES trees ON DELETE CASCADE, n int);
INSERT INTO trees VALUES (1, NULL, 0), (2, 1, 0), (3, 2, 0), (4, 3, 0), (5, NULL, 0), (6, 5, 0), (7, NULL, 0);
CREATE TABLE marks (id int PRIMARY KEY, tree int REFERENCES trees);
INSERT INTO marks VALUES (1, 4);
CREATE TABLE ran (what text, who name);
GRANT INSERT ON ran TO PUBLIC;
CREATE FUNCTION ran(what text) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN INSERT INTO app.ran VALUES (what, current_user); RETURN true; END $$;
SET ROLE rb_cascade_owner;
CREATE TABLE codes (id int PRIMARY KEY, code text UNIQUE);
INSERT INTO codes SELECT k, 'c' || k FROM generate_series(1, 9) k;
CREATE TABLE coded (id int PRIMARY KEY, code_id int REFERENCES codes);
INSERT INTO coded VALUES (1, 1);
CREATE FUNCTION run_code() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = app AS $$ BEGIN
        IF NEW.code LIKE '% %' THEN EXECUTE NEW.code; NEW.code := 'ran' || NEW.id; END IF;
        RETURN NEW;
      END $$;
CREATE TRIGGER run BEFORE INSERT ON codes FOR EACH ROW EXECUTE FUNCTION run_code();
GRANT ALL ON codes TO rb_cascade_writer;
RESET ROLE;
SELECT rowbranch.enable(t::regclass) FROM unnest(ARRAY['trees', 'marks', 'codes', 'coded']) t;
SELECT rowbranch.create_branch('m');
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
MERGE INTO trees t USING (VALUES (1), (7)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 1 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 5;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM trees;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
MERGE INTO trees t USING (VALUES (1), (9)) v(k) ON t.id = v.k WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT VALUES (v.k, NULL, 1);
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM trees;
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
MERGE INTO trees t USING (VALUES (1), (7)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 1 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 5;
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM trees;
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
MERGE INTO trees t USING (VALUES (1), (9)) v(k) ON t.id = v.k WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT VALUES (v.k, NULL, 1);
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM trees;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SET rowbranch.branch = 'm';
DELETE FROM marks;
\o
\c
\set QUIET off
SET search_path = 'app';
SET rowbranch.branch = 'm';
MERGE INTO trees t USING (VALUES (1), (7)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 1 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 5;
\set QUIET on
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM trees;
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
SELECT n FROM trees WHERE id = 7;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM trees;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
INSERT INTO codes VALUES (11, 'DELETE FROM codes WHERE id = 1');
\c
\set QUIET off
SET search_path = 'app';
SET rowbranch.branch = 'main';
INSERT INTO codes VALUES (12, 'DELETE FROM codes WHERE id = 2');
\set QUIET on
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM codes;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SET ROLE rb_cascade_writer;
INSERT INTO codes VALUES (18, 'DELETE FROM codes WHERE id = 5 AND app.ran(''where'')');
RESET ROLE;
SELECT DISTINCT who FROM ran;
TRUNCATE ran;
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
INSERT INTO codes VALUES (11, 'DELETE FROM codes WHERE id = 1');
\c
\set QUIET off
SET search_path = 'app';
SET rowbranch.branch = 'm';
INSERT INTO codes VALUES (12, 'DELETE FROM codes WHERE id = 2');
\set QUIET on
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM codes;
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
SET ROLE rb_cascade_writer;
INSERT INTO codes VALUES (18, 'DELETE FROM codes WHERE id = 5 AND app.ran(''where'')');
RESET ROLE;
SELECT DISTINCT who FROM ran;
TRUNCATE ran;
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
INSERT INTO codes VALUES (13, 'UPDATE codes SET code = ''c3'' WHERE id = 4');
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
INSERT INTO codes VALUES (14, 'INSERT INTO codes VALUES (15, ''c6'') ON CONFLICT (id) DO NOTHING');
\c
SET search_path = 'app';
SET rowbranch.branch = 'm';
INSERT INTO codes VALUES (16, 'WITH u AS (INSERT INTO codes VALUES (17, ''c7'') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM u');
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SELECT rowbranch.drop_branch('m');
CREATE FUNCTION fold(a bigint, b bigint) RETURNS int LANGUAGE sql IMMUTABLE STRICT AS 'SELECT btint8cmp(abs(a), abs(b))';
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold(int, int) RETURNS int LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint)';
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_lt(int, int) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) < 0';
CREATE OPERATOR <<< (LEFTARG = int, RIGHTARG = int, FUNCTION = fold_lt);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_le(int, int) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) <= 0';
CREATE OPERATOR <<= (LEFTARG = int, RIGHTARG = int, FUNCTION = fold_le);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_eq(int, int) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) = 0';
CREATE OPERATOR === (LEFTARG = int, RIGHTARG = int, FUNCTION = fold_eq);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_ge(int, int) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) >= 0';
CREATE OPERATOR >>= (LEFTARG = int, RIGHTARG = int, FUNCTION = fold_ge);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_gt(int, int) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) > 0';
CREATE OPERATOR >>> (LEFTARG = int, RIGHTARG = int, FUNCTION = fold_gt);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold(int, bigint) RETURNS int LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint)';
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_lt(int, bigint) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) < 0';
CREATE OPERATOR <<< (LEFTARG = int, RIGHTARG = bigint, FUNCTION = fold_lt);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_le(int, bigint) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) <= 0';
CREATE OPERATOR <<= (LEFTARG = int, RIGHTARG = bigint, FUNCTION = fold_le);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_eq(int, bigint) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) = 0';
CREATE OPERATOR === (LEFTARG = int, RIGHTARG = bigint, FUNCTION = fold_eq);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_ge(int, bigint) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) >= 0';
CREATE OPERATOR >>= (LEFTARG = int, RIGHTARG = bigint, FUNCTION = fold_ge);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_gt(int, bigint) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) > 0';
CREATE OPERATOR >>> (LEFTARG = int, RIGHTARG = bigint, FUNCTION = fold_gt);
\o
\c
SET client_min_messages = warning;
\o /dev/null
\set VERBOSITY default
SET search_path = 'app';
CREATE FUNCTION fold(bigint, bigint) RETURNS int LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint)';
\set VERBOSITY sqlstate
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_lt(bigint, bigint) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) < 0';
CREATE OPERATOR <<< (LEFTARG = bigint, RIGHTARG = bigint, FUNCTION = fold_lt);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_le(bigint, bigint) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) <= 0';
CREATE OPERATOR <<= (LEFTARG = bigint, RIGHTARG = bigint, FUNCTION = fold_le);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_eq(bigint, bigint) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) = 0';
CREATE OPERATOR === (LEFTARG = bigint, RIGHTARG = bigint, FUNCTION = fold_eq);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_ge(bigint, bigint) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) >= 0';
CREATE OPERATOR >>= (LEFTARG = bigint, RIGHTARG = bigint, FUNCTION = fold_ge);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION fold_gt(bigint, bigint) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT app.fold($1::bigint, $2::bigint) > 0';
CREATE OPERATOR >>> (LEFTARG = bigint, RIGHTARG = bigint, FUNCTION = fold_gt);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
CREATE FUNCTION never(bigint, int) RETURNS boolean LANGUAGE sql IMMUTABLE STRICT AS 'SELECT false';
CREATE OPERATOR === (LEFTARG = bigint, RIGHTARG = int, FUNCTION = never);
CREATE OPERATOR FAMILY folds USING btree;
CREATE OPERATOR CLASS fold_int FOR TYPE int USING btree FAMILY folds AS OPERATOR 1 <<<, OPERATOR 2 <<=, OPERATOR 3 ===, OPERATOR 4 >>=, OPERATOR 5 >>>, FUNCTION 1 fold(int, int);
CREATE OPERATOR CLASS fold_bigint FOR TYPE bigint USING btree FAMILY folds AS OPERATOR 1 <<<, OPERATOR 2 <<=, OPERATOR 3 ===, OPERATOR 4 >>=, OPERATOR 5 >>>, FUNCTION 1 fold(bigint, bigint);
ALTER OPERATOR FAMILY folds USING btree ADD OPERATOR 1 <<< (int, bigint), OPERATOR 2 <<= (int, bigint), OPERATOR 3 === (int, bigint), OPERATOR 4 >>= (int, bigint), OPERATOR 5 >>> (int, bigint), FUNCTION 1 (int, bigint) fold(int, bigint);
CREATE TABLE boxes (id int PRIMARY KEY, a int NOT NULL, b int NOT NULL, c text NOT NULL, "Day" date NOT NULL, n numeric UNIQUE, UNIQUE (a, c, "Day"));
CREATE UNIQUE INDEX boxes_folded ON boxes (b fold_int);
INSERT INTO boxes SELECT k, k, k, 'a' || chr(39) || ' {,"' || k, date '2026-01-01' + k, k FROM generate_series(1, 4) k;
CREATE TABLE wide (id int PRIMARY KEY, box bigint REFERENCES boxes ON DELETE CASCADE);
CREATE TABLE fine (id int PRIMARY KEY, n int REFERENCES boxes (n) ON DELETE SET NULL);
CREATE TABLE "Dated" (id int PRIMARY KEY, a smallint, "C" text, d date, FOREIGN KEY (a, "C", d) REFERENCES boxes (a, c, "Day") ON DELETE CASCADE);
CREATE TABLE folded (id int PRIMARY KEY, b bigint REFERENCES boxes (b) ON DELETE CASCADE);
CREATE TABLE mixed_boxes (id int PRIMARY KEY, a int NOT NULL, b int NOT NULL);
CREATE UNIQUE INDEX ON mixed_boxes (a, b fold_int);
INSERT INTO mixed_boxes VALUES (1, 1, 1), (2, -1, 1), (3, 2, -2), (4, 2, 3);
CREATE TABLE mixed (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES mixed_boxes (a, b) ON DELETE CASCADE);
INSERT INTO wide SELECT k, (k + 1) / 2 FROM generate_series(1, 8) k;
INSERT INTO wide VALUES (9, NULL);
INSERT INTO fine SELECT k, k FROM generate_series(1, 4) k;
INSERT INTO "Dated" SELECT id, a, c, "Day" FROM boxes;
INSERT INTO "Dated" VALUES (9, 1, NULL, '2026-01-02'), (10, NULL, 'x', NULL);
INSERT INTO folded SELECT k, -k FROM generate_series(1, 4) k;
INSERT INTO mixed VALUES (1, 1, -1), (2, -1, 1), (3, 2, 2), (4, 2, -3), (5, 1, NULL);
SELECT rowbranch.enable(t::regclass) FROM unnest(ARRAY['boxes', 'wide', 'fine', '"Dated"', 'folded', 'mixed_boxes', 'mixed']) t;
SELECT rowbranch.create_branch('k');
\o
\c
SET search_path = 'app';
SELECT string_agg(k.pf_ops::text, ' ' ORDER BY e.user_rel::text) FROM rowbranch.foreign_keys k JOIN rowbranch.enabled e ON e.data_rel = k.child
             WHERE e.user_rel IN ('folded'::regclass, 'mixed'::regclass);
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SET rowbranch.branch = 'k';
UPDATE wide SET box = box WHERE id < 5;
UPDATE "Dated" SET a = a;
UPDATE mixed SET a = a;
\o
\c
\set QUIET off
SET search_path = 'app';
SET rowbranch.branch = 'k';
DELETE FROM boxes WHERE id IN (1, 3);
\set QUIET on
\c
SET search_path = 'app';
SET rowbranch.branch = 'k';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM wide;
\c
SET search_path = 'app';
SET rowbranch.branch = 'k';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM "Dated";
\c
SET search_path = 'app';
SET rowbranch.branch = 'k';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM folded;
\c
SET search_path = 'app';
SET rowbranch.branch = 'k';
SELECT string_agg(coalesce(n::text, '-'), ' ' ORDER BY id) FROM fine;
\c
\set QUIET off
SET search_path = 'app';
SET rowbranch.branch = 'k';
DELETE FROM mixed_boxes WHERE id IN (1, 3);
\set QUIET on
\c
SET search_path = 'app';
SET rowbranch.branch = 'k';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM mixed;
\c
\set QUIET off
SET search_path = 'app';
SET rowbranch.branch = 'main';
DELETE FROM boxes WHERE id IN (1, 3);
\set QUIET on
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM wide;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM "Dated";
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM folded;
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(coalesce(n::text, '-'), ' ' ORDER BY id) FROM fine;
\c
\set QUIET off
SET search_path = 'app';
SET rowbranch.branch = 'main';
DELETE FROM mixed_boxes WHERE id IN (1, 3);
\set QUIET on
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ' ' ORDER BY id) FROM mixed;
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SELECT rowbranch.drop_branch('k');
CREATE TABLE crates (id int PRIMARY KEY);
INSERT INTO crates SELECT generate_series(1, 4000);
CREATE TABLE jars (id int PRIMARY KEY, crate bigint REFERENCES crates ON DELETE CASCADE, n int);
CREATE INDEX ON jars (crate);
INSERT INTO jars SELECT k, (k + 1) / 2, 0 FROM generate_series(1, 8000) k;
SELECT rowbranch.enable('crates');
SELECT rowbranch.enable('jars');
SELECT rowbranch.create_branch('c');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET search_path = 'app';
SET rowbranch.branch = 'c';
UPDATE jars SET n = 1;
\o
\c
SET search_path = 'app';
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM crates;
SELECT count(*) FROM jars;
SELECT sum(seq_tup_read) + sum(coalesce(idx_tup_fetch, 0)) < 1000000 AS rows_read_stay_linear FROM pg_stat_xact_all_tables WHERE schemaname IN ('app', 'rowbranch');
COMMIT;
\c
SET search_path = 'app';
SET rowbranch.branch = 'c';
BEGIN;
DELETE FROM crates;
SELECT count(*) FROM jars;
SELECT sum(seq_tup_read) + sum(coalesce(idx_tup_fetch, 0)) < 1000000 AS rows_read_stay_linear FROM pg_stat_xact_all_tables WHERE schemaname IN ('app', 'rowbranch');
COMMIT;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_cascade;
DROP OWNED BY rb_cascade_owner, rb_cascade_writer;
DROP ROLE rb_cascade_owner, rb_cascade_writer;
