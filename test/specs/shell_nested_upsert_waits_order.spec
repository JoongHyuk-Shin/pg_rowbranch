setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE log (n serial, who text, line text);
  CREATE FUNCTION seen() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE w text := '-'; v text := '-'; BEGIN
    IF TG_ARGV[0] = 'tables' AND TG_OP = 'UPDATE' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO w FROM was; END IF;
    IF TG_ARGV[0] = 'tables' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO v FROM now; END IF;
    INSERT INTO log (who, line) VALUES (current_setting('rb.who', true), TG_NAME || ' ' || TG_WHEN || ' ' || TG_OP || ' ' || TG_LEVEL
      || CASE WHEN TG_LEVEL = 'ROW' THEN ' ' || coalesce(NEW.id, OLD.id) ELSE '' END || ' was ' || w || ' now ' || v);
    RETURN NULL; END $$;
  CREATE TABLE st (id int PRIMARY KEY, note text);
  CREATE TRIGGER b BEFORE INSERT OR UPDATE ON st FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');
  CREATE TRIGGER a AFTER INSERT OR UPDATE ON st FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');
  CREATE TABLE tt (id int PRIMARY KEY, note text);
  CREATE TRIGGER ru AFTER UPDATE ON tt REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('tables');
  CREATE TRIGGER ri AFTER INSERT ON tt REFERENCING NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('tables');
  CREATE TRIGGER su AFTER UPDATE ON tt REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');
  CREATE TRIGGER si AFTER INSERT ON tt REFERENCING NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');
  INSERT INTO st SELECT k, 'n' || k FROM generate_series(1, 60) k;
  INSERT INTO tt SELECT k, 'n' || k FROM generate_series(1, 60) k;
  SELECT count(*) AS enabled FROM (SELECT rowbranch.enable(t) FROM unnest(ARRAY['st', 'tt']::regclass[]) t) e;
  SELECT rowbranch.create_branch('f');
  SET rowbranch.branch = 'f';
  UPDATE st SET note = note WHERE id IN (3, 23, 43);
  UPDATE tt SET note = note WHERE id IN (3, 23, 43);
  RESET rowbranch.branch;
  DELETE FROM log;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE st, tt, log;
  DROP FUNCTION seen();
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session first
setup { SET client_min_messages = warning; SET rb.who = 'first'; }
step first_main_tt51 { SET rowbranch.branch = 'main'; BEGIN; WITH up AS (INSERT INTO tt AS u VALUES (51, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step first_f_tt152 { SET rowbranch.branch = 'f'; BEGIN; WITH up AS (INSERT INTO tt AS u VALUES (152, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step first_f_st52 { SET rowbranch.branch = 'f'; BEGIN; WITH up AS (INSERT INTO st AS u VALUES (52, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up; }
step first_main_tt153_nothing { SET rowbranch.branch = 'main'; BEGIN; WITH up AS (INSERT INTO tt AS u VALUES (153, 'up') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up; }
step first_commit { COMMIT; }

session second
setup { SET client_min_messages = warning; SET rb.who = 'second'; }
step second_main_tt51 { SET rowbranch.branch = 'main'; WITH up AS (INSERT INTO tt AS u VALUES (51, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) AS returned FROM up; }
step second_f_tt152 { SET rowbranch.branch = 'f'; WITH up AS (INSERT INTO tt AS u VALUES (152, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) AS returned FROM up; }
step second_f_st52 { SET rowbranch.branch = 'f'; WITH up AS (INSERT INTO st AS u VALUES (52, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) AS returned FROM up; }
step second_main_tt153_nothing { SET rowbranch.branch = 'main'; WITH up AS (INSERT INTO tt AS u VALUES (153, 'up') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) AS returned FROM up; }

session reader
setup { SET client_min_messages = warning; }
step row_main_tt51 { SET rowbranch.branch = 'main'; SELECT coalesce(string_agg(id || ':' || note, ','), 'none') AS row FROM tt WHERE id = 51; }
step row_f_tt152 { SET rowbranch.branch = 'f'; SELECT coalesce(string_agg(id || ':' || note, ','), 'none') AS row FROM tt WHERE id = 152; }
step row_f_st52 { SET rowbranch.branch = 'f'; SELECT coalesce(string_agg(id || ':' || note, ','), 'none') AS row FROM st WHERE id = 52; }
step row_main_tt153 { SET rowbranch.branch = 'main'; SELECT coalesce(string_agg(id || ':' || note, ','), 'none') AS row FROM tt WHERE id = 153; }
step second_triggers { SELECT coalesce(string_agg(line, ' | ' ORDER BY n) FILTER (WHERE who = 'second'), '') AS second_triggers FROM log; }

permutation first_main_tt51 second_main_tt51 first_commit row_main_tt51 second_triggers
permutation first_f_tt152 second_f_tt152 first_commit row_f_tt152 second_triggers
permutation first_f_st52 second_f_st52 first_commit row_f_st52 second_triggers
permutation first_main_tt153_nothing second_main_tt153_nothing first_commit row_main_tt153 second_triggers
