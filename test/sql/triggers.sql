\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE docs (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0, slug text);
CREATE TABLE doc_log (seq serial PRIMARY KEY, op text, doc int, old_body text, new_body text);
CREATE FUNCTION set_slug() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.slug := lower(NEW.body); RETURN NEW; END $$;
CREATE FUNCTION bump() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.body = 'skip' THEN RETURN NULL; END IF; NEW.rev := OLD.rev + 1; NEW.slug := lower(NEW.body); RETURN NEW; END $$;
CREATE FUNCTION log_doc() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO doc_log (op, doc, old_body, new_body) VALUES (TG_OP, coalesce(NEW.id, OLD.id), OLD.body, NEW.body); RETURN NULL; END $$;
CREATE TRIGGER docs_slug BEFORE INSERT ON docs FOR EACH ROW EXECUTE FUNCTION set_slug();
CREATE TRIGGER docs_bump BEFORE UPDATE ON docs FOR EACH ROW EXECUTE FUNCTION bump();
CREATE TRIGGER docs_log AFTER INSERT OR UPDATE OR DELETE ON docs FOR EACH ROW EXECUTE FUNCTION log_doc();
INSERT INTO docs (id, body) VALUES (1, 'One'), (2, 'Two'), (3, 'Three');
TRUNCATE doc_log;
SELECT rowbranch.enable('docs');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, body, rev, coalesce(slug, '-') FROM docs ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = 'ONE!' WHERE id = 1 RETURNING rev, slug;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, body, rev, coalesce(slug, '-') FROM docs ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, body, rev, coalesce(slug, '-') FROM docs ORDER BY id;
\c
SET client_min_messages = warning;
SELECT op, doc, coalesce(old_body, '-'), coalesce(new_body, '-') FROM doc_log ORDER BY seq;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE docs SET body = 'Deux' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SELECT id, body, rev, coalesce(slug, '-') FROM docs ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, body, rev, coalesce(slug, '-') FROM docs ORDER BY id;
\c
SET client_min_messages = warning;
SELECT op, doc, coalesce(old_body, '-'), coalesce(new_body, '-') FROM doc_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (4, 'Four') RETURNING rev, slug;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM docs WHERE id = 3;
\o
\c
SET client_min_messages = warning;
SELECT op, doc, coalesce(old_body, '-'), coalesce(new_body, '-') FROM doc_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = 'skip' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN; UPDATE docs SET body = 'gone' WHERE id = 1; ROLLBACK;
\o
\c
SET client_min_messages = warning;
SELECT op, doc, coalesce(old_body, '-'), coalesce(new_body, '-') FROM doc_log ORDER BY seq;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE docs SET body = body || '?' WHERE id IN (1, 4);
\o
\c
SET client_min_messages = warning;
SELECT op, doc, coalesce(old_body, '-'), coalesce(new_body, '-') FROM doc_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, body, rev, coalesce(slug, '-') FROM docs ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, body, rev, coalesce(slug, '-') FROM docs ORDER BY id;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op, coalesce(new_row ->> 'slug', '-'), coalesce(new_row ->> 'rev', '-') FROM rowbranch.diff('f') ORDER BY 1;
\c
SET client_min_messages = warning;
DROP TABLE doc_log, docs;
DROP SEQUENCE IF EXISTS doc_log_seq_seq;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION set_slug(), bump(), log_doc();
