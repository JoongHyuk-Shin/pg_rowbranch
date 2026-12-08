setup { SET client_min_messages = warning; }
setup { CREATE EXTENSION pg_rowbranch; }
setup { CREATE FUNCTION assign() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE m text[] := regexp_match(NEW.note, '^(\w+)=(.*)$'); BEGIN IF m IS NOT NULL THEN NEW := jsonb_populate_record(NEW, jsonb_build_object(m[1], m[2])); END IF; RETURN NEW; END $$; }
setup { CREATE TABLE keyed (id int PRIMARY KEY, code int UNIQUE, note text); }
setup { INSERT INTO keyed SELECT k, k * 10, 'n' FROM generate_series(1, 12) k; }
setup { CREATE TABLE parts (a int, id numeric, note text, PRIMARY KEY (a, id)); }
setup { INSERT INTO parts SELECT 1, k FROM generate_series(1, 4) k; }
setup { CREATE TABLE made (src int, note text, id int GENERATED ALWAYS AS (src * 10) STORED PRIMARY KEY); }
setup { INSERT INTO made SELECT k FROM generate_series(1, 4) k; }
setup { CREATE TABLE owner (id int PRIMARY KEY, note text); }
setup { INSERT INTO owner SELECT generate_series(1, 6); }
setup { CREATE TABLE fixed (id int PRIMARY KEY, pid int REFERENCES owner); }
setup { INSERT INTO fixed VALUES (1, 1); }
setup { CREATE TABLE follows (id int PRIMARY KEY, pid int REFERENCES owner ON UPDATE CASCADE ON DELETE CASCADE); }
setup { INSERT INTO follows VALUES (1, 2); }
setup { CREATE TABLE outside (id int PRIMARY KEY, pid int REFERENCES owner); }
setup { INSERT INTO outside VALUES (1, 3); }
setup { CREATE TABLE said (n serial, what text); }
setup { CREATE FUNCTION say() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO said (what) VALUES (concat_ws(' ', TG_OP, OLD.id, NEW.id, (SELECT count(*) FROM keyed))); RETURN NULL; END $$; }
setup { CREATE TRIGGER say AFTER INSERT OR UPDATE OR DELETE ON keyed FOR EACH ROW EXECUTE FUNCTION say(); }
setup { CREATE TRIGGER assign BEFORE UPDATE ON keyed FOR EACH ROW EXECUTE FUNCTION assign(); }
setup { CREATE TRIGGER assign BEFORE UPDATE ON parts FOR EACH ROW EXECUTE FUNCTION assign(); }
setup { CREATE TRIGGER assign BEFORE UPDATE ON made FOR EACH ROW EXECUTE FUNCTION assign(); }
setup { CREATE TRIGGER assign BEFORE UPDATE ON owner FOR EACH ROW EXECUTE FUNCTION assign(); }
setup { SELECT rowbranch.enable(t) FROM unnest(ARRAY['keyed', 'parts', 'made', 'owner', 'fixed', 'follows']::regclass[]) t; }
setup { SELECT rowbranch.create_branch(b) FROM unnest(ARRAY['k', 'other']) b; }
setup { SET rowbranch.branch = 'main'; }
setup { UPDATE keyed SET note = 'id=30' WHERE id = 3; }
setup { SET rowbranch.branch = 'main'; }
setup { UPDATE keyed SET code = 41 WHERE id = 4; }
setup { UPDATE keyed SET note = 'id=40' WHERE id = 4; }
setup { SET rowbranch.branch = 'main'; }
setup { UPDATE keyed SET note = 'id=3' WHERE id = 5; }
setup { UPDATE keyed SET note = 'id=4' WHERE id = 40; }
setup { SET rowbranch.branch = 'main'; }
setup { DELETE FROM keyed WHERE id = 6; }
setup { UPDATE keyed SET note = 'id=6' WHERE id = 7; }
setup { SET rowbranch.branch = 'main'; }
setup { UPDATE keyed SET note = 'id=80' WHERE id = 8; }
setup { UPDATE keyed SET note = 'id=8' WHERE id = 9; }
setup { SET rowbranch.branch = 'main'; }
setup { UPDATE keyed SET note = 'id=9' WHERE id = 80; }
setup { UPDATE keyed SET note = 'id=80' WHERE id = 8; }
setup { SET rowbranch.branch = 'main'; }
setup { INSERT INTO keyed AS t VALUES (10, 0, 'x') ON CONFLICT (id) DO UPDATE SET note = 'id=91'; }
setup { SET rowbranch.branch = 'main'; }
setup { UPDATE keyed SET note = 'id=3' WHERE id = 3; }
setup { SET rowbranch.branch = 'main'; }
setup { UPDATE keyed SET note = NULL WHERE id = 3; }
setup { UPDATE keyed SET note = 'code=777' WHERE id = 11; }
setup { ALTER TABLE keyed ENABLE TRIGGER assign; }
setup { RESET rowbranch.branch; }
setup { DELETE FROM said; }
setup { SET rowbranch.branch = 'main'; }
setup { UPDATE keyed SET note = 'id=15' WHERE id = 1; }
setup { UPDATE keyed SET note = 'id=1' WHERE id = 2; }
setup { UPDATE keyed SET note = 'id=2' WHERE id = 15; }
setup { SET rowbranch.branch = 'main'; }
setup { UPDATE keyed SET note = 'id=16' WHERE id = 1; }
setup { UPDATE keyed SET note = 'id=1' WHERE id = 2; }
setup { UPDATE keyed SET note = 'id=2' WHERE id = 1; }
setup { UPDATE keyed SET note = 'id=1' WHERE id = 16; }
setup { SET rowbranch.branch = 'main'; }
setup { UPDATE parts SET note = 'id=2.0' WHERE id = 2; }
setup { UPDATE parts SET note = 'a=5' WHERE id = 3; }
setup { UPDATE parts SET note = 'a=1' WHERE id = 3; }
setup { SET rowbranch.branch = 'main'; }
setup { UPDATE made SET note = 'src=9' WHERE id = 10; }
setup { UPDATE made SET note = 'src=1' WHERE id = 20; }
setup { SET rowbranch.branch = 'main'; }
setup { UPDATE owner SET note = 'id=20' WHERE id = 2; }
setup { SET rowbranch.branch = 'k'; }
setup { UPDATE keyed SET note = 'id=30' WHERE id = 3; }
setup { SET rowbranch.branch = 'k'; }
setup { UPDATE keyed SET code = 41 WHERE id = 4; }
setup { UPDATE keyed SET note = 'id=40' WHERE id = 4; }
setup { SET rowbranch.branch = 'k'; }
setup { UPDATE keyed SET note = 'id=3' WHERE id = 5; }
setup { UPDATE keyed SET note = 'id=4' WHERE id = 40; }
setup { SET rowbranch.branch = 'k'; }
setup { DELETE FROM keyed WHERE id = 6; }
setup { UPDATE keyed SET note = 'id=6' WHERE id = 7; }
setup { SET rowbranch.branch = 'k'; }
setup { UPDATE keyed SET note = 'id=80' WHERE id = 8; }
setup { UPDATE keyed SET note = 'id=8' WHERE id = 9; }
setup { SET rowbranch.branch = 'k'; }
setup { UPDATE keyed SET note = 'id=9' WHERE id = 80; }
setup { UPDATE keyed SET note = 'id=80' WHERE id = 8; }
setup { SET rowbranch.branch = 'k'; }
setup { INSERT INTO keyed AS t VALUES (10, 0, 'x') ON CONFLICT (id) DO UPDATE SET note = 'id=91'; }
setup { SET rowbranch.branch = 'k'; }
setup { UPDATE keyed SET note = 'id=3' WHERE id = 3; }
setup { SET rowbranch.branch = 'k'; }
setup { UPDATE keyed SET note = NULL WHERE id = 3; }
setup { UPDATE keyed SET note = 'code=777' WHERE id = 11; }
setup { ALTER TABLE keyed ENABLE TRIGGER assign; }
setup { RESET rowbranch.branch; }
setup { DELETE FROM said; }
setup { SET rowbranch.branch = 'k'; }
setup { UPDATE keyed SET note = 'id=15' WHERE id = 1; }
setup { UPDATE keyed SET note = 'id=1' WHERE id = 2; }
setup { UPDATE keyed SET note = 'id=2' WHERE id = 15; }
setup { SET rowbranch.branch = 'k'; }
setup { UPDATE keyed SET note = 'id=16' WHERE id = 1; }
setup { UPDATE keyed SET note = 'id=1' WHERE id = 2; }
setup { UPDATE keyed SET note = 'id=2' WHERE id = 1; }
setup { UPDATE keyed SET note = 'id=1' WHERE id = 16; }
setup { SET rowbranch.branch = 'k'; }
setup { UPDATE parts SET note = 'id=2.0' WHERE id = 2; }
setup { UPDATE parts SET note = 'a=5' WHERE id = 3; }
setup { UPDATE parts SET note = 'a=1' WHERE id = 3; }
setup { SET rowbranch.branch = 'k'; }
setup { UPDATE made SET note = 'src=9' WHERE id = 10; }
setup { UPDATE made SET note = 'src=1' WHERE id = 20; }
setup { SET rowbranch.branch = 'k'; }
setup { UPDATE owner SET note = 'id=20' WHERE id = 2; }
setup { SET rowbranch.branch = 'other'; }
setup { UPDATE keyed SET note = 'code=31' WHERE id = 3; }
setup { RESET rowbranch.branch; }
setup { SELECT rowbranch.create_branch('p'); }
setup { SET rowbranch.branch = 'p'; }
setup { UPDATE owner SET note = 'id=60' WHERE id = 6; }
setup { SELECT rowbranch.create_branch('c', 'p'); }
setup { UPDATE owner SET note = 'id=6' WHERE id = 5; }
setup { SET rowbranch.branch = 'c'; }
setup { UPDATE owner SET note = 'id=6' WHERE id = 4; }
setup { RESET rowbranch.branch; }
setup { SELECT rowbranch.merge('c') > 0; }
setup { SELECT rowbranch.merge('p') > 0; }
setup { RESET rowbranch.branch; }
setup { SELECT rowbranch.create_branch('r'); }

teardown
{
  SET client_min_messages = warning;
  DROP TABLE keyed, parts, made, owner, fixed, follows, outside, said;
  DROP FUNCTION assign(), say();
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session holder
setup { SET client_min_messages = warning; SET rowbranch.branch = 'r'; }
step h_insert { BEGIN; INSERT INTO owner VALUES (30); }
step h_code { BEGIN; UPDATE keyed SET code = 1000, note = 'x' WHERE id = 11; }
step h_move { BEGIN; UPDATE keyed SET note = 'id=112' WHERE id = 12; }
step h_other { BEGIN; UPDATE keyed SET code = 2000, note = 'x' WHERE id = 80; }
step h_commit { COMMIT; }
step h_rollback { ROLLBACK; }

session mover
setup { SET client_min_messages = warning; SET rowbranch.branch = 'r'; }
step m_onto_inserted { UPDATE owner SET note = 'id=30' WHERE id = 6; }
step m_after_update { UPDATE keyed SET note = 'id=111' WHERE id = 11 RETURNING id, code; }
step m_after_move { UPDATE keyed SET code = 5 WHERE id = 12 RETURNING id; }
step m_after_rollback { UPDATE keyed SET note = 'id=81' WHERE id = 80 RETURNING id, code; }

session reader
setup { SET client_min_messages = warning; SET rowbranch.branch = 'r'; }
step moved_rows { SELECT id, code FROM keyed WHERE id IN (12, 112) ORDER BY id; }

permutation h_insert m_onto_inserted h_commit h_code m_after_update h_commit h_move m_after_move h_commit moved_rows h_other m_after_rollback h_rollback
