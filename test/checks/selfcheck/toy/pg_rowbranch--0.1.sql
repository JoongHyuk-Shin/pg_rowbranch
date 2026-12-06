\echo Use "CREATE EXTENSION pg_rowbranch" to load this file. \quit

CREATE TABLE rowbranch.branch_list (name text PRIMARY KEY, parent text);
INSERT INTO rowbranch.branch_list VALUES ('main', NULL);
CREATE TABLE rowbranch.enabled (data_rel oid PRIMARY KEY, user_rel regclass NOT NULL, pkcols text[] NOT NULL);
CREATE TABLE rowbranch.rows (rel oid NOT NULL, branch text NOT NULL, pk jsonb NOT NULL, data jsonb NOT NULL, PRIMARY KEY (rel, branch, pk));
CREATE TABLE rowbranch.bases (rel oid NOT NULL, branch text NOT NULL, pk jsonb NOT NULL, data jsonb NOT NULL, PRIMARY KEY (rel, branch, pk));

CREATE FUNCTION rowbranch.current_branch() RETURNS text LANGUAGE plpgsql STABLE AS $$
DECLARE
  v_branch text := coalesce(nullif(current_setting('rowbranch.branch', true), ''), 'main');
BEGIN
  IF NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.name = v_branch) THEN
    RAISE EXCEPTION 'branch "%" does not exist', v_branch USING ERRCODE = 'RB404';
  END IF;
  RETURN v_branch;
END $$;

CREATE FUNCTION rowbranch.toy_key(row_data jsonb, cols text[]) RETURNS jsonb LANGUAGE sql IMMUTABLE AS $$
  SELECT jsonb_object_agg(c, row_data -> c) FROM unnest(cols) c
$$;

CREATE FUNCTION rowbranch.toy_scan(v_rel oid) RETURNS SETOF jsonb LANGUAGE plpgsql STABLE AS $$
DECLARE
  v_branch text := rowbranch.current_branch();
BEGIN
  RETURN QUERY SELECT r.data FROM rowbranch.rows r WHERE r.rel = v_rel AND r.branch = v_branch;
END $$;

CREATE FUNCTION rowbranch.toy_write() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  v_rel oid := TG_ARGV[0]::oid;
  v_branch text := rowbranch.current_branch();
  v_cols text[] := (SELECT e.pkcols FROM rowbranch.enabled e WHERE e.data_rel = TG_ARGV[0]::oid);
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO rowbranch.rows VALUES (v_rel, v_branch, rowbranch.toy_key(to_jsonb(NEW), v_cols), to_jsonb(NEW));
    RETURN NEW;
  ELSIF TG_OP = 'UPDATE' THEN
    UPDATE rowbranch.rows r SET pk = rowbranch.toy_key(to_jsonb(NEW), v_cols), data = to_jsonb(NEW)
      WHERE r.rel = v_rel AND r.branch = v_branch AND r.pk = rowbranch.toy_key(to_jsonb(OLD), v_cols);
    RETURN NEW;
  END IF;
  DELETE FROM rowbranch.rows r WHERE r.rel = v_rel AND r.branch = v_branch AND r.pk = rowbranch.toy_key(to_jsonb(OLD), v_cols);
  RETURN OLD;
END $$;

CREATE FUNCTION rowbranch.enable(tbl regclass) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_rel oid := tbl::oid;
  v_cols text[];
  v_nsp text;
  v_name text;
  v_data text := 'data_' || tbl::oid;
BEGIN
  IF (SELECT count(*) FROM rowbranch.branch_list) > 1 THEN
    RAISE EXCEPTION 'enable() needs main to be the only branch' USING ERRCODE = 'RB400';
  END IF;
  SELECT array_agg(a.attname::text ORDER BY k.ord) INTO v_cols
    FROM pg_index i CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY k(attnum, ord)
    JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
    WHERE i.indrelid = tbl AND i.indisprimary;
  IF v_cols IS NULL THEN
    RAISE EXCEPTION 'table % has no primary key', tbl USING ERRCODE = 'RB400';
  END IF;
  SELECT n.nspname, c.relname INTO v_nsp, v_name FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.oid = tbl;
  EXECUTE format('INSERT INTO rowbranch.rows SELECT %s, %L, rowbranch.toy_key(to_jsonb(t), %L), to_jsonb(t) FROM %s t', v_rel, 'main', v_cols, tbl);
  EXECUTE format('TRUNCATE %s', tbl);
  EXECUTE format('ALTER TABLE %s SET SCHEMA rowbranch', tbl);
  EXECUTE format('ALTER TABLE rowbranch.%I RENAME TO %I', v_name, v_data);
  EXECUTE format('CREATE VIEW %I.%I AS SELECT p.* FROM rowbranch.toy_scan(%s) d, LATERAL jsonb_populate_record(NULL::rowbranch.%I, d) p',
                 v_nsp, v_name, v_rel, v_data);
  EXECUTE format('CREATE TRIGGER toy_write INSTEAD OF INSERT OR UPDATE OR DELETE ON %I.%I FOR EACH ROW EXECUTE FUNCTION rowbranch.toy_write(%s)',
                 v_nsp, v_name, v_rel);
  INSERT INTO rowbranch.enabled VALUES (v_rel, format('%I.%I', v_nsp, v_name)::regclass, v_cols);
END $$;

CREATE FUNCTION rowbranch.toy_drop_table() RETURNS event_trigger LANGUAGE plpgsql AS $$
DECLARE
  e record;
BEGIN
  FOR e IN SELECT en.data_rel, n.nspname, c.relname FROM rowbranch.enabled en
             JOIN pg_class c ON c.oid = en.user_rel JOIN pg_namespace n ON n.oid = c.relnamespace LOOP
    IF current_query() ~* format('\mDROP\s+TABLE\s[^;]*\m%s\M', e.relname) THEN
      EXECUTE format('DROP VIEW %I.%I', e.nspname, e.relname);
      EXECUTE format('ALTER TABLE rowbranch.%I SET SCHEMA %I', 'data_' || e.data_rel, e.nspname);
      EXECUTE format('ALTER TABLE %I.%I RENAME TO %I', e.nspname, 'data_' || e.data_rel, e.relname);
      DELETE FROM rowbranch.rows r WHERE r.rel = e.data_rel;
      DELETE FROM rowbranch.bases b WHERE b.rel = e.data_rel;
      DELETE FROM rowbranch.enabled en WHERE en.data_rel = e.data_rel;
    END IF;
  END LOOP;
END $$;

CREATE EVENT TRIGGER toy_drop_table ON ddl_command_start WHEN TAG IN ('DROP TABLE') EXECUTE FUNCTION rowbranch.toy_drop_table();

CREATE FUNCTION rowbranch.create_branch(branch text, source text DEFAULT 'main') RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_new text := branch;
  v_source text := source;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.name = v_source) THEN
    RAISE EXCEPTION 'branch "%" does not exist', v_source USING ERRCODE = 'RB404';
  END IF;
  IF EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.name = v_new) THEN
    RAISE EXCEPTION 'branch "%" already exists', v_new USING ERRCODE = 'RB400';
  END IF;
  INSERT INTO rowbranch.branch_list VALUES (v_new, v_source);
  INSERT INTO rowbranch.rows SELECT r.rel, v_new, r.pk, r.data FROM rowbranch.rows r WHERE r.branch = v_source;
  INSERT INTO rowbranch.bases SELECT r.rel, v_new, r.pk, r.data FROM rowbranch.rows r WHERE r.branch = v_source;
END $$;

CREATE FUNCTION rowbranch.toy_parent(v_branch text) RETURNS text LANGUAGE plpgsql STABLE AS $$
DECLARE
  v_parent text;
BEGIN
  SELECT b.parent INTO v_parent FROM rowbranch.branch_list b WHERE b.name = v_branch;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'branch "%" does not exist', v_branch USING ERRCODE = 'RB404';
  END IF;
  IF v_parent IS NULL THEN
    RAISE EXCEPTION 'branch "%" has no parent', v_branch USING ERRCODE = 'RB400';
  END IF;
  RETURN v_parent;
END $$;

CREATE FUNCTION rowbranch.toy_changes(v_branch text) RETURNS TABLE (rel oid, pk jsonb, base jsonb, mine jsonb) LANGUAGE sql STABLE AS $$
  SELECT coalesce(m.rel, b.rel), coalesce(m.pk, b.pk), b.data, m.data
  FROM (SELECT * FROM rowbranch.rows WHERE branch = v_branch) m
  FULL JOIN (SELECT * FROM rowbranch.bases WHERE branch = v_branch) b ON m.rel = b.rel AND m.pk = b.pk
  WHERE m.data IS DISTINCT FROM b.data
$$;

CREATE FUNCTION rowbranch.toy_conflicts(v_branch text, v_parent text) RETURNS TABLE (rel oid, pk jsonb, base jsonb, mine jsonb, theirs jsonb)
LANGUAGE sql STABLE AS $$
  SELECT c.rel, c.pk, c.base, c.mine, p.data
  FROM rowbranch.toy_changes(v_branch) c
  LEFT JOIN rowbranch.rows p ON p.rel = c.rel AND p.branch = v_parent AND p.pk = c.pk
  WHERE p.data IS DISTINCT FROM c.base AND p.data IS DISTINCT FROM c.mine
$$;

CREATE FUNCTION rowbranch.merge(branch text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
  v_branch text := branch;
  v_parent text := rowbranch.toy_parent(branch);
  v_applied bigint;
BEGIN
  IF EXISTS (SELECT 1 FROM rowbranch.toy_conflicts(v_branch, v_parent)) THEN
    RAISE EXCEPTION 'merging "%" into "%" conflicts', v_branch, v_parent USING ERRCODE = 'RB409';
  END IF;
  SELECT count(*) INTO v_applied FROM rowbranch.toy_changes(v_branch);
  DELETE FROM rowbranch.rows r USING rowbranch.toy_changes(v_branch) c
    WHERE r.branch = v_parent AND r.rel = c.rel AND r.pk = c.pk;
  INSERT INTO rowbranch.rows SELECT c.rel, v_parent, c.pk, c.mine FROM rowbranch.toy_changes(v_branch) c WHERE c.mine IS NOT NULL;
  DELETE FROM rowbranch.rows r WHERE r.branch = v_branch;
  INSERT INTO rowbranch.rows SELECT r.rel, v_branch, r.pk, r.data FROM rowbranch.rows r WHERE r.branch = v_parent;
  DELETE FROM rowbranch.bases b WHERE b.branch = v_branch;
  INSERT INTO rowbranch.bases SELECT r.rel, v_branch, r.pk, r.data FROM rowbranch.rows r WHERE r.branch = v_parent;
  RETURN v_applied;
END $$;

CREATE FUNCTION rowbranch.diff(branch text) RETURNS TABLE (tbl regclass, pk jsonb, op text, old_row jsonb, new_row jsonb)
LANGUAGE plpgsql STABLE AS $$
DECLARE
  v_branch text := branch;
BEGIN
  PERFORM rowbranch.toy_parent(v_branch);
  RETURN QUERY SELECT e.user_rel, c.pk,
      CASE WHEN c.base IS NULL THEN 'insert' WHEN c.mine IS NULL THEN 'delete' ELSE 'update' END,
      c.base, c.mine
    FROM rowbranch.toy_changes(v_branch) c JOIN rowbranch.enabled e ON e.data_rel = c.rel;
END $$;

CREATE FUNCTION rowbranch.conflicts(branch text) RETURNS TABLE (tbl regclass, pk jsonb, base_row jsonb, branch_row jsonb, parent_row jsonb)
LANGUAGE plpgsql STABLE AS $$
DECLARE
  v_branch text := branch;
  v_parent text := rowbranch.toy_parent(branch);
BEGIN
  RETURN QUERY SELECT e.user_rel, c.pk, c.base, c.mine, c.theirs
    FROM rowbranch.toy_conflicts(v_branch, v_parent) c JOIN rowbranch.enabled e ON e.data_rel = c.rel;
END $$;

CREATE FUNCTION rowbranch.drop_branch(branch text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_branch text := branch;
BEGIN
  IF v_branch = 'main' THEN
    RAISE EXCEPTION 'main cannot be dropped' USING ERRCODE = 'RB400';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.name = v_branch) THEN
    RAISE EXCEPTION 'branch "%" does not exist', v_branch USING ERRCODE = 'RB404';
  END IF;
  IF EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.parent = v_branch) THEN
    RAISE EXCEPTION 'branch "%" has child branches', v_branch USING ERRCODE = 'RB400';
  END IF;
  DELETE FROM rowbranch.rows r WHERE r.branch = v_branch;
  DELETE FROM rowbranch.bases b WHERE b.branch = v_branch;
  DELETE FROM rowbranch.branch_list b WHERE b.name = v_branch;
END $$;

CREATE FUNCTION rowbranch.branches() RETURNS TABLE (name text, parent text) LANGUAGE sql STABLE AS $$
  SELECT b.name, b.parent FROM rowbranch.branch_list b
$$;
