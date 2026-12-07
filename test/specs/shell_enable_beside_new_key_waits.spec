setup
{
  SET client_min_messages = warning;
  CREATE EXTENSION pg_rowbranch;
  CREATE TABLE shop (id int PRIMARY KEY, room int4range, during daterange, who text);
  INSERT INTO shop VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-10,2026-02-10)', 'b');
  CREATE TABLE parts (id int, room int4range, during daterange, who text) PARTITION BY RANGE (id);
  CREATE TABLE elder (id int, room int4range, during daterange, who text);
  CREATE TYPE shop_t AS (id int, room int4range, during daterange, who text);
  CREATE OPERATOR === (LEFTARG = text, RIGHTARG = text, FUNCTION = texteq, COMMUTATOR = ===);
  CREATE OPERATOR CLASS own_ops FOR TYPE text USING spgist AS OPERATOR 3 ===, FUNCTION 1 spg_text_config(internal, internal),
    FUNCTION 2 spg_text_choose(internal, internal), FUNCTION 3 spg_text_picksplit(internal, internal),
    FUNCTION 4 spg_text_inner_consistent(internal, internal), FUNCTION 5 spg_text_leaf_consistent(internal, internal);
  CREATE FUNCTION sqlstate_of(statement text) RETURNS text LANGUAGE plpgsql AS $$
  BEGIN EXECUTE statement; RETURN 'ok'; EXCEPTION WHEN OTHERS THEN RETURN SQLSTATE; END $$;
}

teardown
{
  SET client_min_messages = warning;
  DROP TABLE IF EXISTS keeper, kid;
  DROP TABLE shop;
  DROP TABLE parts, elder;
  DROP TYPE shop_t;
  DROP OPERATOR FAMILY own_ops USING spgist;
  DROP OPERATOR === (text, text);
  DROP FUNCTION sqlstate_of(text);
  DROP EXTENSION pg_rowbranch;
  DROP SCHEMA rowbranch;
}

session holder
setup { SET client_min_messages = warning; }
step h_temporal { BEGIN; ALTER TABLE shop ADD CONSTRAINT shop_room_during UNIQUE (room, during WITHOUT OVERLAPS); }
step h_attach { BEGIN; ALTER TABLE parts ATTACH PARTITION shop FOR VALUES FROM (0) TO (100); }
step h_inherit { BEGIN; ALTER TABLE shop INHERIT elder; }
step h_child { BEGIN; CREATE TABLE kid () INHERITS (shop); }
step h_typed { BEGIN; ALTER TABLE shop OF shop_t; }
step h_keeper { BEGIN; CREATE TABLE keeper (s shop); }
step h_spgist { BEGIN; ALTER TABLE shop ADD CONSTRAINT shop_who EXCLUDE USING spgist (who own_ops WITH ===); }
step h_no_key { BEGIN; ALTER TABLE shop DROP CONSTRAINT shop_pkey; }
step h_reserved { BEGIN; ALTER TABLE shop ADD COLUMN rb_dead int; }
step h_branch { BEGIN; SELECT rowbranch.create_branch('g'); }
step h_enable { BEGIN; SELECT rowbranch.enable('shop'); }
step h_commit { COMMIT; }

session racer
setup { SET client_min_messages = warning; }
step r_enable { SELECT sqlstate_of('SELECT rowbranch.enable(''shop'')') AS enable; }
step r_unique { SELECT sqlstate_of('ALTER TABLE shop ADD CONSTRAINT shop_who UNIQUE (who)') AS add_unique; }
step r_temporal { SELECT sqlstate_of('ALTER TABLE shop ADD CONSTRAINT shop_room_during UNIQUE (room, during WITHOUT OVERLAPS)') AS add_without_overlaps; }

session checker
setup { SET client_min_messages = warning; }
step c_plain { SELECT (SELECT count(*) FROM rowbranch.enabled) AS enabled, (SELECT relkind FROM pg_class WHERE oid = 'shop'::regclass) AS relkind; }
step c_overlap { SELECT sqlstate_of('INSERT INTO shop VALUES (3, ''[1,2)'', ''[2026-01-15,2026-03-01)'', ''x'')') AS overlap; }
step c_empty { SELECT sqlstate_of('INSERT INTO shop VALUES (7, ''[1,2)'', ''empty'', ''m'')') AS empty_range; }
step c_unique { SELECT (SELECT count(*) FROM rowbranch.enabled) AS enabled, sqlstate_of('INSERT INTO shop VALUES (3, ''[3,4)'', NULL, ''a'')') AS same_who; }

permutation h_temporal r_enable h_commit c_plain c_overlap c_empty
permutation h_attach r_enable h_commit
permutation h_inherit r_enable h_commit
permutation h_child r_enable h_commit
permutation h_typed r_enable h_commit
permutation h_keeper r_enable h_commit
permutation h_spgist r_enable h_commit
permutation h_no_key r_enable h_commit
permutation h_reserved r_enable h_commit
permutation h_branch r_enable h_commit
permutation h_enable r_unique h_commit c_unique
permutation h_enable r_temporal h_commit
