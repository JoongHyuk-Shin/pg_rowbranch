\set VERBOSITY sqlstate
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 6) g;
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
SET rowbranch.branch = 'f';
UPDATE items SET val = 'F3' WHERE id = 3;
SELECT rowbranch.create_branch('g', 'f');
SET rowbranch.branch = 'g';
UPDATE items SET val = 'G2' WHERE id = 2;
CREATE FUNCTION seen(k int) RETURNS text LANGUAGE plpgsql AS $$ DECLARE v text; BEGIN SELECT val INTO v FROM items WHERE id = k; RETURN coalesce(v, 'no row'); END $$;
CREATE FUNCTION seen_on_main(k int) RETURNS text LANGUAGE plpgsql SET rowbranch.branch = 'main' AS $$ BEGIN RETURN seen(k); END $$;
CREATE FUNCTION arms() RETURNS text LANGUAGE plpgsql AS $$
DECLARE
  plan text := '';
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (VERBOSE, COSTS OFF) SELECT val FROM items WHERE id = 2' LOOP
    plan := plan || line || E'\n';
  END LOOP;
  RETURN 'parent''s layer: ' || CASE WHEN strpos(plan, 'layer_at(1)') > 0 THEN 'yes' ELSE 'no' END
      || ', layers above it: ' || CASE WHEN strpos(plan, 'chain_layers(2, true)') > 0 THEN 'yes' ELSE 'no' END
      || ', depth guard: ' || CASE WHEN strpos(plan, 'branch_id_within') > 0 THEN 'yes' ELSE 'no' END;
END $$;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT arms() AS on_main;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT arms() AS on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT arms() AS on_g;
\c
SET client_min_messages = warning;
SET plan_cache_mode = force_generic_plan;
SET rowbranch.branch = 'f';
SELECT seen_on_main(2), seen(2), seen(3);
\c
SET client_min_messages = warning;
DROP FUNCTION arms();
DROP FUNCTION seen_on_main(int);
DROP FUNCTION seen(int);
DROP TABLE items;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
