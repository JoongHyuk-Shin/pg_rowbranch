\echo Use "CREATE EXTENSION pg_rowbranch" to load this file. \quit

CREATE SEQUENCE rowbranch.write_seq;
CREATE SEQUENCE rowbranch.branch_id_seq START 2;
CREATE TABLE rowbranch.branch_list (
  id int PRIMARY KEY,
  parent int REFERENCES rowbranch.branch_list (id),
  fork_seq bigint
);
INSERT INTO rowbranch.branch_list VALUES (1, NULL, NULL);
CREATE TABLE rowbranch.branch_names (
  name text PRIMARY KEY,
  layer int NOT NULL REFERENCES rowbranch.branch_list (id) NOT ENFORCED,
  source text REFERENCES rowbranch.branch_names (name)
);
INSERT INTO rowbranch.branch_names VALUES ('main', 1, NULL);
CREATE TABLE rowbranch.enabled (
  data_rel regclass PRIMARY KEY,
  user_rel regclass NOT NULL,
  base_rel regclass NOT NULL,
  pkcols text[] NOT NULL,
  cols text[] NOT NULL,
  triggers text[] NOT NULL DEFAULT '{}'
);
CREATE TABLE rowbranch.index_names (
  storage_name name PRIMARY KEY,
  user_name name NOT NULL,
  is_constraint boolean NOT NULL DEFAULT false,
  deferral "char" NOT NULL DEFAULT 'n',
  comment text,
  method name,
  opclass text
);
SELECT pg_catalog.pg_extension_config_dump('rowbranch.write_seq', '');
SELECT pg_catalog.pg_extension_config_dump('rowbranch.branch_id_seq', '');
SELECT pg_catalog.pg_extension_config_dump('rowbranch.branch_list', 'WHERE id <> 1');
SELECT pg_catalog.pg_extension_config_dump('rowbranch.branch_names', $$WHERE name <> 'main'$$);
SELECT pg_catalog.pg_extension_config_dump('rowbranch.enabled', '');
SELECT pg_catalog.pg_extension_config_dump('rowbranch.index_names', '');

CREATE FUNCTION rowbranch.current_branch_name() RETURNS text LANGUAGE sql STABLE AS $$
  SELECT coalesce(nullif(current_setting('rowbranch.branch', true), ''), 'main')
$$;

CREATE FUNCTION rowbranch.current_branch_id() RETURNS int LANGUAGE c STABLE
  AS 'MODULE_PATHNAME', 'rowbranch_current_branch_id';
CREATE FUNCTION rowbranch.branch_id_within(depth int) RETURNS int LANGUAGE c STABLE STRICT
  AS 'MODULE_PATHNAME', 'rowbranch_branch_id_within';
CREATE FUNCTION rowbranch.count_written(written bigint) RETURNS bigint LANGUAGE c VOLATILE STRICT
  AS 'MODULE_PATHNAME', 'rowbranch_count_written';
CREATE FUNCTION rowbranch.chain_changed() RETURNS trigger LANGUAGE c
  AS 'MODULE_PATHNAME', 'rowbranch_chain_changed';
CREATE TRIGGER rowbranch_chain_changed AFTER INSERT OR UPDATE OR DELETE OR TRUNCATE ON rowbranch.branch_names
  FOR EACH STATEMENT EXECUTE FUNCTION rowbranch.chain_changed();
CREATE FUNCTION rowbranch.layer_at(depth int) RETURNS int LANGUAGE c STABLE STRICT
  AS 'MODULE_PATHNAME', 'rowbranch_layer_at';
CREATE FUNCTION rowbranch.chain_levels(OUT branch_id int, OUT bound bigint, OUT depth int) RETURNS SETOF record LANGUAGE c STABLE ROWS 41
  AS 'MODULE_PATHNAME', 'rowbranch_chain_levels';
CREATE FUNCTION rowbranch.bound_at(depth int) RETURNS bigint LANGUAGE c STABLE STRICT
  AS 'MODULE_PATHNAME', 'rowbranch_bound_at';
CREATE FUNCTION rowbranch.chain_layers(first_depth int, with_root boolean) RETURNS int[] LANGUAGE c STABLE STRICT
  AS 'MODULE_PATHNAME', 'rowbranch_chain_layers';
CREATE FUNCTION rowbranch.level_of(layer int) RETURNS int LANGUAGE c STABLE STRICT
  AS 'MODULE_PATHNAME', 'rowbranch_level_of';
CREATE FUNCTION rowbranch.bound_of(layer int) RETURNS bigint LANGUAGE c STABLE STRICT
  AS 'MODULE_PATHNAME', 'rowbranch_bound_of';

CREATE VIEW rowbranch.chain (branch_id, bound, depth) AS
  WITH RECURSIVE c (branch_id, bound, depth, fork_seq, parent) AS (
    SELECT b.id, 9223372036854775807::bigint, 0, b.fork_seq, b.parent
      FROM rowbranch.branch_list b WHERE b.id = (SELECT rowbranch.current_branch_id())
    UNION ALL
    SELECT p.id, c.fork_seq, c.depth + 1, p.fork_seq, p.parent
      FROM c JOIN rowbranch.branch_list p ON p.id = c.parent
  )
  SELECT c.branch_id, c.bound, c.depth FROM c;
GRANT SELECT ON rowbranch.chain TO PUBLIC;

CREATE FUNCTION rowbranch.chain_of(v_branch int, v_bound bigint) RETURNS TABLE (branch_id int, bound bigint, depth int) LANGUAGE sql STABLE AS $$
  WITH RECURSIVE c (branch_id, bound, depth, fork_seq, parent) AS (
    SELECT b.id, v_bound, 0, b.fork_seq, b.parent
      FROM rowbranch.branch_list b WHERE b.id = v_branch
    UNION ALL
    SELECT p.id, c.fork_seq, c.depth + 1, p.fork_seq, p.parent
      FROM c JOIN rowbranch.branch_list p ON p.id = c.parent
  )
  SELECT c.branch_id, c.bound, c.depth FROM c
$$;

CREATE FUNCTION rowbranch.copy_defaults(v_data regclass, v_view regclass, v_skip text[] DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_col name;
  v_default text;
BEGIN
  FOR v_col, v_default IN
    SELECT a.attname,
           CASE WHEN a.attidentity = 'd'
                THEN format('rowbranch.next_identity(%L::regclass, %L::regclass)', v_view, pg_get_serial_sequence(v_data::text, a.attname))
                ELSE pg_get_expr(ad.adbin, ad.adrelid) END
      FROM pg_attribute v
      JOIN pg_attribute a ON a.attrelid = v_data AND a.attname = v.attname
      LEFT JOIN pg_attrdef ad ON ad.adrelid = a.attrelid AND ad.adnum = a.attnum
     WHERE v.attrelid = v_view AND v.attnum > 0 AND NOT v.attisdropped
       AND a.attgenerated = '' AND (a.attidentity = 'd' OR (a.attidentity = '' AND a.atthasdef))
       AND (v_skip IS NULL OR quote_ident(v.attname) <> ALL (v_skip))
  LOOP
    EXECUTE format('ALTER VIEW %s ALTER COLUMN %I SET DEFAULT %s', v_view, v_col, v_default);
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.move_privileges(v_data regclass, v_view regclass) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_owner oid := (SELECT c.relowner FROM pg_class c WHERE c.oid = v_data);
  v_col text;
  v_priv text;
  v_grantee text;
  v_grantable boolean;
BEGIN
  EXECUTE format('ALTER VIEW %s OWNER TO %s', v_view, v_owner::regrole);
  IF (SELECT c.relacl IS NOT NULL FROM pg_class c WHERE c.oid = v_data) THEN
    EXECUTE format('REVOKE ALL ON %s FROM %s', v_view, v_owner::regrole);
  END IF;
  FOR v_col, v_priv, v_grantee, v_grantable IN
    SELECT NULL, a.privilege_type, rowbranch.grantee_sql(a.grantee), a.is_grantable
      FROM pg_class c CROSS JOIN LATERAL aclexplode(c.relacl) a WHERE c.oid = v_data
    UNION ALL
    SELECT quote_ident(t.attname), a.privilege_type, rowbranch.grantee_sql(a.grantee), a.is_grantable
      FROM pg_attribute t CROSS JOIN LATERAL aclexplode(t.attacl) a
     WHERE t.attrelid = v_data AND t.attnum > 0 AND NOT t.attisdropped
  LOOP
    EXECUTE format('GRANT %s%s ON %s TO %s%s', v_priv, ' (' || v_col || ')', v_view, v_grantee,
                   CASE WHEN v_grantable THEN ' WITH GRANT OPTION' ELSE '' END);
  END LOOP;
  FOR v_grantee IN
    SELECT DISTINCT rowbranch.grantee_sql(a.grantee)
      FROM (SELECT c.relacl AS acl FROM pg_class c WHERE c.oid = v_data
            UNION ALL
            SELECT t.attacl FROM pg_attribute t WHERE t.attrelid = v_data AND t.attnum > 0) s
      CROSS JOIN LATERAL aclexplode(s.acl) a
     WHERE a.grantee <> v_owner
  LOOP
    EXECUTE format('REVOKE ALL ON %s FROM %s CASCADE', v_data, v_grantee);
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.owned_sequences(v_rel regclass) RETURNS text[] LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT array_agg(ARRAY[d.objid::text, a.attname::text] ORDER BY d.objid)
    FROM pg_depend d
    JOIN pg_class s ON s.oid = d.objid AND s.relkind = 'S'
    JOIN pg_attribute a ON a.attrelid = d.refobjid AND a.attnum = d.refobjsubid AND NOT a.attisdropped
   WHERE d.classid = 'pg_class'::regclass AND d.refclassid = 'pg_class'::regclass AND d.refobjid = v_rel
     AND d.refobjsubid > 0 AND d.deptype = 'a'
$$;

CREATE FUNCTION rowbranch.release_sequences(v_rel regclass) RETURNS text[] LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_owned text[] := rowbranch.owned_sequences(v_rel);
  v_pair text[];
BEGIN
  IF v_owned IS NOT NULL THEN
    FOREACH v_pair SLICE 1 IN ARRAY v_owned LOOP
      EXECUTE format('ALTER SEQUENCE %s OWNED BY NONE', v_pair[1]::oid::regclass);
    END LOOP;
  END IF;
  RETURN v_owned;
END $$;

CREATE FUNCTION rowbranch.own_sequences(v_owned text[], v_rel regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_pair text[];
BEGIN
  IF v_owned IS NULL THEN
    RETURN;
  END IF;
  FOREACH v_pair SLICE 1 IN ARRAY v_owned LOOP
    IF EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = v_rel AND a.attname = v_pair[2] AND a.attnum > 0 AND NOT a.attisdropped) THEN
      EXECUTE format('ALTER SEQUENCE %s OWNED BY %s.%I', v_pair[1]::oid::regclass, v_rel, v_pair[2]);
    END IF;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.grantee_sql(v_role oid) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN v_role = 0 THEN 'PUBLIC' ELSE v_role::regrole::text END
$$;

CREATE FUNCTION rowbranch.same_support(internal) RETURNS internal LANGUAGE c IMMUTABLE STRICT PARALLEL SAFE
  AS 'MODULE_PATHNAME', 'rowbranch_same_support';
CREATE FUNCTION rowbranch.same(anycompatible, anycompatible) RETURNS boolean LANGUAGE c IMMUTABLE STRICT PARALLEL SAFE
  SUPPORT rowbranch.same_support AS 'MODULE_PATHNAME', 'rowbranch_same';
CREATE FUNCTION rowbranch.same_any_support(internal) RETURNS internal LANGUAGE c IMMUTABLE STRICT PARALLEL SAFE
  AS 'MODULE_PATHNAME', 'rowbranch_same_any_support';
CREATE FUNCTION rowbranch.same_any(anycompatible, anycompatiblearray) RETURNS boolean LANGUAGE c IMMUTABLE STRICT PARALLEL SAFE
  SUPPORT rowbranch.same_any_support AS 'MODULE_PATHNAME', 'rowbranch_same_any';
CREATE FUNCTION rowbranch.operator_named_support(internal) RETURNS internal LANGUAGE c IMMUTABLE STRICT PARALLEL SAFE
  AS 'MODULE_PATHNAME', 'rowbranch_operator_named_support';
CREATE FUNCTION rowbranch.operator_named(text, "any", "any") RETURNS boolean LANGUAGE c STABLE STRICT PARALLEL SAFE
  SUPPORT rowbranch.operator_named_support AS 'MODULE_PATHNAME', 'rowbranch_operator_named';
CREATE FUNCTION rowbranch.infix_resolves(op text, lhs regtype, rhs regtype) RETURNS boolean LANGUAGE c STABLE STRICT
  AS 'MODULE_PATHNAME', 'rowbranch_infix_resolves';
CREATE FUNCTION rowbranch.operator_sql(op text, lhs text, rhs text, lhs_type regtype, rhs_type regtype) RETURNS text LANGUAGE c STABLE STRICT
  AS 'MODULE_PATHNAME', 'rowbranch_operator_sql';
CREATE FUNCTION rowbranch.differ_support(internal) RETURNS internal LANGUAGE c IMMUTABLE STRICT PARALLEL SAFE
  AS 'MODULE_PATHNAME', 'rowbranch_differ_support';
CREATE FUNCTION rowbranch.differ(anycompatible, anycompatible) RETURNS boolean LANGUAGE c IMMUTABLE PARALLEL SAFE
  SUPPORT rowbranch.differ_support AS 'MODULE_PATHNAME', 'rowbranch_differ';

CREATE FUNCTION rowbranch.match(cols text[], lhs text, rhs text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT string_agg(format('rowbranch.same(%s.%s, %s.%s)', lhs, c, rhs, c), ' AND ') FROM unnest(cols) c
$$;

CREATE FUNCTION rowbranch.key_held_sql(terms text[], full_match boolean) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN full_match THEN '(' || string_agg(format('%s IS NOT NULL', t), ' OR ' ORDER BY j) || ')'
              ELSE string_agg(format('%s IS NOT NULL', t), ' AND ' ORDER BY j) END
    FROM unnest(terms) WITH ORDINALITY u(t, j)
$$;

CREATE FUNCTION rowbranch.prefixed(cols text[], prefix text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT string_agg(format('%s.%s', prefix, c), ', ') FROM unnest(cols) c
$$;

CREATE FUNCTION rowbranch.stored_columns(v_data regclass, cols text[]) RETURNS text[] LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT coalesce(array_agg(k.col ORDER BY k.ord), '{}')
    FROM unnest(cols) WITH ORDINALITY k(col, ord)
   WHERE NOT EXISTS (SELECT 1 FROM pg_attribute a
                      WHERE a.attrelid = v_data AND quote_ident(a.attname) = k.col AND NOT a.attisdropped AND a.attgenerated = 'v')
$$;

CREATE FUNCTION rowbranch.stored_row_sql(v_data regclass, v_alias text, v_as_row boolean) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT CASE WHEN NOT bool_or(a.attgenerated = 'v') THEN v_alias || '.*'
              WHEN v_as_row THEN format('ROW(%s)::rowbranch.%I',
                                        string_agg(CASE WHEN a.attgenerated = 'v' THEN 'NULL' ELSE v_alias || '.' || quote_ident(a.attname) END,
                                                   ', ' ORDER BY a.attnum), (SELECT c.relname FROM pg_class c WHERE c.oid = v_data))
              ELSE string_agg(v_alias || '.' || quote_ident(a.attname), ', ' ORDER BY a.attnum) FILTER (WHERE a.attgenerated <> 'v') END
    FROM pg_attribute a WHERE a.attrelid = v_data AND a.attnum > 0 AND NOT a.attisdropped
$$;

CREATE FUNCTION rowbranch.unread_row_sql(v_data regclass, v_alias text) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT CASE WHEN NOT bool_or(a.attgenerated = 'v') THEN v_alias || '.*'
              ELSE string_agg(CASE WHEN a.attgenerated = 'v' THEN format('NULL::%s AS %I', format_type(a.atttypid, a.atttypmod), a.attname)
                                   ELSE v_alias || '.' || quote_ident(a.attname) END, ', ' ORDER BY a.attnum) END
    FROM pg_attribute a WHERE a.attrelid = v_data AND a.attnum > 0 AND NOT a.attisdropped
$$;

CREATE FUNCTION rowbranch.unread_columns(v_data regclass, cols text[], v_alias text) RETURNS text[] LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT array_agg(CASE WHEN a.attgenerated = 'v'
                        THEN 'NULL::' || format_type(a.atttypid, a.atttypmod) || CASE WHEN v_alias IS NULL THEN ' AS ' || k.col ELSE '' END
                        ELSE concat(v_alias || '.', k.col) END ORDER BY k.ord)
    FROM unnest(cols) WITH ORDINALITY k(col, ord)
    LEFT JOIN pg_attribute a ON a.attrelid = v_data AND quote_ident(a.attname) = k.col AND NOT a.attisdropped
$$;

CREATE FUNCTION rowbranch.computed_columns(v_data regclass, cols text[]) RETURNS text[] LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT array_agg(CASE WHEN a.attgenerated = 'v'
                        THEN format('CAST((%s) AS %s) AS %s', pg_get_expr(d.adbin, d.adrelid), format_type(a.atttypid, a.atttypmod), k.col)
                        ELSE k.col END ORDER BY k.ord)
    FROM unnest(cols) WITH ORDINALITY k(col, ord)
    LEFT JOIN pg_attribute a ON a.attrelid = v_data AND quote_ident(a.attname) = k.col AND NOT a.attisdropped
    LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
$$;

CREATE FUNCTION rowbranch.shown_sql(e rowbranch.enabled, v_stored text, v_row text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN rowbranch.stored_columns(e.data_rel, e.cols) = e.cols THEN v_stored
              ELSE format('rowbranch.shown(%s, %s)', e.data_rel::oid, v_row) END
$$;

CREATE FUNCTION rowbranch.versions_sql(v_data text, v_base text, cols text[]) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format('(SELECT %1$s, rb_branch, rb_seq, rb_dead, NULL::bigint AS rb_until FROM %2$s '
                'UNION ALL SELECT %1$s, rb_branch, rb_seq, rb_dead, rb_until FROM %3$s)', array_to_string(cols, ', '), v_data, v_base)
$$;

CREATE FUNCTION rowbranch.valid_sql(alias text, bound text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format('%1$s.rb_seq <= %2$s AND (%1$s.rb_until IS NULL OR %1$s.rb_until > %2$s)', alias, bound)
$$;

CREATE FUNCTION rowbranch.slots(alias text, side text, idx int[]) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT string_agg(format('%s.%s%s', alias, side, i), ', ' ORDER BY o) FROM unnest(idx) WITH ORDINALITY u(i, o)
$$;

CREATE FUNCTION rowbranch.slots_differ(lhs text, lhs_side text, rhs text, rhs_side text, idx int[]) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT rowbranch.differ_sql(ARRAY(SELECT format('%s.%s%s', lhs, lhs_side, i) FROM unnest(idx) WITH ORDINALITY u(i, o) ORDER BY o),
                              ARRAY(SELECT format('%s.%s%s', rhs, rhs_side, i) FROM unnest(idx) WITH ORDINALITY u(i, o) ORDER BY o))
$$;

CREATE FUNCTION rowbranch.differ_sql(lhs text[], rhs text[]) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT '(' || string_agg(format('rowbranch.differ(%s, %s)', l, r), ' OR ' ORDER BY o) || ')'
    FROM unnest(lhs, rhs) WITH ORDINALITY u(l, r, o)
$$;

CREATE FUNCTION rowbranch.slot_match(lhs text, lhs_cols text[], rhs text, rhs_side text, idx int[], lhs_side text DEFAULT NULL)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT string_agg(format('rowbranch.same(%s.%s, %s.%s%s)', lhs, coalesce(lhs_cols[o], lhs_side || i), rhs, rhs_side, i), ' AND ' ORDER BY o)
    FROM unnest(idx) WITH ORDINALITY u(i, o)
$$;

CREATE FUNCTION rowbranch.begin_writes() RETURNS trigger LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_begin';
CREATE FUNCTION rowbranch.before_write() RETURNS trigger LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_before';
CREATE FUNCTION rowbranch.collect_write() RETURNS trigger LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_collect';
CREATE FUNCTION rowbranch.finish_writes() RETURNS trigger LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_finish';
CREATE FUNCTION rowbranch.as_writer() RETURNS trigger LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_as_writer';
CREATE FUNCTION rowbranch.storage_rows() RETURNS trigger LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_storage_rows';
CREATE FUNCTION rowbranch.vacate_key() RETURNS trigger LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_vacate_key';
CREATE FUNCTION rowbranch.fire_always(v_rel regclass) RETURNS void LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_fire_always';
CREATE FUNCTION rowbranch.pending(rel oid) RETURNS SETOF record LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_pending';
CREATE FUNCTION rowbranch.pending_one(rel oid) RETURNS SETOF record LANGUAGE c STRICT ROWS 1 AS 'MODULE_PATHNAME', 'rowbranch_pending';
CREATE FUNCTION rowbranch.pending_changes(rel oid) RETURNS SETOF record LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_pending_changes';
CREATE FUNCTION rowbranch.pending_summary(rel oid, OUT introduces_keys boolean, OUT written bigint, OUT vacated bigint,
                                          OUT buffered bigint, OUT checked boolean)
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_pending_summary';
CREATE FUNCTION rowbranch.is_read_version(rel oid, version xid) RETURNS boolean
  LANGUAGE c STRICT COST 1000 AS 'MODULE_PATHNAME', 'rowbranch_read_version';
CREATE FUNCTION rowbranch.is_copy_of_read(rel oid, data_row record) RETURNS boolean
  LANGUAGE c STRICT COST 1000 AS 'MODULE_PATHNAME', 'rowbranch_copy_of_read';
CREATE FUNCTION rowbranch.check_read_versions(rel oid) RETURNS void
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_check_read_versions';
CREATE FUNCTION rowbranch.next_identity(view regclass, seq regclass) RETURNS bigint
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_next_identity';
CREATE FUNCTION rowbranch.serial_sequence(table_name text, column_name text) RETURNS text
  LANGUAGE c STABLE STRICT PARALLEL SAFE AS 'MODULE_PATHNAME', 'rowbranch_serial_sequence';
CREATE FUNCTION rowbranch.place_sequence(seq regclass, schema oid, name name) RETURNS void
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_place_sequence';
REVOKE EXECUTE ON FUNCTION rowbranch.place_sequence(regclass, oid, name) FROM PUBLIC;
CREATE FUNCTION rowbranch.identity_sequences(v_rel regclass) RETURNS TABLE (seq oid, seq_name name) LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT s.oid, s.relname
    FROM pg_depend d JOIN pg_class s ON s.oid = d.objid AND s.relkind = 'S'
   WHERE d.classid = 'pg_class'::regclass AND d.refclassid = 'pg_class'::regclass AND d.refobjid = v_rel
     AND d.refobjsubid > 0 AND d.deptype = 'i'
   ORDER BY s.oid
$$;
CREATE FUNCTION rowbranch.draw(seq regclass) RETURNS bigint
  LANGUAGE c STRICT PARALLEL UNSAFE AS 'MODULE_PATHNAME', 'rowbranch_draw';
CREATE FUNCTION rowbranch.generate() RETURNS trigger LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_generate';
CREATE FUNCTION rowbranch.index_terms(v_index oid, v_alias text, OUT keys text[], OUT labels text[], OUT pred text, OUT cols text[],
                                      OUT plain boolean, OUT bare text[]) RETURNS record
  LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_index_terms';

CREATE FUNCTION rowbranch.lock_row(candidate anyelement, data oid, strength int, policy int) RETURNS SETOF anyelement
  LANGUAGE c VOLATILE STRICT AS 'MODULE_PATHNAME', 'rowbranch_lock_row';
CREATE FUNCTION rowbranch.hold_row(candidate record, copied boolean) RETURNS boolean
  LANGUAGE c VOLATILE STRICT AS 'MODULE_PATHNAME', 'rowbranch_hold_row';
CREATE FUNCTION rowbranch.claim_key(given record, arbiters oid[]) RETURNS boolean
  LANGUAGE c VOLATILE STRICT AS 'MODULE_PATHNAME', 'rowbranch_claim_key';
CREATE FUNCTION rowbranch.key_moved(view oid, was record) RETURNS boolean
  LANGUAGE c VOLATILE STRICT AS 'MODULE_PATHNAME', 'rowbranch_key_moved';
CREATE FUNCTION rowbranch.keyed_row(r anyelement, k "any", layer int) RETURNS SETOF anyelement
  LANGUAGE c STABLE ROWS 1 AS 'MODULE_PATHNAME', 'rowbranch_keyed_row';
CREATE FUNCTION rowbranch.seen_by_statement(v_xmin xid) RETURNS boolean
  LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_seen_by_statement';
CREATE FUNCTION rowbranch.stand_in(v anyelement, data oid, col name) RETURNS anyelement
  LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_stand_in';
CREATE FUNCTION rowbranch.value_text(v anyelement) RETURNS text
  LANGUAGE c STABLE STRICT PARALLEL SAFE AS 'MODULE_PATHNAME', 'rowbranch_value_text';
CREATE FUNCTION rowbranch.key_hash(v_seed int, VARIADIC v_parts int[]) RETURNS int
  LANGUAGE c IMMUTABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_key_hash';
CREATE FUNCTION rowbranch.hold_key(v_data oid, v_layer int, v_removed boolean, VARIADIC v_hashes int[]) RETURNS boolean
  LANGUAGE c VOLATILE STRICT AS 'MODULE_PATHNAME', 'rowbranch_hold_key';
CREATE FUNCTION rowbranch.hold_removed_row(v_data oid, v_layer int, VARIADIC v_key "any") RETURNS boolean
  LANGUAGE c VOLATILE AS 'MODULE_PATHNAME', 'rowbranch_hold_removed_row';
CREATE FUNCTION rowbranch.hold_kept_row(v_data oid, v_layer int, VARIADIC v_key "any") RETURNS boolean
  LANGUAGE c VOLATILE AS 'MODULE_PATHNAME', 'rowbranch_hold_kept_row';
CREATE FUNCTION rowbranch.keeps_snapshot() RETURNS boolean LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_keeps_snapshot';
CREATE FUNCTION rowbranch.check_latest(v_child oid, v_name name, v_branch int, v_referenced boolean, v_vals text[]) RETURNS void
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_check_latest';
REVOKE EXECUTE ON FUNCTION rowbranch.check_latest(oid, name, int, boolean, text[]) FROM PUBLIC;

CREATE FUNCTION rowbranch.write_target(v_data oid, v_upsert boolean, v_checked boolean, v_skips text DEFAULT NULL, v_assigned boolean DEFAULT false,
                                       OUT layer int, OUT seq bigint) RETURNS record
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  SELECT n.layer INTO layer FROM rowbranch.branch_names n WHERE n.name = rowbranch.current_branch_name() FOR SHARE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'branch "%" does not exist', rowbranch.current_branch_name() USING ERRCODE = 'RB404';
  END IF;
  PERFORM 1 FROM rowbranch.branch_list b WHERE b.id = layer FOR SHARE;
  seq := rowbranch.note_write(v_data, v_upsert, v_checked, v_skips, v_assigned, rowbranch.write_statement(v_data));
END $$;

CREATE FUNCTION rowbranch.note_write(v_data oid, v_upsert boolean, v_checked boolean, v_skips text, v_assigned boolean, v_statement bigint)
  RETURNS bigint LANGUAGE c VOLATILE AS 'MODULE_PATHNAME', 'rowbranch_note_write';
REVOKE EXECUTE ON FUNCTION rowbranch.note_write(oid, boolean, boolean, text, boolean, bigint) FROM PUBLIC;

CREATE FUNCTION rowbranch.least_seq(v_seqs bigint[]) RETURNS bigint
  LANGUAGE c IMMUTABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_least_seq';

CREATE FUNCTION rowbranch.write_statement(v_data oid) RETURNS bigint LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_write_statement';
REVOKE EXECUTE ON FUNCTION rowbranch.write_statement(oid) FROM PUBLIC;

CREATE FUNCTION rowbranch.reserved_columns() RETURNS name[] LANGUAGE c IMMUTABLE AS 'MODULE_PATHNAME', 'rowbranch_reserved_columns';

CREATE FUNCTION rowbranch.rebuilt_index_settings(tbl regclass) RETURNS text[] LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT coalesce(array_agg(ARRAY[CASE WHEN i.indisprimary THEN 'p' ELSE '' END, ic.relname::text, s.prefix, s.suffix]
                            ORDER BY ic.relname, s.prefix, s.suffix), '{}')
    FROM pg_index i
    JOIN pg_class ic ON ic.oid = i.indexrelid
    CROSS JOIN LATERAL (
      SELECT 'COMMENT ON INDEX ', format(' IS %L', d.description)
        FROM pg_description d WHERE d.classoid = 'pg_class'::regclass AND d.objoid = i.indexrelid AND d.objsubid = 0
      UNION ALL
      SELECT 'ALTER INDEX ', format(' SET (%s)', string_agg(format('%I = %L', o.option_name, o.option_value), ', '))
        FROM pg_options_to_table(ic.reloptions) o HAVING count(*) > 0
      UNION ALL
      SELECT 'ALTER INDEX ', format(' SET TABLESPACE %I', t.spcname) FROM pg_tablespace t WHERE t.oid = ic.reltablespace
      UNION ALL
      SELECT 'ALTER INDEX ', format(' ALTER COLUMN %s SET STATISTICS %s', a.attnum + 1, a.attstattarget)
        FROM pg_attribute a WHERE a.attrelid = i.indexrelid AND a.attnum > 0 AND a.attstattarget IS NOT NULL) s(prefix, suffix)
   WHERE i.indrelid = tbl
     AND (i.indisprimary OR i.indisunique OR EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conindid = i.indexrelid AND c.contype = 'x'))
$$;

CREATE FUNCTION rowbranch.keep_rebuilt_settings(v_data oid, v_index_kept text[], v_constraint_kept text[], v_users name[], v_storages name[])
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE
  v_row text[];
  v_pk name;
  v_storage name;
  v_conname name;
BEGIN
  SELECT ic.relname INTO STRICT v_pk FROM pg_index i JOIN pg_class ic ON ic.oid = i.indexrelid WHERE i.indrelid = v_data AND i.indisprimary;
  IF cardinality(v_index_kept) > 0 THEN
    FOREACH v_row SLICE 1 IN ARRAY v_index_kept LOOP
      v_storage := CASE WHEN v_row[1] = 'p' THEN v_pk ELSE coalesce(v_storages[array_position(v_users, v_row[2]::name)], v_row[2]::name) END;
      EXECUTE v_row[3] || format('rowbranch.%I', v_storage) || v_row[4];
    END LOOP;
  END IF;
  IF cardinality(v_constraint_kept) > 0 THEN
    FOREACH v_row SLICE 1 IN ARRAY v_constraint_kept LOOP
      v_storage := CASE WHEN v_row[1] = 'p' THEN v_pk ELSE coalesce(v_storages[array_position(v_users, v_row[2]::name)], v_row[2]::name) END;
      IF v_row[1] = 'x' THEN
        SELECT c.conname INTO STRICT v_conname
          FROM pg_constraint c JOIN pg_class ic ON ic.oid = c.conindid
         WHERE c.conrelid = v_data AND c.contype = 'x' AND ic.relname = v_storage;
        EXECUTE format('COMMENT ON CONSTRAINT %I ON %s IS %L', v_conname, v_data::regclass, v_row[4]);
      ELSE
        PERFORM rowbranch.comment_index_constraint(v_storage,
                                                   coalesce((SELECT m.user_name FROM rowbranch.index_names m WHERE m.storage_name = v_storage),
                                                            v_storage),
                                                   v_row[4]);
      END IF;
    END LOOP;
  END IF;
END $$;

CREATE FUNCTION rowbranch.enable_body(tbl regclass) RETURNS void LANGUAGE plpgsql
SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_oid oid := tbl::oid;
  v_pk text[];
  v_conname name;
  v_nsp text;
  v_name text;
  v_user text;
  v_data text := format('rowbranch.%I', 'data_' || tbl::oid);
  v_base text := format('rowbranch.%I', 'base_' || tbl::oid);
  v_identity name;
  v_stored_column name;
  v_always text[];
  v_caller_path text := current_setting('search_path');
  v_path text;
  v_index_name name;
  v_is_constraint boolean;
  v_nnd boolean;
  v_spec text;
  v_pred text;
  v_include text;
  v_views text[];
  v_triggers text[];
  v_kind "char";
  v_persistence "char";
  v_partition boolean;
  v_nsp_oid oid;
  v_storage name;
  v_users name[] := '{}';
  v_storages name[] := '{}';
  v_constraints name[] := '{}';
  v_deferral "char";
  v_deferred name[] := '{}';
  v_deferrals "char"[] := '{}';
  v_exclusions text[];
  v_substituted name[] := '{}';
  v_methods name[] := '{}';
  v_opclasses text[] := '{}';
  v_parts text[];
  v_owned text[];
  v_column name;
  v_index_kept text[];
  v_constraint_kept text[];
  v_holder text;
BEGIN
  LOCK TABLE rowbranch.branch_names IN SHARE MODE;
  IF (SELECT count(*) FROM rowbranch.branch_names) > 1 THEN
    RAISE EXCEPTION 'enable() needs main to be the only branch' USING ERRCODE = 'RB400';
  END IF;
  SELECT c.relkind, c.relpersistence, c.relispartition INTO v_kind, v_persistence, v_partition FROM pg_class c WHERE c.oid = tbl;
  IF v_kind <> 'r' OR v_partition THEN
    RAISE EXCEPTION '% is not a plain table, which branches do not support', tbl USING ERRCODE = 'RB400',
      DETAIL = 'Partitioned tables, partitions, views and other relations cannot be enabled.';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_inherits i WHERE i.inhrelid = tbl OR i.inhparent = tbl) THEN
    RAISE EXCEPTION 'table % is in an inheritance tree, which branches do not support', tbl USING ERRCODE = 'RB400',
      DETAIL = 'A table that has inheritance children or inherits from another table cannot be enabled.';
  END IF;
  IF (SELECT c.reloftype FROM pg_class c WHERE c.oid = tbl) <> 0 THEN
    RAISE EXCEPTION 'table % is a typed table of type %, which branches do not support', tbl,
      (SELECT c.reloftype FROM pg_class c WHERE c.oid = tbl)::regtype USING ERRCODE = 'RB400',
      DETAIL = 'A table created with CREATE TABLE ... OF cannot be enabled.',
      HINT = 'ALTER TABLE ... NOT OF makes it a table that can be enabled.';
  END IF;
  IF v_persistence = 't' THEN
    RAISE EXCEPTION 'table % is temporary, which branches do not support', tbl USING ERRCODE = 'RB400';
  END IF;
  v_holder := rowbranch.row_type_holder((SELECT c.reltype FROM pg_class c WHERE c.oid = tbl));
  IF v_holder IS NOT NULL THEN
    RAISE EXCEPTION 'the row type of table % is stored in column %, which branches do not support', tbl, v_holder USING ERRCODE = 'RB400',
      DETAIL = 'A table cannot be enabled while a column of a table or materialized view has its row type, or an array, domain, range or composite type over it.';
  END IF;
  SELECT a.attname INTO v_column
    FROM pg_attribute a
   WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped AND a.attname = ANY (rowbranch.reserved_columns())
   ORDER BY a.attnum
   LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'table % has a column named %, a name that branches use for their own columns', tbl, quote_ident(v_column)
      USING ERRCODE = 'RB400',
            DETAIL = format('A table with a column named %s cannot be enabled.', array_to_string(rowbranch.reserved_columns(), ', '));
  END IF;
  SELECT c.conname, c.contype INTO v_index_name, v_kind
    FROM pg_constraint c
   WHERE c.conrelid = tbl AND c.contype IN ('p', 'u') AND c.conperiod
   ORDER BY c.conname
   LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'table % has % % WITHOUT OVERLAPS, which branches do not support', tbl,
      CASE WHEN v_kind = 'p' THEN 'primary key' ELSE 'unique constraint' END, quote_ident(v_index_name) USING ERRCODE = 'RB400',
      DETAIL = 'A table with a primary key or unique constraint WITHOUT OVERLAPS cannot be enabled.';
  END IF;
  SELECT concat_ws(', ', 'pg_catalog', string_agg(DISTINCT quote_ident(n.nspname), ', '), 'pg_temp') INTO v_path
    FROM pg_index i
    CROSS JOIN LATERAL unnest(i.indclass::oid[]) k(opclass)
    JOIN pg_opclass oc ON oc.oid = k.opclass
    JOIN pg_amop ao ON ao.amopfamily = oc.opcfamily AND ao.amoplefttype = oc.opcintype
                   AND ao.amoprighttype = oc.opcintype AND ao.amopstrategy = 3
    JOIN pg_operator o ON o.oid = ao.amopopr
    JOIN pg_namespace n ON n.oid = o.oprnamespace AND n.nspname <> 'pg_catalog'
   WHERE i.indrelid = tbl AND (i.indisprimary OR i.indisunique);
  PERFORM set_config('search_path', v_path, true);
  SELECT array_agg(quote_ident(a.attname) ORDER BY k.ord), max(c.conname) INTO v_pk, v_conname
    FROM pg_constraint c CROSS JOIN LATERAL unnest(c.conkey) WITH ORDINALITY k(attnum, ord)
    JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = k.attnum
    WHERE c.conrelid = tbl AND c.contype = 'p';
  IF v_pk IS NULL THEN
    RAISE EXCEPTION 'table % has no primary key', tbl USING ERRCODE = 'RB400';
  END IF;
  SELECT c.conname INTO v_index_name
    FROM pg_constraint c
    JOIN pg_index i ON i.indexrelid = c.conindid
    JOIN pg_class ic ON ic.oid = i.indexrelid
    JOIN pg_am am ON am.oid = ic.relam
   WHERE c.conrelid = tbl AND c.contype = 'x' AND am.amname NOT IN ('gist', 'btree', 'hash')
     AND (am.amname <> 'spgist' OR rowbranch.branched_class(i.indclass[0], c.conexclop[1]) IS NULL)
   LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION 'exclusion constraint % of table % uses an operator that no gist or btree operator class of its type has, which branches do not support',
      quote_ident(v_index_name), tbl USING ERRCODE = 'RB400';
  END IF;
  SELECT n.nspname, c.relname, n.oid INTO v_nsp, v_name, v_nsp_oid
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.oid = tbl;
  v_user := format('%I.%I', v_nsp, v_name);
  v_index_kept := rowbranch.rebuilt_index_settings(tbl);
  SELECT coalesce(array_agg(ARRAY[c.contype::text, CASE WHEN c.contype = 'p' THEN '' ELSE ic.relname::text END, c.conname::text, d.description]
                            ORDER BY c.conname), '{}')
    INTO v_constraint_kept
    FROM pg_constraint c
    JOIN pg_class ic ON ic.oid = c.conindid
    JOIN pg_description d ON d.classoid = 'pg_constraint'::regclass AND d.objoid = c.oid AND d.objsubid = 0
   WHERE c.conrelid = tbl AND c.contype IN ('p', 'u', 'x');
  v_views := rowbranch.dependent_views(tbl);
  PERFORM rowbranch.take_foreign_keys(tbl);
  v_triggers := rowbranch.take_triggers(tbl);
  v_owned := rowbranch.release_sequences(tbl);

  EXECUTE format('ALTER TABLE %s ADD COLUMN rb_branch int NOT NULL DEFAULT 1, ADD COLUMN rb_seq bigint NOT NULL DEFAULT 0, '
                 'ADD COLUMN rb_dead boolean NOT NULL DEFAULT false', tbl);
  EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I, ADD CONSTRAINT %I PRIMARY KEY (rb_branch, %s)', tbl, v_conname, v_conname,
                 array_to_string(v_pk, ', '));
  FOR v_index_name, v_kind IN
    SELECT c.relname, c.relkind
      FROM pg_class c
     WHERE c.oid IN (SELECT i.indexrelid FROM pg_index i WHERE i.indrelid = tbl
                     UNION ALL
                     SELECT d.objid FROM pg_depend d
                      WHERE d.classid = 'pg_class'::regclass AND d.refclassid = 'pg_class'::regclass AND d.refobjid = tbl
                        AND d.refobjsubid <> 0 AND d.deptype IN ('a', 'i'))
       AND c.relkind IN ('i', 'S')
       AND EXISTS (SELECT 1 FROM pg_class o WHERE o.relname = c.relname AND o.relnamespace = 'rowbranch'::regnamespace)
     ORDER BY c.relname
  LOOP
    v_storage := rowbranch.free_name(v_index_name, v_nsp_oid);
    EXECUTE format('ALTER %s %I.%I RENAME TO %I', CASE WHEN v_kind = 'i' THEN 'INDEX' ELSE 'SEQUENCE' END, v_nsp, v_index_name, v_storage);
    v_users := v_users || v_index_name;
    v_storages := v_storages || v_storage;
  END LOOP;
  EXECUTE format('ALTER TABLE %s SET SCHEMA rowbranch', tbl);
  EXECUTE format('ALTER TABLE rowbranch.%I RENAME TO %I', v_name, 'data_' || v_oid);
  PERFORM rowbranch.place_sequence(i.seq, v_nsp_oid, coalesce(v_users[array_position(v_storages, i.seq_name)], i.seq_name))
     FROM rowbranch.identity_sequences(v_oid) i;
  SELECT coalesce(array_agg(a.attname::text ORDER BY a.attnum), '{}') INTO v_always
    FROM pg_attribute a WHERE a.attrelid = v_oid AND a.attidentity = 'a' AND NOT a.attisdropped;
  FOR v_identity IN SELECT unnest(v_always) LOOP
    EXECUTE format('ALTER TABLE %s ALTER COLUMN %I SET GENERATED BY DEFAULT', v_data, v_identity);
  END LOOP;
  IF NOT EXISTS (SELECT 1 FROM pg_class c, unnest(c.reloptions) o WHERE c.oid = v_oid AND o LIKE 'fillfactor=%') THEN
    EXECUTE format('ALTER TABLE %s SET (fillfactor = 50)', v_data);
  END IF;
  EXECUTE format('CREATE TABLE %s (LIKE %s INCLUDING GENERATED, rb_until bigint NOT NULL, PRIMARY KEY (rb_branch, %s, rb_until))', v_base, v_data,
                 array_to_string(v_pk, ', '));
  FOR v_stored_column IN SELECT a.attname FROM pg_attribute a
                          WHERE a.attrelid = v_base::regclass AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated = 's' LOOP
    EXECUTE format('ALTER TABLE %s ALTER COLUMN %I DROP EXPRESSION', v_base, v_stored_column);
  END LOOP;
  EXECUTE format('ALTER TABLE %s OWNER TO %s', v_base, (SELECT c.relowner FROM pg_class c WHERE c.oid = v_oid)::regrole);
  EXECUTE (SELECT format('ALTER TABLE %s %s', v_base, string_agg(format('ALTER COLUMN %I SET STATISTICS 0', a.attname), ', '))
             FROM pg_attribute a
            WHERE a.attrelid = v_base::regclass AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated <> 'v'
              AND a.attname NOT IN ('rb_branch', 'rb_seq', 'rb_dead', 'rb_until'));
  FOR v_spec IN SELECT rowbranch.index_body(i.indexrelid) FROM pg_index i
                 WHERE i.indrelid = v_oid AND NOT i.indisunique
                   AND NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conindid = i.indexrelid AND c.contype = 'x') LOOP
    EXECUTE format('CREATE INDEX ON %s %s', v_base, v_spec);
  END LOOP;
  FOR v_index_name, v_is_constraint, v_deferral, v_nnd, v_spec, v_pred, v_include IN
    SELECT ic.relname, EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conindid = i.indexrelid AND c.contype = 'u'),
           coalesce((SELECT CASE WHEN c.condeferred THEN 'd' ELSE 'i' END FROM pg_constraint c
                      WHERE c.conindid = i.indexrelid AND c.contype = 'u' AND c.condeferrable), 'n'),
           i.indnullsnotdistinct,
           string_agg(format('%s%s %I.%I%s', CASE WHEN k.attnum = 0 THEN format('(%s)', t.labels[k.ord]) ELSE quote_ident(a.attname) END,
                             ' COLLATE ' || nullif(k.coll, 0)::regcollation::text, ocn.nspname, oc.opcname,
                             CASE k.flags & 3 WHEN 1 THEN ' DESC NULLS LAST' WHEN 2 THEN ' NULLS FIRST' WHEN 3 THEN ' DESC' ELSE '' END),
                      ', ' ORDER BY k.ord),
           t.pred,
           (SELECT ' INCLUDE (' || string_agg(quote_ident(x.attname), ', ' ORDER BY y.ord) || ')'
              FROM unnest(i.indkey::int2[]) WITH ORDINALITY y(attnum, ord)
              JOIN pg_attribute x ON x.attrelid = i.indrelid AND x.attnum = y.attnum
             WHERE y.ord > i.indnkeyatts)
      FROM pg_index i
      JOIN pg_class ic ON ic.oid = i.indexrelid
      CROSS JOIN LATERAL rowbranch.index_terms(i.indexrelid, NULL) t
      CROSS JOIN LATERAL unnest(i.indkey::int2[], i.indclass::oid[], i.indcollation::oid[], i.indoption::int2[])
                         WITH ORDINALITY k(attnum, opclass, coll, flags, ord)
      LEFT JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
      JOIN pg_opclass oc ON oc.oid = k.opclass
      JOIN pg_namespace ocn ON ocn.oid = oc.opcnamespace
     WHERE i.indrelid = tbl AND i.indisunique AND NOT i.indisprimary AND k.ord <= i.indnkeyatts
     GROUP BY i.indexrelid, ic.relname, t.pred
     ORDER BY ic.relname
  LOOP
    IF v_is_constraint THEN
      v_constraints := v_constraints || v_index_name;
      EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', v_data, v_index_name);
    ELSE
      EXECUTE format('DROP INDEX rowbranch.%I', v_index_name);
    END IF;
    IF v_deferral <> 'n' THEN
      v_deferred := v_deferred || v_index_name;
      v_deferrals := v_deferrals || v_deferral;
    END IF;
    EXECUTE format('CREATE %sINDEX %I ON %s (rb_branch, %s)%s%s WHERE NOT rb_dead%s', CASE WHEN v_deferral = 'n' THEN 'UNIQUE ' ELSE '' END,
                   v_index_name, v_data, v_spec, v_include, CASE WHEN v_nnd THEN ' NULLS NOT DISTINCT' ELSE '' END, ' AND ' || v_pred);
  END LOOP;
  SELECT array_agg(ARRAY[c.conname::text, rowbranch.exclusion_spec(c.oid, true), am.amname::text, rowbranch.named_class(i.indclass[0])]
                   ORDER BY c.conname)
    INTO v_exclusions
    FROM pg_constraint c JOIN pg_index i ON i.indexrelid = c.conindid JOIN pg_class ic ON ic.oid = c.conindid JOIN pg_am am ON am.oid = ic.relam
   WHERE c.conrelid = v_oid AND c.contype = 'x';
  IF v_exclusions IS NOT NULL THEN
    FOREACH v_parts SLICE 1 IN ARRAY v_exclusions LOOP
      EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', v_data, v_parts[1]);
      EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I %s', v_data, v_parts[1], v_parts[2]);
      IF v_parts[3] IN ('hash', 'spgist') THEN
        SELECT v_substituted || ic.relname, v_methods || v_parts[3]::name, v_opclasses || CASE WHEN v_parts[3] = 'spgist' THEN v_parts[4] END
          INTO v_substituted, v_methods, v_opclasses
          FROM pg_constraint c JOIN pg_class ic ON ic.oid = c.conindid
         WHERE c.conrelid = v_oid AND c.contype = 'x' AND c.conname = v_parts[1]::name;
      END IF;
    END LOOP;
  END IF;
  FOR v_storage IN SELECT c.relname FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid WHERE i.indrelid = v_oid ORDER BY c.relname LOOP
    PERFORM rowbranch.name_index(v_storage, coalesce(v_users[array_position(v_storages, v_storage)], v_storage),
                                 v_storage = ANY (v_constraints), coalesce(v_deferrals[array_position(v_deferred, v_storage)], 'n'),
                                 v_methods[array_position(v_substituted, v_storage)], v_opclasses[array_position(v_substituted, v_storage)]);
  END LOOP;
  PERFORM rowbranch.keep_rebuilt_settings(v_oid, v_index_kept, v_constraint_kept, v_users, v_storages);
  PERFORM rowbranch.build(tbl, v_user, v_always, NULL, v_triggers);
  PERFORM rowbranch.swap_row_types(tbl, v_user::regclass);
  FOR v_spec IN
    SELECT s.stmt
      FROM pg_description d
      LEFT JOIN pg_attribute a ON a.attrelid = v_oid AND a.attnum = d.objsubid
      CROSS JOIN LATERAL (VALUES (1, format('COMMENT ON %s IS %L', CASE WHEN d.objsubid = 0 THEN 'VIEW ' || v_user
                                                                       ELSE format('COLUMN %s.%I', v_user, a.attname) END, d.description)),
                                 (2, format('COMMENT ON %s IS NULL', CASE WHEN d.objsubid = 0 THEN 'TABLE ' || v_data
                                                                         ELSE format('COLUMN %s.%I', v_data, a.attname) END))) s(ord, stmt)
     WHERE d.classoid = 'pg_class'::regclass AND d.objoid = v_oid
     ORDER BY d.objsubid, s.ord
  LOOP
    EXECUTE v_spec;
  END LOOP;
  PERFORM rowbranch.move_privileges(v_data::regclass, v_user::regclass);
  PERFORM rowbranch.own_sequences(v_owned, v_user::regclass);
  PERFORM rowbranch.follow_views(v_user::regclass, v_views);
  PERFORM rowbranch.follow_foreign_keys(v_oid::regclass);
  PERFORM set_config('search_path', v_caller_path, true);
END $$;
REVOKE EXECUTE ON FUNCTION rowbranch.enable_body(regclass) FROM PUBLIC;
CREATE FUNCTION rowbranch.enable(tbl regclass) RETURNS void LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_enable';
CREATE FUNCTION rowbranch.row_type_holder(v_type oid) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  WITH RECURSIVE holders(typ) AS (
    SELECT v_type
    UNION
    SELECT CASE WHEN d.classid = 'pg_type'::regclass THEN d.objid ELSE r.reltype END
      FROM holders h
      JOIN pg_depend d ON d.refclassid = 'pg_type'::regclass AND d.refobjid = h.typ
      LEFT JOIN pg_class r ON d.classid = 'pg_class'::regclass AND r.oid = d.objid AND d.objsubid > 0 AND r.relkind NOT IN ('r', 'm', 'p')
     WHERE d.classid = 'pg_type'::regclass OR r.reltype <> 0
  )
  SELECT format('%s.%I', r.oid::regclass, a.attname)
    FROM holders h
    JOIN pg_depend d ON d.refclassid = 'pg_type'::regclass AND d.refobjid = h.typ AND d.classid = 'pg_class'::regclass AND d.objsubid > 0
    JOIN pg_class r ON r.oid = d.objid AND r.relkind IN ('r', 'm', 'p')
    JOIN pg_attribute a ON a.attrelid = r.oid AND a.attnum = d.objsubid AND NOT a.attisdropped
   ORDER BY 1
   LIMIT 1
$$;
CREATE FUNCTION rowbranch.swap_row_types(v_first regclass, v_second regclass) RETURNS void
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_swap_row_types';
REVOKE EXECUTE ON FUNCTION rowbranch.swap_row_types(regclass, regclass) FROM PUBLIC;
CREATE FUNCTION rowbranch.row_allowed(allowed boolean, tbl regclass, is_using boolean) RETURNS boolean LANGUAGE c VOLATILE COST 100000 AS 'MODULE_PATHNAME', 'rowbranch_row_allowed';
CREATE FUNCTION rowbranch.row_checked(given record) RETURNS boolean LANGUAGE c VOLATILE STRICT AS 'MODULE_PATHNAME', 'rowbranch_row_checked';
CREATE FUNCTION rowbranch.before_insert(given anyelement) RETURNS anyelement LANGUAGE c VOLATILE STRICT AS 'MODULE_PATHNAME', 'rowbranch_before_insert';
CREATE FUNCTION rowbranch.met_once(applies boolean, v_index oid, v_key record, v_order bigint, v_triggered boolean) RETURNS boolean
  LANGUAGE c VOLATILE AS 'MODULE_PATHNAME', 'rowbranch_met_once';

CREATE FUNCTION rowbranch.check_definition(v_constraint oid) RETURNS text
  LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_check_definition';

CREATE FUNCTION rowbranch.disable_body(tbl regclass) RETURNS void LANGUAGE plpgsql
SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  e rowbranch.enabled;
  v_suffix text;
  v_nsp text;
  v_name text;
  v_nsp_oid oid;
  v_table regclass;
  v_user text;
  v_owner oid;
  v_views text[];
  v_view text[];
  v_always text[];
  v_column text;
  v_pk_storage name;
  v_pk_user name;
  v_uniques text[];
  v_exclusions text[];
  v_checks text[];
  v_renames text[];
  v_index text[];
  v_parts text[];
  v_identities text[];
  v_comments text[];
  v_index_kept text[];
  v_constraint_comments text[];
  v_grants text[];
  v_defaults text[];
  v_view_acl boolean;
  v_trigger name;
  v_fires text;
  v_spec text;
  v_state text;
  v_message text;
  v_key rowbranch.foreign_keys;
  v_given_back rowbranch.foreign_keys[];
BEGIN
  LOCK TABLE rowbranch.branch_names IN SHARE MODE;
  IF (SELECT count(*) FROM rowbranch.branch_names) > 1 THEN
    RAISE EXCEPTION 'disable() needs main to be the only branch' USING ERRCODE = 'RB400';
  END IF;
  SELECT * INTO e FROM rowbranch.enabled x WHERE x.user_rel = tbl;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'table % is not enabled', tbl USING ERRCODE = 'RB400';
  END IF;
  SELECT coalesce(array_agg(k ORDER BY k.name), '{}') INTO v_given_back
    FROM rowbranch.foreign_keys k WHERE k.child = e.data_rel AND k.disable_restores;
  FOREACH v_key IN ARRAY v_given_back LOOP
    PERFORM rowbranch.unwatch_plain_parent(v_key);
  END LOOP;
  DELETE FROM rowbranch.foreign_keys k WHERE k.child = e.data_rel AND k.disable_restores;
  IF EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.child = e.data_rel OR k.parent = e.data_rel) THEN
    RAISE EXCEPTION 'table % has a foreign key to or from an enabled table, which disable() does not carry', tbl USING ERRCODE = 'RB400',
      DETAIL = 'Drop the foreign key first.';
  END IF;
  EXECUTE format('LOCK TABLE %s, %s, %s IN ACCESS EXCLUSIVE MODE', tbl, e.data_rel, e.base_rel);
  v_table := e.data_rel;
  v_suffix := substr((SELECT c.relname FROM pg_class c WHERE c.oid = v_table), 6);
  SELECT n.nspname, c.relname, n.oid, c.relowner, c.relacl IS NOT NULL INTO v_nsp, v_name, v_nsp_oid, v_owner, v_view_acl
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.oid = tbl;
  v_user := format('%I.%I', v_nsp, v_name);
  v_views := rowbranch.view_definitions(tbl);
  SELECT coalesce(array_agg(u.n ORDER BY u.o) FILTER (WHERE u.o > 1 AND u.n <> ''), '{}') INTO v_always
    FROM pg_trigger t CROSS JOIN LATERAL unnest(string_to_array(encode(t.tgargs, 'escape'), '\000')) WITH ORDINALITY u(n, o)
   WHERE t.tgrelid = tbl AND t.tgname = 'rowbranch_generate';
  SELECT coalesce(array_agg(format('COMMENT ON %s IS %L', CASE WHEN d.objsubid = 0 THEN 'TABLE ' || v_user
                                                              ELSE format('COLUMN %s.%I', v_user, a.attname) END, d.description)
                            ORDER BY d.objsubid), '{}')
    INTO v_comments
    FROM pg_description d LEFT JOIN pg_attribute a ON a.attrelid = d.objoid AND a.attnum = d.objsubid
   WHERE d.classoid = 'pg_class'::regclass AND d.objoid = tbl;
  SELECT coalesce(array_agg(format('GRANT %s%s ON %s TO %s%s', a.privilege_type, ' (' || s.col || ')', v_user, rowbranch.grantee_sql(a.grantee),
                                   CASE WHEN a.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END) ORDER BY s.col NULLS FIRST), '{}')
    INTO v_grants
    FROM (SELECT NULL::text AS col, c.relacl AS acl FROM pg_class c WHERE c.oid = tbl
          UNION ALL
          SELECT quote_ident(t.attname), t.attacl FROM pg_attribute t WHERE t.attrelid = tbl AND t.attnum > 0 AND NOT t.attisdropped) s
    CROSS JOIN LATERAL aclexplode(s.acl) a;
  SELECT coalesce(array_agg(format('ALTER TABLE %s ALTER COLUMN %I %s', v_user, v.attname,
                                   coalesce('SET DEFAULT ' || pg_get_expr(ad.adbin, ad.adrelid), 'DROP DEFAULT')) ORDER BY v.attnum), '{}')
    INTO v_defaults
    FROM pg_attribute v
    JOIN pg_attribute a ON a.attrelid = v_table AND a.attname = v.attname AND a.attnum > 0 AND NOT a.attisdropped
    LEFT JOIN pg_attrdef ad ON ad.adrelid = v.attrelid AND ad.adnum = v.attnum
    LEFT JOIN pg_attrdef td ON td.adrelid = a.attrelid AND td.adnum = a.attnum
   WHERE v.attrelid = tbl AND v.attnum > 0 AND NOT v.attisdropped AND a.attidentity = '' AND a.attgenerated = ''
     AND pg_get_expr(ad.adbin, ad.adrelid) IS DISTINCT FROM pg_get_expr(td.adbin, td.adrelid);
  SELECT c.conname, rowbranch.user_index_name(c.conindid) INTO v_pk_storage, v_pk_user
    FROM pg_constraint c WHERE c.conrelid = v_table AND c.contype = 'p';
  SELECT array_agg(ARRAY[ic.relname::text, coalesce(m.user_name, ic.relname)::text, coalesce(m.is_constraint, false)::text,
                         CASE WHEN right(s.def, length(s.cut)) = s.cut THEN left(s.def, length(s.def) - length(s.cut)) END,
                         coalesce(m.deferral, 'n')::text, (rowbranch.index_terms(i.indexrelid, NULL)).pred, s.def] ORDER BY ic.relname)
    INTO v_uniques
    FROM pg_index i
    JOIN pg_class ic ON ic.oid = i.indexrelid
    CROSS JOIN LATERAL (SELECT pg_get_indexdef(i.indexrelid) AS def, ' WHERE ' || pg_get_expr(i.indpred, i.indrelid) AS cut) s
    LEFT JOIN rowbranch.index_names m ON m.storage_name = ic.relname
   WHERE i.indrelid = v_table AND (i.indisunique OR coalesce(m.deferral, 'n') <> 'n') AND NOT i.indisprimary;
  SELECT array_agg(ARRAY[ic.relname::text, m.user_name::text] ORDER BY ic.relname) INTO v_renames
    FROM pg_index i
    JOIN pg_class ic ON ic.oid = i.indexrelid
    JOIN rowbranch.index_names m ON m.storage_name = ic.relname
   WHERE i.indrelid = v_table AND NOT i.indisunique AND m.deferral = 'n' AND m.user_name <> ic.relname
     AND NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conindid = i.indexrelid AND c.contype = 'x');
  SELECT array_agg(ARRAY[c.conname::text, rowbranch.user_index_name(c.conindid)::text, rowbranch.exclusion_spec(c.oid, false)]
                   ORDER BY c.conname)
    INTO v_exclusions
    FROM pg_constraint c WHERE c.conrelid = v_table AND c.contype = 'x';
  SELECT coalesce(array_agg(s.statement ORDER BY s.statement), '{}') INTO v_index_kept
    FROM pg_index i
    JOIN pg_class ic ON ic.oid = i.indexrelid
    LEFT JOIN pg_attribute b ON b.attrelid = v_table AND b.attname = 'rb_branch' AND b.attnum = i.indkey[0]
    CROSS JOIN LATERAL (SELECT format('%I.%I', v_nsp, rowbranch.user_index_name(i.indexrelid)) AS name) n
    CROSS JOIN LATERAL (
      SELECT format('COMMENT ON INDEX %s IS %L', n.name, d.description) AS statement
        FROM pg_description d WHERE d.classoid = 'pg_class'::regclass AND d.objoid = i.indexrelid AND d.objsubid = 0
      UNION ALL
      SELECT format('ALTER INDEX %s SET (%s)', n.name, string_agg(format('%I = %L', o.option_name, o.option_value), ', '))
        FROM pg_options_to_table(ic.reloptions) o
       WHERE o.option_name = 'fillfactor'
          OR NOT EXISTS (SELECT 1 FROM rowbranch.index_names m WHERE m.storage_name = ic.relname AND m.method IS NOT NULL)
      HAVING count(*) > 0
      UNION ALL
      SELECT format('ALTER INDEX %s SET TABLESPACE %I', n.name, t.spcname) FROM pg_tablespace t WHERE t.oid = ic.reltablespace
      UNION ALL
      SELECT format('ALTER INDEX %s ALTER COLUMN %s SET STATISTICS %s', n.name, a.attnum - 1, a.attstattarget)
        FROM pg_attribute a WHERE a.attrelid = i.indexrelid AND a.attnum > 1 AND a.attstattarget IS NOT NULL) s
   WHERE i.indrelid = v_table
     AND (b.attnum IS NOT NULL OR EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conindid = i.indexrelid AND c.contype = 'x'));
  SELECT array_agg(ARRAY[c.conname::text, rowbranch.check_definition(c.oid)] ORDER BY c.conname)
    INTO v_checks
    FROM pg_constraint c JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attname = 'rb_dead'
   WHERE c.conrelid = v_table AND c.contype = 'c' AND a.attnum = ANY (c.conkey);
  SELECT coalesce(array_agg(format('COMMENT ON CONSTRAINT %I ON %s IS %L', s.name, v_user, s.comment) ORDER BY s.name), '{}')
    INTO v_constraint_comments
    FROM (SELECT m.user_name AS name, m.comment
            FROM pg_index i
            JOIN pg_class ic ON ic.oid = i.indexrelid
            JOIN rowbranch.index_names m ON m.storage_name = ic.relname
           WHERE i.indrelid = v_table AND m.comment IS NOT NULL AND (m.is_constraint OR i.indisprimary)
          UNION ALL
          SELECT CASE WHEN c.contype = 'x' THEN rowbranch.user_index_name(c.conindid) ELSE c.conname END, d.description
            FROM pg_constraint c
            JOIN pg_description d ON d.classoid = 'pg_constraint'::regclass AND d.objoid = c.oid AND d.objsubid = 0
            LEFT JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attname = 'rb_dead'
           WHERE c.conrelid = v_table AND (c.contype = 'x' OR (c.contype = 'c' AND a.attnum = ANY (c.conkey)))) s;

  PERFORM rowbranch.swap_row_types(v_table, tbl);
  EXECUTE format('DELETE FROM %s d WHERE d.rb_branch <> $1 OR d.rb_dead', v_table)
    USING (SELECT n.layer FROM rowbranch.branch_names n WHERE n.name = 'main');
  FOR v_trigger IN
    SELECT t.tgname FROM pg_trigger t JOIN pg_proc p ON p.oid = t.tgfoid
     WHERE t.tgrelid = v_table AND NOT t.tgisinternal AND t.tgname LIKE 'rowbranch\_%' AND p.pronamespace = 'rowbranch'::regnamespace
     ORDER BY t.tgname
  LOOP
    EXECUTE format('DROP TRIGGER %I ON %s', v_trigger, v_table);
  END LOOP;
  DELETE FROM rowbranch.enabled x WHERE x.data_rel = v_table;

  SELECT array_agg(ARRAY[i.seq::text, i.seq_name::text]) INTO v_identities FROM rowbranch.identity_sequences(v_table) i;
  PERFORM rowbranch.place_sequence(i.seq, 'rowbranch'::regnamespace, ('rowbranch_moving_' || i.seq)::name)
     FROM rowbranch.identity_sequences(v_table) i;
  EXECUTE format('ALTER TABLE %s SET SCHEMA %I', v_table, v_nsp);
  IF v_identities IS NOT NULL THEN
    FOREACH v_parts SLICE 1 IN ARRAY v_identities LOOP
      PERFORM rowbranch.place_sequence(v_parts[1]::oid, v_nsp_oid, v_parts[2]::name);
    END LOOP;
  END IF;
  EXECUTE format('ALTER VIEW %s RENAME TO %I', tbl, rowbranch.free_name(('disabled_' || v_suffix)::name, v_nsp_oid));
  EXECUTE format('ALTER TABLE %s RENAME TO %I', v_table, v_name);
  PERFORM rowbranch.own_sequences(rowbranch.owned_sequences(tbl), v_table);
  IF v_views IS NOT NULL THEN
    FOREACH v_view SLICE 1 IN ARRAY v_views LOOP
      BEGIN
        EXECUTE v_view[2];
      EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_message = MESSAGE_TEXT;
        RAISE EXCEPTION 'view % cannot be made to read table % again', v_view[1], v_user USING ERRCODE = 'RB400',
          DETAIL = format('%s: %s', v_state, v_message);
      END;
    END LOOP;
  END IF;
  EXECUTE format('DROP VIEW %s', tbl);
  FOR v_spec IN
    SELECT format('DROP FUNCTION %s', p.oid::regprocedure)
      FROM unnest(ARRAY['apply_', 'book_', 'checks_', 'fkeys_', 'holds_', 'removed_']) f(prefix)
      JOIN pg_proc p ON p.pronamespace = 'rowbranch'::regnamespace AND p.proname = f.prefix || v_suffix
  LOOP
    EXECUTE v_spec;
  END LOOP;
  EXECUTE format('DROP TABLE %s', e.base_rel);

  EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', v_table, v_pk_storage);
  IF v_uniques IS NOT NULL THEN
    FOREACH v_index SLICE 1 IN ARRAY v_uniques LOOP
      EXECUTE format('DROP INDEX %I.%I', v_nsp, v_index[1]);
    END LOOP;
  END IF;
  IF v_exclusions IS NOT NULL THEN
    FOREACH v_index SLICE 1 IN ARRAY v_exclusions LOOP
      EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', v_table, v_index[1]);
    END LOOP;
  END IF;
  EXECUTE format('ALTER TABLE %s DROP COLUMN rb_branch, DROP COLUMN rb_seq, DROP COLUMN rb_dead', v_table);
  IF v_checks IS NOT NULL THEN
    FOREACH v_index SLICE 1 IN ARRAY v_checks LOOP
      EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I %s', v_table, v_index[1], v_index[2]);
    END LOOP;
  END IF;
  IF v_renames IS NOT NULL THEN
    FOREACH v_index SLICE 1 IN ARRAY v_renames LOOP
      EXECUTE format('ALTER INDEX %I.%I RENAME TO %I', v_nsp, v_index[1], v_index[2]);
    END LOOP;
  END IF;
  EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I PRIMARY KEY (%s)', v_table, v_pk_user, array_to_string(e.pkcols, ', '));
  IF v_uniques IS NOT NULL THEN
    FOREACH v_index SLICE 1 IN ARRAY v_uniques LOOP
      v_spec := substr(v_index[4], length(format('CREATE %sINDEX %I ON rowbranch.%I USING ', CASE WHEN v_index[5] = 'n' THEN 'UNIQUE ' ELSE '' END,
                                                 v_index[1], 'data_' || v_suffix)) + 1);
      v_parts := regexp_match(v_spec, '^(\w+) \(rb_branch, (.*)$');
      IF v_parts IS NULL THEN
        RAISE EXCEPTION 'unique index % of table % has a shape disable() does not know: %', v_index[2], v_user, v_index[7];
      END IF;
      EXECUTE format('CREATE UNIQUE INDEX %I ON %s USING %s (%s%s', v_index[2], v_table, v_parts[1], v_parts[2], ' WHERE ' || v_index[6]);
      IF v_index[3]::boolean THEN
        EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I UNIQUE USING INDEX %I%s', v_table, v_index[2], v_index[2],
                       CASE v_index[5] WHEN 'd' THEN ' DEFERRABLE INITIALLY DEFERRED' WHEN 'i' THEN ' DEFERRABLE' ELSE '' END);
      END IF;
    END LOOP;
  END IF;
  IF v_exclusions IS NOT NULL THEN
    FOREACH v_index SLICE 1 IN ARRAY v_exclusions LOOP
      EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I %s', v_table, v_index[2], v_index[3]);
    END LOOP;
  END IF;
  FOREACH v_spec IN ARRAY v_index_kept LOOP
    EXECUTE v_spec;
  END LOOP;
  FOREACH v_spec IN ARRAY v_constraint_comments LOOP
    EXECUTE v_spec;
  END LOOP;
  PERFORM rowbranch.forget_index_names();
  FOREACH v_column IN ARRAY v_always LOOP
    EXECUTE format('ALTER TABLE %s ALTER COLUMN %I SET GENERATED ALWAYS', v_table, v_column);
  END LOOP;
  IF EXISTS (SELECT 1 FROM pg_class c, unnest(c.reloptions) o WHERE c.oid = v_table AND o = 'fillfactor=50') THEN
    EXECUTE format('ALTER TABLE %s RESET (fillfactor)', v_table);
  END IF;
  FOR v_trigger, v_fires IN SELECT substr(u.t, 2), left(u.t, 1) FROM unnest(e.triggers) u(t) WHERE left(u.t, 1) <> 'D' LOOP
    EXECUTE format('ALTER TABLE %s ENABLE %s TRIGGER %I', v_table, CASE v_fires WHEN 'A' THEN 'ALWAYS' WHEN 'R' THEN 'REPLICA' ELSE '' END,
                   v_trigger);
  END LOOP;
  FOREACH v_key IN ARRAY v_given_back LOOP
    EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I FOREIGN KEY (%s) REFERENCES %s (%s) ON UPDATE %s ON DELETE %s%s', v_table, v_key.name,
                   array_to_string(v_key.child_cols, ', '), v_key.parent, array_to_string(v_key.parent_cols, ', '),
                   CASE v_key.on_update WHEN 'r' THEN 'RESTRICT' ELSE 'NO ACTION' END,
                   CASE v_key.on_delete WHEN 'r' THEN 'RESTRICT' ELSE 'NO ACTION' END, CASE WHEN v_key.validated THEN '' ELSE ' NOT VALID' END);
    IF v_key.comment IS NOT NULL THEN
      EXECUTE format('COMMENT ON CONSTRAINT %I ON %s IS %L', v_key.name, v_table, v_key.comment);
    END IF;
    FOR v_trigger IN SELECT t.tgname FROM pg_trigger t JOIN pg_constraint c ON c.oid = t.tgconstraint
                      WHERE NOT v_key.child_on AND t.tgrelid = v_table AND c.conrelid = v_table AND c.contype = 'f' AND c.conname = v_key.name
                      ORDER BY t.tgname LOOP
      EXECUTE format('ALTER TABLE %s DISABLE TRIGGER %I', v_table, v_trigger);
    END LOOP;
  END LOOP;

  FOREACH v_spec IN ARRAY v_defaults LOOP
    EXECUTE v_spec;
  END LOOP;
  FOREACH v_spec IN ARRAY v_comments LOOP
    EXECUTE v_spec;
  END LOOP;
  FOR v_spec IN
    SELECT DISTINCT format('REVOKE ALL ON %s FROM %s CASCADE', v_user, g.grantee)
      FROM (SELECT rowbranch.grantee_sql(a.grantee)
              FROM (SELECT c.relacl AS acl FROM pg_class c WHERE c.oid = v_table
                    UNION ALL
                    SELECT t.attacl FROM pg_attribute t WHERE t.attrelid = v_table AND t.attnum > 0) s
              CROSS JOIN LATERAL aclexplode(s.acl) a
            UNION ALL
            SELECT v_owner::regrole::text WHERE v_view_acl) g(grantee)
  LOOP
    EXECUTE v_spec;
  END LOOP;
  IF NOT v_view_acl THEN
    UPDATE pg_class c SET relacl = NULL WHERE c.oid = v_table AND c.relacl IS NOT NULL;
  END IF;
  FOREACH v_spec IN ARRAY v_grants LOOP
    EXECUTE v_spec;
  END LOOP;
END $$;
REVOKE EXECUTE ON FUNCTION rowbranch.disable_body(regclass) FROM PUBLIC;
CREATE FUNCTION rowbranch.disable(tbl regclass) RETURNS void LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_disable';

CREATE FUNCTION rowbranch.free_name(v_name name, v_schema oid) RETURNS name LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_try text := v_name;
  v_stem text;
  v_pass int := 0;
BEGIN
  WHILE EXISTS (SELECT 1 FROM pg_class c WHERE c.relname = v_try AND c.relnamespace IN ('rowbranch'::regnamespace::oid, v_schema)) LOOP
    v_pass := v_pass + 1;
    v_stem := v_name;
    WHILE octet_length(v_stem || v_pass) > 63 LOOP
      v_stem := left(v_stem, -1);
    END LOOP;
    v_try := v_stem || v_pass;
  END LOOP;
  RETURN v_try;
END $$;

CREATE FUNCTION rowbranch.forget_index_names() RETURNS void LANGUAGE sql
SET search_path = pg_catalog AS $$
  DELETE FROM rowbranch.index_names m
   WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.relname = m.storage_name AND c.relnamespace = 'rowbranch'::regnamespace AND c.relkind = 'i');
$$;

CREATE FUNCTION rowbranch.name_index(v_storage name, v_user name, v_constraint boolean, v_deferral "char" DEFAULT 'n',
                                     v_method name DEFAULT NULL, v_opclass text DEFAULT NULL) RETURNS void
LANGUAGE sql SET search_path = pg_catalog AS $$
  SELECT rowbranch.forget_index_names();
  WITH old AS (DELETE FROM rowbranch.index_names m WHERE m.storage_name = v_storage RETURNING m.comment, m.method, m.opclass)
  INSERT INTO rowbranch.index_names
  SELECT v_storage, v_user, v_constraint, v_deferral, (SELECT o.comment FROM old o), coalesce(v_method, (SELECT o.method FROM old o)),
         coalesce(v_opclass, (SELECT o.opclass FROM old o))
   WHERE v_storage <> v_user OR v_constraint OR (SELECT o.comment FROM old o) IS NOT NULL
      OR coalesce(v_method, (SELECT o.method FROM old o)) IS NOT NULL;
$$;

CREATE FUNCTION rowbranch.comment_index_constraint(v_storage name, v_user name, v_comment text) RETURNS void LANGUAGE sql
SET search_path = pg_catalog AS $$
  INSERT INTO rowbranch.index_names (storage_name, user_name, comment) VALUES (v_storage, v_user, v_comment)
  ON CONFLICT (storage_name) DO UPDATE SET comment = excluded.comment;
  DELETE FROM rowbranch.index_names m
   WHERE m.storage_name = v_storage AND m.storage_name = m.user_name AND NOT m.is_constraint AND m.deferral = 'n' AND m.comment IS NULL
     AND m.method IS NULL;
$$;

CREATE FUNCTION rowbranch.index_renamed(v_old name, v_storage name, v_user name) RETURNS void LANGUAGE sql
SET search_path = pg_catalog AS $$
  SELECT rowbranch.comment_index_constraint(v_storage, v_user, (SELECT m.comment FROM rowbranch.index_names m WHERE m.storage_name = v_old));
  SELECT rowbranch.name_index(v_storage, v_user,
                              coalesce((SELECT m.is_constraint FROM rowbranch.index_names m WHERE m.storage_name = v_old), false),
                              coalesce((SELECT m.deferral FROM rowbranch.index_names m WHERE m.storage_name = v_old), 'n'),
                              (SELECT m.method FROM rowbranch.index_names m WHERE m.storage_name = v_old),
                              (SELECT m.opclass FROM rowbranch.index_names m WHERE m.storage_name = v_old));
$$;

CREATE FUNCTION rowbranch.constraint_index(v_data oid, v_name name) RETURNS oid LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT (SELECT i.indexrelid
            FROM pg_index i
            JOIN pg_class ic ON ic.oid = i.indexrelid
            JOIN rowbranch.index_names m ON m.storage_name = ic.relname AND ic.relnamespace = 'rowbranch'::regnamespace
           WHERE i.indrelid = v_data AND m.is_constraint AND m.user_name = v_name)
$$;

CREATE FUNCTION rowbranch.user_index_name(v_index oid) RETURNS name LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT coalesce((SELECT m.user_name FROM rowbranch.index_names m WHERE m.storage_name = c.relname), c.relname)
    FROM pg_class c WHERE c.oid = v_index
$$;

CREATE FUNCTION rowbranch.constraint_arbiter(v_data oid, v_name name) RETURNS oid LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT coalesce((SELECT i.indexrelid FROM pg_index i
                    WHERE i.indrelid = v_data AND i.indisprimary AND rowbranch.user_index_name(i.indexrelid) = v_name),
                  rowbranch.constraint_index(v_data, v_name))
$$;

CREATE FUNCTION rowbranch.exclusion_named(v_data oid, v_name name) RETURNS oid LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT (SELECT c.oid FROM pg_constraint c
           WHERE c.conrelid = v_data AND c.contype = 'x' AND rowbranch.user_index_name(c.conindid) = v_name)
$$;

CREATE FUNCTION rowbranch.name_constraints(v_view regclass, v_data regclass) RETURNS void
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_name_constraints';
CREATE FUNCTION rowbranch.view_conflict(v_view text) RETURNS boolean
  LANGUAGE c VOLATILE AS 'MODULE_PATHNAME', 'rowbranch_view_conflict';

CREATE FUNCTION rowbranch.index_named(v_schema oid, v_name name) RETURNS oid LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT (SELECT ic.oid
            FROM rowbranch.enabled e
            JOIN pg_class v ON v.oid = e.user_rel
            JOIN pg_index i ON i.indrelid = e.data_rel
            JOIN pg_class ic ON ic.oid = i.indexrelid
            LEFT JOIN rowbranch.index_names m ON m.storage_name = ic.relname
           WHERE v.relnamespace = v_schema AND coalesce(m.user_name, ic.relname) = v_name
           ORDER BY ic.oid
           LIMIT 1)
$$;

CREATE FUNCTION rowbranch.take_triggers(tbl regclass) RETURNS text[] LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  t record;
  v_specs text[] := '{}';
BEGIN
  FOR t IN SELECT g.tgname, g.tgenabled
             FROM pg_trigger g
            WHERE g.tgrelid = tbl AND NOT g.tgisinternal AND g.tgenabled <> 'D' AND g.tgname NOT LIKE 'rowbranch\_%'
            ORDER BY g.tgname LOOP
    v_specs := v_specs || (t.tgenabled::text || t.tgname::text);
    EXECUTE format('ALTER TABLE %s DISABLE TRIGGER %I', tbl, t.tgname);
  END LOOP;
  RETURN v_specs;
END $$;

CREATE FUNCTION rowbranch.wire_triggers(v_user text, v_data text, v_triggers text[]) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_args text;
  v_trigger name;
  v_on text;
BEGIN
  SELECT string_agg(quote_literal(a.n), ', ' ORDER BY a.o) INTO v_args
    FROM (SELECT c.relname::text, 0::bigint FROM pg_class c WHERE c.oid = v_data::regclass
          UNION ALL
          SELECT u.t, u.o FROM unnest(v_triggers) WITH ORDINALITY u(t, o) WHERE left(u.t, 1) <> 'D') a(n, o)
  HAVING count(*) > 1;
  EXECUTE format('CREATE OR REPLACE TRIGGER rowbranch_begin BEFORE INSERT OR UPDATE OR DELETE ON %s FOR EACH STATEMENT '
                 'EXECUTE FUNCTION rowbranch.begin_writes(%s)', v_user, v_args);
  IF v_args IS NOT NULL THEN
    EXECUTE format('CREATE OR REPLACE TRIGGER rowbranch_before INSTEAD OF INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW '
                   'EXECUTE FUNCTION rowbranch.before_write()', v_user);
    EXECUTE format('CREATE OR REPLACE TRIGGER rowbranch_rows_before BEFORE INSERT OR UPDATE ON %s FOR EACH ROW '
                   'EXECUTE FUNCTION rowbranch.storage_rows(%s)', v_data, v_args);
    EXECUTE format('CREATE OR REPLACE TRIGGER rowbranch_rows_after AFTER INSERT OR UPDATE ON %s FOR EACH ROW '
                   'EXECUTE FUNCTION rowbranch.storage_rows(%s)', v_data, v_args);
    EXECUTE format('CREATE OR REPLACE TRIGGER rowbranch_rows_begin BEFORE INSERT ON %s FOR EACH STATEMENT '
                   'EXECUTE FUNCTION rowbranch.storage_rows(%s)', v_data, v_args);
    EXECUTE format('CREATE OR REPLACE TRIGGER rowbranch_rows_end AFTER INSERT ON %s FOR EACH STATEMENT '
                   'EXECUTE FUNCTION rowbranch.storage_rows(%s)', v_data, v_args);
  ELSE
    FOR v_trigger, v_on IN
      SELECT t.tgname, t.tgrelid::regclass::text FROM pg_trigger t
       WHERE (t.tgrelid = v_user::regclass AND t.tgname = 'rowbranch_before')
          OR (t.tgrelid = v_data::regclass
              AND t.tgname IN ('rowbranch_rows_before', 'rowbranch_rows_after', 'rowbranch_rows_begin', 'rowbranch_rows_end'))
    LOOP
      EXECUTE format('DROP TRIGGER %I ON %s', v_trigger, v_on);
    END LOOP;
  END IF;
  PERFORM rowbranch.fire_always(v_user::regclass);
  PERFORM rowbranch.fire_always(v_data::regclass);
END $$;

CREATE FUNCTION rowbranch.set_trigger(tbl regclass, v_name name, v_fires text) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_data regclass := (SELECT e.data_rel FROM rowbranch.enabled e WHERE e.user_rel = tbl);
BEGIN
  EXECUTE format('ALTER TABLE %s DISABLE TRIGGER %I', v_data, v_name);
  PERFORM rowbranch.record_trigger(tbl, v_name, v_fires);
  PERFORM rowbranch.sync_deferred_keys(v_data);
END $$;

CREATE FUNCTION rowbranch.drop_trigger(tbl regclass, v_name name) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_data regclass := (SELECT e.data_rel FROM rowbranch.enabled e WHERE e.user_rel = tbl);
BEGIN
  EXECUTE format('DROP TRIGGER %I ON %s', v_name, v_data);
  PERFORM rowbranch.record_trigger(tbl, v_name, NULL);
  PERFORM rowbranch.sync_deferred_keys(v_data);
END $$;

CREATE FUNCTION rowbranch.record_trigger(tbl regclass, v_name name, v_fires text) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_data regclass;
  v_triggers text[];
BEGIN
  UPDATE rowbranch.enabled e
     SET triggers = ARRAY(SELECT s.t
                            FROM (SELECT u.t FROM unnest(e.triggers) u(t) WHERE substr(u.t, 2) <> v_name::text
                                  UNION ALL
                                  SELECT v_fires || v_name WHERE v_fires IS NOT NULL) s(t)
                           ORDER BY substr(s.t, 2) COLLATE "C")
   WHERE e.user_rel = tbl
  RETURNING e.data_rel, e.triggers INTO v_data, v_triggers;
  PERFORM rowbranch.wire_triggers(tbl::text, v_data::text, v_triggers);
END $$;

CREATE FUNCTION rowbranch.forget_dropped_triggers(rel oid) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
BEGIN
  UPDATE rowbranch.enabled x
     SET triggers = ARRAY(SELECT u.t FROM unnest(x.triggers) WITH ORDINALITY u(t, o)
                           WHERE EXISTS (SELECT 1 FROM pg_trigger g WHERE g.tgrelid = x.data_rel AND g.tgname::text = substr(u.t, 2))
                           ORDER BY u.o)
   WHERE x.data_rel = rel
     AND EXISTS (SELECT 1 FROM pg_class d WHERE d.oid = x.data_rel) AND EXISTS (SELECT 1 FROM pg_class v WHERE v.oid = x.user_rel)
  RETURNING x.* INTO e;
  IF FOUND THEN
    PERFORM rowbranch.wire_triggers(e.user_rel::text, e.data_rel::text, e.triggers);
    PERFORM rowbranch.sync_deferred_keys(e.data_rel);
  END IF;
END $$;

CREATE FUNCTION rowbranch.set_user_triggers(tbl regclass, v_fires text) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_names text[];
  v_name text;
  v_triggers text[];
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = tbl;
  SELECT coalesce(array_agg(t.tgname::text ORDER BY t.tgname), '{}') INTO v_names
    FROM pg_trigger t
   WHERE t.tgrelid = e.data_rel AND NOT t.tgisinternal AND t.tgname NOT LIKE 'rowbranch\_%';
  FOREACH v_name IN ARRAY v_names LOOP
    EXECUTE format('ALTER TABLE %s DISABLE TRIGGER %I', e.data_rel, v_name);
  END LOOP;
  UPDATE rowbranch.enabled x
     SET triggers = ARRAY(SELECT s.t
                            FROM (SELECT u.t FROM unnest(x.triggers) u(t) WHERE substr(u.t, 2) <> ALL (v_names)
                                  UNION ALL
                                  SELECT v_fires || n FROM unnest(v_names) n) s(t)
                           ORDER BY substr(s.t, 2) COLLATE "C")
   WHERE x.user_rel = tbl
  RETURNING x.triggers INTO v_triggers;
  PERFORM rowbranch.wire_triggers(tbl::text, e.data_rel::text, v_triggers);
END $$;

CREATE FUNCTION rowbranch.set_key_triggers(tbl regclass, v_on boolean) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_data regclass := (SELECT e.data_rel FROM rowbranch.enabled e WHERE e.user_rel = tbl);
  v_trigger name;
  v_children int;
  v_parents int;
BEGIN
  UPDATE rowbranch.foreign_keys k SET child_on = v_on WHERE k.child = v_data AND k.child_on <> v_on;
  GET DIAGNOSTICS v_children = ROW_COUNT;
  UPDATE rowbranch.foreign_keys k SET parent_on = v_on WHERE k.parent = v_data AND k.parent_on <> v_on;
  GET DIAGNOSTICS v_parents = ROW_COUNT;
  FOR v_trigger IN SELECT t.tgname FROM pg_trigger t JOIN pg_constraint c ON c.oid = t.tgconstraint
                    WHERE t.tgrelid = v_data AND t.tgisinternal AND c.contype = 'f' ORDER BY t.tgname LOOP
    EXECUTE format('ALTER TABLE %s %s TRIGGER %I', v_data, CASE WHEN v_on THEN 'ENABLE' ELSE 'DISABLE' END, v_trigger);
  END LOOP;
  IF v_children + v_parents > 0 THEN
    PERFORM rowbranch.build_foreign_keys(v_data);
  END IF;
END $$;

CREATE FUNCTION rowbranch.key_with_system_triggers(tbl regclass) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT coalesce((SELECT k.name::text FROM rowbranch.enabled e JOIN rowbranch.foreign_keys k ON k.child = e.data_rel OR k.parent = e.data_rel
                    WHERE e.user_rel = tbl ORDER BY k.name LIMIT 1),
                  (SELECT c.conname::text FROM rowbranch.enabled e JOIN pg_constraint c ON c.conrelid = e.data_rel
                    WHERE e.user_rel = tbl AND c.contype = 'f' ORDER BY c.conname LIMIT 1))
$$;

CREATE FUNCTION rowbranch.rename_trigger(tbl regclass, v_name name, v_new name) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_data regclass;
  v_triggers text[];
BEGIN
  SELECT e.data_rel INTO STRICT v_data FROM rowbranch.enabled e WHERE e.user_rel = tbl;
  EXECUTE format('ALTER TRIGGER %I ON %s RENAME TO %I', v_name, v_data, v_new);
  UPDATE rowbranch.enabled e
     SET triggers = ARRAY(SELECT s.t
                            FROM (SELECT CASE WHEN substr(u.t, 2) = v_name::text THEN left(u.t, 1) || v_new::text ELSE u.t END
                                    FROM unnest(e.triggers) u(t)) s(t)
                           ORDER BY substr(s.t, 2) COLLATE "C")
   WHERE e.user_rel = tbl
  RETURNING e.triggers INTO v_triggers;
  PERFORM rowbranch.wire_triggers(tbl::text, v_data::text, v_triggers);
END $$;
REVOKE EXECUTE ON FUNCTION rowbranch.set_user_triggers(regclass, text), rowbranch.set_key_triggers(regclass, boolean),
  rowbranch.rename_trigger(regclass, name, name), rowbranch.forget_dropped_triggers(oid) FROM PUBLIC;

CREATE FUNCTION rowbranch.with_quoted_body(v_statement text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT pg_catalog.left(v_statement, t.first - 1)
         || pg_catalog.quote_literal(pg_catalog.substr(v_statement, t.first + 3, pg_catalog.length(v_statement) - t.last - t.first - 4))
    FROM (SELECT pg_catalog.strpos(v_statement, '$b$'), pg_catalog.strpos(pg_catalog.reverse(v_statement), '$b$')) t(first, last)
$$;

CREATE FUNCTION rowbranch.build(tbl regclass, v_user text, v_always text[], v_old_cols text[], v_triggers text[] DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_suffix text := substr((SELECT c.relname FROM pg_class c WHERE c.oid = tbl), 6);
  v_pk text[];
  v_cols text[];
  v_stored text[];
  v_data text := format('rowbranch.%I', 'data_' || v_suffix);
  v_base text := format('rowbranch.%I', 'base_' || v_suffix);
  v_versions text;
  v_saved text;
  v_apply text := format('rowbranch.%I', 'apply_' || v_suffix);
  v_types text[];
  v_kidx int[];
  v_all int[];
  v_written int[];
  v_wcols text[];
  v_pending text;
  v_source text;
  v_bodies text[] := '{}';
  v_introduced text;
  v_revacated text;
  v_final text;
  v_fcols text;
  v_rows_fast text;
  v_rows_general text;
  v_rows_vacated text;
  v_vacate_first boolean := EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = tbl AND NOT i.indisprimary AND (i.indisunique OR i.indisexclusion));
  v_upd text;
  v_ins text;
  v_write_args text[];
  v_bounded_args text[];
  v_caller_path text := current_setting('search_path');
  v_path text;
  v_statement text;
  v_checks text := '';
BEGIN
  v_triggers := coalesce(v_triggers, (SELECT e.triggers FROM rowbranch.enabled e WHERE e.data_rel = tbl), '{}');
  SELECT concat_ws(', ', 'pg_catalog', string_agg(DISTINCT quote_ident(n.nspname), ', '), 'pg_temp') INTO v_path
    FROM pg_index i
    CROSS JOIN LATERAL unnest(i.indclass::oid[]) k(opclass)
    JOIN pg_opclass oc ON oc.oid = k.opclass
    JOIN pg_amop ao ON ao.amopfamily = oc.opcfamily AND ao.amoplefttype = oc.opcintype
                   AND ao.amoprighttype = oc.opcintype AND ao.amopstrategy = 3
    JOIN pg_operator o ON o.oid = ao.amopopr
    JOIN pg_namespace n ON n.oid = o.oprnamespace AND n.nspname <> 'pg_catalog'
   WHERE i.indrelid = tbl AND (i.indisprimary OR i.indisunique);
  PERFORM set_config('search_path', v_path, true);
  SELECT array_agg(quote_ident(a.attname) ORDER BY k.ord) INTO v_pk
    FROM pg_constraint c CROSS JOIN LATERAL unnest(c.conkey) WITH ORDINALITY k(attnum, ord)
    JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = k.attnum
    WHERE c.conrelid = tbl AND c.contype = 'p' AND a.attname <> 'rb_branch';
  SELECT array_agg(quote_ident(a.attname) ORDER BY a.attnum), array_agg(format_type(a.atttypid, a.atttypmod) ORDER BY a.attnum)
    INTO v_cols, v_types
    FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped AND a.attname NOT IN ('rb_branch', 'rb_seq', 'rb_dead');
  v_stored := rowbranch.stored_columns(tbl, v_cols);
  SELECT array_agg(array_position(v_cols, k.col) ORDER BY k.ord) INTO v_kidx FROM unnest(v_pk) WITH ORDINALITY k(col, ord);
  SELECT array_agg(i ORDER BY i) INTO v_all FROM generate_subscripts(v_cols, 1) i;
  SELECT array_agg(c.i::int ORDER BY c.i) INTO v_written
    FROM (SELECT row_number() OVER (ORDER BY a.attnum) AS i, a.attgenerated
            FROM pg_attribute a
           WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped AND a.attname NOT IN ('rb_branch', 'rb_seq', 'rb_dead')) c
   WHERE c.attgenerated = '';
  SELECT array_agg(v_cols[i] ORDER BY i) INTO v_wcols FROM unnest(v_written) i;
  v_versions := rowbranch.versions_sql(v_data, v_base, v_cols);
  PERFORM rowbranch.sync_base_indexes(tbl, v_base::regclass);

  EXECUTE format($v$
    CREATE OR REPLACE VIEW %1$s AS
    SELECT %2$s
      FROM %3$s d
     WHERE d.rb_branch = (SELECT rowbranch.current_branch_id())
       AND NOT d.rb_dead
    UNION ALL
    SELECT %2$s
      FROM %6$s d
     WHERE (SELECT rowbranch.layer_at(1)) IS NOT NULL
       AND d.rb_branch = (SELECT rowbranch.layer_at(1))
       AND %7$s
       AND NOT d.rb_dead
       AND NOT EXISTS (SELECT 1 FROM %3$s d0
                        WHERE d0.rb_branch = (SELECT rowbranch.current_branch_id()) AND %5$s)
    UNION ALL
    SELECT %2$s
      FROM %6$s d
     WHERE (SELECT rowbranch.layer_at(2)) IS NOT NULL
       AND d.rb_branch = ANY ((SELECT rowbranch.chain_layers(2, true))::int[])
       AND %8$s
       AND NOT d.rb_dead
       AND NOT EXISTS (SELECT 1 FROM %6$s d2
                        WHERE d2.rb_branch = ANY ((SELECT rowbranch.chain_layers(0, false))::int[])
                          AND %9$s
                          AND rowbranch.level_of(d2.rb_branch) < rowbranch.level_of(d.rb_branch)
                          AND %4$s)
  $v$, v_user, rowbranch.prefixed(v_cols, 'd'), v_data, rowbranch.match(v_pk, 'd2', 'd'), rowbranch.match(v_pk, 'd0', 'd'),
     v_versions, rowbranch.valid_sql('d', '(SELECT rowbranch.bound_at(1))'), rowbranch.valid_sql('d', 'rowbranch.bound_of(d.rb_branch)'),
     rowbranch.valid_sql('d2', 'rowbranch.bound_of(d2.rb_branch)'));
  PERFORM rowbranch.copy_defaults(v_data::regclass, v_user::regclass, v_old_cols);

  v_introduced := format('(p.op <> 3 AND %s)', rowbranch.slots_differ('p', 'o', 'p', 'n', v_kidx));
  v_revacated := format('EXISTS (SELECT 1 FROM p q WHERE q.op <> 1 AND %s AND %s)',
                        rowbranch.slots_differ('q', 'o', 'q', 'n', v_kidx),
                        rowbranch.slot_match('q', NULL, 'p', 'n', v_kidx, 'o'));

  v_final := format($q$
    SELECT %1$s, false, %2$s AND NOT %3$s FROM p WHERE p.op <> 3
    UNION ALL
    (SELECT DISTINCT ON (%4$s) %5$s, true, false FROM p
      WHERE p.op <> 1 AND %6$s
        AND NOT EXISTS (SELECT 1 FROM p q WHERE q.op <> 3 AND %7$s))
  $q$, rowbranch.slots('p', 'n', v_all), v_introduced, v_revacated, rowbranch.slots('p', 'o', v_kidx),
     rowbranch.slots('p', 'o', v_all), rowbranch.slots_differ('p', 'o', 'p', 'n', v_kidx),
     rowbranch.slot_match('q', NULL, 'p', 'o', v_kidx, 'n'));
  v_fcols := (SELECT string_agg('c' || i, ', ' ORDER BY i) FROM unnest(v_all) i);

  v_upd := $q$
        WITH %1$s,
             upd AS (UPDATE %3$s d SET %4$srb_seq = vars.v_seq, rb_dead = f.dead
                       FROM f WHERE d.rb_branch = vars.v_branch AND %5$s AND (d.rb_dead OR NOT f.fresh)
                        AND (f.fresh OR rowbranch.is_read_version(vars.v_view, d.xmin) OR rowbranch.is_copy_of_read(vars.v_view, %16$s))
                     RETURNING WITH (OLD AS was) %15$s),
             saved AS (INSERT INTO %6$s (%13$s, rb_branch, rb_seq, rb_dead, rb_until)
                       SELECT %14$s, u.rb_branch, u.rb_seq, u.rb_dead, vars.v_seq FROM upd u
                        WHERE u.rb_seq <= vars.v_last_fork AND u.rb_seq < vars.v_seq)
        SELECT %2$s, count(*) FROM upd u
          INTO v_final_rows, v_updated$q$;
  v_ins := $q$
        WITH %1$s,
             ins AS (INSERT INTO %3$s AS t (%8$s, rb_branch, rb_seq, rb_dead)
                     SELECT DISTINCT ON (%12$s) %9$s, vars.v_branch, vars.v_seq, f.dead FROM f
                      WHERE NOT EXISTS (SELECT 1 FROM %3$s d WHERE d.rb_branch = vars.v_branch AND %5$s)
                     ON CONFLICT (rb_branch, %7$s) DO UPDATE SET %10$s, rb_seq = EXCLUDED.rb_seq, rb_dead = EXCLUDED.rb_dead
                      WHERE (t.rb_dead OR NOT EXISTS (SELECT 1 FROM f WHERE f.fresh AND %11$s))
                        AND (EXISTS (SELECT 1 FROM f WHERE f.fresh AND %11$s) OR rowbranch.is_read_version(vars.v_view, t.xmin)
                             OR rowbranch.is_copy_of_read(vars.v_view, %17$s))
                     RETURNING WITH (OLD AS was) %15$s),
             saved AS (INSERT INTO %6$s (%13$s, rb_branch, rb_seq, rb_dead, rb_until)
                       SELECT %14$s, u.rb_branch, u.rb_seq, u.rb_dead, vars.v_seq FROM ins u
                        WHERE u.rb_seq <= vars.v_last_fork AND u.rb_seq < vars.v_seq)
        SELECT (SELECT count(*) FROM (SELECT DISTINCT %12$s FROM f) k), count(*) FROM ins i
          INTO v_final_rows, v_inserted$q$;
  v_write_args := ARRAY[
    v_data,
    (SELECT coalesce(string_agg(format('%s = f.c%s, ', v_cols[i], i), '' ORDER BY i), '') FROM unnest(v_written) i WHERE i <> ALL (v_kidx)),
    rowbranch.slot_match('d', v_pk, 'f', 'c', v_kidx), v_base, array_to_string(v_pk, ', '),
    array_to_string(v_wcols, ', '), rowbranch.slots('f', 'c', v_written),
    (SELECT string_agg(format('%s = EXCLUDED.%s', c, c), ', ') FROM unnest(v_wcols) c),
    rowbranch.slot_match('t', v_pk, 'f', 'c', v_kidx), rowbranch.slots('f', 'c', v_kidx),
    array_to_string(v_stored, ', '), rowbranch.prefixed(v_stored, 'u'), rowbranch.stored_row_sql(tbl, 'was', false),
    rowbranch.stored_row_sql(tbl, 'd', true), rowbranch.stored_row_sql(tbl, 't', true)];
  v_bounded_args := v_write_args;
  v_bounded_args[3] := v_write_args[3] || (
    SELECT coalesce(string_agg(format(' AND rowbranch.same_any(d.%s, ARRAY(SELECT fk.c%s FROM f fk))', v_pk[u.o], u.i), '' ORDER BY u.o), '')
      FROM unnest(v_kidx) WITH ORDINALITY u(i, o)
      JOIN pg_attribute a ON a.attrelid = tbl AND quote_ident(a.attname) = v_pk[u.o] AND NOT a.attisdropped
      JOIN pg_type t ON t.oid = a.atttypid
     WHERE t.typcategory <> 'A' AND t.typarray <> 0);
  FOREACH v_source IN ARRAY ARRAY['rowbranch.pending_one', 'rowbranch.pending'] LOOP
    v_pending := format('%s(TG_RELID) AS p(op int, %s, %s)', v_source,
                        (SELECT string_agg(format('o%s %s', i, v_types[i]), ', ' ORDER BY i) FROM unnest(v_all) i),
                        (SELECT string_agg(format('n%s %s', i, v_types[i]), ', ' ORDER BY i) FROM unnest(v_all) i));
    v_checks := rowbranch.unique_checks_sql(tbl, v_cols, v_pk, v_pending) || rowbranch.exclusion_checks_sql(tbl, v_cols, v_pk, v_pending);
    v_rows_fast := format('f (%s, dead, fresh) AS (SELECT %s, false, p.op = 1 FROM %s)',
                          v_fcols, rowbranch.slots('p', 'n', v_all), v_pending);
    v_rows_general := format('p AS MATERIALIZED (SELECT * FROM %s), f (%s, dead, fresh) AS MATERIALIZED (%s)',
                             v_pending, v_fcols, v_final);
    v_rows_vacated := format('f (%s, dead, fresh) AS MATERIALIZED (SELECT %s, true, false FROM %s WHERE p.op <> 1 AND %s)',
                             v_fcols, rowbranch.slots('p', 'o', v_all), v_pending, rowbranch.slots_differ('p', 'o', 'p', 'n', v_kidx));
    v_bodies := v_bodies || format($q$
      IF v_buffered > 0 THEN
      IF v_introduces AND EXISTS (
           WITH p AS MATERIALIZED (SELECT * FROM %1$s),
                ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of(v_branch, 9223372036854775807))
           SELECT 1 FROM p WHERE p.op <> 3 GROUP BY %4$s HAVING count(*) > 1 AND bool_or(%5$s)
           UNION ALL
           SELECT 1 FROM p
            WHERE %5$s AND NOT %6$s
              AND (SELECT NOT v.rb_dead
                     FROM ch CROSS JOIN LATERAL (SELECT d.rb_dead FROM %3$s d WHERE d.rb_branch = ch.branch_id AND %13$s AND %7$s OFFSET 0) v
                    ORDER BY ch.depth LIMIT 1)) THEN
        PERFORM rowbranch.raise_key_taken(%2$L);
      END IF;
      v_seq := rowbranch.draw('rowbranch.write_seq');
      v_last_fork := (SELECT max(b.fork_seq) FROM rowbranch.branch_list b WHERE b.parent = v_branch);
      IF v_vacated = 0 THEN
        %8$s;
        IF v_updated < v_final_rows THEN
          %9$s;
        END IF;
      ELSE%14$s
        %10$s;
        IF v_updated < v_final_rows THEN
          %11$s;
        END IF;
      END IF;
      IF v_updated + v_inserted < v_final_rows THEN
        PERFORM rowbranch.raise_key_taken(%2$L);
      END IF;%12$s
      END IF;
      IF v_checked THEN
        PERFORM rowbranch.%15$I(TG_RELID, v_branch);
      END IF;$q$,
      v_pending, v_data, v_versions, rowbranch.slots('p', 'n', v_kidx), v_introduced, v_revacated,
      rowbranch.slot_match('d', v_pk, 'p', 'n', v_kidx),
      format(v_upd, VARIADIC ARRAY[v_rows_fast, 'vars.v_written'] || v_bounded_args),
      format(v_ins, VARIADIC ARRAY[v_rows_fast, ''] || v_bounded_args),
      format(v_upd, VARIADIC ARRAY[v_rows_general, '(SELECT count(*) FROM f)'] || v_bounded_args),
      format(v_ins, VARIADIC ARRAY[v_rows_general, ''] || v_bounded_args), v_checks, rowbranch.valid_sql('d', 'ch.bound'),
      CASE WHEN v_vacate_first
           THEN format(E'\n        IF v_introduces THEN%s;\n        END IF;', format(v_upd, VARIADIC ARRAY[v_rows_vacated, '0'] || v_bounded_args))
           ELSE '' END, 'fkeys_' || v_suffix);
  END LOOP;

  v_statement := format($f$
    CREATE OR REPLACE FUNCTION %1$s() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path FROM CURRENT AS $b$
    #variable_conflict use_column
    <<vars>>
    DECLARE
      v_branch int := rowbranch.current_branch_id();
      v_view oid := TG_RELID;
      v_fork bigint;
      v_introduces boolean;
      v_written bigint;
      v_vacated bigint;
      v_buffered bigint;
      v_checked boolean;
      v_seq bigint;
      v_last_fork bigint;
      v_final_rows bigint;
      v_updated bigint;
      v_inserted bigint := 0;
      v_dup text;
    BEGIN
      SELECT n.layer INTO v_branch FROM rowbranch.branch_names n WHERE n.name = rowbranch.current_branch_name() FOR SHARE;
      IF NOT FOUND THEN
        RAISE EXCEPTION 'branch "%%" does not exist', rowbranch.current_branch_name() USING ERRCODE = 'RB404';
      END IF;
      SELECT b.fork_seq INTO v_fork FROM rowbranch.branch_list b WHERE b.id = v_branch FOR SHARE;
      SELECT s.introduces_keys, s.written, s.vacated, s.buffered, s.checked INTO v_introduces, v_written, v_vacated, v_buffered, v_checked
        FROM rowbranch.pending_summary(TG_RELID) s;
      IF v_vacated > 0 OR NOT v_introduces THEN
        PERFORM rowbranch.%4$I(TG_RELID, v_branch);
      END IF;
      IF v_buffered = 1 THEN%2$s
      ELSE%3$s
      END IF;
      PERFORM rowbranch.check_read_versions(TG_RELID);
      RETURN NULL;
    END $b$
  $f$, v_apply, v_bodies[1], v_bodies[2], 'holds_' || v_suffix);

  EXECUTE rowbranch.with_quoted_body(v_statement);
  PERFORM rowbranch.wire_triggers(v_user, v_data, v_triggers);
  EXECUTE format('CREATE OR REPLACE TRIGGER rowbranch_write INSTEAD OF INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW '
                 'EXECUTE FUNCTION rowbranch.collect_write(%s)', v_user, array_to_string(v_kidx, ', '));
  IF array_length(v_written, 1) < array_length(v_all, 1) OR v_always <> '{}' THEN
    EXECUTE format('CREATE OR REPLACE TRIGGER rowbranch_generate INSTEAD OF INSERT OR UPDATE ON %s FOR EACH ROW '
                   'EXECUTE FUNCTION rowbranch.generate(%s)', v_user,
                   (SELECT string_agg(quote_literal(n), ', ' ORDER BY o) FROM unnest(ARRAY['data_' || v_suffix] || v_always) WITH ORDINALITY u(n, o)));
  ELSIF EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = v_user::regclass AND t.tgname = 'rowbranch_generate') THEN
    EXECUTE format('DROP TRIGGER rowbranch_generate ON %s', v_user);
  END IF;
  EXECUTE format('CREATE OR REPLACE TRIGGER rowbranch_apply AFTER INSERT OR UPDATE OR DELETE ON %s FOR EACH STATEMENT '
                 'EXECUTE FUNCTION %s()', v_user, v_apply);
  EXECUTE format('CREATE OR REPLACE TRIGGER rowbranch_finish AFTER INSERT OR UPDATE OR DELETE ON %s FOR EACH STATEMENT '
                 'EXECUTE FUNCTION rowbranch.finish_writes()', v_user);
  EXECUTE format('CREATE OR REPLACE FUNCTION %s() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path FROM CURRENT AS %L',
                 format('rowbranch.%I', 'book_' || v_suffix), format($b$
    #variable_conflict use_column
    <<vars>>
    DECLARE
      v_seqs bigint[] := pg_catalog.string_to_array(nullif(current_setting('rowbranch.write_' || TG_RELID, true), ''), ' ')::bigint[];
      v_seq bigint;
      v_layer int;
      v_last_fork bigint;
      v_set text;
    BEGIN
      IF v_seqs IS NULL THEN
        RETURN NULL;
      END IF;
      SELECT n.rb_branch, (SELECT max(b.fork_seq) FROM rowbranch.branch_list b WHERE b.parent = n.rb_branch)
        INTO v_layer, v_last_fork FROM rb_new n WHERE n.rb_seq = ANY (vars.v_seqs) LIMIT 1;
      IF NOT FOUND THEN
        RETURN NULL;
      END IF;
      v_seq := rowbranch.least_seq(vars.v_seqs);
      v_set := set_config('rowbranch.write_' || TG_RELID, '', true);
      IF v_last_fork IS NOT NULL THEN
        INSERT INTO %1$s (%2$s, rb_branch, rb_seq, rb_dead, rb_until)
          SELECT %3$s, o.rb_branch, o.rb_seq, o.rb_dead, vars.v_seq FROM rb_old o WHERE o.rb_seq <= vars.v_last_fork AND o.rb_seq < vars.v_seq;
      END IF;
      RETURN NULL;
    END $b$, v_base, array_to_string(v_stored, ', '), rowbranch.prefixed(v_stored, 'o')));
  IF EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = v_data::regclass AND t.tgname = 'rowbranch_book') THEN
    EXECUTE format('DROP TRIGGER rowbranch_book ON %s', v_data);
  END IF;
  EXECUTE format('CREATE TRIGGER rowbranch_book AFTER UPDATE ON %s REFERENCING OLD TABLE AS rb_old NEW TABLE AS rb_new '
                 'FOR EACH STATEMENT EXECUTE FUNCTION rowbranch.as_writer(%L)', v_data, 'book_' || v_suffix);
  IF rowbranch.has_generated_key(v_data::regclass) THEN
    EXECUTE format('CREATE OR REPLACE TRIGGER rowbranch_vacate BEFORE UPDATE ON %s FOR EACH ROW '
                   'EXECUTE FUNCTION rowbranch.vacate_key()', v_data);
  END IF;
  PERFORM rowbranch.fire_always(v_user::regclass);
  PERFORM rowbranch.fire_always(v_data::regclass);
  INSERT INTO rowbranch.enabled VALUES (v_data::regclass, v_user::regclass, v_base::regclass, v_pk, v_cols, v_triggers)
    ON CONFLICT (data_rel) DO UPDATE SET user_rel = EXCLUDED.user_rel, pkcols = EXCLUDED.pkcols, cols = EXCLUDED.cols;
  PERFORM rowbranch.build_checks(v_data::regclass);
  PERFORM set_config('search_path', v_caller_path, true);
END $$;

CREATE FUNCTION rowbranch.create_branch(branch text, source text DEFAULT 'main') RETURNS void LANGUAGE plpgsql
SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_source int;
  v_id int;
BEGIN
  IF create_branch.branch IS NULL OR create_branch.branch = '' THEN
    RAISE EXCEPTION 'a branch name cannot be empty or NULL' USING ERRCODE = 'RB400',
      DETAIL = 'An empty rowbranch.branch means main, so a branch of that name could never be selected.';
  END IF;
  LOOP
    SELECT n.layer INTO v_source FROM rowbranch.branch_names n WHERE n.name = create_branch.source;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'branch "%" does not exist', create_branch.source USING ERRCODE = 'RB404';
    END IF;
    IF EXISTS (SELECT 1 FROM rowbranch.branch_names n WHERE n.name = create_branch.branch) THEN
      RAISE EXCEPTION 'branch "%" already exists', create_branch.branch USING ERRCODE = 'RB400';
    END IF;
    UPDATE rowbranch.branch_list b SET fork_seq = b.fork_seq WHERE b.id = v_source;
    EXIT WHEN FOUND;
  END LOOP;
  v_id := rowbranch.draw('rowbranch.branch_id_seq');
  INSERT INTO rowbranch.branch_list VALUES (v_id, v_source, rowbranch.draw('rowbranch.write_seq'));
  INSERT INTO rowbranch.branch_names VALUES (create_branch.branch, v_id, create_branch.source);
END $$;

CREATE FUNCTION rowbranch.drop_branch_body(branch text) RETURNS void LANGUAGE plpgsql
SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_id int;
  v_fork bigint;
  v_caller oid := rowbranch.writing_role();
  e rowbranch.enabled;
BEGIN
  IF drop_branch_body.branch = 'main' THEN
    RAISE EXCEPTION 'main cannot be dropped' USING ERRCODE = 'RB400';
  END IF;
  SELECT b.id, b.fork_seq INTO v_id, v_fork
    FROM rowbranch.branch_names n JOIN rowbranch.branch_list b ON b.id = n.layer
   WHERE n.name = drop_branch_body.branch FOR UPDATE OF n;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'branch "%" does not exist', drop_branch_body.branch USING ERRCODE = 'RB404';
  END IF;
  PERFORM set_config('search_path', rowbranch.key_path(), true);
  FOR e IN SELECT * FROM rowbranch.enabled ORDER BY data_rel LOOP
    PERFORM rowbranch.check_drop_rights(v_caller, e, v_id, v_fork, drop_branch_body.branch);
  END LOOP;
  PERFORM set_config('search_path', 'pg_catalog, pg_temp', true);
  IF EXISTS (SELECT 1 FROM rowbranch.branch_names n WHERE n.source = drop_branch_body.branch) THEN
    RAISE EXCEPTION 'branch "%" has child branches', drop_branch_body.branch USING ERRCODE = 'RB400';
  END IF;
  DELETE FROM rowbranch.branch_names n WHERE n.name = drop_branch_body.branch;
  PERFORM rowbranch.collect(NULL);
END $$;
CREATE FUNCTION rowbranch.drop_branch(branch text) RETURNS void LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_drop_branch';

CREATE FUNCTION rowbranch.check_drop_rights(v_caller oid, e rowbranch.enabled, v_id int, v_fork bigint, v_branch text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
  v_schema oid := (SELECT r.relnamespace FROM pg_class r WHERE r.oid = e.user_rel);
  v_policed boolean := rowbranch.is_policed(e.data_rel, v_caller);
  v_held boolean;
  v_pass boolean;
BEGIN
  IF has_table_privilege(v_caller, e.user_rel, 'DELETE') AND has_schema_privilege(v_caller, v_schema, 'USAGE') AND NOT v_policed THEN
    RETURN;
  END IF;
  EXECUTE format('SELECT EXISTS (%s)', rowbranch.changes_sql(e)) INTO v_held USING v_id, v_fork;
  IF NOT v_held THEN
    RETURN;
  END IF;
  IF NOT has_schema_privilege(v_caller, v_schema, 'USAGE') THEN
    RAISE EXCEPTION 'permission denied for schema %', v_schema::regnamespace USING ERRCODE = 'insufficient_privilege',
      DETAIL = format('drop_branch(%L) would delete rows of table %s.', v_branch, rowbranch.user_name(e.data_rel));
  END IF;
  IF NOT has_table_privilege(v_caller, e.user_rel, 'DELETE') THEN
    RAISE EXCEPTION 'permission denied for table %', rowbranch.user_name(e.data_rel) USING ERRCODE = 'insufficient_privilege',
      DETAIL = format('drop_branch(%L) would delete rows of this table.', v_branch);
  END IF;
  IF NOT v_policed THEN
    RETURN;
  END IF;
  IF current_setting('row_security') = 'off' THEN
    RAISE EXCEPTION 'query would be affected by row-level security policy for table "%"', rowbranch.user_name(e.data_rel)
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  EXECUTE format('WITH x AS MATERIALIZED (%s) SELECT coalesce(bool_and(i), true) FROM pg_catalog.unnest(rowbranch.passing_as($3, $4, '
                 '(SELECT pg_catalog.array_agg(ROW(%s)::%s) FROM x WHERE NOT x.rb_dead))) i',
                 rowbranch.changes_sql(e), rowbranch.prefixed(e.cols, 'x'), e.user_rel)
    INTO v_pass USING v_id, v_fork, v_caller, rowbranch.passing_sql(e, rowbranch.policy_sql(v_caller, e.data_rel, 'd', false));
  IF NOT v_pass THEN
    RAISE EXCEPTION 'permission denied for table %', rowbranch.user_name(e.data_rel) USING ERRCODE = 'insufficient_privilege',
      DETAIL = format('drop_branch(%L) would delete rows of this table that its row-level security policies keep from this role.', v_branch);
  END IF;
END $$;
REVOKE EXECUTE ON FUNCTION rowbranch.check_drop_rights(oid, rowbranch.enabled, int, bigint, text) FROM PUBLIC;

CREATE FUNCTION rowbranch.delete_rows(v_id int) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  e rowbranch.enabled;
  v_parent int := (SELECT b.parent FROM rowbranch.branch_list b WHERE b.id = v_id);
BEGIN
  FOR e IN SELECT * FROM rowbranch.enabled LOOP
    EXECUTE format('DELETE FROM %s WHERE rb_branch = $1', e.data_rel) USING v_id;
    EXECUTE format('DELETE FROM %s WHERE rb_branch = $1', e.base_rel) USING v_id;
    EXECUTE format('DELETE FROM %s h WHERE h.rb_branch = $1 AND NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b '
                   'WHERE b.parent = $1 AND b.id <> $2 AND b.fork_seq >= h.rb_seq AND b.fork_seq < h.rb_until)', e.base_rel)
      USING v_parent, v_id;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.collect(v_keep int) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_id int;
  v_collected boolean;
BEGIN
  LOOP
    v_collected := false;
    FOR v_id IN SELECT b.id FROM rowbranch.branch_list b
                 WHERE b.parent IS NOT NULL AND b.id IS DISTINCT FROM v_keep
                   AND NOT EXISTS (SELECT 1 FROM rowbranch.branch_names n WHERE n.layer = b.id)
                   AND NOT EXISTS (SELECT 1 FROM rowbranch.branch_list c WHERE c.parent = b.id)
                   FOR UPDATE OF b SKIP LOCKED LOOP
      CONTINUE WHEN EXISTS (SELECT 1 FROM rowbranch.branch_names n WHERE n.layer = v_id)
                 OR EXISTS (SELECT 1 FROM rowbranch.branch_list c WHERE c.parent = v_id);
      PERFORM rowbranch.delete_rows(v_id);
      DELETE FROM rowbranch.branch_list b WHERE b.id = v_id;
      v_collected := true;
    END LOOP;
    EXIT WHEN NOT v_collected;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.branches() RETURNS TABLE (name text, parent text) LANGUAGE sql STABLE
SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
  SELECT n.name, n.source FROM rowbranch.branch_names n
$$;

CREATE FUNCTION rowbranch.diff(branch text) RETURNS TABLE (tbl regclass, pk jsonb, op text, old_row jsonb, new_row jsonb)
LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_diff';

CREATE FUNCTION rowbranch.diff_for(branch text, caller oid) RETURNS TABLE (tbl regclass, pk jsonb, op text, old_row jsonb, new_row jsonb)
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_id int;
  v_fork bigint;
  v_out text;
  e rowbranch.enabled;
BEGIN
  PERFORM set_config('search_path', rowbranch.key_path(), true);
  SELECT b.id, b.fork_seq INTO v_id, v_fork
    FROM rowbranch.branch_names n JOIN rowbranch.branch_list b ON b.id = n.layer WHERE n.name = diff_for.branch;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'branch "%" does not exist', diff_for.branch USING ERRCODE = 'RB404';
  END IF;
  IF v_fork IS NULL THEN
    RAISE EXCEPTION 'main has no base' USING ERRCODE = 'RB400';
  END IF;
  FOR e IN SELECT * FROM rowbranch.enabled ORDER BY data_rel LOOP
    PERFORM rowbranch.check_readable(caller, e, rowbranch.changes_sql(e), v_id, v_fork, NULL, 'diff', diff_for.branch);
    v_out := format($q$
      %1$L::regclass, jsonb_build_object(%2$s),
             CASE WHEN x.rb_old IS NULL THEN 'insert' WHEN x.rb_new IS NULL THEN 'delete' ELSE 'update' END,
             %3$s, %4$s
    $q$, e.user_rel, (SELECT string_agg(format('%L, x.%s', (parse_ident(c))[1], c), ', ') FROM unnest(e.pkcols) c),
         rowbranch.shown_sql(e, 'x.rb_old', 'x.rb_was'),
         rowbranch.shown_sql(e, 'x.rb_new', format('CASE WHEN NOT x.rb_dead THEN ROW(%s)::%s END', rowbranch.prefixed(e.cols, 'x'), e.user_rel)));
    IF rowbranch.is_policed(e.data_rel, caller) THEN
      RETURN QUERY EXECUTE rowbranch.policed_rows_sql(e, rowbranch.changes_sql(e),
                             ARRAY['x.rb_was', format('CASE WHEN NOT x.rb_dead THEN ROW(%s)::%s END', rowbranch.prefixed(e.cols, 'x'), e.user_rel)], v_out)
      USING v_id, v_fork, NULL::int, caller, rowbranch.passing_sql(e, rowbranch.policy_sql(caller, e.data_rel, 'r', false));
      CONTINUE;
    END IF;
    RETURN QUERY EXECUTE format('SELECT %s FROM (%s) x', v_out, rowbranch.changes_sql(e)) USING v_id, v_fork;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.changes_sql(e rowbranch.enabled) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format($q$
    SELECT %8$s,
           CASE WHEN NOT bs.rb_dead THEN to_jsonb(ROW(%1$s)::%2$s) END AS rb_old,
           CASE WHEN NOT o.rb_dead THEN to_jsonb(ROW(%3$s)::%2$s) END AS rb_new,
           CASE WHEN NOT bs.rb_dead THEN ROW(%1$s)::%2$s END AS rb_was
      FROM %4$s o
      LEFT JOIN LATERAL (
        SELECT d.* FROM rowbranch.chain_of($1, $2) ch
          JOIN %5$s d ON d.rb_branch = ch.branch_id AND %6$s AND %7$s
         ORDER BY ch.depth LIMIT 1
      ) bs ON true
     WHERE o.rb_branch = $1 AND o.rb_seq > $2
       AND (coalesce(NOT bs.rb_dead, false) <> NOT o.rb_dead
            OR (NOT o.rb_dead AND NOT (ROW(%1$s)::%2$s OPERATOR(pg_catalog.*=) ROW(%3$s)::%2$s)))
  $q$, rowbranch.prefixed(e.cols, 'bs'), e.user_rel, array_to_string(rowbranch.unread_columns(e.data_rel, e.cols, 'o'), ', '), e.data_rel,
     rowbranch.versions_sql(e.data_rel::text, e.base_rel::text, rowbranch.unread_columns(e.data_rel, e.cols, NULL)),
     rowbranch.valid_sql('d', 'ch.bound'), rowbranch.match(e.pkcols, 'd', 'o'), rowbranch.unread_row_sql(e.data_rel, 'o'))
$$;

CREATE FUNCTION rowbranch.conflicts_sql(e rowbranch.enabled) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format($q$
    SELECT x.*,
           CASE WHEN NOT p.rb_dead THEN to_jsonb(ROW(%1$s)::%2$s) END AS rb_parent,
           CASE WHEN NOT p.rb_dead THEN ROW(%1$s)::%2$s END AS rb_parent_was
      FROM (%3$s) x
      LEFT JOIN LATERAL (
        SELECT d.* FROM rowbranch.chain_of($3, 9223372036854775807) ch
          JOIN %4$s d ON d.rb_branch = ch.branch_id AND %6$s AND %5$s
         ORDER BY ch.depth LIMIT 1
      ) p ON true
     WHERE NOT (coalesce(NOT p.rb_dead, false) = (x.rb_old IS NOT NULL)
                AND (p.rb_dead IS NOT FALSE OR ROW(%1$s)::%2$s OPERATOR(pg_catalog.*=) x.rb_was))
       AND NOT (coalesce(NOT p.rb_dead, false) = NOT x.rb_dead
                AND (p.rb_dead IS NOT FALSE OR ROW(%1$s)::%2$s OPERATOR(pg_catalog.*=) ROW(%7$s)::%2$s))
  $q$, rowbranch.prefixed(e.cols, 'p'), e.user_rel, rowbranch.changes_sql(e),
     rowbranch.versions_sql(e.data_rel::text, e.base_rel::text, rowbranch.unread_columns(e.data_rel, e.cols, NULL)),
     rowbranch.match(e.pkcols, 'd', 'x'), rowbranch.valid_sql('d', 'ch.bound'), rowbranch.prefixed(e.cols, 'x'))
$$;

CREATE FUNCTION rowbranch.key_path() RETURNS text LANGUAGE sql STABLE AS $$
  SELECT concat_ws(', ', 'pg_catalog', string_agg(DISTINCT quote_ident(n.nspname), ', '), 'pg_temp')
    FROM rowbranch.enabled e
    JOIN pg_index i ON i.indrelid = e.data_rel AND (i.indisprimary OR i.indisunique)
    CROSS JOIN LATERAL unnest(i.indclass::oid[]) k(opclass)
    JOIN pg_opclass oc ON oc.oid = k.opclass
    JOIN pg_amop ao ON ao.amopfamily = oc.opcfamily AND ao.amoplefttype = oc.opcintype
                   AND ao.amoprighttype = oc.opcintype AND ao.amopstrategy = 3
    JOIN pg_operator o ON o.oid = ao.amopopr
    JOIN pg_namespace n ON n.oid = o.oprnamespace AND n.nspname <> 'pg_catalog'
$$;

CREATE FUNCTION rowbranch.check_readable(v_caller oid, e rowbranch.enabled, v_rows text, v_id int, v_fork bigint, v_target int,
                                         v_call text, v_branch text) RETURNS void LANGUAGE plpgsql STABLE AS $$
DECLARE
  v_found boolean;
BEGIN
  IF has_schema_privilege(v_caller, (SELECT r.relnamespace FROM pg_class r WHERE r.oid = e.user_rel), 'USAGE')
     AND (SELECT bool_and(has_column_privilege(v_caller, e.user_rel, (parse_ident(c))[1], 'SELECT')) FROM unnest(e.cols) c) THEN
    RETURN;
  END IF;
  EXECUTE format('SELECT EXISTS (%s)', v_rows) INTO v_found USING v_id, v_fork, v_target;
  IF v_found THEN
    RAISE EXCEPTION 'permission denied for table %', e.user_rel USING ERRCODE = 'insufficient_privilege',
      DETAIL = format('%s(%L) would return rows of this table.', v_call, v_branch);
  END IF;
END $$;

CREATE FUNCTION rowbranch.is_policed(v_rel oid, v_role oid) RETURNS boolean LANGUAGE c STABLE STRICT
AS 'MODULE_PATHNAME', 'rowbranch_is_policed';

CREATE FUNCTION rowbranch.passing_as(v_role oid, v_query text, v_rows anyarray) RETURNS boolean[] LANGUAGE c VOLATILE STRICT
AS 'MODULE_PATHNAME', 'rowbranch_passing_as';
REVOKE EXECUTE ON FUNCTION rowbranch.passing_as(oid, text, anyarray), rowbranch.is_policed(oid, oid) FROM PUBLIC;

CREATE FUNCTION rowbranch.shown(v_data oid, v_row anyelement) RETURNS jsonb LANGUAGE c STABLE STRICT
AS 'MODULE_PATHNAME', 'rowbranch_shown';
REVOKE EXECUTE ON FUNCTION rowbranch.shown(oid, anyelement) FROM PUBLIC;

CREATE FUNCTION rowbranch.policy_sql(v_role oid, v_rel oid, v_cmd "char", v_check boolean) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format('((%s)%s)',
                coalesce(string_agg(format('(%s)', p.expr), ' OR ' ORDER BY p.polname) FILTER (WHERE p.polpermissive), 'false'),
                coalesce(string_agg(format(' AND (%s)', p.expr), '' ORDER BY p.polname) FILTER (WHERE NOT p.polpermissive), ''))
    FROM (SELECT x.polname, x.polpermissive,
                 coalesce(CASE WHEN v_check THEN pg_get_expr(x.polwithcheck, x.polrelid) END, pg_get_expr(x.polqual, x.polrelid)) AS expr
            FROM pg_policy x
           WHERE x.polrelid = v_rel AND x.polcmd IN ('*', v_cmd)
             AND EXISTS (SELECT 1 FROM unnest(x.polroles) r(id) WHERE CASE WHEN r.id = 0 THEN true ELSE pg_has_role(v_role, r.id, 'USAGE') END)) p
   WHERE p.expr IS NOT NULL
$$;

CREATE FUNCTION rowbranch.passing_sql(e rowbranch.enabled, v_expr text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format('SELECT pg_catalog.array_agg((%1$s IS NULL OR %2$s) IS TRUE ORDER BY rowbranch_ord) FROM %3$s',
                e.pkcols[1], v_expr,
                CASE WHEN rowbranch.stored_columns(e.data_rel, e.cols) = e.cols
                     THEN format('pg_catalog.unnest($1) WITH ORDINALITY AS %I(%s, rowbranch_ord)', r.relname, array_to_string(e.cols, ', '))
                     ELSE format('(SELECT %s, rowbranch_ord FROM pg_catalog.unnest($1) WITH ORDINALITY AS rowbranch_given(%s, rowbranch_ord)) %I',
                                 array_to_string(rowbranch.computed_columns(e.data_rel, e.cols), ', '), array_to_string(e.cols, ', '), r.relname) END)
    FROM pg_class r WHERE r.oid = e.data_rel
$$;

CREATE FUNCTION rowbranch.parent_versions_sql(e rowbranch.enabled) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format($q$
    SELECT x.*, ROW(%7$s)::%2$s AS rb_branch_was, coalesce(NOT p.rb_dead, false) AS rb_parent_live,
           CASE WHEN NOT p.rb_dead THEN ROW(%1$s)::%2$s END AS rb_parent_was
      FROM (%3$s) x
      LEFT JOIN LATERAL (
        SELECT d.* FROM rowbranch.chain_of($3, 9223372036854775807) ch
          JOIN %4$s d ON d.rb_branch = ch.branch_id AND %6$s AND %5$s
         ORDER BY ch.depth LIMIT 1
      ) p ON true
  $q$, rowbranch.prefixed(e.cols, 'p'), e.user_rel, rowbranch.changes_sql(e),
     rowbranch.versions_sql(e.data_rel::text, e.base_rel::text, rowbranch.unread_columns(e.data_rel, e.cols, NULL)),
     rowbranch.match(e.pkcols, 'd', 'x'), rowbranch.valid_sql('d', 'ch.bound'), rowbranch.prefixed(e.cols, 'x'))
$$;

CREATE FUNCTION rowbranch.check_merge_grants(v_caller oid, e rowbranch.enabled, v_id int, v_fork bigint, v_branch text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
  v_written text[] := ARRAY(SELECT k.col FROM unnest(e.cols) WITH ORDINALITY k(col, ord)
                              JOIN pg_attribute a ON a.attrelid = e.data_rel AND quote_ident(a.attname) = k.col AND NOT a.attisdropped
                             WHERE a.attgenerated = '' ORDER BY k.ord);
  v_schema oid := (SELECT r.relnamespace FROM pg_class r WHERE r.oid = e.user_rel);
  v_inserts boolean;
  v_updates boolean;
  v_deletes boolean;
  v_col text;
  v_changed boolean;
BEGIN
  IF has_table_privilege(v_caller, e.user_rel, 'INSERT') AND has_table_privilege(v_caller, e.user_rel, 'UPDATE')
     AND has_table_privilege(v_caller, e.user_rel, 'DELETE') AND has_schema_privilege(v_caller, v_schema, 'USAGE')
     AND (SELECT bool_and(has_column_privilege(v_caller, e.user_rel, (parse_ident(c))[1], 'SELECT')) FROM unnest(e.pkcols) c) THEN
    RETURN;
  END IF;
  EXECUTE format('SELECT coalesce(bool_or(x.rb_was IS NULL AND NOT x.rb_dead), false), '
                 'coalesce(bool_or(NOT (x.rb_was IS NULL) AND NOT x.rb_dead), false), coalesce(bool_or(x.rb_dead), false) FROM (%s) x',
                 rowbranch.changes_sql(e))
    INTO v_inserts, v_updates, v_deletes USING v_id, v_fork;
  IF NOT (v_inserts OR v_updates OR v_deletes) THEN
    RETURN;
  END IF;
  IF NOT has_schema_privilege(v_caller, v_schema, 'USAGE') THEN
    RAISE EXCEPTION 'permission denied for schema %', v_schema::regnamespace USING ERRCODE = 'insufficient_privilege',
      DETAIL = format('merge(%L) would write rows of table %s.', v_branch, rowbranch.user_name(e.data_rel));
  END IF;
  IF v_inserts AND EXISTS (SELECT 1 FROM unnest(v_written) c WHERE NOT has_column_privilege(v_caller, e.user_rel, (parse_ident(c))[1], 'INSERT')) THEN
    PERFORM rowbranch.refuse_merge(e, v_branch, 'insert rows into this table');
  END IF;
  IF v_deletes AND NOT has_table_privilege(v_caller, e.user_rel, 'DELETE') THEN
    PERFORM rowbranch.refuse_merge(e, v_branch, 'delete rows of this table');
  END IF;
  IF (v_updates OR v_deletes)
     AND EXISTS (SELECT 1 FROM unnest(e.pkcols) c WHERE NOT has_column_privilege(v_caller, e.user_rel, (parse_ident(c))[1], 'SELECT')) THEN
    PERFORM rowbranch.refuse_merge(e, v_branch, 'update or delete rows of this table by a key that this role may not read');
  END IF;
  IF NOT v_updates THEN
    RETURN;
  END IF;
  FOREACH v_col IN ARRAY v_written LOOP
    CONTINUE WHEN v_col = ANY (e.pkcols) OR has_column_privilege(v_caller, e.user_rel, (parse_ident(v_col))[1], 'UPDATE');
    EXECUTE format('SELECT EXISTS (SELECT 1 FROM (%s) x WHERE NOT (x.rb_was IS NULL) AND NOT x.rb_dead '
                   'AND NOT (ROW(x.%2$s)::record OPERATOR(pg_catalog.*=) ROW((x.rb_was).%2$s)::record))', rowbranch.changes_sql(e), v_col)
      INTO v_changed USING v_id, v_fork;
    IF v_changed THEN
      PERFORM rowbranch.refuse_merge(e, v_branch, format('update column %s of this table', v_col));
    END IF;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.refuse_merge(e rowbranch.enabled, v_branch text, v_action text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'permission denied for table %', rowbranch.user_name(e.data_rel) USING ERRCODE = 'insufficient_privilege',
    DETAIL = format('merge(%L) would %s.', v_branch, v_action);
END $$;

CREATE FUNCTION rowbranch.check_merge_policies(v_caller oid, e rowbranch.enabled, v_id int, v_fork bigint, v_target int, v_branch text)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_seen text;
  v_inserts_pass boolean;
  v_olds_pass boolean;
  v_news_pass boolean;
  v_deletes_pass boolean;
BEGIN
  IF NOT rowbranch.is_policed(e.data_rel, v_caller) THEN
    RETURN;
  END IF;
  IF current_setting('row_security') = 'off' THEN
    RAISE EXCEPTION 'query would be affected by row-level security policy for table "%"', rowbranch.user_name(e.data_rel)
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  v_seen := rowbranch.policy_sql(v_caller, e.data_rel, 'r', false);
  EXECUTE format($q$
    WITH x AS MATERIALIZED (%s)
    SELECT (SELECT coalesce(bool_and(i), true) FROM unnest(rowbranch.passing_as($4, $5,
              (SELECT array_agg(x.rb_branch_was) FROM x WHERE x.rb_was IS NULL AND NOT x.rb_dead))) i),
           (SELECT coalesce(bool_and(i), true) FROM unnest(rowbranch.passing_as($4, $6,
              (SELECT array_agg(x.rb_parent_was) FROM x WHERE NOT (x.rb_was IS NULL) AND NOT x.rb_dead AND x.rb_parent_live))) i),
           (SELECT coalesce(bool_and(i), true) FROM unnest(rowbranch.passing_as($4, $7,
              (SELECT array_agg(x.rb_branch_was) FROM x WHERE NOT (x.rb_was IS NULL) AND NOT x.rb_dead))) i),
           (SELECT coalesce(bool_and(i), true) FROM unnest(rowbranch.passing_as($4, $8,
              (SELECT array_agg(x.rb_parent_was) FROM x WHERE x.rb_dead AND x.rb_parent_live))) i)
  $q$, rowbranch.parent_versions_sql(e))
    INTO v_inserts_pass, v_olds_pass, v_news_pass, v_deletes_pass
    USING v_id, v_fork, v_target, v_caller,
          rowbranch.passing_sql(e, rowbranch.policy_sql(v_caller, e.data_rel, 'a', true)),
          rowbranch.passing_sql(e, rowbranch.policy_sql(v_caller, e.data_rel, 'w', false) || ' AND ' || v_seen),
          rowbranch.passing_sql(e, rowbranch.policy_sql(v_caller, e.data_rel, 'w', true) || ' AND ' || v_seen),
          rowbranch.passing_sql(e, rowbranch.policy_sql(v_caller, e.data_rel, 'd', false) || ' AND ' || v_seen);
  IF NOT v_olds_pass THEN
    PERFORM rowbranch.refuse_merge(e, v_branch, 'update rows of this table that its row-level security policies keep from this role');
  END IF;
  IF NOT v_deletes_pass THEN
    PERFORM rowbranch.refuse_merge(e, v_branch, 'delete rows of this table that its row-level security policies keep from this role');
  END IF;
  IF NOT (v_inserts_pass AND v_news_pass) THEN
    RAISE EXCEPTION 'new row violates row-level security policy for table "%"', rowbranch.user_name(e.data_rel)
      USING ERRCODE = 'insufficient_privilege', DETAIL = format('merge(%L) would write it.', v_branch);
  END IF;
END $$;

CREATE FUNCTION rowbranch.policed_rows_sql(e rowbranch.enabled, v_rows text, v_versions text[], v_out text) RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT format($q$
    WITH x AS MATERIALIZED (SELECT row_number() OVER () AS rb_ord, y.* FROM (%1$s) y),
         s AS (SELECT %2$s FROM x)
    SELECT %3$s FROM x, s WHERE %4$s
  $q$, v_rows,
     (SELECT string_agg(format('rowbranch.passing_as($4, $5, array_agg(%s ORDER BY x.rb_ord)) AS rb_pass%s', v, n), ', ' ORDER BY n)
        FROM unnest(v_versions) WITH ORDINALITY u(v, n)),
     v_out,
     (SELECT string_agg(format('s.rb_pass%s[x.rb_ord]', n), ' AND ' ORDER BY n) FROM generate_subscripts(v_versions, 1) n))
$$;

CREATE FUNCTION rowbranch.conflicts(branch text) RETURNS TABLE (tbl regclass, pk jsonb, base_row jsonb, branch_row jsonb, parent_row jsonb)
LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_conflicts';

CREATE FUNCTION rowbranch.conflicts_for(branch text, caller oid)
RETURNS TABLE (tbl regclass, pk jsonb, base_row jsonb, branch_row jsonb, parent_row jsonb)
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_id int;
  v_fork bigint;
  v_target int;
  v_out text;
  e rowbranch.enabled;
BEGIN
  PERFORM set_config('search_path', rowbranch.key_path(), true);
  SELECT b.id, b.fork_seq, t.layer INTO v_id, v_fork, v_target
    FROM rowbranch.branch_names n JOIN rowbranch.branch_list b ON b.id = n.layer
    LEFT JOIN rowbranch.branch_names t ON t.name = n.source
   WHERE n.name = conflicts_for.branch;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'branch "%" does not exist', conflicts_for.branch USING ERRCODE = 'RB404';
  END IF;
  IF v_target IS NULL THEN
    RAISE EXCEPTION 'main has no parent to conflict with' USING ERRCODE = 'RB400';
  END IF;
  FOR e IN SELECT * FROM rowbranch.enabled ORDER BY data_rel LOOP
    PERFORM rowbranch.check_readable(caller, e, rowbranch.conflicts_sql(e), v_id, v_fork, v_target, 'conflicts', conflicts_for.branch);
    v_out := format('%1$L::regclass, jsonb_build_object(%2$s), %3$s, %4$s, %5$s', e.user_rel,
                    (SELECT string_agg(format('%L, x.%s', (parse_ident(c))[1], c), ', ') FROM unnest(e.pkcols) c),
                    rowbranch.shown_sql(e, 'x.rb_old', 'x.rb_was'),
                    rowbranch.shown_sql(e, 'x.rb_new', format('CASE WHEN NOT x.rb_dead THEN ROW(%s)::%s END', rowbranch.prefixed(e.cols, 'x'), e.user_rel)),
                    rowbranch.shown_sql(e, 'x.rb_parent', 'x.rb_parent_was'));
    IF rowbranch.is_policed(e.data_rel, caller) THEN
      RETURN QUERY EXECUTE rowbranch.policed_rows_sql(e, rowbranch.conflicts_sql(e),
                             ARRAY['x.rb_was', format('CASE WHEN NOT x.rb_dead THEN ROW(%s)::%s END', rowbranch.prefixed(e.cols, 'x'), e.user_rel),
                                   'x.rb_parent_was'], v_out)
      USING v_id, v_fork, v_target, caller, rowbranch.passing_sql(e, rowbranch.policy_sql(caller, e.data_rel, 'r', false));
      CONTINUE;
    END IF;
    RETURN QUERY EXECUTE format('SELECT %s FROM (%s) x', v_out, rowbranch.conflicts_sql(e)) USING v_id, v_fork, v_target;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.merge_body(branch text) RETURNS bigint LANGUAGE plpgsql
SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_id int;
  v_source text;
  v_fork bigint;
  v_target int;
  v_applied bigint := 0;
  v_conflicting boolean;
  v_unique text[];
  v_caller oid := rowbranch.writing_role();
  e rowbranch.enabled;
BEGIN
  PERFORM set_config('search_path', rowbranch.key_path(), true);
  SELECT n.layer, n.source INTO v_id, v_source FROM rowbranch.branch_names n WHERE n.name = merge_body.branch FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'branch "%" does not exist', merge_body.branch USING ERRCODE = 'RB404';
  END IF;
  IF v_source IS NULL THEN
    RAISE EXCEPTION 'main has no parent to merge into' USING ERRCODE = 'RB400';
  END IF;
  SELECT b.fork_seq INTO v_fork FROM rowbranch.branch_list b WHERE b.id = v_id;
  SELECT n.layer INTO v_target FROM rowbranch.branch_names n WHERE n.name = v_source FOR NO KEY UPDATE;
  PERFORM 1 FROM rowbranch.branch_list b WHERE b.id = v_target FOR NO KEY UPDATE;
  FOR e IN SELECT * FROM rowbranch.enabled ORDER BY data_rel LOOP
    PERFORM rowbranch.check_merge_grants(v_caller, e, v_id, v_fork, merge_body.branch);
  END LOOP;
  FOR e IN SELECT * FROM rowbranch.enabled ORDER BY data_rel LOOP
    EXECUTE format('SELECT EXISTS (%s)', rowbranch.conflicts_sql(e)) INTO v_conflicting USING v_id, v_fork, v_target;
    IF v_conflicting THEN
      RAISE EXCEPTION 'branch "%" changed rows that its parent changed differently', merge_body.branch
        USING ERRCODE = 'RB409', HINT = format('rowbranch.conflicts(%L) lists them.', merge_body.branch);
    END IF;
  END LOOP;
  FOR e IN SELECT * FROM rowbranch.enabled ORDER BY data_rel LOOP
    PERFORM rowbranch.check_merge_policies(v_caller, e, v_id, v_fork, v_target, merge_body.branch);
  END LOOP;
  FOR e IN SELECT * FROM rowbranch.enabled ORDER BY data_rel LOOP
    SELECT array_agg(DISTINCT u.col) INTO v_unique
      FROM (SELECT x.cols FROM rowbranch.unique_indexes(e.data_rel, e.cols) x
            UNION ALL
            SELECT x.xcols FROM rowbranch.exclusion_constraints(e.data_rel, e.cols) x) x(cols)
      CROSS JOIN unnest(x.cols) u(col);
    IF v_unique IS NULL THEN
      v_applied := v_applied + rowbranch.merge_rows(e, v_id, v_fork, v_target, 'true', 'true', 'c0.rb_dead');
    ELSE
      v_applied := v_applied + rowbranch.merge_rows(e, v_id, v_fork, v_target, 'c0.rb_dead',
                     format('c0.rb_dead OR (c0.rb_old IS NOT NULL AND NOT (ROW(%s)::record OPERATOR(pg_catalog.*=) ROW(%s)::record))',
                            rowbranch.prefixed(v_unique, 'c0'), rowbranch.prefixed(v_unique, '(c0.rb_was)')),
                     'true');
      v_applied := v_applied + rowbranch.merge_rows(e, v_id, v_fork, v_target, 'true', 'NOT c0.rb_dead', 'false');
    END IF;
  END LOOP;
  PERFORM rowbranch.check_merged_unique(v_id, v_fork, v_target);
  PERFORM rowbranch.check_merged_exclusion(v_id, v_fork, v_target);
  PERFORM rowbranch.check_merged_keys(merge_body.branch, v_source, v_id, v_fork, v_target, v_caller);
  PERFORM rowbranch.reset(merge_body.branch, v_id, v_target);
  RETURN v_applied;
END $$;
CREATE FUNCTION rowbranch.merge(branch text) RETURNS bigint LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_merge';
REVOKE EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.merge(text), rowbranch.drop_branch(text), rowbranch.diff(text),
  rowbranch.conflicts(text), rowbranch.branches(), rowbranch.merge_body(text), rowbranch.drop_branch_body(text) FROM PUBLIC;

CREATE FUNCTION rowbranch.merge_rows(e rowbranch.enabled, v_id int, v_fork bigint, v_target int, v_counted text, v_filter text, v_dead text)
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
  v_seq bigint := rowbranch.draw('rowbranch.write_seq');
  v_last_fork bigint := (SELECT max(b.fork_seq) FROM rowbranch.branch_list b WHERE b.parent = v_target);
  v_all int[] := ARRAY(SELECT generate_subscripts(e.cols, 1));
  v_kidx int[] := ARRAY(SELECT array_position(e.cols, k.col) FROM unnest(e.pkcols) WITH ORDINALITY k(col, ord) ORDER BY k.ord);
  v_written int[];
  v_applied bigint;
BEGIN
  SELECT array_agg(k.ord::int ORDER BY k.ord) INTO v_written
    FROM unnest(e.cols) WITH ORDINALITY k(col, ord)
    JOIN pg_attribute a ON a.attrelid = e.data_rel AND quote_ident(a.attname) = k.col AND NOT a.attisdropped
   WHERE a.attgenerated = '';
  EXECUTE format($q$
    WITH c (%1$s, dead, counted) AS MATERIALIZED (SELECT %2$s, %3$s, %4$s FROM (%5$s) c0 WHERE %6$s),
         upd AS (UPDATE %7$s d SET %8$srb_seq = $4, rb_dead = c.dead FROM c WHERE d.rb_branch = $3 AND %9$s
                 RETURNING WITH (OLD AS was) %17$s),
         ins AS (INSERT INTO %7$s AS t (%10$s, rb_branch, rb_seq, rb_dead)
                 SELECT %11$s, $3, $4, c.dead FROM c WHERE NOT EXISTS (SELECT 1 FROM %7$s d WHERE d.rb_branch = $3 AND %9$s)
                 ON CONFLICT (rb_branch, %12$s) DO UPDATE SET %13$s, rb_seq = EXCLUDED.rb_seq, rb_dead = EXCLUDED.rb_dead
                 RETURNING WITH (OLD AS was) %17$s),
         saved AS (INSERT INTO %14$s (%15$s, rb_branch, rb_seq, rb_dead, rb_until)
                   SELECT %16$s, u.rb_branch, u.rb_seq, u.rb_dead, $4 FROM (SELECT * FROM upd UNION ALL SELECT * FROM ins) u
                    WHERE u.rb_seq <= $5 AND u.rb_seq < $4)
    SELECT count(*) FILTER (WHERE c.counted) FROM c
  $q$, (SELECT string_agg('c' || i, ', ' ORDER BY i) FROM unnest(v_all) i), rowbranch.prefixed(e.cols, 'c0'), v_dead, v_counted,
     rowbranch.changes_sql(e), v_filter, e.data_rel,
     (SELECT coalesce(string_agg(format('%s = c.c%s, ', e.cols[i], i), '' ORDER BY i), '') FROM unnest(v_written) i WHERE i <> ALL (v_kidx)),
     rowbranch.slot_match('d', e.pkcols, 'c', 'c', v_kidx),
     (SELECT string_agg(e.cols[i], ', ' ORDER BY i) FROM unnest(v_written) i), rowbranch.slots('c', 'c', v_written),
     array_to_string(e.pkcols, ', '),
     (SELECT string_agg(format('%s = EXCLUDED.%s', e.cols[i], e.cols[i]), ', ' ORDER BY i) FROM unnest(v_written) i),
     e.base_rel, array_to_string(rowbranch.stored_columns(e.data_rel, e.cols), ', '),
     rowbranch.prefixed(rowbranch.stored_columns(e.data_rel, e.cols), 'u'), rowbranch.stored_row_sql(e.data_rel, 'was', false))
    INTO v_applied USING v_id, v_fork, v_target, v_seq, v_last_fork;
  RETURN v_applied;
END $$;

CREATE FUNCTION rowbranch.reset(v_name text, v_id int, v_target int) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_layer int := rowbranch.draw('rowbranch.branch_id_seq');
  e rowbranch.enabled;
BEGIN
  INSERT INTO rowbranch.branch_list VALUES (v_layer, v_target, rowbranch.draw('rowbranch.write_seq'));
  UPDATE rowbranch.branch_names n SET layer = v_layer WHERE n.name = v_name;
  IF NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.parent = v_id) THEN
    FOR e IN SELECT * FROM rowbranch.enabled LOOP
      EXECUTE format('DELETE FROM %s h WHERE h.rb_branch = $1 AND EXISTS (SELECT 1 FROM %s d WHERE d.rb_branch = $2 AND %s) '
                     'AND NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.parent = $1 AND b.id <> $2 '
                     'AND b.fork_seq >= h.rb_seq AND b.fork_seq < h.rb_until)', e.base_rel, e.data_rel, rowbranch.match(e.pkcols, 'd', 'h'))
        USING (SELECT b.parent FROM rowbranch.branch_list b WHERE b.id = v_id), v_id;
    END LOOP;
  END IF;
  PERFORM rowbranch.collect(v_id);
END $$;

CREATE FUNCTION rowbranch.dependent_views(tbl regclass) RETURNS text[] LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_reader text;
BEGIN
  SELECT CASE WHEN c.relkind = 'm' THEN format('materialized view %s', c.oid::regclass)
              ELSE format('rule %I on %s', r.rulename, c.oid::regclass) END
    INTO v_reader
    FROM pg_depend d JOIN pg_rewrite r ON r.oid = d.objid JOIN pg_class c ON c.oid = r.ev_class
   WHERE d.classid = 'pg_rewrite'::regclass AND d.refclassid = 'pg_class'::regclass AND d.refobjid = tbl
     AND NOT (c.relkind = 'v' AND r.rulename = '_RETURN')
   ORDER BY 1 LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION '% refers to table %, which branches do not support', v_reader, tbl USING ERRCODE = 'RB400';
  END IF;
  SELECT format('function %s', p.oid::regprocedure) INTO v_reader
    FROM pg_depend d JOIN pg_proc p ON p.oid = d.objid
   WHERE d.classid = 'pg_proc'::regclass AND d.refclassid = 'pg_class'::regclass AND d.refobjid = tbl
   ORDER BY 1 LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION '% reads table % in a SQL-standard body, which branches do not support', v_reader, tbl USING ERRCODE = 'RB400';
  END IF;
  SELECT format('policy %I on %s', p.polname, p.polrelid::regclass) INTO v_reader
    FROM pg_depend d JOIN pg_policy p ON p.oid = d.objid
   WHERE d.classid = 'pg_policy'::regclass AND d.refclassid = 'pg_class'::regclass AND d.refobjid = tbl AND p.polrelid <> tbl
   ORDER BY 1 LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION '% reads table %, which branches do not support', v_reader, tbl USING ERRCODE = 'RB400';
  END IF;
  RETURN rowbranch.view_definitions(tbl);
END $$;

CREATE FUNCTION rowbranch.view_definitions(tbl regclass) RETURNS text[] LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT array_agg(ARRAY[format('%I.%I', n.nspname, c.relname),
                         format('CREATE OR REPLACE VIEW %I.%I%s AS %s', n.nspname, c.relname,
                                ' WITH (' || (SELECT string_agg(format('%s = %L', split_part(o, '=', 1), substr(o, strpos(o, '=') + 1)), ', ')
                                                FROM unnest(c.reloptions) o) || ')',
                                rtrim(pg_get_viewdef(c.oid), ';'))] ORDER BY c.oid)
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE c.relkind = 'v' AND c.oid <> tbl
     AND c.oid IN (SELECT r.ev_class FROM pg_depend d JOIN pg_rewrite r ON r.oid = d.objid
                    WHERE d.classid = 'pg_rewrite'::regclass AND d.refclassid = 'pg_class'::regclass AND d.refobjid = tbl
                      AND r.rulename = '_RETURN')
$$;

CREATE FUNCTION rowbranch.follow_views(tbl regclass, v_views text[]) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_view text[];
  v_state text;
  v_message text;
BEGIN
  IF v_views IS NULL THEN
    RETURN;
  END IF;
  FOREACH v_view SLICE 1 IN ARRAY v_views LOOP
    BEGIN
      EXECUTE v_view[2];
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_message = MESSAGE_TEXT;
      RAISE EXCEPTION 'view % cannot be made to read table % on the session''s branch', v_view[1], tbl USING ERRCODE = 'RB400',
        DETAIL = format('%s: %s', v_state, v_message);
    END;
  END LOOP;
END $$;

CREATE TABLE rowbranch.foreign_keys (
  child regclass NOT NULL,
  name name NOT NULL,
  parent regclass NOT NULL,
  child_cols text[] NOT NULL,
  parent_cols text[] NOT NULL,
  pf_ops text[] NOT NULL,
  pp_ops text[] NOT NULL,
  ff_ops text[] NOT NULL,
  on_update "char" NOT NULL,
  on_delete "char" NOT NULL,
  deferral "char" NOT NULL DEFAULT 'n',
  validated boolean NOT NULL DEFAULT true,
  child_on boolean NOT NULL DEFAULT true,
  parent_on boolean NOT NULL DEFAULT true,
  delete_set_cols text[],
  comment text,
  disable_restores boolean NOT NULL DEFAULT false,
  match_full boolean NOT NULL DEFAULT false,
  creation_order bigint NOT NULL DEFAULT 0,
  to_primary_key boolean NOT NULL DEFAULT false,
  PRIMARY KEY (child, name)
);
SELECT pg_catalog.pg_extension_config_dump('rowbranch.foreign_keys', '');

CREATE FUNCTION rowbranch.configuration_loaded() RETURNS trigger LANGUAGE c
  AS 'MODULE_PATHNAME', 'rowbranch_configuration_loaded';
REVOKE EXECUTE ON FUNCTION rowbranch.configuration_loaded() FROM PUBLIC;
CREATE TRIGGER rowbranch_configuration_loaded AFTER INSERT ON rowbranch.enabled
  FOR EACH STATEMENT EXECUTE FUNCTION rowbranch.configuration_loaded();
CREATE TRIGGER rowbranch_configuration_loaded AFTER INSERT ON rowbranch.index_names
  FOR EACH STATEMENT EXECUTE FUNCTION rowbranch.configuration_loaded();
CREATE TRIGGER rowbranch_configuration_loaded AFTER INSERT ON rowbranch.foreign_keys
  FOR EACH STATEMENT EXECUTE FUNCTION rowbranch.configuration_loaded();
ALTER TABLE rowbranch.enabled ENABLE ALWAYS TRIGGER rowbranch_configuration_loaded;
ALTER TABLE rowbranch.index_names ENABLE ALWAYS TRIGGER rowbranch_configuration_loaded;
ALTER TABLE rowbranch.foreign_keys ENABLE ALWAYS TRIGGER rowbranch_configuration_loaded;

CREATE FUNCTION rowbranch.comment_foreign_key(v_child oid, v_name name, v_comment text) RETURNS void LANGUAGE sql
SET search_path = pg_catalog AS $$
  UPDATE rowbranch.foreign_keys k SET comment = v_comment WHERE k.child = v_child AND k.name = v_name;
$$;

CREATE FUNCTION rowbranch.constraint_comment(v_data oid, v_name name) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT coalesce((SELECT k.comment FROM rowbranch.foreign_keys k WHERE k.child = v_data AND k.name = v_name),
                  (SELECT m.comment FROM pg_class c JOIN rowbranch.index_names m ON m.storage_name = c.relname
                    WHERE c.oid = rowbranch.constraint_arbiter(v_data, v_name)),
                  obj_description(rowbranch.exclusion_named(v_data, v_name), 'pg_constraint'),
                  (SELECT obj_description(c.oid, 'pg_constraint') FROM pg_constraint c
                    WHERE c.conrelid = v_data AND c.contype = 't' AND c.conname = v_name))
$$;

CREATE UNLOGGED TABLE rowbranch.deferred_checks (
  child oid NOT NULL,
  key oid NOT NULL,
  branch int NOT NULL,
  referenced boolean NOT NULL,
  vals text[] NOT NULL,
  contended boolean NOT NULL DEFAULT false,
  writer oid NOT NULL
);

CREATE UNLOGGED TABLE rowbranch.deferred_triggers (
  child oid NOT NULL,
  key oid NOT NULL,
  trigger oid NOT NULL,
  event int NOT NULL,
  branch text NOT NULL,
  old_row bytea,
  new_row bytea
);

CREATE FUNCTION rowbranch.take_foreign_keys(tbl regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_refused text;
  v_child regclass;
  v_name name;
BEGIN
  SELECT format('foreign key %I on %s', c.conname, c.conrelid::regclass) INTO v_refused
    FROM pg_constraint c JOIN pg_class r ON r.oid = c.conrelid
   WHERE c.contype = 'f' AND c.confrelid = tbl
     AND (c.confupdtype NOT IN ('a', 'r', 'c', 'n', 'd') OR c.confdeltype NOT IN ('a', 'r', 'c', 'n', 'd') OR c.confmatchtype NOT IN ('s', 'f')
          OR c.conperiod OR NOT c.conenforced OR r.relkind <> 'r' OR c.conparentid <> 0)
   ORDER BY 1 LIMIT 1;
  IF FOUND THEN
    RAISE EXCEPTION '% refers to table % with an action or match type that branches do not support', v_refused, tbl
      USING ERRCODE = 'RB400';
  END IF;
  INSERT INTO rowbranch.foreign_keys (child, name, parent, child_cols, parent_cols, pf_ops, pp_ops, ff_ops, on_update, on_delete,
                                      deferral, validated, delete_set_cols, comment, match_full, creation_order, to_primary_key)
  SELECT c.conrelid, c.conname, c.confrelid,
         ARRAY(SELECT quote_ident(a.attname) FROM unnest(c.conkey) WITH ORDINALITY k(attnum, ord)
                 JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = k.attnum ORDER BY k.ord),
         ARRAY(SELECT quote_ident(a.attname) FROM unnest(c.confkey) WITH ORDINALITY k(attnum, ord)
                 JOIN pg_attribute a ON a.attrelid = c.confrelid AND a.attnum = k.attnum ORDER BY k.ord),
         rowbranch.operators(c.conpfeqop), rowbranch.operators(c.conppeqop), rowbranch.operators(c.conffeqop),
         c.confupdtype, c.confdeltype, CASE WHEN NOT c.condeferrable THEN 'n' WHEN c.condeferred THEN 'd' ELSE 'i' END,
         c.convalidated,
         CASE WHEN cardinality(c.confdelsetcols) > 0
              THEN ARRAY(SELECT quote_ident(a.attname) FROM unnest(c.confdelsetcols) WITH ORDINALITY k(attnum, ord)
                           JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = k.attnum ORDER BY k.ord) END,
         obj_description(c.oid, 'pg_constraint'), c.confmatchtype = 'f', c.oid::bigint,
         EXISTS (SELECT 1 FROM pg_index i WHERE i.indexrelid = c.conindid AND i.indisprimary)
    FROM pg_constraint c WHERE c.contype = 'f' AND c.confrelid = tbl;
  FOR v_child, v_name IN SELECT c.conrelid::regclass, c.conname FROM pg_constraint c WHERE c.contype = 'f' AND c.confrelid = tbl LOOP
    EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', v_child, v_name);
  END LOOP;
  INSERT INTO rowbranch.foreign_keys (child, name, parent, child_cols, parent_cols, pf_ops, pp_ops, ff_ops, on_update, on_delete,
                                      validated, child_on, comment, disable_restores, creation_order, to_primary_key)
  SELECT c.conrelid, c.conname, c.confrelid,
         ARRAY(SELECT quote_ident(a.attname) FROM unnest(c.conkey) WITH ORDINALITY k(attnum, ord)
                 JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = k.attnum ORDER BY k.ord),
         ARRAY(SELECT quote_ident(a.attname) FROM unnest(c.confkey) WITH ORDINALITY k(attnum, ord)
                 JOIN pg_attribute a ON a.attrelid = c.confrelid AND a.attnum = k.attnum ORDER BY k.ord),
         rowbranch.operators(c.conpfeqop), rowbranch.operators(c.conppeqop), rowbranch.operators(c.conffeqop),
         c.confupdtype, c.confdeltype, false,
         NOT EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgconstraint = c.oid AND t.tgrelid = c.conrelid AND t.tgenabled = 'D'),
         obj_description(c.oid, 'pg_constraint'), true, c.oid::bigint,
         EXISTS (SELECT 1 FROM pg_index i WHERE i.indexrelid = c.conindid AND i.indisprimary)
    FROM pg_constraint c JOIN pg_class r ON r.oid = c.confrelid
   WHERE c.contype = 'f' AND c.conrelid = tbl AND c.confrelid <> tbl AND NOT c.convalidated AND c.conenforced AND NOT c.condeferrable
     AND NOT c.conperiod AND c.confmatchtype = 's' AND c.confupdtype IN ('a', 'r') AND c.confdeltype IN ('a', 'r')
     AND r.relkind = 'r' AND NOT r.relispartition
     AND NOT EXISTS (SELECT 1 FROM pg_operator o
                      WHERE o.oid = ANY (c.conpfeqop || c.conppeqop || c.conffeqop) AND o.oprnamespace <> 'pg_catalog'::regnamespace);
  FOR v_name IN SELECT k.name FROM rowbranch.foreign_keys k WHERE k.child = tbl AND k.disable_restores ORDER BY k.name LOOP
    EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', tbl, v_name);
  END LOOP;
  UPDATE rowbranch.foreign_keys k SET disable_restores = false WHERE k.parent = tbl AND k.disable_restores;
  FOR v_name IN SELECT t.tgname FROM pg_trigger t
                 WHERE t.tgrelid = tbl
                   AND t.tgfoid IN ('rowbranch.check_plain_child'::regproc, 'rowbranch.check_plain_parent_rows'::regproc,
                                    'rowbranch.refuse_plain_parent_truncate'::regproc) LOOP
    EXECUTE format('DROP TRIGGER %I ON %s', v_name, tbl);
  END LOOP;
  PERFORM rowbranch.defer_plain_keys(tbl, '{}', '{}') FROM pg_class c WHERE c.oid = tbl AND c.relkind = 'r';
END $$;

CREATE FUNCTION rowbranch.follow_foreign_keys(tbl regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  f rowbranch.foreign_keys;
  v_rel regclass;
BEGIN
  FOR f IN SELECT * FROM rowbranch.foreign_keys k
            WHERE k.parent = tbl AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.child) LOOP
    PERFORM rowbranch.watch_plain_child(f);
  END LOOP;
  FOR f IN SELECT * FROM rowbranch.foreign_keys k WHERE k.child = tbl AND k.disable_restores ORDER BY k.name LOOP
    PERFORM rowbranch.watch_plain_parent(f);
  END LOOP;
  FOR v_rel IN SELECT tbl
               UNION SELECT k.parent FROM rowbranch.foreign_keys k WHERE k.child = tbl
               UNION SELECT k.child FROM rowbranch.foreign_keys k WHERE k.parent = tbl LOOP
    IF EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = v_rel) THEN
      PERFORM rowbranch.build_foreign_keys(v_rel);
    END IF;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.build_foreign_keys(rel regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_statement text;
  v_checks text;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.data_rel = rel;
  v_checks := rowbranch.child_checks_sql(rel, rowbranch.pending_sql(e, 'v_rel'), NULL,
                                         format('ROWS FROM (%s) WITH ORDINALITY', replace(rowbranch.pending_sql(e, 'v_rel'), ' AS p(', ' AS (')))
              || rowbranch.referenced_sql(rel, rowbranch.pending_sql(e, 'v_rel'));
  IF EXISTS (SELECT 1 FROM rowbranch.foreign_keys k
              WHERE k.parent = rel AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.child)) THEN
    v_checks := v_checks || format(E'\n      PERFORM rowbranch.check_plain_children(%L::regclass, v_rel, v_branch);', rel);
  END IF;
  v_checks := rowbranch.unless_replica(v_checks);
  v_statement := format($f$
    CREATE OR REPLACE FUNCTION rowbranch.%1$I(v_rel oid, v_branch int) RETURNS void LANGUAGE plpgsql
    SET search_path = pg_catalog, pg_temp AS $b$
    #variable_conflict use_column
    DECLARE
      v_bad text;
      v_restricts boolean;
      v_late text[];
      v_gone text[];
    BEGIN%2$s
      RETURN;
    END $b$
  $f$, 'fkeys_' || substr((SELECT c.relname FROM pg_class c WHERE c.oid = rel), 6), v_checks);
  PERFORM rowbranch.build_key_holds(rel);
  PERFORM rowbranch.sync_deferred_keys(rel);
  EXECUTE rowbranch.with_quoted_body(v_statement);
  PERFORM rowbranch.build_checks(rel);
END $$;

CREATE FUNCTION rowbranch.build_key_holds(rel regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_suffix text := substr((SELECT c.relname FROM pg_class c WHERE c.oid = rel), 6);
  v_pending text;
  v_referenced text[];
  v_holds text;
  v_spec text;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.data_rel = rel;
  v_pending := rowbranch.pending_sql(e, 'v_rel');
  v_holds := format(E'\n      IF v_branch = 1 THEN%s\n      ELSE%s%s\n      END IF;', rowbranch.main_holds_sql(e, v_pending, 'o'),
                    rowbranch.row_holds_sql(e, v_pending), rowbranch.parent_holds_sql(e, v_pending));
  v_holds := rowbranch.parent_holds_sql(e, v_pending, true) || v_holds;
  EXECUTE rowbranch.with_quoted_body(format($f$
    CREATE OR REPLACE FUNCTION rowbranch.%1$I(v_rel oid, v_branch int) RETURNS void LANGUAGE plpgsql
    SET search_path = pg_catalog, pg_temp AS $b$
    BEGIN%2$s
      RETURN;
    END $b$
  $f$, 'holds_' || v_suffix, v_holds));
  FOR v_spec IN SELECT format('DROP FUNCTION %s', p.oid::regprocedure) FROM pg_proc p
                 WHERE p.pronamespace = 'rowbranch'::regnamespace AND p.proname = 'removed_' || v_suffix LOOP
    EXECUTE v_spec;
  END LOOP;
  v_referenced := ARRAY(SELECT c FROM unnest(e.cols) WITH ORDINALITY u(c, i)
                         WHERE EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.parent = rel AND c = ANY (k.parent_cols)) ORDER BY i);
  IF cardinality(v_referenced) BETWEEN 1 AND 98 THEN
    EXECUTE format('CREATE FUNCTION rowbranch.%I(oid, int, %s) RETURNS boolean LANGUAGE sql VOLATILE RETURN %s', 'removed_' || v_suffix,
                   (SELECT string_agg(format_type(a.atttypid, a.atttypmod), ', ' ORDER BY u.i)
                      FROM unnest(v_referenced) WITH ORDINALITY u(c, i)
                      JOIN pg_attribute a ON a.attrelid = rel AND quote_ident(a.attname) = u.c AND NOT a.attisdropped),
                   coalesce((SELECT string_agg(format('rowbranch.hold_key($1, %s, true, %s)', CASE WHEN h.plain THEN '0' ELSE '$2' END,
                                                      h.hashes), ' AND ' ORDER BY h.plain DESC)
                               FROM (SELECT h.plain, string_agg(DISTINCT h.hash, ', ')
                                       FROM (SELECT rowbranch.has_plain_watch(k),
                                                    rowbranch.key_hash_sql(k, ARRAY(SELECT format('$%s', array_position(v_referenced, c) + 2)
                                                                                     FROM unnest(k.parent_cols) WITH ORDINALITY u(c, j) ORDER BY j), false)
                                               FROM rowbranch.foreign_keys k
                                              WHERE k.parent = rel AND k.parent_on
                                                AND (EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.child)
                                                     OR rowbranch.has_plain_watch(k))) h(plain, hash)
                                      GROUP BY h.plain) h(plain, hashes)), 'true'));
  END IF;
END $$;

CREATE FUNCTION rowbranch.has_plain_watch(f rowbranch.foreign_keys) RETURNS boolean LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_proc p ON p.oid = t.tgfoid
                  WHERE t.tgrelid = f.child AND p.proname = 'check_plain_child' AND p.pronamespace = 'rowbranch'::regnamespace)
$$;

CREATE FUNCTION rowbranch.parent_holds_sql(e rowbranch.enabled, v_rows text, v_plain boolean DEFAULT false) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT coalesce(string_agg(format(E'\n        PERFORM rowbranch.hold_key(%L::regclass, %s, true, %s) FROM %s WHERE p.op <> 1 AND %s AND (p.op = 3 OR %s);',
                                    e.data_rel::text, CASE WHEN v_plain THEN '0' ELSE 'v_branch' END, h.hash, v_rows, h.held, h.changed),
                             '' ORDER BY h.hash), '')
    FROM (SELECT DISTINCT
                 rowbranch.key_hash_sql(k, ARRAY(SELECT format('p.o%s', i) FROM unnest(s.side) WITH ORDINALITY u(i, j) ORDER BY j), false) AS hash,
                 (SELECT string_agg(format('p.o%s IS NOT NULL', i), ' AND ') FROM unnest(s.side) i) AS held,
                 rowbranch.changed_sql(s.side, k.pp_ops) AS changed
            FROM rowbranch.foreign_keys k
            CROSS JOIN LATERAL (SELECT ARRAY(SELECT array_position(e.cols, c) FROM unnest(k.parent_cols) WITH ORDINALITY u(c, j) ORDER BY j)) s(side)
           WHERE k.parent = e.data_rel AND k.parent_on
             AND CASE WHEN v_plain THEN rowbranch.has_plain_watch(k)
                      ELSE EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.child) END) h
$$;

CREATE FUNCTION rowbranch.main_holds_sql(e rowbranch.enabled, v_rows text, v_side text) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT format(E'\n        PERFORM 1 FROM (SELECT %s.* FROM %s CROSS JOIN LATERAL (SELECT %s) o CROSS JOIN LATERAL (SELECT %s) n '
                'WHERE p.op <> 1 AND (p.op = 3 OR (%s) IS NOT TRUE%s)) k JOIN %s d ON d.rb_branch = 1 AND %s FOR UPDATE OF d;',
                v_side, v_rows, s.olds, s.news, rowbranch.key_equal(e.data_rel, 'o', 'n'), c.changed, e.data_rel,
                rowbranch.key_equal(e.data_rel, 'd', 'k'))
    FROM (SELECT string_agg(format('p.o%s AS %s', array_position(e.cols, c), c), ', ' ORDER BY j),
                 string_agg(format('p.n%s AS %s', array_position(e.cols, c), c), ', ' ORDER BY j)
            FROM unnest(e.pkcols) WITH ORDINALITY u(c, j)) s(olds, news)
    CROSS JOIN (SELECT string_agg(DISTINCT ' OR ' || rowbranch.changed_sql(
                                    ARRAY(SELECT array_position(e.cols, c) FROM unnest(k.parent_cols) WITH ORDINALITY u(c, j) ORDER BY j), k.pp_ops), '')
                  FROM rowbranch.foreign_keys k
                 WHERE k.parent = e.data_rel AND k.parent_on AND EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.child)) c(changed)
$$;

CREATE FUNCTION rowbranch.row_holds_sql(e rowbranch.enabled, v_rows text) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT format(E'\n        PERFORM rowbranch.hold_removed_row(%L::regclass, $2, %s) FROM %s CROSS JOIN LATERAL (SELECT %s) o '
                'CROSS JOIN LATERAL (SELECT %s) n WHERE p.op <> 1 AND (p.op = 3 OR (%s) IS NOT TRUE);',
                e.data_rel::text, s.keys, v_rows, s.olds, s.news, rowbranch.key_equal(e.data_rel, 'o', 'n'))
    FROM (SELECT string_agg(format('p.o%s AS %s', array_position(e.cols, c), c), ', ' ORDER BY j),
                 string_agg(format('p.n%s AS %s', array_position(e.cols, c), c), ', ' ORDER BY j),
                 string_agg(format('o.%s', c), ', ' ORDER BY j)
            FROM unnest(e.pkcols) WITH ORDINALITY u(c, j)) s(olds, news, keys)
$$;

CREATE FUNCTION rowbranch.key_hash_sql(f rowbranch.foreign_keys, v_terms text[], v_child boolean) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT format('rowbranch.key_hash(%s, %s)', hashtext(array_to_string(f.parent_cols, ',')),
                CASE WHEN bool_and(h.procs IS NOT NULL)
                     THEN string_agg(format('%s(%s%s)', CASE WHEN v_child THEN h.procs[2] ELSE h.procs[1] END, u.term,
                                            (SELECT format(' COLLATE %I.%I', n.nspname, c.collname)
                                               FROM pg_collation c JOIN pg_namespace n ON n.oid = c.collnamespace WHERE c.oid = pa.attcollation)),
                                     ', ' ORDER BY u.j)
                     ELSE '0' END)
    FROM unnest(f.parent_cols, f.child_cols, f.pf_ops, v_terms) WITH ORDINALITY u(pcol, ccol, op, term, j)
    JOIN pg_attribute pa ON pa.attrelid = f.parent AND quote_ident(pa.attname) = u.pcol AND NOT pa.attisdropped
    JOIN pg_attribute ca ON ca.attrelid = f.child AND quote_ident(ca.attname) = u.ccol AND NOT ca.attisdropped
    LEFT JOIN LATERAL (
      SELECT ARRAY[format('pg_catalog.%I', lp.proname), format('pg_catalog.%I', rp.proname)] AS procs
        FROM pg_operator o
        JOIN pg_namespace n ON n.oid = o.oprnamespace AND format('OPERATOR(%I.%s)', n.nspname, o.oprname) = u.op
        JOIN pg_amop ao ON ao.amopopr = o.oid AND ao.amopstrategy = 1 AND ao.amopmethod = (SELECT m.oid FROM pg_am m WHERE m.amname = 'hash')
        JOIN pg_amproc la ON la.amprocfamily = ao.amopfamily AND la.amproclefttype = o.oprleft AND la.amprocrighttype = o.oprleft AND la.amprocnum = 1
        JOIN pg_amproc ra ON ra.amprocfamily = ao.amopfamily AND ra.amproclefttype = o.oprright AND ra.amprocrighttype = o.oprright AND ra.amprocnum = 1
        JOIN pg_proc lp ON lp.oid = la.amproc AND lp.pronamespace = 'pg_catalog'::regnamespace
        JOIN pg_proc rp ON rp.oid = ra.amproc AND rp.pronamespace = 'pg_catalog'::regnamespace
       WHERE o.oprleft = rowbranch.compared_type(pa.atttypid) AND o.oprright = rowbranch.compared_type(ca.atttypid)
       ORDER BY ao.amopfamily
       LIMIT 1) h ON true
$$;

CREATE FUNCTION rowbranch.compared_type(v_type oid) RETURNS oid LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT CASE WHEN b.typtype = 'e' THEN 'anyenum'::regtype WHEN b.oid = 'varchar'::regtype THEN 'text'::regtype ELSE b.oid END
    FROM pg_type t JOIN pg_type b ON b.oid = CASE WHEN t.typtype = 'd' THEN t.typbasetype ELSE t.oid END
   WHERE t.oid = v_type
$$;

CREATE FUNCTION rowbranch.sync_deferred_keys(rel regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_names name[];
  v_deferrals "char"[];
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.data_rel = rel;
  SELECT coalesce(array_agg(k.name ORDER BY k.name), '{}'), coalesce(array_agg(k.deferral ORDER BY k.name), '{}')
    INTO v_names, v_deferrals
    FROM (SELECT k.name, k.deferral FROM rowbranch.foreign_keys k
           WHERE k.child = rel AND k.deferral <> 'n' AND EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.parent)
          UNION ALL
          SELECT u.index_name, u.deferral FROM rowbranch.deferred_uniques(rel, e.cols) u
          UNION ALL
          SELECT x.constraint_name, x.deferral FROM rowbranch.exclusion_constraints(rel, e.cols) x WHERE x.deferral <> 'n'
          UNION ALL
          SELECT c.conname, (CASE WHEN NOT t.tgdeferrable THEN 'N' WHEN t.tginitdeferred THEN 'D' ELSE 'I' END)::"char"
            FROM pg_trigger t JOIN pg_constraint c ON c.oid = t.tgconstraint
           WHERE t.tgrelid = rel AND NOT t.tgisinternal AND t.tgname NOT LIKE 'rowbranch\_%') k;
  PERFORM rowbranch.defer_keys(e.user_rel, rel, v_names, v_deferrals);
  PERFORM rowbranch.sync_plain_deferrals(c.child)
     FROM (SELECT DISTINCT k.child FROM rowbranch.foreign_keys k
            WHERE k.parent = rel AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.child)) c;
END $$;

CREATE FUNCTION rowbranch.sync_plain_deferrals(v_child regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_names name[];
  v_deferrals "char"[];
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = v_child AND c.relkind = 'r')
     OR EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = v_child) THEN
    RETURN;
  END IF;
  SELECT coalesce(array_agg(k.name ORDER BY k.name), '{}'), coalesce(array_agg(k.deferral ORDER BY k.name), '{}')
    INTO v_names, v_deferrals
    FROM rowbranch.foreign_keys k
   WHERE k.child = v_child AND k.deferral <> 'n' AND EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.parent);
  PERFORM rowbranch.defer_plain_keys(v_child, v_names, v_deferrals);
END $$;

CREATE FUNCTION rowbranch.defer_plain_keys(v_child regclass, v_names name[], v_deferrals "char"[]) RETURNS void
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_defer_plain_keys';
REVOKE EXECUTE ON FUNCTION rowbranch.sync_plain_deferrals(regclass), rowbranch.defer_plain_keys(regclass, name[], "char"[]) FROM PUBLIC;

CREATE FUNCTION rowbranch.child_check_sql(e rowbranch.enabled, f rowbranch.foreign_keys, v_branch_expr text, v_rows text, v_into text,
                                          v_mode text DEFAULT 'first', v_main boolean DEFAULT false)
RETURNS text LANGUAGE plpgsql STABLE AS $$
DECLARE
  v_keys int[] := ARRAY(SELECT array_position(e.cols, c) FROM unnest(e.pkcols) WITH ORDINALITY u(c, j) ORDER BY j);
BEGIN
  RETURN format($q$
      WITH %1$sv AS MATERIALIZED (%2$s)
      SELECT %3$s%4$s FROM v WHERE NOT %5$s%6$s$q$,
    CASE WHEN v_main THEN ''
         ELSE format('ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of(%s, 9223372036854775807)), ', v_branch_expr) END,
    rowbranch.child_values_sql(e, f, v_rows, CASE WHEN v_mode = 'late' THEN v_keys ELSE '{}' END),
    CASE WHEN v_mode = 'late' THEN format('array_agg(ARRAY[%s])', (SELECT string_agg(format('rowbranch.value_text(v.q%s)', j), ', ' ORDER BY j)
                                                                     FROM generate_subscripts(v_keys, 1) j))
         ELSE rowbranch.found_sql(cardinality(f.child_cols), v_mode) END,
    v_into,
    rowbranch.referenced_row_sql(f, v_main, true),
    CASE WHEN v_mode = 'late' THEN '' ELSE ' LIMIT 1' END);
END $$;

CREATE FUNCTION rowbranch.child_values_sql(e rowbranch.enabled, f rowbranch.foreign_keys, v_rows text, v_keys int[]) RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT format('SELECT DISTINCT %s%s FROM %s WHERE p.op <> 3 AND %s AND (p.op = 1 OR %s)',
                (SELECT string_agg(format('p.n%s AS k%s', s, j), ', ' ORDER BY j) FROM unnest(v.side) WITH ORDINALITY u(s, j)),
                (SELECT string_agg(format(', p.n%s AS q%s', s, j), '' ORDER BY j) FROM unnest(v_keys) WITH ORDINALITY u(s, j)),
                v_rows,
                rowbranch.key_held_sql(ARRAY(SELECT format('p.n%s', s) FROM unnest(v.side) WITH ORDINALITY u(s, j) ORDER BY j), f.match_full),
                rowbranch.changed_sql(v.side, f.ff_ops))
    FROM (SELECT ARRAY(SELECT array_position(e.cols, c) FROM unnest(f.child_cols) WITH ORDINALITY u(c, j) ORDER BY j)) v(side)
$$;

CREATE FUNCTION rowbranch.referenced_row_sql(f rowbranch.foreign_keys, v_main boolean, v_per_level boolean) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN v_main THEN format('EXISTS (SELECT 1 FROM %s d WHERE d.rb_branch = 1 AND NOT d.rb_dead AND %s FOR KEY SHARE OF d)', f.parent, m.cond)
              ELSE rowbranch.visible_sql(f.parent, m.cond, 'ch', v_per_level) END
    FROM (SELECT rowbranch.key_match(f.parent_cols, f.pf_ops, 'd', 'v', false)) m(cond)
$$;

CREATE FUNCTION rowbranch.found_sql(v_count int, v_mode text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format(CASE WHEN v_mode = 'late' THEN 'array_agg(ARRAY[%s])' ELSE 'concat_ws('', '', %s)' END,
                string_agg(format('rowbranch.value_text(v.k%s)', j), ', ' ORDER BY j))
    FROM generate_series(1, v_count) j
$$;

CREATE FUNCTION rowbranch.parent_check_sql(e rowbranch.enabled, f rowbranch.foreign_keys, v_branch_expr text, v_rows text, v_into text,
                                           v_mode text DEFAULT 'first', v_all boolean DEFAULT false)
RETURNS text LANGUAGE plpgsql STABLE AS $$
DECLARE
  v_side int[] := ARRAY(SELECT array_position(e.cols, c) FROM unnest(f.parent_cols) WITH ORDINALITY u(c, j) ORDER BY j);
BEGIN
  RETURN format($q$
      WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of(%1$s, 9223372036854775807)),
           v AS MATERIALIZED (%2$s)
      SELECT %3$s%4$s FROM v WHERE %5$s AND %6$s%7$s$q$,
    v_branch_expr,
    rowbranch.parent_values_sql(e, f, v_rows),
    CASE WHEN v_all THEN format('array_agg(ARRAY[%s, v.no_action::text])',
                                (SELECT string_agg(format('rowbranch.value_text(v.k%s)', j), ', ' ORDER BY j) FROM generate_subscripts(v_side, 1) j))
         WHEN v_mode = 'late' THEN rowbranch.found_sql(cardinality(v_side), v_mode)
         ELSE rowbranch.found_sql(cardinality(v_side), v_mode) || ', v.restricts' END,
    v_into,
    format(CASE v_mode WHEN 'late' THEN 'v.waits AND NOT %s' WHEN 'restrict' THEN 'NOT v.waits AND NOT (v.no_action AND %s)'
                       ELSE 'NOT (v.no_action AND %s)' END,
           rowbranch.visible_sql(e.data_rel, rowbranch.key_match(f.parent_cols, f.pp_ops, 'd', 'v', false), 'ch')),
    rowbranch.visible_sql(f.child, rowbranch.key_match(f.child_cols, f.pf_ops, 'd', 'v', true), 'ch'),
    CASE WHEN v_mode = 'late' THEN '' ELSE ' LIMIT 1' END);
END $$;

CREATE FUNCTION rowbranch.parent_values_sql(e rowbranch.enabled, f rowbranch.foreign_keys, v_rows text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format('SELECT DISTINCT %s, (p.op = 3 AND %s OR p.op = 2 AND %s) AS waits, (p.op = 3 AND %s OR p.op = 2 AND %s) AS no_action, '
                '(p.op = 3 AND %s OR p.op = 2 AND %s) AS restricts '
                'FROM %s WHERE p.op <> 1 AND %s AND (p.op = 3 OR %s)',
                (SELECT string_agg(format('p.o%s AS k%s', s, j), ', ' ORDER BY j) FROM unnest(v.side) WITH ORDINALITY u(s, j)),
                (f.on_delete = 'a')::text, (f.on_update = 'a')::text,
                (f.on_delete = 'a' OR v.child_enabled AND f.on_delete IN ('c', 'n', 'd'))::text,
                (f.on_update = 'a' OR v.child_enabled AND f.on_update IN ('c', 'n', 'd'))::text,
                (f.on_delete = 'r')::text, (f.on_update = 'r')::text,
                v_rows,
                (SELECT string_agg(format('p.o%s IS NOT NULL', s), ' AND ') FROM unnest(v.side) s),
                rowbranch.changed_sql(v.side, f.pp_ops))
    FROM (SELECT ARRAY(SELECT array_position(e.cols, c) FROM unnest(f.parent_cols) WITH ORDINALITY u(c, j) ORDER BY j),
                 EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = f.child)) v(side, child_enabled)
$$;

CREATE FUNCTION rowbranch.latest_check_sql(f rowbranch.foreign_keys, v_referenced boolean, v_slots text, v_values text) RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT format($c$
      IF rowbranch.keeps_snapshot() THEN
        SELECT array_agg(ARRAY[%1$s]) INTO v_late FROM (%2$s) v;
        IF v_late IS NOT NULL THEN
          PERFORM rowbranch.check_latest(%3$L::regclass::oid, %4$L, v_branch, %5$L, v_late);
        END IF;
      END IF;$c$, v_slots, v_values, f.child::text, f.name, v_referenced)
$$;

CREATE FUNCTION rowbranch.unique_indexes(tbl regclass, v_cols text[])
RETURNS TABLE (index_name name, nnd boolean, uidx int[], ucols text[], index_oid oid, cols text[]) LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT rowbranch.user_index_name(i.indexrelid), i.indnullsnotdistinct,
         CASE WHEN t.plain THEN ARRAY(SELECT array_position(v_cols, u.c) FROM unnest(t.labels) WITH ORDINALITY u(c, o) ORDER BY u.o) END,
         t.labels, i.indexrelid, t.cols
    FROM pg_index i
    JOIN pg_class ic ON ic.oid = i.indexrelid
    CROSS JOIN LATERAL rowbranch.index_terms(i.indexrelid, NULL) t
   WHERE i.indrelid = tbl AND i.indisunique AND NOT i.indisprimary
   ORDER BY ic.relname
$$;

CREATE FUNCTION rowbranch.deferred_uniques(tbl regclass, v_cols text[])
RETURNS TABLE (index_name name, nnd boolean, uidx int[], ucols text[], index_oid oid, deferral "char") LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT m.user_name, i.indnullsnotdistinct,
         ARRAY(SELECT array_position(v_cols, u.c) FROM unnest(t.labels) WITH ORDINALITY u(c, o) ORDER BY u.o),
         t.labels, i.indexrelid, m.deferral
    FROM pg_index i
    JOIN pg_class ic ON ic.oid = i.indexrelid
    JOIN rowbranch.index_names m ON m.storage_name = ic.relname AND ic.relnamespace = 'rowbranch'::regnamespace
    CROSS JOIN LATERAL rowbranch.index_terms(i.indexrelid, NULL) t
   WHERE i.indrelid = tbl AND NOT i.indisunique AND m.deferral <> 'n'
   ORDER BY ic.relname
$$;

CREATE FUNCTION rowbranch.index_deferral(v_index oid) RETURNS "char" LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT coalesce((SELECT m.deferral FROM pg_class c JOIN rowbranch.index_names m ON m.storage_name = c.relname
                    WHERE c.oid = v_index AND c.relnamespace = 'rowbranch'::regnamespace), 'n')
$$;

CREATE FUNCTION rowbranch.unique_late_sql(tbl regclass, v_ucols text[], v_nnd boolean) RETURNS text
LANGUAGE plpgsql STABLE SET search_path = pg_catalog AS $$
BEGIN
  RETURN (SELECT format($c$
        WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of($1, 9223372036854775807)),
             v AS MATERIALIZED (SELECT DISTINCT %1$s
                                  FROM (SELECT pg_catalog.array_agg(u.slot ORDER BY u.o) AS slots
                                          FROM pg_catalog.unnest($2) WITH ORDINALITY u(slot, o)
                                         GROUP BY (u.o - 1) / pg_catalog.array_length($2, 2)) r)
        SELECT concat_ws(', ', %2$s)
          FROM v
          JOIN ch ON true
          CROSS JOIN LATERAL (SELECT * FROM %3$s d WHERE d.rb_branch = ch.branch_id AND %4$s AND NOT d.rb_dead AND %5$s OFFSET 0) d
         WHERE %6$s NOT EXISTS (SELECT 1 FROM ch c2
                             CROSS JOIN LATERAL (SELECT 1 FROM %3$s d2 WHERE d2.rb_branch = c2.branch_id AND %7$s AND %8$s OFFSET 0) d2
                            WHERE c2.depth < ch.depth)
         GROUP BY %9$s HAVING count(*) > 1
         LIMIT 1$c$,
    rowbranch.typed_slots(tbl, v_ucols, false, 'r.slots'),
    (SELECT string_agg(format('coalesce(rowbranch.value_text(v.k%s), %L)', o, 'null'), ', ' ORDER BY o) FROM generate_subscripts(v_ucols, 1) o),
    rowbranch.versions_sql(format('rowbranch.%I', c.relname), format('rowbranch.%I', 'base_' || substr(c.relname, 6)), e.cols),
    rowbranch.valid_sql('d', 'ch.bound'),
    (SELECT string_agg(CASE WHEN v_nnd THEN format('(rowbranch.same(d.%1$s, v.k%2$s) OR d.%1$s IS NULL AND v.k%2$s IS NULL)', u.c, u.o)
                            ELSE format('rowbranch.same(d.%s, v.k%s)', u.c, u.o) END, ' AND ' ORDER BY u.o)
       FROM unnest(v_ucols) WITH ORDINALITY u(c, o)),
    CASE WHEN v_nnd THEN '' ELSE (SELECT string_agg(format('v.k%s IS NOT NULL AND ', o), '') FROM generate_subscripts(v_ucols, 1) o) END,
    rowbranch.match(e.pkcols, 'd2', 'd'), rowbranch.valid_sql('d2', 'c2.bound'),
    (SELECT string_agg(format('v.k%s', o), ', ' ORDER BY o) FROM generate_subscripts(v_ucols, 1) o))
    FROM pg_class c JOIN rowbranch.enabled e ON e.data_rel = c.oid WHERE c.oid = tbl);
END $$;

CREATE FUNCTION rowbranch.check_late_unique(v_child oid, v_name name, v_branch int, v_vals text[], v_contended boolean DEFAULT false)
RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_dup text := rowbranch.late_duplicate(v_child, v_name, v_branch, v_vals, v_contended);
BEGIN
  IF v_dup IS NOT NULL THEN
    RAISE EXCEPTION 'duplicate key value violates unique constraint "%"', v_name USING ERRCODE = 'unique_violation',
      CONSTRAINT = v_name, DETAIL = format('Key (%s)=(%s) already exists.', (
        SELECT array_to_string(u.ucols, ', ')
          FROM rowbranch.enabled e CROSS JOIN LATERAL rowbranch.deferred_uniques(e.data_rel, e.cols) u
         WHERE e.data_rel = v_child AND u.index_name = v_name), v_dup),
      SCHEMA = rowbranch.user_schema(v_child), TABLE = rowbranch.user_name(v_child);
  END IF;
END $$;
REVOKE EXECUTE ON FUNCTION rowbranch.check_late_unique(oid, name, int, text[], boolean) FROM PUBLIC;

CREATE FUNCTION rowbranch.late_duplicate(v_child oid, v_name name, v_branch int, v_vals text[], v_contended boolean) RETURNS text
LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  e rowbranch.enabled;
  x record;
  v_dup text;
BEGIN
  SELECT * INTO e FROM rowbranch.enabled y WHERE y.data_rel = v_child;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  SELECT * INTO x FROM rowbranch.deferred_uniques(v_child, e.cols) u WHERE u.index_name = v_name;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  PERFORM set_config('search_path', (
    SELECT concat_ws(', ', 'pg_catalog', string_agg(DISTINCT quote_ident(n.nspname), ', '), 'pg_temp')
      FROM pg_index i
      CROSS JOIN LATERAL unnest(i.indclass::oid[]) k(opclass)
      JOIN pg_opclass oc ON oc.oid = k.opclass
      JOIN pg_amop ao ON ao.amopfamily = oc.opcfamily AND ao.amoplefttype = oc.opcintype
                     AND ao.amoprighttype = oc.opcintype AND ao.amopstrategy = 3
      JOIN pg_operator o ON o.oid = ao.amopopr
      JOIN pg_namespace n ON n.oid = o.oprnamespace AND n.nspname <> 'pg_catalog'
     WHERE i.indexrelid = x.index_oid), true);
  IF v_contended THEN
    v_dup := rowbranch.unique_wait(x.index_oid, v_branch, v_vals);
  END IF;
  IF v_dup IS NULL THEN
    EXECUTE rowbranch.unique_late_sql(v_child, x.ucols, x.nnd) INTO v_dup USING v_branch, v_vals;
  END IF;
  RETURN v_dup;
END $$;
REVOKE EXECUTE ON FUNCTION rowbranch.late_duplicate(oid, name, int, text[], boolean) FROM PUBLIC;

CREATE FUNCTION rowbranch.unique_dup_sql(tbl regclass, v_cols text[], v_pk text[], v_rows text, v_branch text, v_into text,
                                         v_nnd boolean, v_uidx int[], v_ucols text[]) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT format($c$
        WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of(%1$s, 9223372036854775807)),
             v AS MATERIALIZED (SELECT DISTINCT %2$s FROM %3$s
                                 WHERE p.op <> 3 AND (p.op = 1 OR %4$s)%5$s)
        SELECT concat_ws(', ', %6$s)%7$s
          FROM v
          JOIN ch ON ch.depth > 0
          CROSS JOIN LATERAL (SELECT * FROM %8$s d WHERE d.rb_branch = ch.branch_id AND %11$s AND NOT d.rb_dead AND %9$s OFFSET 0) d
         WHERE NOT EXISTS (SELECT 1 FROM ch c2
                             CROSS JOIN LATERAL (SELECT 1 FROM %8$s d2 WHERE d2.rb_branch = c2.branch_id AND %12$s AND %10$s OFFSET 0) d2
                            WHERE c2.depth < ch.depth)
         LIMIT 1$c$,
    v_branch,
    (SELECT string_agg(format('p.n%s AS u%s', s, o), ', ' ORDER BY o) FROM unnest(v_uidx) WITH ORDINALITY u(s, o)),
    v_rows, rowbranch.slots_differ('p', 'n', 'p', 'o', v_uidx),
    CASE WHEN v_nnd THEN '' ELSE (SELECT string_agg(format(' AND p.n%s IS NOT NULL', s), '') FROM unnest(v_uidx) s) END,
    (SELECT string_agg(format('coalesce(rowbranch.value_text(v.u%s), %L)', o, 'null'), ', ' ORDER BY o) FROM generate_subscripts(v_uidx, 1) o),
    v_into,
    rowbranch.versions_sql(format('rowbranch.%I', c.relname), format('rowbranch.%I', 'base_' || substr(c.relname, 6)), v_cols),
    (SELECT string_agg(CASE WHEN v_nnd THEN format('(rowbranch.same(d.%1$s, v.u%2$s) OR d.%1$s IS NULL AND v.u%2$s IS NULL)', u.c, u.o)
                            ELSE format('rowbranch.same(d.%s, v.u%s)', u.c, u.o) END, ' AND ' ORDER BY u.o)
       FROM unnest(v_ucols) WITH ORDINALITY u(c, o)),
    rowbranch.match(v_pk, 'd2', 'd'), rowbranch.valid_sql('d', 'ch.bound'), rowbranch.valid_sql('d2', 'c2.bound'))
    FROM pg_class c WHERE c.oid = tbl
$$;

CREATE FUNCTION rowbranch.unique_held_sql(tbl regclass, v_cols text[], v_pk text[], v_ucols text[], v_index oid, OUT v_query text, OUT v_args text)
RETURNS record LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  WITH k AS (SELECT u.c, u.o, format('OPERATOR(%I.%s)', ln.nspname, lo.oprname) AS lt, format('OPERATOR(%I.%s)', gn.nspname, go.oprname) AS gt,
                    format('OPERATOR(%I.%s)', len.nspname, leo.oprname) AS le, format('OPERATOR(%I.%s)', gen.nspname, geo.oprname) AS ge
               FROM unnest(v_ucols) WITH ORDINALITY u(c, o)
               JOIN pg_index i ON i.indexrelid = v_index
               JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = i.indkey[u.o]
               JOIN pg_opclass oc ON oc.oid = i.indclass[u.o] AND oc.opcdefault AND oc.opcintype = a.atttypid
               JOIN pg_am am ON am.oid = oc.opcmethod AND am.amname = 'btree'
               JOIN pg_amop l ON l.amopfamily = oc.opcfamily AND l.amoplefttype = a.atttypid AND l.amoprighttype = a.atttypid AND l.amopstrategy = 1
               JOIN pg_operator lo ON lo.oid = l.amopopr JOIN pg_namespace ln ON ln.oid = lo.oprnamespace
               JOIN pg_amop le ON le.amopfamily = oc.opcfamily AND le.amoplefttype = a.atttypid AND le.amoprighttype = a.atttypid AND le.amopstrategy = 2
               JOIN pg_operator leo ON leo.oid = le.amopopr JOIN pg_namespace len ON len.oid = leo.oprnamespace
               JOIN pg_amop ge ON ge.amopfamily = oc.opcfamily AND ge.amoplefttype = a.atttypid AND ge.amoprighttype = a.atttypid AND ge.amopstrategy = 4
               JOIN pg_operator geo ON geo.oid = ge.amopopr JOIN pg_namespace gen ON gen.oid = geo.oprnamespace
               JOIN pg_amop g ON g.amopfamily = oc.opcfamily AND g.amoplefttype = a.atttypid AND g.amoprighttype = a.atttypid AND g.amopstrategy = 5
               JOIN pg_operator go ON go.oid = g.amopopr JOIN pg_namespace gn ON gn.oid = go.oprnamespace
              WHERE i.indcollation[u.o] = a.attcollation AND i.indkey[u.o] > 0 AND u.c = ANY (v_cols))
  SELECT format($c$
        WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of($1, 9223372036854775807))
        SELECT 'held'
          FROM ch
          CROSS JOIN LATERAL (SELECT d FROM %1$s d WHERE d.rb_branch = ch.branch_id AND %2$s AND NOT d.rb_dead AND %3$s OFFSET 0) x(r)
         WHERE ch.depth > 0
           AND NOT EXISTS (SELECT 1 FROM ch c2
                             CROSS JOIN LATERAL (SELECT 1 FROM %1$s d2 WHERE d2.rb_branch = c2.branch_id AND %4$s AND %5$s OFFSET 0) d2
                            WHERE c2.depth < ch.depth)
         LIMIT 1$c$,
           rowbranch.versions_sql(format('rowbranch.%I', c.relname), format('rowbranch.%I', 'base_' || substr(c.relname, 6)), v_cols),
           rowbranch.valid_sql('d', 'ch.bound'),
           (SELECT string_agg(format('d.%1$s %2$s $%3$s AND d.%1$s %4$s $%5$s', k.c, k.ge, 2 * k.o, k.le, 2 * k.o + 1), ' AND ' ORDER BY k.o) FROM k),
           rowbranch.valid_sql('d2', 'c2.bound'), rowbranch.match(v_pk, 'd2', '(x.r)')),
         (SELECT string_agg(format('(SELECT n.%1$s FROM rb_new n WHERE n.rb_seq = vars.v_seq AND NOT n.rb_dead AND n.%1$s IS NOT NULL ORDER BY n.%1$s USING %2$s LIMIT 1), '
                                   '(SELECT n.%1$s FROM rb_new n WHERE n.rb_seq = vars.v_seq AND NOT n.rb_dead AND n.%1$s IS NOT NULL ORDER BY n.%1$s USING %3$s LIMIT 1)',
                                   k.c, k.lt, k.gt), ', ' ORDER BY k.o) FROM k)
    FROM pg_class c
   WHERE c.oid = tbl AND (SELECT count(*) FROM k) = cardinality(v_ucols)
$$;

CREATE FUNCTION rowbranch.expr_dup_sql(tbl regclass, v_cols text[], v_pk text[], v_rows text, v_branch text, v_into text,
                                       v_nnd boolean, v_index oid) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT format($c$
        WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of(%1$s, 9223372036854775807)),
             v AS MATERIALIZED (SELECT DISTINCT %2$s
                                  FROM %3$s CROSS JOIN LATERAL (SELECT %4$s) rb_n CROSS JOIN LATERAL (SELECT %5$s) rb_o
                                 WHERE p.op <> 3
                                   AND CASE WHEN NOT coalesce(%6$s, false) THEN false%7$s
                                            WHEN p.op = 1 OR NOT coalesce(%8$s, false) THEN true
                                            ELSE %9$s END)
        SELECT concat_ws(', ', %10$s)%11$s
          FROM v
          JOIN ch ON ch.depth > 0
          CROSS JOIN LATERAL (SELECT * FROM %12$s d WHERE d.rb_branch = ch.branch_id AND %15$s AND NOT d.rb_dead AND %13$s OFFSET 0) d
         WHERE NOT EXISTS (SELECT 1 FROM ch c2
                             CROSS JOIN LATERAL (SELECT 1 FROM %12$s d2 WHERE d2.rb_branch = c2.branch_id AND %16$s AND %14$s OFFSET 0) d2
                            WHERE c2.depth < ch.depth)
         LIMIT 1$c$,
    v_branch,
    (SELECT string_agg(format('%s AS u%s', u.k, u.o), ', ' ORDER BY u.o) FROM unnest(n.keys) WITH ORDINALITY u(k, o)),
    v_rows,
    (SELECT string_agg(format('p.n%s AS %s', i, v_cols[i]), ', ' ORDER BY i) FROM generate_subscripts(v_cols, 1) i),
    (SELECT string_agg(format('p.o%s AS %s', i, v_cols[i]), ', ' ORDER BY i) FROM generate_subscripts(v_cols, 1) i),
    coalesce(n.pred, 'true'),
    CASE WHEN v_nnd THEN '' ELSE (SELECT string_agg(format(' WHEN %s IS NULL THEN false', k), '') FROM unnest(n.keys) k) END,
    coalesce(o.pred, 'true'),
    rowbranch.differ_sql(n.keys, o.keys),
    (SELECT string_agg(format('coalesce(rowbranch.value_text(v.u%s), %L)', i, 'null'), ', ' ORDER BY i) FROM generate_subscripts(n.keys, 1) i),
    v_into,
    rowbranch.versions_sql(format('rowbranch.%I', c.relname), format('rowbranch.%I', 'base_' || substr(c.relname, 6)), v_cols),
    concat_ws(' AND ', d.pred,
              (SELECT string_agg(CASE WHEN v_nnd THEN format('(rowbranch.same(%1$s, v.u%2$s) OR %1$s IS NULL AND v.u%2$s IS NULL)', u.k, u.o)
                                      ELSE format('rowbranch.same(%s, v.u%s)', u.k, u.o) END, ' AND ' ORDER BY u.o)
                 FROM unnest(d.bare) WITH ORDINALITY u(k, o) WHERE d.bare IS DISTINCT FROM d.keys),
              (SELECT string_agg(CASE WHEN v_nnd THEN format('(rowbranch.same(%1$s, v.u%2$s) OR %1$s IS NULL AND v.u%2$s IS NULL)', u.k, u.o)
                                      ELSE format('rowbranch.same(%s, v.u%s)', u.k, u.o) END, ' AND ' ORDER BY u.o)
                 FROM unnest(d.keys) WITH ORDINALITY u(k, o))),
    rowbranch.match(v_pk, 'd2', 'd'), rowbranch.valid_sql('d', 'ch.bound'), rowbranch.valid_sql('d2', 'c2.bound'))
    FROM pg_class c
    CROSS JOIN LATERAL rowbranch.index_terms(v_index, 'rb_n') n
    CROSS JOIN LATERAL rowbranch.index_terms(v_index, 'rb_o') o
    CROSS JOIN LATERAL rowbranch.index_terms(v_index, 'd') d
   WHERE c.oid = tbl
$$;

CREATE FUNCTION rowbranch.index_dup_sql(tbl regclass, v_cols text[], v_pk text[], v_rows text, v_branch text, v_into text,
                                        v_nnd boolean, v_uidx int[], v_ucols text[], v_index oid) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT CASE WHEN v_uidx IS NOT NULL THEN rowbranch.unique_dup_sql(tbl, v_cols, v_pk, v_rows, v_branch, v_into, v_nnd, v_uidx, v_ucols)
              ELSE rowbranch.expr_dup_sql(tbl, v_cols, v_pk, v_rows, v_branch, v_into, v_nnd, v_index) END
$$;

CREATE FUNCTION rowbranch.exclusion_terms(v_index oid, v_alias text, OUT keys text[], OUT labels text[], OUT pred text, OUT cols text[])
RETURNS record LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT CASE WHEN i.indkey[0] = 0 THEN t.keys[2:] ELSE t.keys END,
         CASE WHEN i.indkey[0] = 0 THEN t.labels[2:] ELSE t.labels END, t.pred, t.cols
    FROM pg_index i CROSS JOIN LATERAL rowbranch.index_terms(i.indexrelid, v_alias) t
   WHERE i.indexrelid = v_index
$$;

CREATE FUNCTION rowbranch.branched_class(v_class oid, v_operator oid) RETURNS oid LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT (SELECT b.oid
            FROM pg_opclass c
            JOIN pg_opclass b ON b.opcintype = c.opcintype
            JOIN pg_am am ON am.oid = b.opcmethod AND am.amname IN ('btree', 'gist')
            JOIN pg_amop ao ON ao.amopfamily = b.opcfamily AND ao.amopopr = v_operator AND ao.amoppurpose = 's'
           WHERE c.oid = v_class
           ORDER BY b.opcdefault DESC, am.amname, b.oid
           LIMIT 1)
$$;

CREATE FUNCTION rowbranch.named_class(v_class oid) RETURNS text LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT format('%I.%I', n.nspname, oc.opcname) FROM pg_opclass oc JOIN pg_namespace n ON n.oid = oc.opcnamespace
   WHERE oc.oid = v_class AND NOT oc.opcdefault
$$;

CREATE FUNCTION rowbranch.exclusion_spec(v_constraint oid, v_branched boolean) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT format('EXCLUDE USING %s (%s%s)%s%s%s',
                CASE WHEN v_branched THEN b.method ELSE coalesce(m.method, am.amname) END,
                CASE WHEN NOT v_branched THEN ''
                     WHEN b.method = 'gist' THEN 'pg_catalog.int4range(rb_branch, rb_branch, ''[]'') WITH OPERATOR(pg_catalog.=), '
                     ELSE 'rb_branch WITH OPERATOR(pg_catalog.=), ' END,
                (SELECT string_agg(format('%s%s %s WITH OPERATOR(%I.%s)', u.k,
                                          ' COLLATE ' || nullif(i.indcollation[u.o - 1 + s.shift], 0)::regcollation::text,
                                          CASE WHEN m.method = 'spgist' AND NOT v_branched THEN m.opclass
                                               ELSE format('%I.%I', ocn.nspname, oc.opcname) END, opn.nspname, o.oprname), ', ' ORDER BY u.o)
                   FROM unnest(t.keys) WITH ORDINALITY u(k, o)
                   JOIN pg_opclass oc ON oc.oid = CASE WHEN v_branched AND am.amname = 'spgist' THEN b.opclass
                                                       ELSE i.indclass[u.o - 1 + s.shift] END
                   JOIN pg_namespace ocn ON ocn.oid = oc.opcnamespace
                   JOIN pg_operator o ON o.oid = c.conexclop[u.o + s.shift]
                   JOIN pg_namespace opn ON opn.oid = o.oprnamespace),
                (SELECT ' INCLUDE (' || string_agg(quote_ident(a.attname), ', ' ORDER BY k.ord) || ')'
                   FROM unnest(i.indkey::int2[]) WITH ORDINALITY k(attnum, ord)
                   JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
                  WHERE k.ord > i.indnkeyatts),
                CASE WHEN v_branched THEN ' WHERE ((NOT rb_dead)' || coalesce(' AND ' || t.pred, '') || ')'
                     ELSE coalesce(' WHERE (' || t.pred || ')', '') END,
                CASE WHEN c.condeferred THEN ' DEFERRABLE INITIALLY DEFERRED' WHEN c.condeferrable THEN ' DEFERRABLE' ELSE '' END)
    FROM pg_constraint c
    JOIN pg_index i ON i.indexrelid = c.conindid
    JOIN pg_class ic ON ic.oid = i.indexrelid
    JOIN pg_am am ON am.oid = ic.relam
    LEFT JOIN rowbranch.index_names m ON m.storage_name = ic.relname AND ic.relnamespace = 'rowbranch'::regnamespace
    LEFT JOIN pg_opclass bc ON am.amname = 'spgist' AND bc.oid = rowbranch.branched_class(i.indclass[0], c.conexclop[1])
    LEFT JOIN pg_am bm ON bm.oid = bc.opcmethod
    CROSS JOIN LATERAL (SELECT bc.oid AS opclass, CASE am.amname WHEN 'hash' THEN 'btree' WHEN 'spgist' THEN bm.amname ELSE am.amname END AS method) b
    CROSS JOIN LATERAL (SELECT CASE WHEN v_branched THEN 0 ELSE 1 END AS shift) s
    CROSS JOIN LATERAL (SELECT x.keys, x.pred FROM rowbranch.index_terms(c.conindid, NULL) x WHERE v_branched
                        UNION ALL
                        SELECT x.keys, x.pred FROM rowbranch.exclusion_terms(c.conindid, NULL) x WHERE NOT v_branched) t
   WHERE c.oid = v_constraint
$$;

CREATE FUNCTION rowbranch.exclusion_constraints(tbl regclass, v_cols text[])
RETURNS TABLE (constraint_name name, am name, index_oid oid, xcols text[], xops text[], deferral "char") LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT rowbranch.user_index_name(c.conindid), am.amname, c.conindid, t.cols,
         ARRAY(SELECT format('OPERATOR(%I.%s)', n.nspname, o.oprname)
                 FROM unnest(c.conexclop) WITH ORDINALITY k(op, ord)
                 JOIN pg_operator o ON o.oid = k.op
                 JOIN pg_namespace n ON n.oid = o.oprnamespace
                WHERE k.ord > 1
                ORDER BY k.ord),
         CASE WHEN c.condeferred THEN 'd'::"char" WHEN c.condeferrable THEN 'i'::"char" ELSE 'n'::"char" END
    FROM pg_constraint c
    JOIN pg_class ic ON ic.oid = c.conindid
    JOIN pg_am am ON am.oid = ic.relam
    CROSS JOIN LATERAL rowbranch.exclusion_terms(c.conindid, NULL) t
   WHERE c.conrelid = tbl AND c.contype = 'x'
   ORDER BY 1
$$;

CREATE FUNCTION rowbranch.exclusion_written_sql(v_cols text[], v_pk text[], v_rows text, v_branch text, v_index oid, v_late boolean) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT format($c$
        WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of(%1$s, 9223372036854775807)),
             v AS MATERIALIZED (SELECT %2$s
                                  FROM %3$s CROSS JOIN LATERAL (SELECT %4$s) rb_n CROSS JOIN LATERAL (SELECT %5$s) rb_o
                                 WHERE p.op <> 3
                                   AND CASE WHEN NOT coalesce(%6$s, false) THEN false
                                            WHEN p.op = 1 OR NOT coalesce(%7$s, false) THEN true
                                            ELSE %8$s END)$c$,
    v_branch,
    (SELECT string_agg(format('%s AS u%s', u.k, u.o), ', ' ORDER BY u.o) FROM unnest(n.keys) WITH ORDINALITY u(k, o))
      || CASE WHEN v_late THEN (SELECT string_agg(format(', rb_n.%s AS q%s', u.c, u.o), '' ORDER BY u.o) FROM unnest(v_pk) WITH ORDINALITY u(c, o))
              ELSE '' END,
    v_rows,
    (SELECT string_agg(format('p.n%s AS %s', i, v_cols[i]), ', ' ORDER BY i) FROM generate_subscripts(v_cols, 1) i),
    (SELECT string_agg(format('p.o%s AS %s', i, v_cols[i]), ', ' ORDER BY i) FROM generate_subscripts(v_cols, 1) i),
    coalesce(n.pred, 'true'), coalesce(o.pred, 'true'),
    format('ROW(%s)::record OPERATOR(pg_catalog.*<>) ROW(%s)::record',
           concat_ws(', ', array_to_string(n.keys, ', '), CASE WHEN v_late THEN rowbranch.prefixed(v_pk, 'rb_n') END),
           concat_ws(', ', array_to_string(o.keys, ', '), CASE WHEN v_late THEN rowbranch.prefixed(v_pk, 'rb_o') END)))
    FROM rowbranch.exclusion_terms(v_index, 'rb_n') n
    CROSS JOIN rowbranch.exclusion_terms(v_index, 'rb_o') o
$$;

CREATE FUNCTION rowbranch.exclusion_inherited_sql(tbl regclass, v_cols text[], v_pk text[], v_am name, v_index oid, v_xops text[]) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT format($c$ch
          CROSS JOIN LATERAL (SELECT * FROM %1$s d WHERE d.rb_branch = ch.branch_id AND %4$s AND NOT d.rb_dead%5$s AND %2$s OFFSET 0) d
         WHERE ch.depth > 0
           AND NOT EXISTS (SELECT 1 FROM ch c2
                             CROSS JOIN LATERAL (SELECT 1 FROM %1$s d2 WHERE d2.rb_branch = c2.branch_id AND %3$s AND %6$s OFFSET 0) d2
                            WHERE c2.depth < ch.depth)$c$,
    rowbranch.versions_sql(format('rowbranch.%I', c.relname), format('rowbranch.%I', 'base_' || substr(c.relname, 6)), v_cols),
    concat_ws(' AND ', d.pred,
              (SELECT string_agg(format('%s %s v.u%s', u.k, v_xops[u.o], u.o), ' AND ' ORDER BY u.o) FROM unnest(d.keys) WITH ORDINALITY u(k, o))),
    rowbranch.match(v_pk, 'd2', 'd'), rowbranch.valid_sql('d', 'ch.bound'),
    CASE WHEN v_am = 'gist'
         THEN ' AND pg_catalog.int4range(d.rb_branch, d.rb_branch, ''[]'') OPERATOR(pg_catalog.=) pg_catalog.int4range(ch.branch_id, ch.branch_id, ''[]'')'
         ELSE '' END,
    rowbranch.valid_sql('d2', 'c2.bound'))
    FROM pg_class c
    CROSS JOIN LATERAL rowbranch.exclusion_terms(v_index, 'd') d
   WHERE c.oid = tbl
$$;

CREATE FUNCTION rowbranch.exclusion_hit_sql(tbl regclass, v_cols text[], v_pk text[], v_rows text, v_branch text, v_into text,
                                            v_am name, v_index oid, v_xops text[]) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT rowbranch.exclusion_written_sql(v_cols, v_pk, v_rows, v_branch, v_index, false) || format($c$
        SELECT pg_catalog.format('Key (%%1$s)=(%%2$s) conflicts with existing key (%%1$s)=(%%3$s).', %1$L,
                                 pg_catalog.concat_ws(', ', %2$s), pg_catalog.concat_ws(', ', %3$s))%4$s
          FROM v CROSS JOIN %5$s
         LIMIT 1$c$,
    array_to_string(d.labels, ', '),
    (SELECT string_agg(format('coalesce(rowbranch.value_text(v.u%s), %L)', i, 'null'), ', ' ORDER BY i) FROM generate_subscripts(d.keys, 1) i),
    (SELECT string_agg(format('coalesce(rowbranch.value_text(%s), %L)', u.k, 'null'), ', ' ORDER BY u.o) FROM unnest(d.keys) WITH ORDINALITY u(k, o)),
    v_into, rowbranch.exclusion_inherited_sql(tbl, v_cols, v_pk, v_am, v_index, v_xops))
    FROM rowbranch.exclusion_terms(v_index, 'd') d
$$;

CREATE FUNCTION rowbranch.exclusion_suspects_sql(tbl regclass, v_cols text[], v_pk text[], v_rows text, v_branch text, v_am name, v_index oid,
                                                 v_xops text[]) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT rowbranch.exclusion_written_sql(v_cols, v_pk, v_rows, v_branch, v_index, true) || format($c$
        SELECT pg_catalog.array_agg(ARRAY[%1$s]) AS vals
          FROM v
         WHERE (SELECT rowbranch.exclusion_suspect(%2$L::pg_catalog.regclass, t.ctid)
                  FROM %3$s t WHERE t.rb_branch = %4$s AND %5$s AND NOT t.rb_dead)
            OR EXISTS (SELECT 1 FROM %6$s)$c$,
    (SELECT string_agg(format('rowbranch.value_text(v.q%s)', o), ', ' ORDER BY o) FROM generate_subscripts(v_pk, 1) o),
    v_index::regclass::text, tbl::text, v_branch,
    (SELECT string_agg(format('t.%s = v.q%s', u.c, u.o), ' AND ' ORDER BY u.o) FROM unnest(v_pk) WITH ORDINALITY u(c, o)),
    rowbranch.exclusion_inherited_sql(tbl, v_cols, v_pk, v_am, v_index, v_xops))
$$;

CREATE FUNCTION rowbranch.exclusion_suspect(v_index regclass, v_row tid) RETURNS boolean
  LANGUAGE c STRICT COST 100000 AS 'MODULE_PATHNAME', 'rowbranch_exclusion_suspect';
CREATE FUNCTION rowbranch.exclusion_recheck(v_index regclass, v_row tid) RETURNS void
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_exclusion_recheck';
REVOKE EXECUTE ON FUNCTION rowbranch.exclusion_suspect(regclass, tid), rowbranch.exclusion_recheck(regclass, tid) FROM PUBLIC;

CREATE FUNCTION rowbranch.exclusion_queued_sql(e rowbranch.enabled, v_select text) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT format('SELECT %s FROM (SELECT DISTINCT %s FROM generate_subscripts($2, 1) i) q JOIN %s d ON d.rb_branch = $1 AND %s AND NOT d.rb_dead',
                v_select, rowbranch.typed_slots(e.data_rel, e.pkcols, true), e.data_rel, rowbranch.key_equal(e.data_rel, 'd', 'q'))
$$;

CREATE FUNCTION rowbranch.check_late_exclusion(v_child oid, v_name name, v_branch int, v_vals text[]) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  e rowbranch.enabled;
  x record;
  v_rows text;
  v_hit text;
BEGIN
  SELECT * INTO e FROM rowbranch.enabled y WHERE y.data_rel = v_child;
  IF NOT FOUND THEN
    RETURN;
  END IF;
  SELECT * INTO x FROM rowbranch.exclusion_constraints(v_child, e.cols) c WHERE c.constraint_name = v_name;
  IF NOT FOUND THEN
    RETURN;
  END IF;
  PERFORM set_config('search_path', rowbranch.key_path(), true);
  IF (SELECT b.fork_seq FROM rowbranch.branch_list b WHERE b.id = v_branch) IS NOT NULL THEN
    SELECT string_agg(format('NULL::%s AS o%s', format_type(a.atttypid, a.atttypmod), k.ord), ', ' ORDER BY k.ord) || ', '
           || string_agg(format('d.%s AS n%s', k.col, k.ord), ', ' ORDER BY k.ord)
      INTO v_rows
      FROM unnest(e.cols) WITH ORDINALITY k(col, ord)
      JOIN pg_attribute a ON a.attrelid = e.data_rel AND quote_ident(a.attname) = k.col AND NOT a.attisdropped;
    EXECUTE rowbranch.exclusion_hit_sql(e.data_rel, e.cols, e.pkcols, format('(%s) AS p', rowbranch.exclusion_queued_sql(e, '1 AS op, ' || v_rows)),
                                        '$1', '', x.am, x.index_oid, x.xops) INTO v_hit USING v_branch, v_vals;
    IF v_hit IS NOT NULL THEN
      RAISE EXCEPTION 'conflicting key value violates exclusion constraint "%"', v_name USING ERRCODE = 'exclusion_violation',
        CONSTRAINT = v_name, DETAIL = v_hit, SCHEMA = rowbranch.user_schema(v_child), TABLE = rowbranch.user_name(v_child);
    END IF;
  END IF;
  EXECUTE rowbranch.exclusion_queued_sql(e, format('rowbranch.exclusion_recheck(%L::regclass, d.ctid)', x.index_oid::regclass))
    USING v_branch, v_vals;
END $$;
REVOKE EXECUTE ON FUNCTION rowbranch.check_late_exclusion(oid, name, int, text[]) FROM PUBLIC;

CREATE FUNCTION rowbranch.exclusion_checks_sql(tbl regclass, v_cols text[], v_pk text[], v_rows text) RETURNS text
LANGUAGE plpgsql STABLE SET search_path = pg_catalog AS $$
DECLARE
  v_checks text := '';
  x record;
BEGIN
  FOR x IN SELECT * FROM rowbranch.exclusion_constraints(tbl, v_cols) LOOP
    IF x.deferral <> 'n' THEN
      v_checks := v_checks || format($c$
      PERFORM rowbranch.defer_check(%1$L::regclass::oid, %2$L, v_branch, false, a.vals)
         FROM (%3$s) a
        WHERE a.vals IS NOT NULL;$c$,
        tbl::text, x.constraint_name, rowbranch.exclusion_suspects_sql(tbl, v_cols, v_pk, v_rows, 'vars.v_branch', x.am, x.index_oid, x.xops));
      CONTINUE;
    END IF;
    v_checks := v_checks || format($c$
      IF v_fork IS NOT NULL THEN%1$s;
        IF FOUND THEN
          RAISE EXCEPTION 'conflicting key value violates exclusion constraint "%%"', %2$L USING ERRCODE = 'exclusion_violation',
            CONSTRAINT = %2$L, DETAIL = v_dup, SCHEMA = rowbranch.user_schema(%3$L), TABLE = rowbranch.user_name(%3$L);
        END IF;
      END IF;$c$,
      rowbranch.exclusion_hit_sql(tbl, v_cols, v_pk, v_rows, 'v_branch', ' INTO v_dup', x.am, x.index_oid, x.xops),
      x.constraint_name, tbl);
  END LOOP;
  RETURN v_checks;
END $$;

CREATE FUNCTION rowbranch.unique_checks_sql(tbl regclass, v_cols text[], v_pk text[], v_rows text, v_new_rows boolean DEFAULT false)
RETURNS text LANGUAGE plpgsql STABLE SET search_path = pg_catalog AS $$
DECLARE
  v_checks text := '';
  x record;
  v_held text;
  v_held_args text;
BEGIN
  FOR x IN SELECT * FROM rowbranch.unique_indexes(tbl, v_cols) LOOP
    v_held := NULL;
    IF v_new_rows AND x.uidx IS NOT NULL AND NOT x.nnd THEN
      SELECT h.v_query, h.v_args INTO v_held, v_held_args FROM rowbranch.unique_held_sql(tbl, v_cols, v_pk, x.ucols, x.index_oid) h;
    END IF;
    IF v_held IS NOT NULL THEN
      v_checks := v_checks || format($c$
      IF v_fork IS NOT NULL THEN
        v_dup := 'unknown';
        IF EXISTS (SELECT 1 FROM rb_new OFFSET 999) THEN
          EXECUTE %5$L INTO v_dup USING v_branch, %6$s;
        END IF;
        IF v_dup IS NOT NULL THEN%1$s;
          IF FOUND THEN
            RAISE EXCEPTION 'duplicate key value violates unique constraint "%%"', %2$L USING ERRCODE = 'unique_violation',
              CONSTRAINT = %2$L, DETAIL = format('Key (%%s)=(%%s) already exists.', %3$L, v_dup),
              SCHEMA = rowbranch.user_schema(%4$L), TABLE = rowbranch.user_name(%4$L);
          END IF;
        END IF;
      END IF;$c$,
        rowbranch.unique_dup_sql(tbl, v_cols, v_pk, v_rows, 'v_branch', ' INTO v_dup', x.nnd, x.uidx, x.ucols),
        x.index_name, array_to_string(x.ucols, ', '), tbl,
        v_held, v_held_args);
      CONTINUE;
    END IF;
    v_checks := v_checks || format($c$
      IF v_fork IS NOT NULL THEN%1$s;
        IF FOUND THEN
          RAISE EXCEPTION 'duplicate key value violates unique constraint "%%"', %2$L USING ERRCODE = 'unique_violation',
            CONSTRAINT = %2$L, DETAIL = format('Key (%%s)=(%%s) already exists.', %3$L, v_dup),
            SCHEMA = rowbranch.user_schema(%4$L), TABLE = rowbranch.user_name(%4$L);
        END IF;
      END IF;$c$,
      rowbranch.index_dup_sql(tbl, v_cols, v_pk, v_rows, 'v_branch', ' INTO v_dup', x.nnd, x.uidx, x.ucols, x.index_oid),
      x.index_name, array_to_string(x.ucols, ', '), tbl);
  END LOOP;
  FOR x IN SELECT * FROM rowbranch.deferred_uniques(tbl, v_cols) LOOP
    v_checks := v_checks || format($c$
      PERFORM rowbranch.defer_check(%1$L::regclass::oid, %2$L, v_branch, false, a.vals, %9$L::pg_catalog.regclass)
         FROM (SELECT pg_catalog.array_agg(ARRAY[%3$s]) AS vals
                 FROM (SELECT DISTINCT %4$s FROM %5$s WHERE p.op <> 3 AND (p.op = 1 OR %6$s)%7$s) v(%8$s)) a
        WHERE a.vals IS NOT NULL;$c$,
      tbl::text, x.index_name,
      (SELECT string_agg(format('rowbranch.value_text(v.k%s)', o), ', ' ORDER BY o) FROM generate_subscripts(x.uidx, 1) o),
      (SELECT string_agg(format('p.n%s', s), ', ' ORDER BY o) FROM unnest(x.uidx) WITH ORDINALITY u(s, o)),
      v_rows, rowbranch.slots_differ('p', 'n', 'p', 'o', x.uidx),
      CASE WHEN x.nnd THEN '' ELSE (SELECT string_agg(format(' AND p.n%s IS NOT NULL', s), '') FROM unnest(x.uidx) s) END,
      (SELECT string_agg(format('k%s', o), ', ' ORDER BY o) FROM generate_subscripts(x.uidx, 1) o),
      x.index_oid::regclass::text);
  END LOOP;
  RETURN v_checks;
END $$;

CREATE FUNCTION rowbranch.child_checks_sql(rel regclass, v_rows text, v_versions text DEFAULT NULL, v_ordered text DEFAULT NULL)
RETURNS text LANGUAGE plpgsql STABLE
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  f rowbranch.foreign_keys;
  v_checks text := '';
  v_keys int[];
  v_slots text;
  v_values text;
  v_confirmed text;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.data_rel = rel;
  v_keys := ARRAY(SELECT array_position(e.cols, c) FROM unnest(e.pkcols) WITH ORDINALITY u(c, j) ORDER BY j);
  v_slots := (SELECT string_agg(format('rowbranch.value_text(v.q%s)', j), ', ' ORDER BY j) FROM generate_subscripts(e.pkcols, 1) j);
  FOR f IN SELECT * FROM rowbranch.foreign_keys k WHERE k.child = rel AND k.child_on ORDER BY k.name LOOP
    IF NOT EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = f.parent) THEN
      v_checks := v_checks || format($c$
      %1$s;
      IF v_late IS NOT NULL THEN
        PERFORM rowbranch.check_plain_parent(%2$L::regclass::oid, %3$L, v_late);
      END IF;$c$, rowbranch.plain_parent_values_sql(e, f, coalesce(v_versions, v_rows), ' INTO v_late'), f.child::text, f.name);
      CONTINUE;
    END IF;
    IF f.deferral <> 'n' THEN
      v_checks := v_checks || rowbranch.defer_sql(f, rowbranch.confirmed_child_check_sql(e, f, v_rows, v_versions, 'v_late', 'late'), false);
      CONTINUE;
    END IF;
    v_values := rowbranch.child_values_sql(e, f, v_rows, v_keys);
    v_confirmed := CASE WHEN v_ordered IS NOT NULL AND f.parent = rel THEN rowbranch.unacted_values_sql(e, f, v_ordered, v_keys)
                        ELSE v_values END;
    v_checks := v_checks || format($c$
      %1$s;
      IF v_bad IS NOT NULL THEN
        SELECT array_agg(ARRAY[%8$s]) INTO v_late FROM (%9$s) v;
        IF v_branch = 1 THEN
          EXECUTE %10$L INTO v_bad USING v_branch, v_late;
        ELSE
          EXECUTE %11$L INTO v_bad USING v_branch, v_late;
        END IF;
      END IF;
      IF v_bad IS NOT NULL THEN
        RAISE EXCEPTION 'insert or update on table "%%" violates foreign key constraint "%%"', %2$L, %3$L
          USING ERRCODE = 'foreign_key_violation', CONSTRAINT = %3$L,
                DETAIL = rowbranch.key_detail(%6$L, %4$L, v_bad, %5$L),
                SCHEMA = rowbranch.user_schema(%6$L), TABLE = rowbranch.user_name(%6$L);
      END IF;
      IF v_branch <> 1 THEN%7$s
      END IF;$c$,
      rowbranch.confirmed_child_check_sql(e, f, v_rows, v_versions, 'v_bad', 'first'),
      rowbranch.user_name(rel), f.name, f.child_cols, format('is not present in table "%s".', rowbranch.user_name(f.parent)), rel,
      rowbranch.latest_check_sql(f, false, v_slots, v_values), v_slots, v_confirmed,
      rowbranch.late_check_sql(f, false, false, true), rowbranch.late_check_sql(f, false));
  END LOOP;
  RETURN v_checks;
END $$;

CREATE FUNCTION rowbranch.unacted_values_sql(e rowbranch.enabled, f rowbranch.foreign_keys, v_ordered text, v_keys int[]) RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT format('%s AND NOT EXISTS (SELECT 1 FROM %s r WHERE r.ordinality < p.ordinality AND r.op = 3 AND %s)',
                rowbranch.child_values_sql(e, f, v_ordered || ' p', v_keys), v_ordered,
                string_agg(rowbranch.op_sql(f.pf_ops[j], 'r.o' || array_position(e.cols, f.parent_cols[j]),
                                            'p.n' || array_position(e.cols, f.child_cols[j])), ' AND ' ORDER BY j))
    FROM generate_subscripts(f.child_cols, 1) j
$$;

CREATE FUNCTION rowbranch.confirmed_child_check_sql(e rowbranch.enabled, f rowbranch.foreign_keys, v_rows text, v_versions text, v_found text,
                                                    v_mode text) RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT format(E'\n      IF v_branch = 1 THEN%s%s;\n      ELSE\n        PERFORM rowbranch.hold_key(%L::regclass, v_branch, false, %s) FROM (%s) v;%s%s;\n      END IF',
                rowbranch.child_check_sql(e, f, 'v_branch', v_rows, ' INTO ' || v_found, v_mode, true),
                CASE WHEN EXISTS (SELECT 1 FROM pg_catalog.pg_attribute a
                                   WHERE a.attrelid = f.parent AND a.attgenerated <> '' AND quote_ident(a.attname) = ANY (f.parent_cols))
                       OR EXISTS (SELECT 1 FROM rowbranch.enabled x
                                   WHERE x.data_rel = f.parent AND NOT (f.parent_cols @> x.pkcols AND f.parent_cols <@ x.pkcols))
                     THEN ';' || rowbranch.child_check_sql(e, f, 'v_branch', v_rows, ' INTO ' || v_found, v_mode) ELSE '' END,
                f.parent::text, rowbranch.key_hash_sql(f, ARRAY(SELECT format('v.k%s', j) FROM generate_subscripts(f.child_cols, 1) j ORDER BY j), true),
                rowbranch.child_values_sql(e, f, v_rows, '{}'),
                rowbranch.child_check_sql(e, f, 'v_branch', v_rows, ' INTO ' || v_found, v_mode),
                CASE WHEN v_versions IS NULL THEN ''
                     ELSE format(E';\n      IF %s IS NOT NULL THEN%s;\n      END IF', v_found,
                                 rowbranch.child_check_sql(e, f, 'v_branch', v_versions, ' INTO ' || v_found, v_mode)) END)
$$;

CREATE FUNCTION rowbranch.rows_sql(v_branch text, v_seq text, template text, VARIADIC parts text[]) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format(replace(replace(template, 'v_seq', v_seq), 'v_branch', v_branch), VARIADIC parts)
$$;

CREATE FUNCTION rowbranch.checks_sql(rel regclass, v_branch text, v_seq text, OUT v_ins_checks text, OUT v_upd_checks text,
                                     OUT v_tombstoned text, OUT v_overwritten text) RETURNS record LANGUAGE plpgsql STABLE
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_types text[];
  v_inserted text;
  v_updated text;
  v_written text;
  v_pairs text := format('rb_new n JOIN rb_old o ON o.rb_branch = n.rb_branch AND %s', rowbranch.key_equal(rel, 'o', 'n'));
  v_generated boolean := EXISTS (SELECT 1 FROM rowbranch.foreign_keys k JOIN pg_attribute a ON a.attrelid = rel AND a.attgenerated <> ''
                                  WHERE k.child = rel AND quote_ident(a.attname) = ANY (k.child_cols)
                                     OR k.parent = rel AND quote_ident(a.attname) = ANY (k.parent_cols))
                         OR EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.child = rel AND k.match_full AND NOT k.validated);
  v_assigned boolean;
  v_gate text := '';
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.data_rel = rel;
  v_assigned := NOT v_generated AND EXISTS (SELECT 1 FROM rowbranch.foreign_keys k
                                             WHERE k.parent = rel AND NOT (k.parent_cols @> e.pkcols AND k.parent_cols <@ e.pkcols));
  SELECT array_agg(format_type(a.atttypid, a.atttypmod) ORDER BY k.ord) INTO v_types
    FROM unnest(e.cols) WITH ORDINALITY k(col, ord)
    JOIN pg_attribute a ON a.attrelid = rel AND quote_ident(a.attname) = k.col AND NOT a.attisdropped;
  v_inserted := rowbranch.rows_sql(v_branch, v_seq, '(SELECT 1 AS op, %s, %s FROM rb_new n WHERE n.rb_seq = v_seq AND NOT n.rb_dead) AS p',
                       (SELECT string_agg(format('NULL::%s AS o%s', v_types[i], i), ', ' ORDER BY i) FROM generate_subscripts(e.cols, 1) i),
                       (SELECT string_agg(format('n.%s AS n%s', e.cols[i], i), ', ' ORDER BY i) FROM generate_subscripts(e.cols, 1) i));
  IF rowbranch.has_generated_key(rel) THEN
    v_pairs := '(SELECT *, row_number() OVER () AS rb_was FROM rb_new) n '
               'JOIN (SELECT *, row_number() OVER () AS rb_was FROM rb_old) o ON o.rb_was = n.rb_was';
  END IF;
  v_updated := rowbranch.rows_sql(v_branch, v_seq, '(SELECT CASE WHEN o.rb_dead THEN 1 ELSE 2 END AS op, %s, %s FROM %s WHERE n.rb_seq = v_seq AND NOT n.rb_dead) AS p',
                      (SELECT string_agg(format('o.%s AS o%s', e.cols[i], i), ', ' ORDER BY i) FROM generate_subscripts(e.cols, 1) i),
                      (SELECT string_agg(format('n.%s AS n%s', e.cols[i], i), ', ' ORDER BY i) FROM generate_subscripts(e.cols, 1) i),
                      v_pairs);
  v_written := rowbranch.rows_sql(v_branch, v_seq, '(WITH c AS MATERIALIZED (SELECT * FROM rowbranch.chain_of(v_branch, 9223372036854775807)) '
                      'SELECT CASE WHEN o.rb_branch IS NULL THEN 1 ELSE 2 END AS op, %s, %s FROM rb_new n '
                      'LEFT JOIN LATERAL (SELECT d.* FROM c CROSS JOIN LATERAL (SELECT * FROM %s d '
                      'WHERE d.rb_branch = c.branch_id AND %s AND %s OFFSET 0) d WHERE c.depth > 0 ORDER BY c.depth LIMIT 1) o ON NOT o.rb_dead '
                      'AND (v_seq || '' none'' = ANY (pg_catalog.string_to_array(current_setting(''rowbranch.skip_'' || %L::regclass::oid, true), '',''))) IS NOT TRUE '
                      'WHERE n.rb_seq = v_seq AND NOT n.rb_dead) AS p',
                      (SELECT string_agg(format('o.%s AS o%s', e.cols[i], i), ', ' ORDER BY i) FROM generate_subscripts(e.cols, 1) i),
                      (SELECT string_agg(format('n.%s AS n%s', e.cols[i], i), ', ' ORDER BY i) FROM generate_subscripts(e.cols, 1) i),
                      rowbranch.versions_sql(e.data_rel::text, e.base_rel::text, e.cols), rowbranch.key_equal(rel, 'd', 'n'),
                      rowbranch.valid_sql('d', 'c.bound'), rel::text);
  v_ins_checks := rowbranch.unique_checks_sql(rel, e.cols, e.pkcols, v_inserted, true) || rowbranch.exclusion_checks_sql(rel, e.cols, e.pkcols, v_inserted)
                  || rowbranch.unless_replica(rowbranch.child_checks_sql(rel, v_inserted, v_written));
  v_upd_checks := rowbranch.unique_checks_sql(rel, e.cols, e.pkcols, v_updated, true) || rowbranch.exclusion_checks_sql(rel, e.cols, e.pkcols, v_updated)
                  || rowbranch.unless_replica(rowbranch.child_checks_sql(rel, v_updated));
  v_tombstoned := rowbranch.rows_sql(v_branch, v_seq, '(SELECT 3 AS op, %s, %s FROM rb_new n WHERE n.rb_seq = v_seq AND n.rb_dead) AS p',
                         (SELECT string_agg(format('n.%s AS o%s', e.cols[i], i), ', ' ORDER BY i) FROM generate_subscripts(e.cols, 1) i),
                         (SELECT string_agg(format('NULL::%s AS n%s', v_types[i], i), ', ' ORDER BY i) FROM generate_subscripts(e.cols, 1) i));
  v_overwritten := rowbranch.rows_sql(v_branch, v_seq, '(SELECT 3 AS op, %s, %s FROM %s WHERE n.rb_seq = v_seq AND n.rb_dead AND NOT o.rb_dead) AS p',
                          (SELECT string_agg(format('o.%s AS o%s', e.cols[i], i), ', ' ORDER BY i) FROM generate_subscripts(e.cols, 1) i),
                          (SELECT string_agg(format('NULL::%s AS n%s', v_types[i], i), ', ' ORDER BY i) FROM generate_subscripts(e.cols, 1) i),
                          v_pairs);
  IF v_assigned THEN
    v_gate := rowbranch.rows_sql(v_branch, v_seq, ' WHERE v_seq::text = ANY (pg_catalog.string_to_array(pg_catalog.current_setting(%L, true), '' ''))',
                                 format('rowbranch.assigned_%s', rel::oid));
  END IF;
  IF v_generated OR v_assigned THEN
    v_tombstoned := format('(SELECT * FROM %s UNION ALL SELECT * FROM %s%s) AS p', v_tombstoned, v_written, v_gate);
    v_overwritten := format('(SELECT * FROM %s UNION ALL SELECT * FROM %s%s) AS p', v_overwritten, v_updated, v_gate);
  END IF;
  IF (v_generated OR v_assigned) AND rowbranch.parent_holds_sql(e, v_updated) <> '' THEN
    v_upd_checks := v_upd_checks || format(E'\n      IF v_branch = 1 THEN%s\n      END IF;', rowbranch.main_holds_sql(
      e, CASE WHEN v_assigned THEN format('(SELECT * FROM %s%s) AS p', v_updated, v_gate) ELSE v_updated END, 'n'));
  END IF;
  v_ins_checks := v_ins_checks || rowbranch.unless_replica(rowbranch.referenced_sql(rel, v_tombstoned));
  v_upd_checks := v_upd_checks || rowbranch.unless_replica(rowbranch.referenced_sql(
    rel, v_overwritten,
    rowbranch.rows_sql(v_branch, v_seq, 'EXISTS (SELECT 1 FROM %s d WHERE d.rb_branch = v_branch AND d.rb_seq = v_seq AND d.rb_dead '
                       'AND NOT EXISTS (SELECT 1 FROM rb_new n WHERE n.rb_branch = d.rb_branch AND %s))', rel::text, rowbranch.key_equal(rel, 'd', 'n'))));
END $$;

CREATE FUNCTION rowbranch.build_checks(rel regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_function text := format('rowbranch.%I', 'checks_' || substr((SELECT c.relname FROM pg_class c WHERE c.oid = rel), 6));
  v_checks record;
  v_ins_checks text;
  v_upd_checks text;
  v_path text;
  v_trigger name;
BEGIN
  PERFORM rowbranch.name_constraints((SELECT e.user_rel FROM rowbranch.enabled e WHERE e.data_rel = rel), rel);
  PERFORM rowbranch.sync_deferred_keys(rel);
  v_checks := rowbranch.checks_sql(rel, 'vars.v_branch', 'vars.v_seq');
  v_ins_checks := v_checks.v_ins_checks;
  v_upd_checks := v_checks.v_upd_checks;
  IF EXISTS (SELECT 1 FROM rowbranch.foreign_keys k
              WHERE k.parent = rel AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.child)) THEN
    v_checks := rowbranch.checks_sql(rel, '$1', '$2');
    v_ins_checks := v_ins_checks || rowbranch.unless_replica(rowbranch.plain_children_checks_sql(v_checks.v_tombstoned));
    v_upd_checks := v_upd_checks || rowbranch.unless_replica(rowbranch.plain_children_checks_sql(v_checks.v_overwritten));
  END IF;
  FOR v_trigger IN SELECT t.tgname FROM pg_trigger t
                    WHERE t.tgrelid = rel AND t.tgname IN ('rowbranch_checks_insert', 'rowbranch_checks_update') LOOP
    EXECUTE format('DROP TRIGGER %I ON %s', v_trigger, rel);
  END LOOP;
  IF v_ins_checks = '' THEN
    IF to_regprocedure(v_function || '()') IS NOT NULL THEN
      EXECUTE format('DROP FUNCTION %s()', v_function);
    END IF;
    RETURN;
  END IF;
  SELECT concat_ws(', ', 'pg_catalog', string_agg(DISTINCT quote_ident(n.nspname), ', '), 'pg_temp') INTO v_path
    FROM pg_index i
    CROSS JOIN LATERAL unnest(i.indclass::oid[]) k(opclass)
    JOIN pg_opclass oc ON oc.oid = k.opclass
    JOIN pg_amop ao ON ao.amopfamily = oc.opcfamily AND ao.amoplefttype = oc.opcintype
                   AND ao.amoprighttype = oc.opcintype AND ao.amopstrategy = 3
    JOIN pg_operator o ON o.oid = ao.amopopr
    JOIN pg_namespace n ON n.oid = o.oprnamespace AND n.nspname <> 'pg_catalog'
   WHERE i.indrelid = rel AND (i.indisprimary OR i.indisunique);
  EXECUTE format('CREATE OR REPLACE FUNCTION %s() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = %s AS %L',
                 v_function, v_path, format($b$
    #variable_conflict use_column
    <<vars>>
    DECLARE
      v_seqs bigint[] := pg_catalog.string_to_array(nullif(current_setting('rowbranch.checked_' || TG_RELID, true), ''), ' ')::bigint[];
      v_seq bigint;
      v_branch int;
      v_fork bigint;
      v_dup text;
      v_bad text;
      v_restricts boolean;
      v_late text[];
      v_gone text[];
      e rowbranch.enabled;
      f rowbranch.foreign_keys;
    BEGIN
      IF v_seqs IS NULL THEN
        RETURN NULL;
      END IF;
      FOREACH v_seq IN ARRAY v_seqs LOOP
      SELECT n.rb_branch INTO v_branch FROM rb_new n WHERE n.rb_seq = vars.v_seq LIMIT 1;
      CONTINUE WHEN NOT FOUND;
      SELECT b.fork_seq INTO v_fork FROM rowbranch.branch_list b WHERE b.id = v_branch;
      IF TG_OP = 'INSERT' THEN%s
      ELSE%s
      END IF;
      END LOOP;
      RETURN NULL;
    END $b$, v_ins_checks, v_upd_checks));
  EXECUTE format('CREATE TRIGGER rowbranch_checks_insert AFTER INSERT ON %s REFERENCING NEW TABLE AS rb_new '
                 'FOR EACH STATEMENT EXECUTE FUNCTION %s()', rel, v_function);
  EXECUTE format('CREATE TRIGGER rowbranch_checks_update AFTER UPDATE ON %s REFERENCING OLD TABLE AS rb_old NEW TABLE AS rb_new '
                 'FOR EACH STATEMENT EXECUTE FUNCTION %s()', rel, v_function);
  PERFORM rowbranch.fire_always(rel);
END $$;

CREATE FUNCTION rowbranch.has_generated_key(rel regclass) RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT EXISTS (SELECT 1 FROM pg_index i JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY (i.indkey)
                  WHERE i.indrelid = rel AND i.indisprimary AND a.attgenerated <> '')
$$;

CREATE FUNCTION rowbranch.referenced_sql(rel regclass, v_rows text, v_later text DEFAULT NULL) RETURNS text LANGUAGE plpgsql STABLE
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  f rowbranch.foreign_keys;
  v_steps text := '';
  v_holds text;
  v_acted boolean := false;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.data_rel = rel;
  v_holds := rowbranch.parent_holds_sql(e, v_rows);
  IF v_holds <> '' THEN
    v_steps := format(E'\n      IF v_branch <> 1 THEN%s\n      END IF;', v_holds);
  END IF;
  v_steps := v_steps || rowbranch.parent_holds_sql(e, v_rows, true);
  FOR f IN SELECT * FROM rowbranch.foreign_keys k
            WHERE k.parent = rel AND k.parent_on AND EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.child)
            ORDER BY k.child, k.creation_order, k.name LOOP
    v_steps := v_steps || rowbranch.unless_truncated_sql(f.child, false, rowbranch.cascade_sql(e, f, v_rows))
               || rowbranch.unless_truncated_sql(f.child, true, rowbranch.parent_checks_sql(e, f, v_rows, CASE WHEN v_acted THEN v_later END));
    v_acted := v_acted OR f.on_delete IN ('c', 'n', 'd');
  END LOOP;
  RETURN v_steps;
END $$;

CREATE FUNCTION rowbranch.is_truncated(v_data oid, v_unemptied boolean) RETURNS boolean
  LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_truncated';
REVOKE EXECUTE ON FUNCTION rowbranch.is_truncated(oid, boolean) FROM PUBLIC;

CREATE FUNCTION rowbranch.unless_truncated_sql(v_child regclass, v_unemptied boolean, v_steps text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN v_steps = '' THEN '' ELSE format($c$
      IF NOT rowbranch.is_truncated(%1$L::regclass::oid, %2$L) THEN%3$s
      END IF;$c$, v_child::text, v_unemptied, v_steps) END
$$;

CREATE FUNCTION rowbranch.parent_checks_sql(e rowbranch.enabled, f rowbranch.foreign_keys, v_rows text, v_later text) RETURNS text
LANGUAGE plpgsql STABLE SET search_path = pg_catalog AS $$
DECLARE
  v_deferred boolean := f.deferral <> 'n';
  v_mode text := CASE WHEN v_deferred THEN 'restrict' ELSE 'first' END;
  v_postponed text := '';
  v_unless text := '';
  v_checks text := '';
BEGIN
  IF EXISTS (SELECT 1 FROM rowbranch.action_keys() k WHERE e.data_rel IN (k.parent, k.child)) THEN
    v_postponed := format($c$
      IF v_bad IS NOT NULL THEN
        %s;
        v_bad := CASE WHEN %s THEN NULL ELSE v_bad END;
      END IF;$c$,
      rowbranch.parent_check_sql(e, f, 'v_branch', v_rows, ' INTO v_late', v_mode, true), rowbranch.postpone_sql(f, false, v_later));
    v_unless := format(' AND (%s) IS NOT TRUE', rowbranch.postpone_sql(f, true, v_later));
  END IF;
  IF NOT v_deferred OR f.on_delete <> 'a' OR f.on_update <> 'a' THEN
    v_checks := format($c$
      %1$s;
      IF v_bad IS NOT NULL THEN%9$s
        %1$s;
      END IF;%7$s
      IF v_bad IS NOT NULL AND v_restricts THEN
        RAISE EXCEPTION 'update or delete on table "%%" violates RESTRICT setting of foreign key constraint "%%" on table "%%"', %2$L, %3$L, %4$L
          USING ERRCODE = 'restrict_violation', CONSTRAINT = %3$L,
                DETAIL = rowbranch.key_detail(%8$L, %5$L, v_bad, format('is referenced from table "%%s".', %4$L)),
                SCHEMA = rowbranch.user_schema(%6$L), TABLE = rowbranch.user_name(%6$L);
      END IF;
      IF v_bad IS NOT NULL THEN
        RAISE EXCEPTION 'update or delete on table "%%" violates foreign key constraint "%%" on table "%%"', %2$L, %3$L, %4$L
          USING ERRCODE = 'foreign_key_violation', CONSTRAINT = %3$L,
                DETAIL = rowbranch.key_detail(%8$L, %5$L, v_bad, format('is still referenced from table "%%s".', %4$L)),
                SCHEMA = rowbranch.user_schema(%6$L), TABLE = rowbranch.user_name(%6$L);
      END IF;$c$,
      rowbranch.parent_check_sql(e, f, 'v_branch', v_rows, ' INTO v_bad, v_restricts', v_mode),
      rowbranch.user_name(e.data_rel), f.name, rowbranch.user_name(f.child), f.parent_cols, f.child, v_postponed, e.data_rel,
      rowbranch.child_locks_sql(e, f, v_rows, v_mode));
  END IF;
  IF v_deferred THEN
    v_checks := v_checks || rowbranch.defer_sql(f, rowbranch.parent_check_sql(e, f, 'v_branch', v_rows, ' INTO v_late', 'late'), true, v_unless);
  ELSE
    v_checks := v_checks || rowbranch.latest_check_sql(
      f, true, (SELECT string_agg(format('rowbranch.value_text(v.k%s)', j), ', ' ORDER BY j) FROM generate_subscripts(f.parent_cols, 1) j) || ', v.no_action::text',
      rowbranch.parent_values_sql(e, f, v_rows));
  END IF;
  RETURN v_checks;
END $$;

CREATE FUNCTION rowbranch.child_locks_sql(e rowbranch.enabled, f rowbranch.foreign_keys, v_rows text, v_mode text) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT format($c$
        IF v_branch = 1 THEN
          PERFORM 1 FROM (WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of(v_branch, 9223372036854775807)),
                               v AS MATERIALIZED (SELECT * FROM (%1$s) v WHERE %2$s)
                          SELECT 1 FROM v WHERE EXISTS (SELECT 1 FROM %3$s d WHERE d.rb_branch = 1 AND NOT d.rb_dead AND %4$s FOR KEY SHARE OF d)) l;
        ELSE
          PERFORM 1 FROM (WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of(v_branch, 9223372036854775807)),
                               v AS MATERIALIZED (SELECT v.*, v_branch AS rb_layer FROM (%1$s) v WHERE %2$s)
                          SELECT 1 FROM v CROSS JOIN LATERAL (%5$s) r) l;
        END IF;$c$,
    rowbranch.parent_values_sql(e, f, v_rows),
    format(CASE WHEN v_mode = 'restrict' THEN 'NOT v.waits AND NOT (v.no_action AND %s)' ELSE 'NOT (v.no_action AND %s)' END,
           rowbranch.visible_sql(e.data_rel, rowbranch.key_match(f.parent_cols, f.pp_ops, 'd', 'v', false), 'ch')),
    f.child::text,
    rowbranch.key_match(f.child_cols, f.pf_ops, 'd', 'v', true),
    rowbranch.visible_rows_sql(f.child, rowbranch.key_match(f.child_cols, f.pf_ops, 'd', 'v', true), 'ch',
                               format('rowbranch.hold_kept_row(%L::regclass, v.rb_layer, %s)', f.child::text,
                                      (SELECT string_agg('d.' || u.c, ', ' ORDER BY u.j)
                                         FROM rowbranch.enabled x CROSS JOIN LATERAL unnest(x.pkcols) WITH ORDINALITY u(c, j)
                                        WHERE x.data_rel = f.child))))
$$;

CREATE FUNCTION rowbranch.postpone_sql(f rowbranch.foreign_keys, v_deferrable boolean, v_later text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT concat_ws(' OR ', format(c.call, f.child::text, f.name, v_deferrable, false), v_later || ' AND ' || format(c.call, f.child::text, f.name, v_deferrable, true))
    FROM (VALUES ('rowbranch.postpone_check(%L::regclass::oid, %L, v_branch, %L, %L, v_late)')) c(call)
$$;

CREATE FUNCTION rowbranch.action_keys() RETURNS SETOF rowbranch.foreign_keys LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT k.*
    FROM rowbranch.foreign_keys k
    JOIN rowbranch.enabled c ON c.data_rel = k.child
    JOIN rowbranch.enabled p ON p.data_rel = k.parent
   WHERE k.on_delete IN ('c', 'n', 'd') OR k.on_update IN ('c', 'n', 'd')
$$;

CREATE FUNCTION rowbranch.cascade_sql(e rowbranch.enabled, f rowbranch.foreign_keys, v_rows text) RETURNS text
LANGUAGE plpgsql STABLE SET search_path = pg_catalog AS $$
DECLARE
  v_side int[] := ARRAY(SELECT array_position(e.cols, c) FROM unnest(f.parent_cols) WITH ORDINALITY u(c, j) ORDER BY j);
  v_width int := cardinality(f.parent_cols);
  v_types text[] := ARRAY(SELECT format_type(a.atttypid, a.atttypmod) FROM unnest(f.parent_cols) WITH ORDINALITY u(col, j)
                            JOIN pg_attribute a ON a.attrelid = f.parent AND quote_ident(a.attname) = u.col AND NOT a.attisdropped
                           ORDER BY u.j);
  v_olds text := (SELECT string_agg(format('($1)[i][%s]::%s AS k%s', j, v_types[j], j), ', ' ORDER BY j) FROM generate_subscripts(v_types, 1) j);
  v_match text := rowbranch.child_match_sql(f);
  v_present text := (SELECT string_agg(format('p.o%s IS NOT NULL', s), ' AND ') FROM unnest(v_side) s);
  v_old_keys text := (SELECT string_agg(format('p.o%s AS k%s', s, j), ', ' ORDER BY j) FROM unnest(v_side) WITH ORDINALITY u(s, j));
  v_referencing text := rowbranch.referencing_sql(f);
  v_delete_set text := (SELECT format('SET %s ', string_agg(format('%s = %s', c, CASE f.on_delete WHEN 'n' THEN 'NULL' ELSE 'DEFAULT' END), ', '))
                          FROM unnest(coalesce(f.delete_set_cols, f.child_cols)) c);
  v_update_set text := (SELECT format('SET %s ', string_agg(format('%s = %s', c, CASE f.on_update WHEN 'n' THEN 'NULL' ELSE 'DEFAULT' END), ', '))
                          FROM unnest(f.child_cols) c);
  v_steps text := '';
BEGIN
  IF f.on_delete IN ('c', 'n', 'd') THEN
    v_steps := rowbranch.cascade_step_sql(
      f.child, v_rows, v_old_keys, 'p.op = 3 AND ' || v_present, CASE f.on_delete WHEN 'c' THEN 'DELETE FROM' ELSE 'UPDATE' END,
      CASE f.on_delete WHEN 'c' THEN '' ELSE v_delete_set END || v_referencing, v_width);
  END IF;
  IF f.on_update IN ('n', 'd') THEN
    v_steps := v_steps || rowbranch.cascade_step_sql(
      f.child, v_rows, v_old_keys, 'p.op = 2 AND ' || v_present || ' AND ' || rowbranch.changed_sql(v_side, f.pp_ops), 'UPDATE',
      v_update_set || v_referencing, v_width);
  END IF;
  IF f.on_update = 'c' THEN
    v_steps := v_steps || rowbranch.cascade_step_sql(
      f.child, v_rows,
      (SELECT string_agg(format('p.o%s AS k%s', s, j), ', ' ORDER BY j) FROM unnest(v_side) WITH ORDINALITY u(s, j)) || ', '
        || (SELECT string_agg(format('p.n%s AS k%s', s, v_width + j), ', ' ORDER BY j) FROM unnest(v_side) WITH ORDINALITY u(s, j)),
      'p.op = 2 AND ' || v_present || ' AND ' || rowbranch.changed_sql(v_side, f.pp_ops), 'UPDATE',
      format('SET %s FROM (SELECT %s, %s FROM pg_catalog.generate_subscripts($1, 1) i) v WHERE %s',
             (SELECT string_agg(format('%s = v.n%s', c, j), ', ' ORDER BY j) FROM unnest(f.child_cols) WITH ORDINALITY u(c, j)),
             v_olds,
             (SELECT string_agg(format('($1)[i][%s]::%s AS n%s', v_width + j, v_types[j], j), ', ' ORDER BY j) FROM generate_subscripts(v_types, 1) j),
             v_match),
      2 * v_width);
  END IF;
  RETURN v_steps;
END $$;

CREATE FUNCTION rowbranch.referencing_sql(f rowbranch.foreign_keys) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT CASE WHEN count(DISTINCT u.op) = 1 AND bool_and(p.atttypid = c.atttypid OR u.op = 'OPERATOR(pg_catalog.=)')
                   AND bool_and(rowbranch.infix_resolves(u.op, c.atttypid, p.atttypid))
              THEN format('WHERE (%s) %s ANY (SELECT %s FROM (SELECT pg_catalog.array_agg(u.slot ORDER BY u.o) AS slots '
                          'FROM pg_catalog.unnest($1) WITH ORDINALITY u(slot, o) '
                          'GROUP BY (u.o OPERATOR(pg_catalog.-) 1) OPERATOR(pg_catalog./) pg_catalog.array_length($1, 2)) r)',
                          string_agg('d.' || u.ccol, ', ' ORDER BY u.j), min(u.op), rowbranch.typed_slots(f.parent, f.parent_cols, false, 'r.slots'))
              ELSE format('WHERE EXISTS (SELECT 1 FROM (SELECT %s FROM pg_catalog.generate_subscripts($1, 1) i) v WHERE %s)',
                          rowbranch.typed_slots(f.parent, f.parent_cols, false, '($1)[i]'), rowbranch.child_match_sql(f)) END
    FROM unnest(f.parent_cols, f.child_cols, f.pf_ops) WITH ORDINALITY u(pcol, ccol, op, j)
    JOIN pg_catalog.pg_attribute p ON p.attrelid = f.parent AND quote_ident(p.attname) = u.pcol AND NOT p.attisdropped
    JOIN pg_catalog.pg_attribute c ON c.attrelid = f.child AND quote_ident(c.attname) = u.ccol AND NOT c.attisdropped
$$;

CREATE FUNCTION rowbranch.child_match_sql(f rowbranch.foreign_keys) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT string_agg(rowbranch.operator_sql(u.op, 'v.k' || u.j, 'd.' || u.ccol, p.atttypid, c.atttypid), ' AND ' ORDER BY u.j)
    FROM unnest(f.parent_cols, f.child_cols, f.pf_ops) WITH ORDINALITY u(pcol, ccol, op, j)
    JOIN pg_catalog.pg_attribute p ON p.attrelid = f.parent AND quote_ident(p.attname) = u.pcol AND NOT p.attisdropped
    JOIN pg_catalog.pg_attribute c ON c.attrelid = f.child AND quote_ident(c.attname) = u.ccol AND NOT c.attisdropped
$$;

CREATE FUNCTION rowbranch.cascade_step_sql(v_child regclass, v_rows text, v_keys text, v_cond text, v_verb text, v_rest text,
                                           v_count int) RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT format($c$
      SELECT array_agg(ARRAY[%1$s]) INTO v_gone FROM (SELECT DISTINCT %2$s FROM %3$s WHERE %4$s) v;
      IF v_gone IS NOT NULL THEN
        PERFORM rowbranch.cascade_write(%5$L::regclass, %6$L, %7$L, v_gone);
      END IF;$c$,
    (SELECT string_agg(format('rowbranch.value_text(v.k%s)', j), ', ' ORDER BY j) FROM generate_series(1, v_count) j),
    v_keys, v_rows, v_cond, v_child::text, v_verb, v_rest)
$$;

CREATE FUNCTION rowbranch.cascade_write(v_child regclass, v_verb text, v_rest text, v_vals text[]) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_view regclass;
BEGIN
  SELECT e.user_rel INTO STRICT v_view FROM rowbranch.enabled e WHERE e.data_rel = v_child;
  PERFORM rowbranch.cascade(v_view, format('%s %s d %s', v_verb, v_view, v_rest), v_vals);
END $$;

CREATE FUNCTION rowbranch.cascade(v_view regclass, v_query text, v_vals text[]) RETURNS void
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_cascade';
REVOKE EXECUTE ON FUNCTION rowbranch.cascade(regclass, text, text[]), rowbranch.cascade_write(regclass, text, text, text[]) FROM PUBLIC;

CREATE FUNCTION rowbranch.defer_sql(f rowbranch.foreign_keys, v_query text, v_referenced boolean, v_unless text DEFAULT '') RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT format($c$
      %1$s;
      IF v_late IS NOT NULL%5$s THEN
        PERFORM rowbranch.defer_check(%2$L::regclass::oid, %3$L, v_branch, %4$L, v_late);
      END IF;$c$, v_query, f.child::text, f.name, v_referenced, v_unless)
$$;

CREATE FUNCTION rowbranch.postpone_check(v_child oid, v_name name, v_branch int, v_deferrable boolean, v_later boolean, v_vals text[])
RETURNS boolean LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_postpone_check';

CREATE FUNCTION rowbranch.check_postponed(v_child oid, v_name name, v_branch int, v_deferrable boolean, v_vals text[], v_writer oid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  f rowbranch.foreign_keys;
  v_bad text;
  v_restricts boolean;
BEGIN
  PERFORM rowbranch.run_code_as(v_writer);
  SELECT * INTO f FROM rowbranch.foreign_keys k WHERE k.child = v_child AND k.name = v_name;
  IF NOT FOUND THEN
    RETURN;
  END IF;
  IF v_deferrable THEN
    EXECUTE rowbranch.late_check_sql(f, true) INTO v_bad USING v_branch, v_vals;
  ELSE
    EXECUTE rowbranch.late_check_sql(f, true, true) INTO v_bad, v_restricts USING v_branch, v_vals;
  END IF;
  IF v_bad IS NULL THEN
    RETURN;
  END IF;
  IF v_deferrable THEN
    PERFORM rowbranch.defer_check(v_child, v_name, v_branch, true, v_vals, NULL, v_writer);
  ELSE
    PERFORM rowbranch.raise_referenced(f, v_bad, v_restricts, v_writer);
  END IF;
END $$;
REVOKE EXECUTE ON FUNCTION rowbranch.postpone_check(oid, name, int, boolean, boolean, text[]),
  rowbranch.check_postponed(oid, name, int, boolean, text[], oid) FROM PUBLIC;

CREATE FUNCTION rowbranch.raise_referenced(f rowbranch.foreign_keys, v_bad text, v_restricts boolean DEFAULT false,
                                           v_writer oid DEFAULT NULL) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
  IF v_restricts THEN
    RAISE EXCEPTION 'update or delete on table "%" violates RESTRICT setting of foreign key constraint "%" on table "%"',
      rowbranch.user_name(f.parent), f.name, rowbranch.user_name(f.child)
      USING ERRCODE = 'restrict_violation', CONSTRAINT = f.name,
            DETAIL = rowbranch.key_detail(f.parent, f.parent_cols, v_bad,
                                          format('is referenced from table "%s".', rowbranch.user_name(f.child)), v_writer),
            SCHEMA = rowbranch.user_schema(f.child), TABLE = rowbranch.user_name(f.child);
  END IF;
  RAISE EXCEPTION 'update or delete on table "%" violates foreign key constraint "%" on table "%"',
    rowbranch.user_name(f.parent), f.name, rowbranch.user_name(f.child)
    USING ERRCODE = 'foreign_key_violation', CONSTRAINT = f.name,
          DETAIL = rowbranch.key_detail(f.parent, f.parent_cols, v_bad,
                                        format('is still referenced from table "%s".', rowbranch.user_name(f.child)), v_writer),
          SCHEMA = rowbranch.user_schema(f.child), TABLE = rowbranch.user_name(f.child);
END $$;

CREATE FUNCTION rowbranch.defer_check(v_child oid, v_name name, v_branch int, v_referenced boolean, v_vals text[],
                                      v_index regclass DEFAULT NULL, v_writer oid DEFAULT NULL) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_queued tid;
  v_key oid;
  v_contended boolean := v_index IS NOT NULL AND rowbranch.unique_contended(v_index, v_branch, v_vals);
BEGIN
  IF v_index IS NOT NULL AND NOT v_contended AND rowbranch.late_duplicate(v_child, v_name, v_branch, v_vals, false) IS NULL THEN
    RETURN;
  END IF;
  SELECT c.oid INTO STRICT v_key
    FROM pg_constraint c
   WHERE c.conrelid = coalesce((SELECT e.user_rel FROM rowbranch.enabled e WHERE e.data_rel = v_child), v_child)
     AND c.conname = v_name AND c.contype = 't';
  PERFORM rowbranch.check_queued(v_child, v_key, v_referenced);
  INSERT INTO rowbranch.deferred_checks (child, key, branch, referenced, vals, contended, writer)
  VALUES (v_child, v_key, v_branch, v_referenced, v_vals, v_contended, coalesce(v_writer, rowbranch.writing_role()))
  RETURNING ctid INTO STRICT v_queued;
  DELETE FROM rowbranch.deferred_checks WHERE ctid = v_queued;
END $$;

CREATE FUNCTION rowbranch.check_queued(v_child oid, v_key oid, v_referenced boolean) RETURNS void
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_check_queued';
CREATE FUNCTION rowbranch.check_fired(v_child oid, v_key oid, v_referenced boolean) RETURNS void
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_check_fired';
REVOKE EXECUTE ON FUNCTION rowbranch.check_queued(oid, oid, boolean), rowbranch.check_fired(oid, oid, boolean) FROM PUBLIC;

CREATE FUNCTION rowbranch.writing_role() RETURNS oid LANGUAGE c VOLATILE AS 'MODULE_PATHNAME', 'rowbranch_writing_role';
CREATE FUNCTION rowbranch.run_code_as(v_role oid) RETURNS void LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_run_code_as';
REVOKE EXECUTE ON FUNCTION rowbranch.writing_role(), rowbranch.run_code_as(oid) FROM PUBLIC;

CREATE FUNCTION rowbranch.unique_contended(v_index regclass, v_layer int, v_vals text[]) RETURNS boolean
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_unique_contended';
CREATE FUNCTION rowbranch.unique_wait(v_index regclass, v_layer int, v_vals text[]) RETURNS text
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_unique_wait';
REVOKE EXECUTE ON FUNCTION rowbranch.unique_contended(regclass, int, text[]), rowbranch.unique_wait(regclass, int, text[]) FROM PUBLIC;

CREATE FUNCTION rowbranch.check_deferred_key() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  f rowbranch.foreign_keys;
  v_name name;
  v_bad text;
BEGIN
  PERFORM rowbranch.check_fired(NEW.child, NEW.key, NEW.referenced);
  PERFORM rowbranch.run_code_as(NEW.writer);
  SELECT c.conname INTO STRICT v_name FROM pg_constraint c WHERE c.oid = NEW.key;
  SELECT * INTO f FROM rowbranch.foreign_keys k WHERE k.child = NEW.child AND k.name = v_name;
  IF NOT FOUND THEN
    IF rowbranch.exclusion_named(NEW.child, v_name) IS NULL THEN
      PERFORM rowbranch.check_late_unique(NEW.child, v_name, NEW.branch, NEW.vals, NEW.contended);
    ELSE
      PERFORM rowbranch.check_late_exclusion(NEW.child, v_name, NEW.branch, NEW.vals);
    END IF;
    RETURN NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = f.child)
     AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = f.parent) THEN
    PERFORM rowbranch.check_queued_plain_key(f, NEW.branch, NEW.referenced, NEW.vals, NEW.writer);
    RETURN NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = f.child)
     OR NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = f.parent) THEN
    RETURN NULL;
  END IF;
  EXECUTE rowbranch.late_check_sql(f, NEW.referenced, false, NEW.branch = 1) INTO v_bad USING NEW.branch, NEW.vals;
  IF v_bad IS NOT NULL AND NEW.referenced THEN
    EXECUTE rowbranch.late_locks_sql(f, NEW.branch = 1) USING NEW.branch, NEW.vals;
    EXECUTE rowbranch.late_check_sql(f, true) INTO v_bad USING NEW.branch, NEW.vals;
  END IF;
  IF v_bad IS NULL AND NOT NEW.referenced AND NEW.branch = 1 THEN
    EXECUTE rowbranch.late_check_sql(f, false) INTO v_bad USING NEW.branch, NEW.vals;
  END IF;
  IF v_bad IS NULL THEN
    RETURN NULL;
  END IF;
  IF NEW.referenced THEN
    PERFORM rowbranch.raise_referenced(f, v_bad, false, NEW.writer);
  END IF;
  RAISE EXCEPTION 'insert or update on table "%" violates foreign key constraint "%"', rowbranch.user_name(f.child), f.name
    USING ERRCODE = 'foreign_key_violation', CONSTRAINT = f.name,
          DETAIL = rowbranch.key_detail(f.child, f.child_cols, v_bad,
                                        format('is not present in table "%s".', rowbranch.user_name(f.parent)), NEW.writer),
          SCHEMA = rowbranch.user_schema(f.child), TABLE = rowbranch.user_name(f.child);
END $$;

CREATE FUNCTION rowbranch.late_check_sql(f rowbranch.foreign_keys, v_referenced boolean, v_marked boolean DEFAULT false,
                                         v_main boolean DEFAULT false) RETURNS text
LANGUAGE plpgsql STABLE SET search_path = pg_catalog AS $$
DECLARE
  c rowbranch.enabled;
  v_taken text := rowbranch.visible_sql(f.parent, rowbranch.key_match(f.parent_cols, f.pp_ops, 'd', 'v', false), 'ch');
BEGIN
  IF v_referenced THEN
    RETURN format($q$
      WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of($1, 9223372036854775807)),
           v AS MATERIALIZED (SELECT DISTINCT %1$s
                                FROM (SELECT array_agg(u.slot ORDER BY u.o) AS slots FROM unnest($2) WITH ORDINALITY u(slot, o)
                                       GROUP BY (u.o - 1) / array_length($2, 2)) r)
      SELECT concat_ws(', ', %2$s)%5$s FROM v WHERE %3$s AND NOT %4$s LIMIT 1$q$,
      rowbranch.typed_slots(f.parent, f.parent_cols, false, 'r.slots')
        || CASE WHEN v_marked THEN format(', r.slots[%s]::boolean AS no_action', cardinality(f.parent_cols) + 1) ELSE '' END,
      (SELECT string_agg(format('rowbranch.value_text(v.k%s)', j), ', ' ORDER BY j) FROM generate_subscripts(f.parent_cols, 1) j),
      rowbranch.visible_sql(f.child, rowbranch.key_match(f.child_cols, f.pf_ops, 'd', 'v', true), 'ch'),
      CASE WHEN v_marked THEN format('(v.no_action AND %s)', v_taken) ELSE v_taken END,
      CASE WHEN v_marked THEN ', NOT v.no_action' ELSE '' END);
  END IF;
  SELECT * INTO c FROM rowbranch.enabled x WHERE x.data_rel = f.child;
  IF NOT FOUND THEN
    RETURN rowbranch.plain_child_sql(f, format('(SELECT %s FROM (SELECT array_agg(u.slot ORDER BY u.o) AS slots FROM unnest($2) WITH ORDINALITY u(slot, o) '
                                               'GROUP BY (u.o - 1) / array_length($2, 2)) g)', rowbranch.typed_slots(f.child, f.child_cols, true, 'g.slots')));
  END IF;
  RETURN format($q$
      WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of($1, 9223372036854775807)),
           q AS MATERIALIZED (SELECT DISTINCT %1$s FROM generate_subscripts($2, 1) i),
           v AS MATERIALIZED (SELECT DISTINCT r.* FROM q CROSS JOIN LATERAL (%2$s) r WHERE %3$s)
      SELECT concat_ws(', ', %4$s) FROM v WHERE NOT %5$s LIMIT 1$q$,
    rowbranch.typed_slots(f.child, c.pkcols, true),
    rowbranch.visible_rows_sql(f.child, rowbranch.key_equal(f.child, 'd', 'q'), 'ch',
                               (SELECT string_agg(format('d.%s AS k%s', u.col, u.j), ', ' ORDER BY u.j)
                                  FROM unnest(f.child_cols) WITH ORDINALITY u(col, j))),
    rowbranch.key_held_sql(ARRAY(SELECT format('r.k%s', j) FROM generate_subscripts(f.child_cols, 1) j ORDER BY j), f.match_full),
    (SELECT string_agg(format('rowbranch.value_text(v.k%s)', j), ', ' ORDER BY j) FROM generate_subscripts(f.child_cols, 1) j),
    rowbranch.referenced_row_sql(f, v_main, false));
END $$;

CREATE FUNCTION rowbranch.late_locks_sql(f rowbranch.foreign_keys, v_main boolean) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog AS $$
  SELECT format($q$
      WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of($1, 9223372036854775807)),
           v AS MATERIALIZED (SELECT DISTINCT %1$s, $1 AS rb_layer
                                FROM (SELECT array_agg(u.slot ORDER BY u.o) AS slots FROM unnest($2) WITH ORDINALITY u(slot, o)
                                       GROUP BY (u.o - 1) / array_length($2, 2)) r),
           w AS MATERIALIZED (SELECT * FROM v WHERE NOT %2$s)
      SELECT 1 FROM w v %3$s$q$,
    rowbranch.typed_slots(f.parent, f.parent_cols, false, 'r.slots'),
    rowbranch.visible_sql(f.parent, rowbranch.key_match(f.parent_cols, f.pp_ops, 'd', 'v', false), 'ch'),
    CASE WHEN v_main
         THEN format('WHERE EXISTS (SELECT 1 FROM %s d WHERE d.rb_branch = 1 AND NOT d.rb_dead AND %s FOR KEY SHARE OF d)',
                     f.child::text, rowbranch.key_match(f.child_cols, f.pf_ops, 'd', 'v', true))
         ELSE format('CROSS JOIN LATERAL (%s) r',
                     rowbranch.visible_rows_sql(f.child, rowbranch.key_match(f.child_cols, f.pf_ops, 'd', 'v', true), 'ch',
                                                format('rowbranch.hold_kept_row(%L::regclass, v.rb_layer, %s)', f.child::text,
                                                       (SELECT string_agg('d.' || u.c, ', ' ORDER BY u.j)
                                                          FROM rowbranch.enabled x CROSS JOIN LATERAL unnest(x.pkcols) WITH ORDINALITY u(c, j)
                                                         WHERE x.data_rel = f.child)))) END)
$$;

CREATE FUNCTION rowbranch.typed_slots(rel regclass, v_cols text[], v_named boolean, v_slots text DEFAULT '($2)[i]') RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT string_agg(format('%s[%s]::%s AS %s', v_slots, u.j, pg_catalog.format_type(a.atttypid, a.atttypmod),
                           CASE WHEN v_named THEN u.col ELSE 'k' || u.j END), ', ' ORDER BY u.j)
    FROM unnest(v_cols) WITH ORDINALITY u(col, j)
    JOIN pg_catalog.pg_attribute a ON a.attrelid = rel AND quote_ident(a.attname) = u.col AND NOT a.attisdropped
$$;

CREATE FUNCTION rowbranch.fire_deferred_trigger() RETURNS trigger LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_fire_queued';

CREATE FUNCTION rowbranch.defer_keys(v_view regclass, v_data regclass, v_names name[], v_deferrals "char"[]) RETURNS void
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_defer_keys';
REVOKE EXECUTE ON FUNCTION rowbranch.defer_keys(regclass, regclass, name[], "char"[]), rowbranch.sync_deferred_keys(regclass),
  rowbranch.fire_deferred_trigger(),
  rowbranch.defer_check(oid, name, int, boolean, text[], regclass, oid) FROM PUBLIC;

CREATE FUNCTION rowbranch.unless_replica(v_checks text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN coalesce(v_checks, '') = '' THEN '' ELSE
    format(E'\n      IF pg_catalog.current_setting(%L) <> %L THEN%s\n      END IF;', 'session_replication_role', 'replica', v_checks) END
$$;

CREATE FUNCTION rowbranch.plain_children_checks_sql(v_rows text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format($c$
      SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.data_rel = TG_RELID;
      FOR f IN SELECT * FROM rowbranch.foreign_keys k
                WHERE k.parent = TG_RELID AND k.parent_on
                  AND EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t
                               WHERE t.tgrelid = k.child AND t.tgfoid = 'rowbranch.check_plain_child()'::pg_catalog.regprocedure)
                ORDER BY k.child, k.name LOOP
        EXECUTE rowbranch.plain_child_check_sql(e, f, '$1', %1$L, rowbranch.plain_child_mode(f)) INTO v_bad, v_restricts USING v_branch, v_seq;
        IF v_bad IS NOT NULL THEN
          PERFORM rowbranch.raise_referenced(f, v_bad, v_restricts);
        END IF;
        IF f.deferral <> 'n' THEN
          EXECUTE rowbranch.plain_child_late_sql(e, f, '$1', %1$L) INTO v_late USING v_branch, v_seq;
          IF v_late IS NOT NULL THEN
            PERFORM rowbranch.defer_check(f.child::pg_catalog.oid, f.name, v_branch, true, v_late);
          END IF;
        END IF;
      END LOOP;$c$, v_rows)
$$;

CREATE FUNCTION rowbranch.plain_child_mode(f rowbranch.foreign_keys) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN f.deferral = 'n' THEN 'first' ELSE 'restrict' END
$$;

CREATE FUNCTION rowbranch.plain_child_late_sql(e rowbranch.enabled, f rowbranch.foreign_keys, v_branch_expr text, v_rows text) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT format($q$
      WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of(%1$s, 9223372036854775807))
      SELECT %2$s FROM (%3$s) v WHERE v.waits AND NOT %4$s$q$,
    v_branch_expr, rowbranch.found_sql(cardinality(f.parent_cols), 'late'), rowbranch.parent_values_sql(e, f, v_rows),
    rowbranch.visible_sql(e.data_rel, rowbranch.key_match(f.parent_cols, f.pp_ops, 'd', 'v', false), 'ch'))
$$;

CREATE FUNCTION rowbranch.check_plain_children(rel regclass, v_rel oid, v_branch int) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  e rowbranch.enabled;
  f rowbranch.foreign_keys;
  v_bad text;
  v_restricts boolean;
  v_late text[];
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.data_rel = rel;
  FOR f IN SELECT * FROM rowbranch.foreign_keys k
            WHERE k.parent = rel AND k.parent_on
              AND EXISTS (SELECT 1 FROM pg_trigger t
                           WHERE t.tgrelid = k.child AND t.tgfoid = 'rowbranch.check_plain_child()'::regprocedure)
            ORDER BY k.child, k.name LOOP
    EXECUTE rowbranch.plain_child_check_sql(e, f, '$1', rowbranch.pending_sql(e, '$2'), rowbranch.plain_child_mode(f))
      INTO v_bad, v_restricts USING v_branch, v_rel;
    IF v_bad IS NOT NULL THEN
      PERFORM rowbranch.raise_referenced(f, v_bad, v_restricts);
    END IF;
    IF f.deferral <> 'n' THEN
      EXECUTE rowbranch.plain_child_late_sql(e, f, '$1', rowbranch.pending_sql(e, '$2')) INTO v_late USING v_branch, v_rel;
      IF v_late IS NOT NULL THEN
        PERFORM rowbranch.defer_check(f.child::oid, f.name, v_branch, true, v_late);
      END IF;
    END IF;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.plain_child_check_sql(e rowbranch.enabled, f rowbranch.foreign_keys, v_branch_expr text, v_rows text,
                                                v_mode text DEFAULT 'first') RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
  SELECT format($q$
      WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of(%1$s, 9223372036854775807))
      SELECT concat_ws(', ', %2$s), v.restricts
        FROM unnest((SELECT rowbranch.referenced_keys(%3$s::oid, %4$L, array_agg(ROW(%2$s, v.no_action, v.restricts)))
                       FROM (%5$s) v WHERE %8$sNOT (v.no_action AND %7$s))) AS v(%6$s)
       LIMIT 1$q$,
    v_branch_expr, k.keys, (SELECT c.relowner FROM pg_catalog.pg_class c WHERE c.oid = f.child),
    format('WITH c AS MATERIALIZED (SELECT v.* FROM unnest($1) AS v(%2$s) WHERE EXISTS (SELECT 1 FROM %3$s d WHERE %4$s)) '
           'SELECT array_agg(ROW(%1$s, v.no_action, v.restricts)) FROM c v WHERE EXISTS (SELECT 1 FROM %3$s d WHERE %4$s FOR KEY SHARE OF d)',
           k.keys, k.columns, f.child, k.matches),
    CASE WHEN v_mode = 'queued'
         THEN format('SELECT DISTINCT %s, true AS waits, true AS no_action, false AS restricts '
                     'FROM (SELECT array_agg(u.slot ORDER BY u.o) AS slots FROM unnest($2) WITH ORDINALITY u(slot, o) '
                     'GROUP BY (u.o - 1) / array_length($2, 2)) r',
                     rowbranch.typed_slots(f.parent, f.parent_cols, false, 'r.slots'))
         ELSE rowbranch.parent_values_sql(e, f, v_rows) END,
    k.columns,
    rowbranch.visible_sql(e.data_rel, rowbranch.key_match(f.parent_cols, f.pp_ops, 'd', 'v', false), 'ch'),
    CASE WHEN v_mode = 'restrict' THEN 'NOT v.waits AND ' ELSE '' END)
    FROM (SELECT string_agg(format('v.k%s', u.j), ', ' ORDER BY u.j),
                 string_agg(format('k%s %s', u.j, format_type(a.atttypid, a.atttypmod)), ', ' ORDER BY u.j) || ', no_action boolean, restricts boolean',
                 string_agg(rowbranch.operator_sql(u.op, format('v.k%s%s', u.j, l.clause), 'd.' || u.child_col, a.atttypid, ca.atttypid),
                            ' AND ' ORDER BY u.j)
            FROM unnest(f.parent_cols, f.child_cols, f.pf_ops) WITH ORDINALITY u(col, child_col, op, j)
            JOIN pg_catalog.pg_attribute a ON a.attrelid = f.parent AND quote_ident(a.attname) = u.col AND NOT a.attisdropped
            JOIN pg_catalog.pg_attribute ca ON ca.attrelid = f.child AND quote_ident(ca.attname) = u.child_col AND NOT ca.attisdropped
            LEFT JOIN LATERAL (SELECT format(' COLLATE %I.%I', n.nspname, c.collname)
                                 FROM pg_catalog.pg_collation c JOIN pg_catalog.pg_namespace n ON n.oid = c.collnamespace
                                WHERE c.oid = a.attcollation) l(clause) ON true) k(keys, columns, matches)
$$;

CREATE FUNCTION rowbranch.referenced_keys(v_owner oid, v_query text, v_keys record[]) RETURNS record[]
  LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_referenced_keys';
REVOKE EXECUTE ON FUNCTION rowbranch.referenced_keys(oid, text, record[]) FROM PUBLIC;

CREATE FUNCTION rowbranch.check_merged_unique(v_id int, v_fork bigint, v_target int) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
  e rowbranch.enabled;
  x record;
  v_dup text;
  v_vals text[];
BEGIN
  FOR e IN SELECT * FROM rowbranch.enabled ORDER BY data_rel LOOP
    FOR x IN SELECT * FROM rowbranch.deferred_uniques(e.data_rel, e.cols) LOOP
      EXECUTE format('SELECT array_agg(ARRAY[%s]) FROM (SELECT DISTINCT %s FROM %s WHERE p.op <> 3) v(%s)',
                     (SELECT string_agg(format('rowbranch.value_text(v.k%s)', o), ', ' ORDER BY o) FROM generate_subscripts(x.uidx, 1) o),
                     (SELECT string_agg(format('p.n%s', s), ', ' ORDER BY o) FROM unnest(x.uidx) WITH ORDINALITY u(s, o)),
                     rowbranch.diff_rows_sql(e),
                     (SELECT string_agg(format('k%s', o), ', ' ORDER BY o) FROM generate_subscripts(x.uidx, 1) o))
        INTO v_vals USING v_id, v_fork, v_target;
      IF v_vals IS NOT NULL THEN
        PERFORM rowbranch.check_late_unique(e.data_rel, x.index_name, v_target, v_vals);
      END IF;
    END LOOP;
  END LOOP;
  IF (SELECT b.fork_seq FROM rowbranch.branch_list b WHERE b.id = v_target) IS NULL THEN
    RETURN;
  END IF;
  FOR e IN SELECT * FROM rowbranch.enabled ORDER BY data_rel LOOP
    FOR x IN SELECT * FROM rowbranch.unique_indexes(e.data_rel, e.cols) LOOP
      EXECUTE rowbranch.index_dup_sql(e.data_rel, e.cols, e.pkcols, rowbranch.diff_rows_sql(e), '$3', '', x.nnd, x.uidx, x.ucols, x.index_oid)
        INTO v_dup USING v_id, v_fork, v_target;
      IF v_dup IS NOT NULL THEN
        RAISE EXCEPTION 'duplicate key value violates unique constraint "%"', x.index_name USING ERRCODE = 'unique_violation',
          CONSTRAINT = x.index_name, DETAIL = format('Key (%s)=(%s) already exists.', array_to_string(x.ucols, ', '), v_dup);
      END IF;
    END LOOP;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.check_merged_exclusion(v_id int, v_fork bigint, v_target int) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
  e rowbranch.enabled;
  x record;
  v_vals text[];
  v_hit text;
BEGIN
  FOR e IN SELECT * FROM rowbranch.enabled ORDER BY data_rel LOOP
    FOR x IN SELECT * FROM rowbranch.exclusion_constraints(e.data_rel, e.cols) c WHERE c.deferral <> 'n' LOOP
      EXECUTE format('SELECT array_agg(ARRAY[%s]) FROM %s WHERE p.op <> 3',
                     (SELECT string_agg(format('rowbranch.value_text(p.n%s)', array_position(e.cols, k.col)), ', ' ORDER BY k.ord)
                        FROM unnest(e.pkcols) WITH ORDINALITY k(col, ord)),
                     rowbranch.diff_rows_sql(e))
        INTO v_vals USING v_id, v_fork, v_target;
      IF v_vals IS NOT NULL THEN
        PERFORM rowbranch.check_late_exclusion(e.data_rel, x.constraint_name, v_target, v_vals);
      END IF;
    END LOOP;
  END LOOP;
  IF (SELECT b.fork_seq FROM rowbranch.branch_list b WHERE b.id = v_target) IS NULL THEN
    RETURN;
  END IF;
  FOR e IN SELECT * FROM rowbranch.enabled ORDER BY data_rel LOOP
    FOR x IN SELECT * FROM rowbranch.exclusion_constraints(e.data_rel, e.cols) c WHERE c.deferral = 'n' LOOP
      EXECUTE rowbranch.exclusion_hit_sql(e.data_rel, e.cols, e.pkcols, rowbranch.diff_rows_sql(e), '$3', '', x.am, x.index_oid, x.xops)
        INTO v_hit USING v_id, v_fork, v_target;
      IF v_hit IS NOT NULL THEN
        RAISE EXCEPTION 'conflicting key value violates exclusion constraint "%"', x.constraint_name USING ERRCODE = 'exclusion_violation',
          CONSTRAINT = x.constraint_name, DETAIL = v_hit;
      END IF;
    END LOOP;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.check_merged_keys(v_name text, v_parent text, v_id int, v_fork bigint, v_target int, v_caller oid) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
  f rowbranch.foreign_keys;
  p rowbranch.enabled;
  c rowbranch.enabled;
  v_bad text;
  v_restricts boolean;
  v_vals text[];
BEGIN
  FOR f IN SELECT * FROM rowbranch.foreign_keys k
            WHERE EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.parent)
              AND (EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.child)
                   OR EXISTS (SELECT 1 FROM pg_catalog.pg_trigger t
                               WHERE t.tgrelid = k.child AND t.tgfoid = 'rowbranch.check_plain_child()'::regprocedure))
            ORDER BY k.child, k.name LOOP
    SELECT * INTO STRICT p FROM rowbranch.enabled x WHERE x.data_rel = f.parent;
    SELECT * INTO c FROM rowbranch.enabled x WHERE x.data_rel = f.child;
    IF FOUND THEN
      EXECUTE rowbranch.child_check_sql(c, f, '$3', rowbranch.diff_rows_sql(c), '') INTO v_bad USING v_id, v_fork, v_target;
      IF v_bad IS NOT NULL THEN
        RAISE EXCEPTION 'merge of branch "%" into "%" violates foreign key constraint "%" on table "%"',
          v_name, v_parent, f.name, rowbranch.user_name(f.child)
          USING ERRCODE = 'foreign_key_violation', CONSTRAINT = f.name,
                DETAIL = rowbranch.key_detail(f.child, f.child_cols, v_bad,
                                              format('is not present in table "%s".', rowbranch.user_name(f.parent)), v_caller);
      END IF;
    END IF;
    EXECUTE CASE WHEN c.data_rel IS NULL THEN rowbranch.plain_child_check_sql(p, f, '$3', rowbranch.diff_rows_sql(p))
                 ELSE rowbranch.parent_check_sql(p, f, '$3', rowbranch.diff_rows_sql(p), '') END INTO v_bad, v_restricts USING v_id, v_fork, v_target;
    IF v_bad IS NOT NULL THEN
      RAISE EXCEPTION 'merge of branch "%" into "%" violates foreign key constraint "%" on table "%"',
        v_name, v_parent, f.name, rowbranch.user_name(f.child)
        USING ERRCODE = 'foreign_key_violation', CONSTRAINT = f.name,
              DETAIL = rowbranch.key_detail(f.parent, f.parent_cols, v_bad,
                                            format('is still referenced from table "%s".', rowbranch.user_name(f.child)), v_caller);
    END IF;
  END LOOP;
  FOR f IN SELECT * FROM rowbranch.foreign_keys k
            WHERE EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.child)
              AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = k.parent)
            ORDER BY k.child, k.name LOOP
    SELECT * INTO STRICT c FROM rowbranch.enabled x WHERE x.data_rel = f.child;
    EXECUTE rowbranch.plain_parent_values_sql(c, f, rowbranch.diff_rows_sql(c), '') INTO v_vals USING v_id, v_fork, v_target;
    v_bad := CASE WHEN v_vals IS NOT NULL THEN rowbranch.missing_plain_parent(f, v_vals) END;
    IF v_bad IS NOT NULL THEN
      RAISE EXCEPTION 'merge of branch "%" into "%" violates foreign key constraint "%" on table "%"',
        v_name, v_parent, f.name, rowbranch.user_name(f.child)
        USING ERRCODE = 'foreign_key_violation', CONSTRAINT = f.name,
              DETAIL = rowbranch.key_detail(f.child, f.child_cols, v_bad,
                                            format('is not present in table "%s".', rowbranch.user_name(f.parent)), v_caller);
    END IF;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.diff_rows_sql(e rowbranch.enabled) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format($q$(SELECT CASE WHEN x.rb_old IS NULL THEN 1 WHEN x.rb_new IS NULL THEN 3 ELSE 2 END AS op, %1$s, %2$s
                      FROM (%3$s) x LEFT JOIN LATERAL pg_catalog.jsonb_populate_record(NULL::%4$s, x.rb_old) b ON true) p$q$,
                string_agg(format('b.%s AS o%s', u.c, u.i), ', ' ORDER BY u.i), string_agg(format('x.%s AS n%s', u.c, u.i), ', ' ORDER BY u.i),
                rowbranch.changes_sql(e), e.user_rel)
    FROM unnest(e.cols) WITH ORDINALITY u(c, i)
$$;

CREATE FUNCTION rowbranch.check_plain_child() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  f rowbranch.foreign_keys;
  v_bad text[];
  v_late text[];
BEGIN
  FOR f IN SELECT * FROM rowbranch.foreign_keys k
            WHERE k.child = TG_RELID AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.parent)
            ORDER BY k.creation_order, k.name LOOP
    IF f.deferral <> 'n' THEN
      EXECUTE rowbranch.plain_child_values_sql(f, 'rb_new') INTO v_late;
      IF v_late IS NOT NULL THEN
        PERFORM rowbranch.defer_check(f.child::oid, f.name, 1, false, v_late);
      END IF;
      CONTINUE;
    END IF;
    EXECUTE rowbranch.plain_child_hold_sql(f, 'rb_new');
    EXECUTE rowbranch.plain_child_sql(f, 'rb_new') INTO v_bad;
    IF v_bad IS NOT NULL THEN
      RAISE EXCEPTION 'insert or update on table "%" violates foreign key constraint "%"', TG_TABLE_NAME, f.name
        USING ERRCODE = 'foreign_key_violation', CONSTRAINT = f.name,
              DETAIL = rowbranch.key_detail(f.child, f.child_cols, v_bad[2],
                                            format('is not present in table "%s" on branch "%s".', rowbranch.user_name(f.parent), v_bad[1])),
              SCHEMA = TG_TABLE_SCHEMA, TABLE = TG_TABLE_NAME;
    END IF;
    IF rowbranch.keeps_snapshot() THEN
      EXECUTE rowbranch.plain_child_values_sql(f, 'rb_new') INTO v_late;
      IF v_late IS NOT NULL THEN
        PERFORM rowbranch.check_latest(f.child::oid, f.name, 1, false, v_late);
      END IF;
    END IF;
  END LOOP;
  RETURN NULL;
END $$;

CREATE FUNCTION rowbranch.check_queued_plain_key(f rowbranch.foreign_keys, v_branch int, v_referenced boolean, v_vals text[], v_writer oid)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  e rowbranch.enabled;
  v_bad text;
  v_restricts boolean;
BEGIN
  IF NOT v_referenced THEN
    PERFORM rowbranch.check_queued_plain_rows(f, v_vals);
    RETURN;
  END IF;
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.data_rel = f.parent;
  EXECUTE rowbranch.plain_child_check_sql(e, f, '$1', NULL, 'queued') INTO v_bad, v_restricts USING v_branch, v_vals;
  IF v_bad IS NOT NULL THEN
    PERFORM rowbranch.raise_referenced(f, v_bad, false, v_writer);
  END IF;
END $$;

CREATE FUNCTION rowbranch.check_queued_plain_rows(f rowbranch.foreign_keys, v_vals text[]) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_rows text := rowbranch.queued_rows_sql(f);
  v_bad text[];
  v_late text[];
BEGIN
  EXECUTE rowbranch.plain_child_hold_sql(f, v_rows) USING NULL::int, v_vals;
  EXECUTE rowbranch.plain_child_sql(f, v_rows) INTO v_bad USING NULL::int, v_vals;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'insert or update on table "%" violates foreign key constraint "%"', rowbranch.user_name(f.child), f.name
      USING ERRCODE = 'foreign_key_violation', CONSTRAINT = f.name,
            DETAIL = rowbranch.key_detail(f.child, f.child_cols, v_bad[2],
                                          format('is not present in table "%s" on branch "%s".', rowbranch.user_name(f.parent), v_bad[1])),
            SCHEMA = rowbranch.user_schema(f.child), TABLE = rowbranch.user_name(f.child);
  END IF;
  IF rowbranch.keeps_snapshot() THEN
    EXECUTE rowbranch.plain_child_values_sql(f, v_rows) INTO v_late USING NULL::int, v_vals;
    IF v_late IS NOT NULL THEN
      PERFORM rowbranch.check_latest(f.child::oid, f.name, 1, false, v_late);
    END IF;
  END IF;
END $$;

CREATE FUNCTION rowbranch.queued_rows_sql(f rowbranch.foreign_keys) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT format('(SELECT d.* FROM %s d WHERE EXISTS (SELECT 1 FROM (SELECT %s FROM (SELECT array_agg(u.slot ORDER BY u.o) AS slots '
                'FROM pg_catalog.unnest($2) WITH ORDINALITY u(slot, o) '
                'GROUP BY (u.o OPERATOR(pg_catalog.-) 1) OPERATOR(pg_catalog./) pg_catalog.array_length($2, 2)) g) q WHERE %s))',
                f.child, rowbranch.typed_slots(f.child, f.child_cols, false, 'g.slots'),
                string_agg(rowbranch.operator_sql(u.op, 'd.' || u.col, 'q.k' || u.j, a.atttypid, a.atttypid), ' AND ' ORDER BY u.j))
    FROM unnest(f.child_cols, f.ff_ops) WITH ORDINALITY u(col, op, j)
    JOIN pg_attribute a ON a.attrelid = f.child AND quote_ident(a.attname) = u.col AND NOT a.attisdropped
$$;

CREATE FUNCTION rowbranch.operators(ops oid[]) RETURNS text[] LANGUAGE sql STABLE AS $$
  SELECT ARRAY(SELECT format('OPERATOR(%I.%s)', n.nspname, o.oprname)
                 FROM unnest(ops) WITH ORDINALITY k(op, ord)
                 JOIN pg_catalog.pg_operator o ON o.oid = k.op
                 JOIN pg_catalog.pg_namespace n ON n.oid = o.oprnamespace
                ORDER BY k.ord)
$$;

CREATE FUNCTION rowbranch.op_sql(op text, lhs text, rhs text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format('rowbranch.operator_named(%L, %s, %s)', op, lhs, rhs)
$$;

CREATE FUNCTION rowbranch.user_name(rel regclass) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT c.relname::text FROM pg_catalog.pg_class c
   WHERE c.oid = coalesce((SELECT e.user_rel FROM rowbranch.enabled e WHERE e.data_rel = rel), rel)
$$;

CREATE FUNCTION rowbranch.user_schema(rel regclass) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT n.nspname::text FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
   WHERE c.oid = coalesce((SELECT e.user_rel FROM rowbranch.enabled e WHERE e.data_rel = rel), rel)
$$;

CREATE FUNCTION rowbranch.is_key_shown(v_rel oid, v_cols text[], v_role oid) RETURNS boolean
  LANGUAGE c VOLATILE AS 'MODULE_PATHNAME', 'rowbranch_is_key_shown';

CREATE FUNCTION rowbranch.key_detail(v_rel regclass, v_cols text[], v_vals text, v_rest text, v_role oid DEFAULT NULL) RETURNS text
LANGUAGE sql VOLATILE AS $$
  SELECT CASE WHEN rowbranch.is_key_shown(v_rel, v_cols, v_role)
              THEN pg_catalog.format('Key (%s)=(%s) %s', pg_catalog.array_to_string(v_cols, ', '), v_vals, v_rest)
              ELSE pg_catalog.format('Key %s', v_rest) END
$$;

CREATE FUNCTION rowbranch.raise_key_taken(v_data regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_name text := (SELECT rowbranch.user_index_name(c.conindid) FROM pg_constraint c WHERE c.conrelid = v_data AND c.contype = 'p');
BEGIN
  RAISE EXCEPTION 'duplicate key value violates unique constraint "%"', v_name
    USING ERRCODE = 'unique_violation', CONSTRAINT = v_name, SCHEMA = rowbranch.user_schema(v_data), TABLE = rowbranch.user_name(v_data);
END $$;

CREATE FUNCTION rowbranch.pending_sql(e rowbranch.enabled, rel text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format('rowbranch.pending_changes(%s) AS p(op int, %s, %s)', rel,
                string_agg(format('o%s %s', k.ord, pg_catalog.format_type(a.atttypid, a.atttypmod)), ', ' ORDER BY k.ord),
                string_agg(format('n%s %s', k.ord, pg_catalog.format_type(a.atttypid, a.atttypmod)), ', ' ORDER BY k.ord))
    FROM unnest(e.cols) WITH ORDINALITY k(col, ord)
    JOIN pg_catalog.pg_attribute a ON a.attrelid = e.data_rel AND quote_ident(a.attname) = k.col AND NOT a.attisdropped
$$;

CREATE FUNCTION rowbranch.changed_sql(side int[], ops text[]) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT format('(%s OR NOT (%s))',
                string_agg(format('p.o%1$s IS NULL OR p.n%1$s IS NULL', s), ' OR ' ORDER BY j),
                string_agg(rowbranch.op_sql(ops[j], 'p.n' || s, 'p.o' || s), ' AND ' ORDER BY j))
    FROM unnest(side) WITH ORDINALITY u(s, j)
$$;

CREATE FUNCTION rowbranch.key_match(cols text[], ops text[], lhs text, rhs text, key_first boolean) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT string_agg(CASE WHEN key_first THEN rowbranch.op_sql(ops[j], format('%s.k%s', rhs, j), format('%s.%s', lhs, c))
                         ELSE rowbranch.op_sql(ops[j], format('%s.%s', lhs, c), format('%s.k%s', rhs, j)) END, ' AND ' ORDER BY j)
    FROM unnest(cols) WITH ORDINALITY u(c, j)
$$;

CREATE FUNCTION rowbranch.key_versions_sql(rel regclass) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT rowbranch.versions_sql(e.data_rel::text, e.base_rel::text,
                                ARRAY(SELECT DISTINCT c FROM (SELECT unnest(e.pkcols) UNION ALL
                                                              SELECT unnest(k.parent_cols) FROM rowbranch.foreign_keys k WHERE k.parent = rel
                                                              UNION ALL
                                                              SELECT unnest(k.child_cols) FROM rowbranch.foreign_keys k WHERE k.child = rel) u(c)))
    FROM rowbranch.enabled e WHERE e.data_rel = rel
$$;

CREATE FUNCTION rowbranch.visible_sql(rel regclass, cond text, chain text, v_per_level boolean DEFAULT false) RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT format('EXISTS (%s)', rowbranch.visible_rows_sql(rel, cond, chain, '1', v_per_level))
$$;

CREATE FUNCTION rowbranch.visible_rows_sql(rel regclass, cond text, chain text, v_select text, v_per_level boolean DEFAULT false)
RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format(CASE WHEN v_per_level THEN
                  $q$SELECT %7$s FROM %1$s ch
                       CROSS JOIN LATERAL (SELECT * FROM %2$s d WHERE d.rb_branch = ch.branch_id AND %5$s AND NOT d.rb_dead AND %3$s OFFSET 0) d
                   WHERE NOT EXISTS (SELECT 1 FROM %1$s c2
                                       CROSS JOIN LATERAL (SELECT 1 FROM %2$s d2 WHERE d2.rb_branch = c2.branch_id AND %6$s AND %4$s OFFSET 0) d2
                                      WHERE c2.depth < ch.depth)$q$
                ELSE
                  $q$SELECT %7$s FROM %1$s ch JOIN %2$s d ON d.rb_branch = ch.branch_id AND %5$s AND NOT d.rb_dead AND %3$s
                   WHERE NOT EXISTS (SELECT 1 FROM %1$s c2 JOIN %2$s d2 ON d2.rb_branch = c2.branch_id AND %6$s
                                      WHERE c2.depth < ch.depth AND %4$s)$q$
                END,
                chain, rowbranch.key_versions_sql(rel),
                cond, rowbranch.key_equal(rel, 'd2', 'd'), rowbranch.valid_sql('d', 'ch.bound'), rowbranch.valid_sql('d2', 'c2.bound'),
                v_select)
$$;

CREATE FUNCTION rowbranch.key_equal(rel regclass, lhs text, rhs text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT string_agg(rowbranch.op_sql(format('OPERATOR(%I.%s)', n.nspname, o.oprname), format('%s.%I', lhs, a.attname), format('%s.%I', rhs, a.attname)),
                    ' AND ' ORDER BY k.ord)
    FROM pg_catalog.pg_index i
    CROSS JOIN LATERAL unnest(i.indkey::int2[], i.indclass::oid[]) WITH ORDINALITY k(attnum, opclass, ord)
    JOIN pg_catalog.pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
    JOIN pg_catalog.pg_opclass oc ON oc.oid = k.opclass
    JOIN pg_catalog.pg_amop ao ON ao.amopfamily = oc.opcfamily AND ao.amoplefttype = oc.opcintype
                              AND ao.amoprighttype = oc.opcintype AND ao.amopstrategy = 3
    JOIN pg_catalog.pg_operator o ON o.oid = ao.amopopr
    JOIN pg_catalog.pg_namespace n ON n.oid = o.oprnamespace
   WHERE i.indrelid = rel AND i.indisprimary AND a.attname <> 'rb_branch'
$$;

CREATE FUNCTION rowbranch.drop_column_keys(v_data regclass, v_gone name[], v_cascade boolean) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  f rowbranch.foreign_keys;
  v_cols text[] := ARRAY(SELECT quote_ident(c) FROM unnest(v_gone) c);
  v_col name;
BEGIN
  PERFORM rowbranch.forget_plain_child(k.child::oid)
     FROM rowbranch.foreign_keys k
    WHERE k.parent = v_data AND k.parent_cols && v_cols AND NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = k.child);
  FOR f IN SELECT * FROM rowbranch.foreign_keys k WHERE k.child = v_data AND k.child_cols && v_cols ORDER BY k.name LOOP
    PERFORM rowbranch.drop_foreign_key(f.child, f.name);
  END LOOP;
  FOR f IN SELECT * FROM rowbranch.foreign_keys k WHERE k.parent = v_data AND k.parent_cols && v_cols ORDER BY k.child, k.name LOOP
    IF NOT v_cascade THEN
      SELECT c INTO STRICT v_col FROM unnest(v_gone) c WHERE quote_ident(c) = ANY (f.parent_cols) ORDER BY array_position(f.parent_cols, quote_ident(c)) LIMIT 1;
      RAISE EXCEPTION 'cannot drop column % of table % because other objects depend on it', v_col, rowbranch.user_name(v_data)
        USING ERRCODE = 'dependent_objects_still_exist',
              DETAIL = format('constraint %s on table %s depends on column %s of table %s', f.name, rowbranch.user_name(f.child),
                              v_col, rowbranch.user_name(v_data)),
              HINT = 'Use DROP ... CASCADE to drop the dependent objects too.';
    END IF;
    RAISE NOTICE 'drop cascades to constraint % on table %', f.name, rowbranch.user_name(f.child);
    PERFORM rowbranch.drop_foreign_key(f.child, f.name);
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.is_key_index(f rowbranch.foreign_keys, v_index oid) RETURNS boolean LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT coalesce((SELECT i.indisunique AND i.indisvalid AND i.indimmediate AND am.amname = 'btree' AND i.indexprs IS NULL AND t.pred IS NULL
                          AND (cardinality(t.labels) = i.indnkeyatts OR EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = f.parent))
                          AND cardinality(t.labels) = cardinality(f.parent_cols) AND t.labels @> f.parent_cols AND t.labels <@ f.parent_cols
                     FROM pg_index i
                     JOIN pg_class c ON c.oid = i.indexrelid
                     JOIN pg_am am ON am.oid = c.relam
                     CROSS JOIN LATERAL rowbranch.index_terms(i.indexrelid, NULL) t
                    WHERE i.indexrelid = v_index AND i.indrelid = f.parent), false)
$$;

CREATE FUNCTION rowbranch.drop_unique_keys(v_index oid, v_object text, v_cascade boolean) RETURNS oid[] LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  f rowbranch.foreign_keys;
  v_touched oid[] := '{}';
BEGIN
  FOR f IN SELECT k.* FROM rowbranch.foreign_keys k JOIN pg_index i ON i.indrelid = k.parent
            WHERE i.indexrelid = v_index
              AND (SELECT o.indexrelid FROM pg_index o
                    WHERE o.indrelid = k.parent AND rowbranch.is_key_index(k, o.indexrelid)
                    ORDER BY (k.to_primary_key AND o.indisprimary) DESC, o.indexrelid LIMIT 1) = v_index
            ORDER BY k.child, k.name LOOP
    IF NOT v_cascade THEN
      RAISE EXCEPTION 'cannot drop % because other objects depend on it', v_object
        USING ERRCODE = 'dependent_objects_still_exist',
              DETAIL = format('constraint %s on table %s depends on index %s', f.name, rowbranch.user_name(f.child),
                              rowbranch.user_index_name(v_index)),
              HINT = 'Use DROP ... CASCADE to drop the dependent objects too.';
    END IF;
    RAISE NOTICE 'drop cascades to constraint % on table %', f.name, rowbranch.user_name(f.child);
    v_touched := v_touched || coalesce((SELECT e.user_rel::oid FROM rowbranch.enabled e WHERE e.data_rel = f.child), f.child::oid)
                 || rowbranch.drop_foreign_key(f.child, f.name)::oid;
  END LOOP;
  RETURN v_touched;
END $$;

CREATE FUNCTION rowbranch.alter_begin(v_view regclass, v_dropped text[], v_retyped text[], v_recomputed text[], v_cascade boolean) RETURNS int2[] LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_col text;
  v_dep text;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  FOREACH v_col IN ARRAY v_dropped LOOP
    IF v_col IN ('rb_branch', 'rb_seq', 'rb_dead') THEN
      RAISE EXCEPTION 'column "%" of relation "%" does not exist', v_col, rowbranch.user_name(e.data_rel) USING ERRCODE = 'undefined_column';
    END IF;
    IF quote_ident(v_col) = ANY (e.pkcols) THEN
      RAISE EXCEPTION 'cannot drop column % of table %, which is part of its primary key', quote_ident(v_col), v_view
        USING ERRCODE = 'feature_not_supported', DETAIL = 'Every branch of a branched table stores its rows by the primary key.';
    END IF;
  END LOOP;
  PERFORM rowbranch.drop_column_keys(e.data_rel, v_dropped::name[], v_cascade);
  FOREACH v_col IN ARRAY v_retyped LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = e.data_rel AND a.attname = v_col AND NOT a.attisdropped) THEN
      CONTINUE;
    END IF;
    SELECT format('%s %s', CASE WHEN c.relkind = 'm' THEN 'materialized view' ELSE 'view' END, c.oid::regclass) INTO v_dep
      FROM pg_depend d JOIN pg_rewrite r ON r.oid = d.objid JOIN pg_class c ON c.oid = r.ev_class
      JOIN pg_attribute a ON a.attrelid = v_view AND a.attnum = d.refobjsubid
     WHERE d.classid = 'pg_rewrite'::regclass AND d.refclassid = 'pg_class'::regclass AND d.refobjid = v_view
       AND a.attname = v_col AND r.ev_class <> v_view
     ORDER BY 1 LIMIT 1;
    IF FOUND THEN
      RAISE EXCEPTION 'cannot alter type of a column used by a view or rule'
        USING ERRCODE = 'feature_not_supported', DETAIL = format('%s depends on column %s', v_dep, quote_ident(v_col));
    END IF;
  END LOOP;
  IF v_retyped <> '{}' OR v_recomputed <> '{}' THEN
    EXECUTE format('DELETE FROM %1$s d WHERE d.rb_dead AND NOT EXISTS (SELECT 1 FROM %2$s x WHERE NOT x.rb_dead AND %3$s)',
                   e.data_rel, rowbranch.key_versions_sql(e.data_rel), rowbranch.key_equal(e.data_rel, 'x', 'd'));
    EXECUTE format('DELETE FROM %1$s d WHERE d.rb_dead AND NOT EXISTS (SELECT 1 FROM %2$s x WHERE NOT x.rb_dead AND %3$s)',
                   e.base_rel, rowbranch.key_versions_sql(e.data_rel), rowbranch.key_equal(e.data_rel, 'x', 'd'));
  END IF;
  FOR v_col IN SELECT a.attname FROM pg_attribute a
                WHERE a.attrelid = e.data_rel AND a.attname::text = ANY (v_dropped) AND NOT a.attisdropped AND a.attidentity <> ''
  LOOP
    EXECUTE format('ALTER VIEW %s ALTER COLUMN %I DROP DEFAULT', v_view, v_col);
  END LOOP;
  IF v_dropped <> '{}' OR v_retyped <> '{}' THEN
    EXECUTE format('CREATE OR REPLACE VIEW %s AS SELECT %s WHERE false', v_view,
                   string_agg(format('CAST(NULL AS %s)%s AS %I', format_type(a.atttypid, a.atttypmod),
                                     ' COLLATE ' || nullif(a.attcollation, 0)::regcollation::text, a.attname), ', ' ORDER BY a.attnum))
      FROM pg_attribute a WHERE a.attrelid = v_view AND a.attnum > 0 AND NOT a.attisdropped;
  END IF;
  RETURN ARRAY(SELECT coalesce(d.attnum, 0)
                 FROM pg_attribute v
                 LEFT JOIN pg_attribute d ON d.attrelid = e.data_rel AND d.attname = v.attname AND NOT d.attisdropped
                WHERE v.attrelid = v_view AND v.attnum > 0 AND NOT v.attisdropped
                ORDER BY v.attnum);
END $$;

CREATE FUNCTION rowbranch.key_conversion_sql(v_view regclass, v_cols text[], v_new text[]) RETURNS text[] LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_all text;
  v_old text[];
  v_conv text[];
  v_changed text[];
  v_pkname text;
  v_versions text;
  v_chains text;
  v_hot text;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  IF NOT EXISTS (SELECT 1 FROM unnest(v_cols) c WHERE quote_ident(c) = ANY (e.pkcols)) THEN
    RETURN NULL;
  END IF;
  v_all := rowbranch.versions_sql(e.data_rel::text, e.base_rel::text,
                                  ARRAY(SELECT quote_ident(a.attname)::text FROM pg_attribute a
                                         WHERE a.attrelid = e.data_rel AND a.attnum > 0 AND NOT a.attisdropped
                                           AND a.attname NOT IN ('rb_branch', 'rb_seq', 'rb_dead')
                                         ORDER BY a.attnum));
  SELECT array_agg(format('d.%s AS o%s', k.c, k.o) ORDER BY k.o),
         array_agg(format('%s AS n%s', coalesce(v_new[array_position(ARRAY(SELECT quote_ident(c) FROM unnest(v_cols) c), k.c)], 'd.' || k.c), k.o)
                   ORDER BY k.o),
         array_agg(format('s.n%s', k.o) ORDER BY k.o) FILTER (WHERE k.c = ANY (ARRAY(SELECT quote_ident(c) FROM unnest(v_cols) c)))
    INTO v_old, v_conv, v_changed
    FROM unnest(e.pkcols) WITH ORDINALITY k(c, o);
  SELECT string_agg(format('(%L, %s, %s, %s::bigint, %s)', s.name, s.k, c.branch_id, c.bound, c.depth), ', ')
    INTO v_chains
    FROM (SELECT n.name, n.layer, bd.bound, row_number() OVER (ORDER BY n.name, bd.bound) AS k
            FROM rowbranch.branch_names n JOIN rowbranch.branch_list b ON b.id = n.layer
           CROSS JOIN LATERAL (SELECT 9223372036854775807::bigint UNION ALL SELECT b.fork_seq WHERE b.fork_seq IS NOT NULL) bd(bound)) s
   CROSS JOIN LATERAL rowbranch.chain_of(s.layer, s.bound) c;
  v_versions := format($q$
    SELECT DISTINCT ON (ch.k, %4$s) ch.k, ch.name, d.rb_dead, %1$s
      FROM ch JOIN %2$s d ON d.rb_branch = ch.branch_id AND %3$s
     WHERE (%4$s) IN (SELECT %5$s FROM hot)
     ORDER BY ch.k, %4$s, ch.depth$q$,
    array_to_string(v_conv, ', '), v_all, rowbranch.valid_sql('d', 'ch.bound'), rowbranch.prefixed(e.pkcols, 'd'),
    (SELECT string_agg(format('hot.o%s', o), ', ' ORDER BY o) FROM generate_subscripts(e.pkcols, 1) o));
  v_hot := format($q$
    conv AS MATERIALIZED (SELECT DISTINCT %1$s, %2$s FROM %3$s d),
    hot AS MATERIALIZED (SELECT %4$s FROM conv WHERE (%5$s) IN (SELECT %5$s FROM conv GROUP BY %5$s HAVING count(*) > 1))$q$,
    array_to_string(v_old, ', '), array_to_string(v_conv, ', '), v_all,
    (SELECT string_agg(format('conv.o%s', o), ', ' ORDER BY o) FROM generate_subscripts(e.pkcols, 1) o),
    (SELECT string_agg(format('n%s', o), ', ' ORDER BY o) FROM generate_subscripts(e.pkcols, 1) o));
  SELECT rowbranch.user_index_name(i.indexrelid) INTO v_pkname FROM pg_index i WHERE i.indrelid = e.data_rel AND i.indisprimary;
  RETURN ARRAY[
    format('SELECT concat_ws(%L, %s) FROM (SELECT %s, %s FROM %s d) s GROUP BY %s HAVING %s LIMIT 1',
           ', ', (SELECT string_agg(format('rowbranch.value_text(s.o%s)', o), ', ' ORDER BY o) FROM generate_subscripts(e.pkcols, 1) o),
           array_to_string(v_old, ', '), array_to_string(v_conv, ', '), v_all,
           (SELECT string_agg(format('s.o%s', o), ', ' ORDER BY o) FROM generate_subscripts(e.pkcols, 1) o),
           (SELECT string_agg(format('count(DISTINCT %s) > 1', c), ' OR ') FROM unnest(v_changed) c)),
    format($q$WITH ch (name, k, branch_id, bound, depth) AS MATERIALIZED (VALUES %5$s), %6$s
              SELECT s.name, concat_ws(%1$L, %2$s) FROM (%3$s) s
               WHERE NOT s.rb_dead GROUP BY s.k, s.name, %4$s HAVING count(*) > 1 ORDER BY s.k LIMIT 1$q$,
           ', ', (SELECT string_agg(format('rowbranch.value_text(s.n%s)', o), ', ' ORDER BY o) FROM generate_subscripts(e.pkcols, 1) o),
           v_versions, (SELECT string_agg(format('s.n%s', o), ', ' ORDER BY o) FROM generate_subscripts(e.pkcols, 1) o),
           v_chains, v_hot),
    v_pkname,
    array_to_string(e.pkcols, ', ')];
END $$;

CREATE FUNCTION rowbranch.check_retyped_indexes(v_view regclass, v_cols text[]) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_quoted text[] := ARRAY(SELECT quote_ident(c) FROM unnest(v_cols) c);
  v_type text;
  v_class text;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  SELECT format_type(a.atttypid, NULL), m.opclass INTO v_type, v_class
    FROM rowbranch.exclusion_constraints(e.data_rel, e.cols) x
    JOIN pg_index i ON i.indexrelid = x.index_oid
    JOIN pg_class ic ON ic.oid = i.indexrelid
    JOIN rowbranch.index_names m ON m.storage_name = ic.relname AND m.method = 'spgist'
    JOIN pg_attribute a ON (a.attrelid, a.attnum) = (CASE i.indkey[1] WHEN 0 THEN i.indexrelid ELSE i.indrelid END,
                                                     CASE i.indkey[1] WHEN 0 THEN 2 ELSE i.indkey[1] END)
   WHERE x.xcols && v_quoted
     AND NOT EXISTS (SELECT 1 FROM pg_opclass b
                       JOIN pg_opclass s ON s.opcintype = b.opcintype
                       JOIN pg_am sm ON sm.oid = s.opcmethod AND sm.amname = 'spgist'
                       JOIN pg_amop ao ON ao.amopfamily = s.opcfamily AND ao.amoppurpose = 's'
                       JOIN pg_constraint c ON c.conindid = i.indexrelid AND c.conexclop[2] = ao.amopopr
                      WHERE b.oid = i.indclass[1] AND rowbranch.named_class(s.oid) IS NOT DISTINCT FROM m.opclass)
   ORDER BY x.constraint_name LIMIT 1;
  IF FOUND AND v_class IS NULL THEN
    RAISE EXCEPTION 'data type % has no default operator class for access method "spgist"', v_type USING ERRCODE = 'undefined_object',
      HINT = 'You must specify an operator class for the index or define a default operator class for the data type.';
  ELSIF FOUND THEN
    RAISE EXCEPTION 'operator class "%" does not accept data type %', (parse_ident(v_class))[2], v_type USING ERRCODE = 'datatype_mismatch';
  END IF;
  PERFORM rowbranch.retyped_duplicates(v_view, i.indexrelid)
     FROM pg_index i
    WHERE i.indrelid = e.data_rel AND NOT i.indisprimary AND NOT i.indisexclusion
      AND (i.indisunique OR rowbranch.index_deferral(i.indexrelid) <> 'n')
      AND (rowbranch.index_terms(i.indexrelid, NULL)).cols && v_quoted
    ORDER BY i.indexrelid;
  PERFORM rowbranch.exclusion_overlaps(v_view, x.constraint_name)
     FROM rowbranch.exclusion_constraints(e.data_rel, e.cols) x
    WHERE x.xcols && v_quoted
    ORDER BY x.constraint_name;
END $$;

CREATE FUNCTION rowbranch.retyped_duplicates(v_view regclass, v_index oid) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  t record;
  v_nnd boolean;
  v_deferrable boolean;
  v_all text;
  v_branch text;
  v_layer int;
  v_bound bigint;
  v_where text;
  v_dup text;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  t := rowbranch.index_terms(v_index, 'd');
  SELECT i.indnullsnotdistinct, NOT i.indisunique INTO v_nnd, v_deferrable FROM pg_index i WHERE i.indexrelid = v_index;
  v_all := rowbranch.versions_sql(e.data_rel::text, e.base_rel::text,
                                  ARRAY(SELECT quote_ident(a.attname)::text FROM pg_attribute a
                                         WHERE a.attrelid = e.data_rel AND a.attnum > 0 AND NOT a.attisdropped
                                           AND a.attname NOT IN ('rb_branch', 'rb_seq', 'rb_dead')
                                         ORDER BY a.attnum));
  FOR v_branch, v_layer, v_bound, v_where IN
    SELECT n.name, n.layer, bd.bound, bd.place
      FROM rowbranch.branch_names n JOIN rowbranch.branch_list b ON b.id = n.layer
     CROSS JOIN LATERAL (VALUES (9223372036854775807::bigint, 'on branch'), (b.fork_seq, 'in the base of branch')) bd(bound, place)
     WHERE bd.bound IS NOT NULL AND (b.fork_seq IS NOT NULL OR v_deferrable) ORDER BY n.name, bd.bound DESC
  LOOP
    EXECUTE format($q$
      WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of($1, $2))
      SELECT concat_ws(', ', %1$s)
        FROM (SELECT %2$s
                FROM ch JOIN %3$s d ON d.rb_branch = ch.branch_id AND %4$s AND NOT d.rb_dead%5$s
               WHERE NOT EXISTS (SELECT 1 FROM ch c2 JOIN %3$s d2 ON d2.rb_branch = c2.branch_id AND %6$s
                                  WHERE c2.depth < ch.depth AND %7$s)) s
       GROUP BY %8$s HAVING count(*) > 1 LIMIT 1$q$,
      (SELECT string_agg(format('coalesce(rowbranch.value_text(s.u%s), %L)', o, 'null'), ', ' ORDER BY o) FROM generate_subscripts(t.keys, 1) o),
      (SELECT string_agg(format('%s AS u%s', c, o), ', ' ORDER BY o) FROM unnest(t.keys) WITH ORDINALITY u(c, o)),
      v_all, rowbranch.valid_sql('d', 'ch.bound'),
      format(' AND CASE WHEN %s THEN %s ELSE false END', coalesce(t.pred, 'true'),
             CASE WHEN v_nnd THEN 'true' ELSE (SELECT string_agg(format('%s IS NOT NULL', c), ' AND ') FROM unnest(t.keys) c) END),
      rowbranch.valid_sql('d2', 'c2.bound'), rowbranch.key_equal(e.data_rel, 'd2', 'd'),
      (SELECT string_agg(format('s.u%s', o), ', ' ORDER BY o) FROM generate_subscripts(t.keys, 1) o))
    INTO v_dup USING v_layer, v_bound;
    IF v_dup IS NOT NULL THEN
      RAISE EXCEPTION 'could not create unique index "%"', rowbranch.user_index_name(v_index)
        USING ERRCODE = 'unique_violation',
              DETAIL = format('Key (%s)=(%s) is duplicated %s %s.', array_to_string(t.labels, ', '), v_dup, v_where, quote_literal(v_branch));
    END IF;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.sync_base(v_data regclass, v_base regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_names text[];
  v_specs text[];
  v_spec text;
  v_attnum int2;
  v_next int := 1;
  v_found int;
  v_drop text[] := '{}';
  v_col name;
BEGIN
  SELECT array_agg(a.attname::text ORDER BY a.attnum), array_agg(format('%I %s', a.attname, format_type(a.atttypid, a.atttypmod)) ORDER BY a.attnum)
    INTO v_names, v_specs
    FROM pg_attribute a WHERE a.attrelid = v_base AND a.attnum > 0 AND NOT a.attisdropped AND a.attname <> 'rb_until';
  FOR v_attnum, v_spec IN
    SELECT a.attnum, format('%I %s', a.attname, format_type(a.atttypid, a.atttypmod))
      FROM pg_attribute a WHERE a.attrelid = v_data AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum
  LOOP
    v_found := array_position(v_specs, v_spec, v_next);
    IF v_found IS NULL THEN
      RAISE EXCEPTION 'column % of % is missing from %', v_attnum, v_data, v_base;
    END IF;
    v_drop := v_drop || v_names[v_next:v_found - 1];
    v_next := v_found + 1;
  END LOOP;
  v_drop := v_drop || coalesce(v_names[v_next:], '{}');
  FOR v_col IN SELECT a.attname FROM pg_attribute a
                WHERE a.attrelid = v_base AND a.attname = ANY (v_drop) AND NOT a.attisdropped
                ORDER BY a.attgenerated = '', a.attnum LOOP
    EXECUTE format('ALTER TABLE %s DROP COLUMN %I', v_base, v_col);
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.fill_drawn(v_view regclass, v_added text[]) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_drawn text[];
  v_slots int[];
  v_set text;
  v_old text[];
  v_col text;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  SELECT array_agg(quote_ident(a.attname) ORDER BY a.attnum) INTO v_drawn
    FROM pg_attribute a
   WHERE a.attrelid = e.data_rel AND a.attnum > 0 AND NOT a.attisdropped AND a.attname = ANY (v_added) AND a.attgenerated = ''
     AND (a.attidentity <> '' OR (a.atthasdef AND NOT a.atthasmissing));
  IF v_drawn IS NULL THEN
    RETURN;
  END IF;
  SELECT array_agg(i ORDER BY i), string_agg(format('%s = p.c%s', v_drawn[i], i), ', ' ORDER BY i) INTO v_slots, v_set
    FROM generate_subscripts(v_drawn, 1) i;
  FOREACH v_col IN ARRAY v_drawn LOOP
    EXECUTE format('ALTER TABLE %s ALTER COLUMN %s DROP DEFAULT', e.base_rel, v_col);
  END LOOP;
  SELECT array_agg(quote_ident(a.attname) ORDER BY a.attnum) INTO v_old
    FROM pg_attribute a
   WHERE a.attrelid = e.data_rel AND a.attnum > 0 AND NOT a.attisdropped AND a.attname <> ALL (v_added)
     AND a.attname NOT IN ('rb_branch', 'rb_seq', 'rb_dead');
  EXECUTE format(
    'WITH v AS (SELECT %L::text AS src, t.ctid AS rid, t.rb_seq AS rs, ROW(%s) AS img, %s FROM %s t WHERE NOT t.rb_dead '
    'UNION ALL SELECT %L, t.ctid, t.rb_seq, ROW(%s), %s FROM %s t WHERE NOT t.rb_dead), '
    'pick AS (SELECT DISTINCT ON (r.src, r.rid) r.src, r.rid, s.src AS from_src, s.rid AS from_rid, %s '
    'FROM v r JOIN v s ON r.img::text = s.img::text AND r.img OPERATOR(pg_catalog.*=) s.img '
    'ORDER BY r.src, r.rid, s.rs, s.src, s.rid), '
    'moved AS (UPDATE %s t SET %s FROM pick p WHERE p.src = %L AND t.ctid = p.rid AND (p.from_src, p.from_rid) <> (p.src, p.rid) RETURNING 1) '
    'UPDATE %s t SET %s FROM pick p WHERE p.src = %L AND t.ctid = p.rid AND (p.from_src, p.from_rid) <> (p.src, p.rid)',
    'd', rowbranch.prefixed(v_old, 't'), (SELECT string_agg(format('t.%s AS c%s', v_drawn[i], i), ', ' ORDER BY i) FROM unnest(v_slots) i), e.data_rel,
    'b', rowbranch.prefixed(v_old, 't'), rowbranch.prefixed(v_drawn, 't'), e.base_rel,
    rowbranch.slots('s', 'c', v_slots),
    e.data_rel, v_set, 'd',
    e.base_rel, v_set, 'b');
END $$;

CREATE FUNCTION rowbranch.recompute_base_sql(v_view regclass, v_cols text[]) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT (SELECT format('UPDATE %s SET %s', e.base_rel,
                        string_agg(format('%I = (%s)', a.attname, pg_get_expr(d.adbin, d.adrelid)), ', ' ORDER BY a.attnum))
            FROM rowbranch.enabled e
            JOIN pg_attribute a ON a.attrelid = e.data_rel
            JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
           WHERE e.user_rel = v_view AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated <> '' AND a.attname = ANY (v_cols)
           GROUP BY e.base_rel)
$$;

CREATE FUNCTION rowbranch.index_body(v_index oid) RETURNS text LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT substr(pg_get_indexdef(i.indexrelid),
                length(format('CREATE %sINDEX %I ON %I.%I ', CASE WHEN i.indisunique THEN 'UNIQUE ' ELSE '' END,
                              ic.relname, n.nspname, c.relname)) + 1)
    FROM pg_index i
    JOIN pg_class ic ON ic.oid = i.indexrelid
    JOIN pg_class c ON c.oid = i.indrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
   WHERE i.indexrelid = v_index
$$;

CREATE FUNCTION rowbranch.sync_base_indexes(v_data regclass, v_base regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_wanted text[];
  v_index regclass;
  v_body text;
BEGIN
  SELECT coalesce(array_agg(DISTINCT rowbranch.index_body(i.indexrelid)), '{}') INTO v_wanted
    FROM pg_index i
   WHERE i.indrelid = v_data
     AND (i.indisunique AND NOT i.indisprimary OR i.indisexclusion OR rowbranch.index_deferral(i.indexrelid) <> 'n');
  FOR v_index, v_body IN
    SELECT i.indexrelid::regclass, rowbranch.index_body(i.indexrelid)
      FROM pg_index i
      JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attname = 'rb_branch'
     WHERE i.indrelid = v_base AND NOT i.indisprimary
       AND EXISTS (SELECT 1 FROM pg_depend d
                    WHERE d.classid = 'pg_class'::regclass AND d.objid = i.indexrelid
                      AND d.refclassid = 'pg_class'::regclass AND d.refobjid = i.indrelid AND d.refobjsubid = a.attnum)
     ORDER BY i.indexrelid
  LOOP
    IF v_body = ANY (v_wanted) THEN
      v_wanted := array_remove(v_wanted, v_body);
    ELSE
      EXECUTE format('DROP INDEX %s', v_index);
    END IF;
  END LOOP;
  FOREACH v_body IN ARRAY v_wanted LOOP
    EXECUTE format('CREATE INDEX ON %s %s', v_base, v_body);
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.rename_column(v_view regclass, v_old name, v_new name) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_always text[];
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  EXECUTE format('ALTER TABLE %s RENAME COLUMN %I TO %I', e.data_rel, v_old, v_new);
  EXECUTE format('ALTER TABLE %s RENAME COLUMN %I TO %I', e.base_rel, v_old, v_new);
  UPDATE rowbranch.foreign_keys k
     SET child_cols = CASE WHEN k.child = e.data_rel THEN array_replace(k.child_cols, quote_ident(v_old), quote_ident(v_new)) ELSE k.child_cols END,
         delete_set_cols = CASE WHEN k.child = e.data_rel THEN array_replace(k.delete_set_cols, quote_ident(v_old), quote_ident(v_new))
                                ELSE k.delete_set_cols END,
         parent_cols = CASE WHEN k.parent = e.data_rel THEN array_replace(k.parent_cols, quote_ident(v_old), quote_ident(v_new)) ELSE k.parent_cols END
   WHERE (k.child = e.data_rel AND quote_ident(v_old) = ANY (k.child_cols))
      OR (k.parent = e.data_rel AND quote_ident(v_old) = ANY (k.parent_cols));
  SELECT coalesce(array_agg(CASE WHEN u.n = v_old THEN v_new::text ELSE u.n END ORDER BY u.o) FILTER (WHERE u.o > 1 AND u.n <> ''), '{}')
    INTO v_always
    FROM pg_trigger t CROSS JOIN LATERAL unnest(string_to_array(encode(t.tgargs, 'escape'), '\000')) WITH ORDINALITY u(n, o)
   WHERE t.tgrelid = v_view AND t.tgname = 'rowbranch_generate';
  PERFORM rowbranch.build(e.data_rel,
                          (SELECT format('%I.%I', n.nspname, c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                            WHERE c.oid = v_view),
                          v_always,
                          ARRAY(SELECT quote_ident(a.attname)::text FROM pg_attribute a
                                 WHERE a.attrelid = v_view AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum));
  PERFORM rowbranch.build_foreign_keys(r.rel)
     FROM (SELECT e.data_rel AS rel
           UNION SELECT k.parent FROM rowbranch.foreign_keys k WHERE k.child = e.data_rel
           UNION SELECT k.child FROM rowbranch.foreign_keys k WHERE k.parent = e.data_rel) r
    WHERE EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = r.rel)
    ORDER BY r.rel::oid;
END $$;

CREATE FUNCTION rowbranch.alter_end(v_view regclass, v_attnums int2[], v_cascade boolean) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_nsp text;
  v_user text;
  v_owner regrole;
  v_always text[];
  v_kept text[];
  v_gone int2[];
  v_retyped boolean;
  v_dep text;
  v_kind "char";
  v_column name;
  v_views text[];
  v_options text;
  v_has_acl boolean;
  v_replay text[];
  v_stmt text;
  v_tmp text := 'rowbranch_old_' || v_view::oid;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  SELECT n.nspname, format('%I.%I', n.nspname, c.relname), c.relowner::regrole,
         (SELECT string_agg(format('%s = %L', split_part(o, '=', 1), substr(o, strpos(o, '=') + 1)), ', ') FROM unnest(c.reloptions) o),
         c.relacl IS NOT NULL
    INTO v_nsp, v_user, v_owner, v_options, v_has_acl
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.oid = v_view;
  PERFORM rowbranch.sync_base(e.data_rel, e.base_rel);
  SELECT coalesce(array_agg(u.n ORDER BY u.o) FILTER (WHERE u.o > 1 AND EXISTS (
           SELECT 1 FROM pg_attribute a WHERE a.attrelid = e.data_rel AND a.attname = u.n AND NOT a.attisdropped)), '{}')
    INTO v_always
    FROM pg_trigger t CROSS JOIN LATERAL unnest(string_to_array(encode(t.tgargs, 'escape'), '\000')) WITH ORDINALITY u(n, o)
   WHERE t.tgrelid = v_view AND t.tgname = 'rowbranch_generate';
  SELECT coalesce(array_agg(quote_ident(v.attname)::text ORDER BY v.attnum) FILTER (WHERE v.kept), '{}'),
         coalesce(array_agg(v.attnum) FILTER (WHERE NOT v.kept), '{}'),
         coalesce(bool_or(v.retyped), false)
    INTO v_kept, v_gone, v_retyped
    FROM (SELECT a.attname, a.attnum, d.attnum IS NOT NULL AS kept,
                 (d.atttypid, d.atttypmod, d.attcollation) IS DISTINCT FROM (a.atttypid, a.atttypmod, a.attcollation) AS retyped
            FROM pg_attribute a
            LEFT JOIN pg_attribute d ON d.attrelid = e.data_rel AND d.attnum = v_attnums[a.attnum] AND NOT d.attisdropped
           WHERE a.attrelid = v_view AND a.attnum > 0 AND NOT a.attisdropped) v;
  IF v_gone = '{}' AND NOT v_retyped THEN
    PERFORM rowbranch.build(e.data_rel, v_user, v_always, v_kept);
    PERFORM rowbranch.build_foreign_keys(e.data_rel);
    RETURN;
  END IF;
  FOR v_dep, v_kind, v_column IN
    SELECT DISTINCT format('%I.%I', n.nspname, c.relname), c.relkind, a.attname
      FROM pg_depend d JOIN pg_rewrite r ON r.oid = d.objid JOIN pg_class c ON c.oid = r.ev_class
      JOIN pg_namespace n ON n.oid = c.relnamespace
      JOIN pg_attribute a ON a.attrelid = v_view AND a.attnum = d.refobjsubid
     WHERE d.classid = 'pg_rewrite'::regclass AND d.refclassid = 'pg_class'::regclass AND d.refobjid = v_view
       AND d.refobjsubid = ANY (v_gone) AND r.ev_class <> v_view
  LOOP
    IF NOT v_cascade THEN
      RAISE EXCEPTION 'cannot drop column % of table % because other objects depend on it', v_column, v_user
        USING ERRCODE = 'dependent_objects_still_exist', DETAIL = format('view %s depends on column %s of table %s', v_dep, v_column, v_user),
              HINT = 'Use DROP ... CASCADE to drop the dependent objects too.';
    END IF;
    EXECUTE format('DROP %s IF EXISTS %s CASCADE', CASE WHEN v_kind = 'm' THEN 'MATERIALIZED VIEW' ELSE 'VIEW' END, v_dep);
  END LOOP;
  v_views := rowbranch.dependent_views(v_view);
  v_replay := ARRAY(
    SELECT format('GRANT %s%s ON %s TO %s%s', g.privilege_type, ' (' || g.col || ')', v_user, rowbranch.grantee_sql(g.grantee),
                  CASE WHEN g.is_grantable THEN ' WITH GRANT OPTION' ELSE '' END)
      FROM (SELECT NULL::text AS col, a.* FROM pg_class c CROSS JOIN LATERAL aclexplode(c.relacl) a WHERE c.oid = v_view
            UNION ALL
            SELECT quote_ident(t.attname), a.* FROM pg_attribute t CROSS JOIN LATERAL aclexplode(t.attacl) a
             WHERE t.attrelid = v_view AND t.attnum > 0 AND NOT t.attisdropped AND t.attnum <> ALL (v_gone)) g
    UNION ALL
    SELECT format('COMMENT ON %s IS %L', CASE WHEN d.objsubid = 0 THEN 'VIEW ' || v_user ELSE format('COLUMN %s.%I', v_user, a.attname) END, d.description)
      FROM pg_description d LEFT JOIN pg_attribute a ON a.attrelid = v_view AND a.attnum = d.objsubid
     WHERE d.classoid = 'pg_class'::regclass AND d.objoid = v_view AND d.objsubid <> ALL (v_gone)
    UNION ALL
    SELECT format('ALTER VIEW %s ALTER COLUMN %I SET DEFAULT %s', v_user, a.attname, pg_get_expr(ad.adbin, ad.adrelid))
      FROM pg_attrdef ad JOIN pg_attribute a ON a.attrelid = ad.adrelid AND a.attnum = ad.adnum
     WHERE ad.adrelid = v_view AND ad.adnum <> ALL (v_gone)
    UNION ALL
    SELECT pg_get_triggerdef(t.oid)
      FROM pg_trigger t
     WHERE t.tgrelid = v_view AND NOT t.tgisinternal
       AND t.tgname NOT IN ('rowbranch_begin', 'rowbranch_before', 'rowbranch_write', 'rowbranch_generate', 'rowbranch_apply', 'rowbranch_finish'));
  EXECUTE format('ALTER VIEW %s RENAME TO %I', v_user, v_tmp);
  PERFORM rowbranch.build(e.data_rel, v_user, v_always, v_kept);
  PERFORM rowbranch.swap_row_types(format('%I.%I', v_nsp, v_tmp)::regclass, v_user::regclass);
  EXECUTE format('ALTER VIEW %s OWNER TO %s', v_user, v_owner);
  IF v_options IS NOT NULL THEN
    EXECUTE format('ALTER VIEW %s SET (%s)', v_user, v_options);
  END IF;
  IF v_has_acl THEN
    EXECUTE format('REVOKE ALL ON %s FROM %s', v_user, v_owner);
  END IF;
  FOREACH v_stmt IN ARRAY v_replay LOOP
    EXECUTE v_stmt;
  END LOOP;
  PERFORM rowbranch.follow_views(v_user::regclass, v_views);
  PERFORM rowbranch.own_sequences(rowbranch.owned_sequences(format('%I.%I', v_nsp, v_tmp)::regclass), v_user::regclass);
  EXECUTE format('DROP VIEW %I.%I', v_nsp, v_tmp);
  PERFORM rowbranch.build_foreign_keys(e.data_rel);
END $$;

CREATE FUNCTION rowbranch.check_key_types(v_child regclass, v_parent regclass, v_name text, v_child_cols text[], v_parent_cols text[])
  RETURNS void LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_check_key_types';

CREATE FUNCTION rowbranch.check_retyped_keys(v_rel regclass, v_cols text[]) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  f rowbranch.foreign_keys;
  v_type oid := (SELECT r.reltype FROM pg_class r WHERE r.oid = v_rel);
  v_keys rowbranch.foreign_keys[] := ARRAY(
    SELECT k FROM rowbranch.foreign_keys k JOIN pg_class c ON c.oid = k.child JOIN pg_class p ON p.oid = k.parent
     WHERE ((c.oid = v_rel OR c.reloftype = v_type) AND k.child_cols && v_cols)
        OR ((p.oid = v_rel OR p.reloftype = v_type) AND k.parent_cols && v_cols)
     ORDER BY k.child, k.name);
BEGIN
  FOREACH f IN ARRAY v_keys LOOP
    PERFORM rowbranch.check_key_types(f.child, coalesce((SELECT x.user_rel FROM rowbranch.enabled x WHERE x.data_rel = f.parent), f.parent), f.name,
                                      ARRAY(SELECT a.attname::text FROM unnest(f.child_cols) WITH ORDINALITY u(c, j)
                                              JOIN pg_attribute a ON a.attrelid = f.child AND quote_ident(a.attname) = u.c AND NOT a.attisdropped
                                             ORDER BY u.j),
                                      ARRAY(SELECT a.attname::text FROM unnest(f.parent_cols) WITH ORDINALITY u(c, j)
                                              JOIN pg_attribute a ON a.attrelid = f.parent AND quote_ident(a.attname) = u.c AND NOT a.attisdropped
                                             ORDER BY u.j));
    IF f.child <> f.parent AND NOT rowbranch.holds_by(f, f.parent = v_rel) THEN
      PERFORM rowbranch.build_foreign_keys(CASE WHEN f.parent = v_rel THEN f.child ELSE f.parent END);
    END IF;
  END LOOP;
  FOREACH f IN ARRAY v_keys LOOP
    IF f.validated THEN
      PERFORM rowbranch.check_key_rows(f);
    END IF;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.holds_by(f rowbranch.foreign_keys, v_child boolean) RETURNS boolean LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT EXISTS (SELECT 1 FROM pg_proc p
                  WHERE p.pronamespace = 'rowbranch'::regnamespace
                    AND p.proname = CASE WHEN v_child THEN 'fkeys_' ELSE 'holds_' END || substr(c.relname, 6)
                    AND position(rowbranch.key_hash_sql(f, v.terms, v_child) IN p.prosrc) > 0)
    FROM pg_class c
    JOIN rowbranch.enabled e ON e.data_rel = c.oid
    JOIN rowbranch.enabled o ON o.data_rel = CASE WHEN v_child THEN f.parent ELSE f.child END
    CROSS JOIN LATERAL (SELECT CASE WHEN v_child THEN ARRAY(SELECT format('v.k%s', j) FROM generate_subscripts(f.child_cols, 1) j ORDER BY j)
                                    ELSE ARRAY(SELECT format('p.o%s', array_position(e.cols, u.c)) FROM unnest(f.parent_cols) WITH ORDINALITY u(c, j)
                                                ORDER BY u.j) END) v(terms)
   WHERE c.oid = CASE WHEN v_child THEN f.child ELSE f.parent END
$$;

CREATE FUNCTION rowbranch.drop_tables(v_data oid[], v_suffixes text[], v_others oid[], v_cascade boolean) RETURNS oid[] LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_name name;
  v_child text;
  v_parent text;
  v_partners regclass[];
  v_partner regclass;
  v_plain_children regclass[];
  v_key rowbranch.foreign_keys;
BEGIN
  FOR v_name, v_child, v_parent IN
    SELECT k.name, rowbranch.user_name(k.child), rowbranch.user_name(k.parent)
      FROM rowbranch.foreign_keys k
     WHERE k.parent::oid = ANY (v_data) AND k.child::oid <> ALL (v_data) AND k.child::oid <> ALL (v_others)
       AND EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = k.child)
     ORDER BY k.child, k.name
  LOOP
    IF NOT v_cascade THEN
      RAISE EXCEPTION 'cannot drop table % because other objects depend on it', v_parent
        USING ERRCODE = 'dependent_objects_still_exist',
              DETAIL = format('constraint %s on table %s depends on table %s', v_name, v_child, v_parent),
              HINT = 'Use DROP ... CASCADE to drop the dependent objects too.';
    END IF;
    RAISE NOTICE 'drop cascades to constraint % on table %', v_name, v_child;
  END LOOP;
  SELECT array_agg(DISTINCT k.child) INTO v_plain_children
    FROM rowbranch.foreign_keys k
   WHERE k.parent::oid = ANY (v_data) AND k.child::oid <> ALL (v_data)
     AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.child);
  FOR v_key IN SELECT * FROM rowbranch.foreign_keys k
                WHERE k.child::oid = ANY (v_data) AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.parent)
                ORDER BY k.child, k.name LOOP
    PERFORM rowbranch.unwatch_plain_parent(v_key);
  END LOOP;
  SELECT array_agg(DISTINCT p.rel) INTO v_partners
    FROM (SELECT k.child FROM rowbranch.foreign_keys k WHERE k.parent::oid = ANY (v_data)
          UNION SELECT k.parent FROM rowbranch.foreign_keys k WHERE k.child::oid = ANY (v_data)) p(rel)
   WHERE p.rel::oid <> ALL (v_data) AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = p.rel);
  DELETE FROM rowbranch.foreign_keys k WHERE k.parent::oid = ANY (v_data) OR k.child::oid = ANY (v_data);
  DELETE FROM rowbranch.enabled e WHERE e.data_rel::oid = ANY (v_data);
  FOREACH v_partner IN ARRAY coalesce(v_plain_children, '{}') LOOP
    PERFORM rowbranch.unwatch_plain_child(v_partner);
  END LOOP;
  FOREACH v_partner IN ARRAY coalesce(v_partners, '{}') LOOP
    PERFORM rowbranch.build_foreign_keys(v_partner);
  END LOOP;
  RETURN ARRAY(SELECT p.oid
                 FROM unnest(v_suffixes) s(suffix)
                 CROSS JOIN unnest(ARRAY['apply_', 'book_', 'checks_', 'fkeys_', 'holds_', 'removed_']) f(prefix)
                 JOIN pg_proc p ON p.pronamespace = 'rowbranch'::regnamespace AND p.proname = f.prefix || s.suffix);
END $$;

CREATE FUNCTION rowbranch.index_created(v_view regclass, v_index regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
BEGIN
  IF rowbranch.index_duplicates(v_view, v_index) THEN
    PERFORM rowbranch.rebuild(v_view);
  END IF;
END $$;

CREATE FUNCTION rowbranch.index_duplicates(v_view regclass, v_index regclass) RETURNS boolean LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_ucols text[];
  v_nnd boolean;
  d record;
  v_layer int;
  v_branch text;
  v_dup text;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  SELECT t.labels, i.indnullsnotdistinct INTO v_ucols, v_nnd
    FROM pg_index i CROSS JOIN LATERAL rowbranch.index_terms(i.indexrelid, NULL) t
   WHERE i.indexrelid = v_index AND (i.indisunique OR rowbranch.index_deferral(v_index) <> 'n');
  IF coalesce(cardinality(v_ucols), 0) = 0 THEN
    RETURN false;
  END IF;
  d := rowbranch.index_terms(v_index, 'd');
  PERFORM set_config('search_path', (
    SELECT concat_ws(', ', 'pg_catalog', string_agg(DISTINCT quote_ident(n.nspname), ', '), 'pg_temp')
      FROM pg_index i
      CROSS JOIN LATERAL unnest(i.indclass::oid[]) k(opclass)
      JOIN pg_opclass oc ON oc.oid = k.opclass
      JOIN pg_amop ao ON ao.amopfamily = oc.opcfamily AND ao.amoplefttype = oc.opcintype
                     AND ao.amoprighttype = oc.opcintype AND ao.amopstrategy = 3
      JOIN pg_operator o ON o.oid = ao.amopopr
      JOIN pg_namespace n ON n.oid = o.oprnamespace AND n.nspname <> 'pg_catalog'
     WHERE i.indexrelid = v_index), true);
  FOR v_branch, v_layer IN SELECT n.name, n.layer FROM rowbranch.branch_names n WHERE n.name <> 'main' ORDER BY n.name LOOP
    EXECUTE format($q$
      WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of($1, 9223372036854775807))
      SELECT concat_ws(', ', %1$s)
        FROM (SELECT DISTINCT ON (%2$s) v.*
                FROM ch JOIN %3$s v ON v.rb_branch = ch.branch_id AND %4$s
               ORDER BY %2$s, ch.depth) d
       WHERE NOT d.rb_dead%5$s
       GROUP BY %6$s HAVING count(*) > 1 LIMIT 1
    $q$,
      (SELECT string_agg(format('coalesce(rowbranch.value_text(%s), %L)', c, 'null'), ', ' ORDER BY o) FROM unnest(d.keys) WITH ORDINALITY u(c, o)),
      rowbranch.prefixed(e.pkcols, 'v'), rowbranch.versions_sql(e.data_rel::text, e.base_rel::text, e.cols),
      rowbranch.valid_sql('v', 'ch.bound'),
      coalesce(' AND ' || d.pred, '')
        || CASE WHEN v_nnd THEN '' ELSE (SELECT string_agg(format(' AND %s IS NOT NULL', c), '') FROM unnest(d.bare) c) END,
      array_to_string(d.keys, ', '))
    INTO v_dup USING v_layer;
    IF v_dup IS NOT NULL THEN
      RAISE EXCEPTION 'could not create unique index "%"', rowbranch.user_index_name(v_index)
        USING ERRCODE = 'unique_violation',
              DETAIL = format('Key (%s)=(%s) is duplicated on branch %s.', array_to_string(v_ucols, ', '), v_dup, quote_literal(v_branch));
    END IF;
  END LOOP;
  RETURN true;
END $$;

CREATE FUNCTION rowbranch.exclusion_added(v_view regclass, v_storage name, v_user name, v_method name DEFAULT NULL, v_class oid DEFAULT 0)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
  PERFORM rowbranch.name_index(v_storage, v_user, false, 'n', v_method, rowbranch.named_class(v_class));
  PERFORM rowbranch.exclusion_overlaps(v_view, v_user);
  PERFORM rowbranch.rebuild(v_view);
END $$;

CREATE FUNCTION rowbranch.exclusion_overlaps(v_view regclass, v_user name) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  x record;
  a record;
  b record;
  v_main int;
  v_layer int;
  v_hit text;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled y WHERE y.user_rel = v_view;
  SELECT * INTO STRICT x FROM rowbranch.exclusion_constraints(e.data_rel, e.cols) c WHERE c.constraint_name = v_user;
  SELECT * INTO STRICT a FROM rowbranch.exclusion_terms(x.index_oid, 'a');
  SELECT * INTO STRICT b FROM rowbranch.exclusion_terms(x.index_oid, 'b');
  SELECT n.layer INTO STRICT v_main FROM rowbranch.branch_names n WHERE n.name = 'main';
  FOR v_layer IN SELECT n.layer FROM rowbranch.branch_names n WHERE n.name <> 'main' ORDER BY n.name LOOP
    EXECUTE format($q$
      WITH ch AS MATERIALIZED (SELECT * FROM rowbranch.chain_of($1, 9223372036854775807)),
           s AS MATERIALIZED (SELECT d.* FROM (SELECT DISTINCT ON (%1$s) v.*
                                                 FROM ch JOIN %2$s v ON v.rb_branch = ch.branch_id AND %3$s
                                                ORDER BY %1$s, ch.depth) d
                               WHERE NOT d.rb_dead)
      SELECT pg_catalog.format('Key (%%1$s)=(%%2$s) conflicts with key (%%1$s)=(%%3$s).', %4$L,
                               pg_catalog.concat_ws(', ', %5$s), pg_catalog.concat_ws(', ', %6$s))
        FROM s a JOIN s b ON %7$s AND %8$s
       WHERE a.rb_branch <> $2 OR a.rb_until IS NOT NULL
       LIMIT 1$q$,
      rowbranch.prefixed(e.pkcols, 'v'), rowbranch.versions_sql(e.data_rel::text, e.base_rel::text, e.cols),
      rowbranch.valid_sql('v', 'ch.bound'), array_to_string(a.labels, ', '),
      (SELECT string_agg(format('coalesce(rowbranch.value_text(%s), %L)', u.k, 'null'), ', ' ORDER BY u.o) FROM unnest(a.keys) WITH ORDINALITY u(k, o)),
      (SELECT string_agg(format('coalesce(rowbranch.value_text(%s), %L)', u.k, 'null'), ', ' ORDER BY u.o) FROM unnest(b.keys) WITH ORDINALITY u(k, o)),
      rowbranch.differ_sql(ARRAY(SELECT 'a.' || c FROM unnest(e.pkcols) WITH ORDINALITY u(c, o) ORDER BY o),
                           ARRAY(SELECT 'b.' || c FROM unnest(e.pkcols) WITH ORDINALITY u(c, o) ORDER BY o)),
      concat_ws(' AND ', a.pred, b.pred,
                (SELECT string_agg(format('%s %s %s', a.keys[o], x.xops[o], b.keys[o]), ' AND ' ORDER BY o)
                   FROM generate_subscripts(a.keys, 1) o)))
    INTO v_hit USING v_layer, v_main;
    IF v_hit IS NOT NULL THEN
      RAISE EXCEPTION 'could not create exclusion constraint "%"', v_user
        USING ERRCODE = 'exclusion_violation', DETAIL = v_hit, CONSTRAINT = v_user,
              SCHEMA = rowbranch.user_schema(e.data_rel), TABLE = rowbranch.user_name(e.data_rel);
    END IF;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.rebuild(v_view regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_always text[];
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  SELECT coalesce(array_agg(u.n ORDER BY u.o) FILTER (WHERE u.o > 1 AND u.n <> ''), '{}') INTO v_always
    FROM pg_trigger t CROSS JOIN LATERAL unnest(string_to_array(encode(t.tgargs, 'escape'), '\000')) WITH ORDINALITY u(n, o)
   WHERE t.tgrelid = v_view AND t.tgname = 'rowbranch_generate';
  PERFORM rowbranch.build(e.data_rel,
                          (SELECT format('%I.%I', n.nspname, c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                            WHERE c.oid = v_view),
                          v_always,
                          ARRAY(SELECT quote_ident(a.attname)::text FROM pg_attribute a
                                 WHERE a.attrelid = v_view AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum));
END $$;

CREATE FUNCTION rowbranch.identity_changed(v_view regclass, v_column name, v_action text, v_generated "char") RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_always text[];
  v_new text[];
  v_seq oid;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  SELECT coalesce(array_agg(u.n ORDER BY u.o) FILTER (WHERE u.o > 1 AND u.n <> ''), '{}') INTO v_always
    FROM pg_trigger t CROSS JOIN LATERAL unnest(string_to_array(encode(t.tgargs, 'escape'), '\000')) WITH ORDINALITY u(n, o)
   WHERE t.tgrelid = v_view AND t.tgname = 'rowbranch_generate';
  IF v_action = 'drop' THEN
    EXECUTE format('ALTER VIEW %s ALTER COLUMN %I DROP DEFAULT', v_view, v_column);
  ELSIF v_action = 'add' THEN
    SELECT d.objid INTO STRICT v_seq
      FROM pg_depend d JOIN pg_attribute a ON a.attrelid = d.refobjid AND a.attnum = d.refobjsubid
     WHERE d.classid = 'pg_class'::regclass AND d.objsubid = 0 AND d.refclassid = 'pg_class'::regclass AND d.refobjid = e.data_rel
       AND a.attname = v_column AND d.deptype = 'i';
    EXECUTE format('ALTER VIEW %s ALTER COLUMN %I SET DEFAULT rowbranch.next_identity(%L::regclass, %L::regclass)', v_view, v_column,
                   v_view, v_seq::regclass);
  END IF;
  v_new := CASE WHEN v_action = 'set' AND v_generated = '' THEN v_always
                WHEN v_action <> 'drop' AND v_generated = 'a' AND v_column::text = ANY (v_always) THEN v_always
                WHEN v_action <> 'drop' AND v_generated = 'a' THEN array_remove(v_always, v_column::text) || v_column::text
                ELSE array_remove(v_always, v_column::text) END;
  IF v_new IS DISTINCT FROM v_always THEN
    PERFORM rowbranch.build(e.data_rel,
                            (SELECT format('%I.%I', n.nspname, c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                              WHERE c.oid = v_view),
                            v_new,
                            ARRAY(SELECT quote_ident(a.attname)::text FROM pg_attribute a
                                   WHERE a.attrelid = v_view AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum));
  END IF;
END $$;

CREATE FUNCTION rowbranch.view_of(v_data oid) RETURNS oid LANGUAGE sql STABLE
SET search_path = pg_catalog AS $$
  SELECT (SELECT e.user_rel::oid FROM rowbranch.enabled e WHERE e.data_rel::oid = v_data)
$$;

CREATE FUNCTION rowbranch.layer_duplicates(v_view regclass, v_index name, v_names text[], v_nnd boolean) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_ucols text[] := ARRAY(SELECT quote_ident(n) FROM unnest(v_names) n);
  v_layer int;
  v_dup text;
  v_branch text;
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  PERFORM set_config('search_path', (
    SELECT concat_ws(', ', 'pg_catalog', string_agg(DISTINCT quote_ident(n.nspname), ', '), 'pg_temp')
      FROM pg_attribute a
      JOIN pg_operator o ON o.oprname = '=' AND o.oprleft = a.atttypid AND o.oprright = a.atttypid
      JOIN pg_namespace n ON n.oid = o.oprnamespace AND n.nspname <> 'pg_catalog'
     WHERE a.attrelid = e.data_rel AND a.attnum > 0 AND NOT a.attisdropped AND a.attname = ANY (v_names)), true);
  EXECUTE format('SELECT d.rb_branch, concat_ws(%L, %s) FROM %s d WHERE NOT d.rb_dead%s GROUP BY d.rb_branch, %s HAVING count(*) > 1 LIMIT 1',
                 ', ', (SELECT string_agg(format('coalesce(rowbranch.value_text(d.%s), %L)', c, 'null'), ', ') FROM unnest(v_ucols) c), e.data_rel,
                 CASE WHEN v_nnd THEN '' ELSE (SELECT string_agg(format(' AND d.%s IS NOT NULL', c), '') FROM unnest(v_ucols) c) END,
                 rowbranch.prefixed(v_ucols, 'd'))
    INTO v_layer, v_dup;
  IF v_dup IS NOT NULL THEN
    SELECT n.name INTO v_branch FROM rowbranch.branch_names n WHERE n.layer = v_layer ORDER BY n.name LIMIT 1;
    RAISE EXCEPTION 'could not create unique index "%"', v_index
      USING ERRCODE = 'unique_violation',
            DETAIL = format('Key (%s)=(%s) is duplicated%s.', array_to_string(v_ucols, ', '), v_dup, ' on branch ' || quote_literal(v_branch));
  END IF;
END $$;

CREATE FUNCTION rowbranch.watch_plain_child(f rowbranch.foreign_keys) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
BEGIN
  IF rowbranch.has_plain_watch(f) THEN
    RETURN;
  END IF;
  EXECUTE format('CREATE TRIGGER rowbranch_insert_keys AFTER INSERT ON %s REFERENCING NEW TABLE AS rb_new FOR EACH STATEMENT '
                 'EXECUTE FUNCTION rowbranch.check_plain_child()', f.child);
  EXECUTE format('CREATE TRIGGER rowbranch_update_keys AFTER UPDATE ON %s REFERENCING NEW TABLE AS rb_new FOR EACH STATEMENT '
                 'EXECUTE FUNCTION rowbranch.check_plain_child()', f.child);
END $$;

CREATE FUNCTION rowbranch.unwatch_plain_child(v_child regclass) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_trigger name;
BEGIN
  PERFORM rowbranch.sync_plain_deferrals(v_child);
  IF EXISTS (SELECT 1 FROM rowbranch.foreign_keys k WHERE k.child = v_child) THEN
    RETURN;
  END IF;
  FOR v_trigger IN SELECT t.tgname FROM pg_trigger t
                    WHERE t.tgrelid = v_child AND t.tgfoid = 'rowbranch.check_plain_child()'::regprocedure ORDER BY t.tgname LOOP
    EXECUTE format('DROP TRIGGER %I ON %s', v_trigger, v_child);
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.plain_child_keys_sql(f rowbranch.foreign_keys, v_rows text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format('(SELECT DISTINCT %s FROM %s r WHERE %s) v',
    (SELECT string_agg(format('r.%s AS k%s', c, j), ', ' ORDER BY j) FROM unnest(f.child_cols) WITH ORDINALITY u(c, j)),
    v_rows,
    rowbranch.key_held_sql(ARRAY(SELECT format('r.%s', c) FROM unnest(f.child_cols) WITH ORDINALITY u(c, j) ORDER BY j), f.match_full))
$$;

CREATE FUNCTION rowbranch.plain_child_sql(f rowbranch.foreign_keys, v_rows text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format($q$
    SELECT ARRAY[n.name, concat_ws(', ', %1$s)]
      FROM %2$s CROSS JOIN rowbranch.branch_names n
     WHERE NOT %3$s
     LIMIT 1$q$,
    (SELECT string_agg(format('rowbranch.value_text(v.k%s)', j), ', ' ORDER BY j) FROM generate_subscripts(f.child_cols, 1) j),
    rowbranch.plain_child_keys_sql(f, v_rows),
    rowbranch.visible_sql(f.parent, rowbranch.key_match(f.parent_cols, f.pf_ops, 'd', 'v', false),
                          'rowbranch.chain_of(n.layer, 9223372036854775807)'))
$$;

CREATE FUNCTION rowbranch.plain_child_hold_sql(f rowbranch.foreign_keys, v_rows text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format('SELECT rowbranch.hold_key(%L::regclass, 0, false, %s) FROM %s',
    f.parent::text,
    rowbranch.key_hash_sql(f, ARRAY(SELECT format('v.k%s', j) FROM generate_subscripts(f.child_cols, 1) j ORDER BY j), true),
    rowbranch.plain_child_keys_sql(f, v_rows))
$$;

CREATE FUNCTION rowbranch.plain_child_values_sql(f rowbranch.foreign_keys, v_rows text) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format('SELECT array_agg(ARRAY[%s]) FROM %s',
    (SELECT string_agg(format('rowbranch.value_text(v.k%s)', j), ', ' ORDER BY j) FROM generate_subscripts(f.child_cols, 1) j),
    rowbranch.plain_child_keys_sql(f, v_rows))
$$;

CREATE FUNCTION rowbranch.branch_child_sql(f rowbranch.foreign_keys, v_bases boolean DEFAULT false) RETURNS text LANGUAGE sql STABLE AS $$
  SELECT format($q$
    SELECT ARRAY[n.name, concat_ws(', ', %1$s)]
      FROM rowbranch.branch_names n JOIN rowbranch.branch_list b ON b.id = n.layer
      CROSS JOIN LATERAL (
        SELECT DISTINCT %2$s
          FROM %10$s xc
          JOIN %7$s x ON x.rb_branch = xc.branch_id AND %8$s AND NOT x.rb_dead
         WHERE %4$s
           AND NOT EXISTS (SELECT 1 FROM %10$s xc2
                             JOIN %7$s x2 ON x2.rb_branch = xc2.branch_id AND %9$s
                            WHERE xc2.depth < xc.depth AND %5$s)) v
     WHERE %11$s AND NOT %6$s
     LIMIT 1$q$,
    (SELECT string_agg(format('rowbranch.value_text(v.k%s)', j), ', ' ORDER BY j) FROM generate_subscripts(f.child_cols, 1) j),
    (SELECT string_agg(format('x.%s AS k%s', c, j), ', ' ORDER BY j) FROM unnest(f.child_cols) WITH ORDINALITY u(c, j)),
    f.child,
    rowbranch.key_held_sql(ARRAY(SELECT format('x.%s', c) FROM unnest(f.child_cols) WITH ORDINALITY u(c, j) ORDER BY j), f.match_full),
    rowbranch.key_equal(f.child, 'x2', 'x'),
    CASE WHEN EXISTS (SELECT 1 FROM rowbranch.enabled x WHERE x.data_rel = f.parent)
         THEN rowbranch.visible_sql(f.parent, rowbranch.key_match(f.parent_cols, f.pf_ops, 'd', 'v', false), ch.chain)
         ELSE format('EXISTS (SELECT 1 FROM %s d WHERE %s)', f.parent, rowbranch.key_match(f.parent_cols, f.pf_ops, 'd', 'v', false)) END,
    rowbranch.key_versions_sql(f.child),
    rowbranch.valid_sql('x', 'xc.bound'), rowbranch.valid_sql('x2', 'xc2.bound'),
    ch.chain, CASE WHEN v_bases THEN 'b.fork_seq IS NOT NULL' ELSE 'true' END)
    FROM (SELECT CASE WHEN v_bases THEN 'rowbranch.chain_of(n.layer, b.fork_seq)'
                      ELSE 'rowbranch.chain_of(n.layer, 9223372036854775807)' END AS chain) ch
$$;

CREATE FUNCTION rowbranch.check_base_references(v_view regclass, v_col name) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  f rowbranch.foreign_keys;
  v_bad text[];
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  FOR f IN SELECT * FROM rowbranch.foreign_keys k WHERE k.child = e.data_rel AND k.child_cols = ARRAY[quote_ident(v_col)::text] ORDER BY k.name LOOP
    EXECUTE rowbranch.branch_child_sql(f, true) INTO v_bad;
    IF v_bad IS NOT NULL THEN
      RAISE EXCEPTION 'insert or update on table "%" violates foreign key constraint "%"', rowbranch.user_name(f.child), f.name
        USING ERRCODE = 'foreign_key_violation', CONSTRAINT = f.name,
              DETAIL = rowbranch.key_detail(f.child, f.child_cols, v_bad[2],
                                            format('is not present in table "%s" in the base of branch "%s".', rowbranch.user_name(f.parent), v_bad[1]));
    END IF;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.check_base_unique(v_view regclass, v_col name, v_nulls_not_distinct boolean) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  e rowbranch.enabled;
  v_bad text[];
BEGIN
  SELECT * INTO STRICT e FROM rowbranch.enabled x WHERE x.user_rel = v_view;
  EXECUTE format($q$
    SELECT ARRAY[n.name, coalesce(rowbranch.value_text(v.k), 'null')]
      FROM rowbranch.branch_names n JOIN rowbranch.branch_list b ON b.id = n.layer
      CROSS JOIN LATERAL (
        SELECT x.%1$I AS k
          FROM rowbranch.chain_of(n.layer, b.fork_seq) xc
          JOIN %2$s x ON x.rb_branch = xc.branch_id AND %3$s AND NOT x.rb_dead
         WHERE NOT EXISTS (SELECT 1 FROM rowbranch.chain_of(n.layer, b.fork_seq) xc2
                             JOIN %2$s x2 ON x2.rb_branch = xc2.branch_id AND %4$s
                            WHERE xc2.depth < xc.depth AND %5$s)%6$s
         GROUP BY x.%1$I HAVING count(*) > 1) v
     WHERE b.fork_seq IS NOT NULL
     LIMIT 1$q$,
    v_col, rowbranch.versions_sql(e.data_rel::text, e.base_rel::text, e.pkcols || quote_ident(v_col)::text),
    rowbranch.valid_sql('x', 'xc.bound'), rowbranch.valid_sql('x2', 'xc2.bound'), rowbranch.key_equal(e.data_rel, 'x2', 'x'),
    CASE WHEN v_nulls_not_distinct THEN '' ELSE format(' AND x.%I IS NOT NULL', v_col) END)
    INTO v_bad;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'could not create a unique constraint on column "%" of table "%"', v_col, rowbranch.user_name(e.data_rel)
      USING ERRCODE = 'unique_violation',
            DETAIL = format('Key (%s)=(%s) is duplicated in the base of branch "%s".', quote_ident(v_col), v_bad[2], v_bad[1]);
  END IF;
END $$;

CREATE FUNCTION rowbranch.check_persistence(v_view regclass, v_logged boolean) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_data regclass := (SELECT e.data_rel FROM rowbranch.enabled e WHERE e.user_rel = v_view);
  f rowbranch.foreign_keys;
  v_other regclass;
  v_is_logged boolean := (SELECT c.relpersistence = 'p' FROM pg_class c WHERE c.oid = v_data);
BEGIN
  IF v_is_logged = v_logged THEN
    RETURN;
  END IF;
  FOR f IN SELECT * FROM rowbranch.foreign_keys k
            WHERE CASE WHEN v_logged THEN k.child = v_data AND k.parent <> v_data ELSE k.parent = v_data AND k.child <> v_data END
            ORDER BY k.name LOOP
    v_other := CASE WHEN v_logged THEN f.parent ELSE f.child END;
    IF (SELECT c.relpersistence = 'p' FROM pg_class c WHERE c.oid = v_other) <> v_logged THEN
      RAISE EXCEPTION 'could not change table "%" to % because it references % table "%"', rowbranch.user_name(v_data),
                      CASE WHEN v_logged THEN 'logged' ELSE 'unlogged' END, CASE WHEN v_logged THEN 'unlogged' ELSE 'logged' END,
                      rowbranch.user_name(v_other)
        USING ERRCODE = 'invalid_table_definition', CONSTRAINT = f.name;
    END IF;
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.add_foreign_key(v_child regclass, v_name name, v_parent regclass, v_child_cols text[], v_parent_cols text[],
                                          v_pf oid[], v_pp oid[], v_ff oid[], v_on_update "char", v_on_delete "char",
                                          v_validated boolean, v_deferral "char", v_delete_set_cols text[], v_match_full boolean,
                                          v_to_primary_key boolean)
RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  f rowbranch.foreign_keys;
  v_branched boolean := EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = v_child);
BEGIN
  INSERT INTO rowbranch.foreign_keys (child, name, parent, child_cols, parent_cols, pf_ops, pp_ops, ff_ops, on_update, on_delete,
                                      deferral, validated, delete_set_cols, match_full, creation_order, to_primary_key)
  SELECT v_child, v_name, v_parent, v_child_cols, v_parent_cols, rowbranch.operators(v_pf), rowbranch.operators(v_pp),
         rowbranch.operators(v_ff), v_on_update, v_on_delete, v_deferral, v_validated,
         CASE WHEN cardinality(v_delete_set_cols) > 0 THEN v_delete_set_cols END, v_match_full, max(m.made) + 1, v_to_primary_key
    FROM (SELECT k.creation_order AS made FROM rowbranch.foreign_keys k UNION ALL SELECT c.oid::bigint FROM pg_constraint c) m
  RETURNING * INTO STRICT f;
  IF v_validated THEN
    PERFORM rowbranch.check_key_rows(f);
  END IF;
  IF v_branched THEN
    PERFORM rowbranch.build_foreign_keys(v_child);
  ELSE
    PERFORM rowbranch.watch_plain_child(f);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = v_parent) THEN
    PERFORM rowbranch.watch_plain_parent(f);
  ELSIF v_parent <> v_child THEN
    PERFORM rowbranch.build_foreign_keys(v_parent);
  END IF;
END $$;

CREATE FUNCTION rowbranch.check_key_rows(f rowbranch.foreign_keys) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_bad text[];
BEGIN
  IF EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = f.child) THEN
    EXECUTE rowbranch.branch_child_sql(f) INTO v_bad;
  ELSE
    EXECUTE rowbranch.plain_child_sql(f, f.child::text) INTO v_bad;
  END IF;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'insert or update on table "%" violates foreign key constraint "%"', rowbranch.user_name(f.child), f.name
      USING ERRCODE = 'foreign_key_violation', CONSTRAINT = f.name,
            DETAIL = rowbranch.key_detail(f.child, f.child_cols, v_bad[2],
                                          format('is not present in table "%s" on branch "%s".', rowbranch.user_name(f.parent), v_bad[1]));
  END IF;
END $$;

CREATE FUNCTION rowbranch.validate_foreign_key(v_child regclass, v_name name) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  f rowbranch.foreign_keys;
BEGIN
  SELECT * INTO STRICT f FROM rowbranch.foreign_keys k WHERE k.child = v_child AND k.name = v_name FOR UPDATE;
  IF NOT f.validated THEN
    PERFORM rowbranch.check_key_rows(f);
    UPDATE rowbranch.foreign_keys k SET validated = true WHERE k.child = v_child AND k.name = v_name;
  END IF;
END $$;

CREATE FUNCTION rowbranch.drop_foreign_key(v_child regclass, v_name name) RETURNS regclass LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  f rowbranch.foreign_keys;
BEGIN
  DELETE FROM rowbranch.foreign_keys k WHERE k.child = v_child AND k.name = v_name RETURNING * INTO f;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  IF EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = v_child) THEN
    PERFORM rowbranch.build_foreign_keys(v_child);
  ELSE
    PERFORM rowbranch.unwatch_plain_child(v_child);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = f.parent) THEN
    PERFORM rowbranch.unwatch_plain_parent(f);
    RETURN f.parent;
  END IF;
  IF f.parent <> v_child THEN
    PERFORM rowbranch.build_foreign_keys(f.parent);
  END IF;
  RETURN (SELECT e.user_rel FROM rowbranch.enabled e WHERE e.data_rel = f.parent);
END $$;

CREATE FUNCTION rowbranch.rename_foreign_key(v_child regclass, v_name name, v_new name) RETURNS regclass LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  f rowbranch.foreign_keys;
  v_plain boolean;
BEGIN
  SELECT * INTO STRICT f FROM rowbranch.foreign_keys k WHERE k.child = v_child AND k.name = v_name FOR UPDATE;
  v_plain := NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = f.parent);
  IF v_plain THEN
    PERFORM rowbranch.unwatch_plain_parent(f);
  END IF;
  UPDATE rowbranch.foreign_keys k SET name = v_new WHERE k.child = v_child AND k.name = v_name RETURNING * INTO STRICT f;
  IF EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = v_child) THEN
    PERFORM rowbranch.build_foreign_keys(v_child);
  END IF;
  IF v_plain THEN
    PERFORM rowbranch.watch_plain_parent(f);
    RETURN f.parent;
  END IF;
  IF f.parent <> v_child THEN
    PERFORM rowbranch.build_foreign_keys(f.parent);
  END IF;
  RETURN (SELECT e.user_rel FROM rowbranch.enabled e WHERE e.data_rel = f.parent);
END $$;

CREATE FUNCTION rowbranch.defer_foreign_key(v_child regclass, v_name name, v_deferral "char") RETURNS regclass LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  f rowbranch.foreign_keys;
BEGIN
  SELECT * INTO STRICT f FROM rowbranch.foreign_keys k WHERE k.child = v_child AND k.name = v_name FOR UPDATE;
  IF NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = f.parent) THEN
    IF v_deferral <> 'n' THEN
      RAISE EXCEPTION 'a foreign key of branched table "%" to table "%", which is not branched, cannot be deferrable',
        rowbranch.user_name(f.child), (SELECT c.relname FROM pg_class c WHERE c.oid = f.parent)
        USING ERRCODE = 'feature_not_supported';
    END IF;
    RETURN f.parent;
  END IF;
  IF f.deferral <> v_deferral THEN
    UPDATE rowbranch.foreign_keys k SET deferral = v_deferral WHERE k.child = v_child AND k.name = v_name;
    PERFORM rowbranch.build_foreign_keys(v_child);
    IF f.parent <> v_child THEN
      PERFORM rowbranch.build_foreign_keys(f.parent);
    END IF;
  END IF;
  RETURN (SELECT e.user_rel FROM rowbranch.enabled e WHERE e.data_rel = f.parent);
END $$;

CREATE FUNCTION rowbranch.forget_plain_parent(v_parent oid, v_cascade boolean, v_named oid[]) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  f rowbranch.foreign_keys;
BEGIN
  FOR f IN SELECT * FROM rowbranch.foreign_keys k
            WHERE k.parent::oid = v_parent
              AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.child AND e.user_rel::oid <> ALL (v_named))
            ORDER BY k.child, k.name LOOP
    IF NOT v_cascade THEN
      RAISE EXCEPTION 'cannot drop table % because other objects depend on it', rowbranch.user_name(f.parent)
        USING ERRCODE = 'dependent_objects_still_exist',
              DETAIL = format('constraint %s on table %s depends on table %s', f.name, rowbranch.user_name(f.child), rowbranch.user_name(f.parent)),
              HINT = 'Use DROP ... CASCADE to drop the dependent objects too.';
    END IF;
    RAISE NOTICE 'drop cascades to constraint % on table %', f.name, rowbranch.user_name(f.child);
    PERFORM rowbranch.drop_foreign_key(f.child, f.name);
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.rename_plain_column(v_rel oid, v_old text, v_new text) RETURNS void LANGUAGE sql
SET search_path = pg_catalog AS $$
  UPDATE rowbranch.foreign_keys k
     SET parent_cols = CASE WHEN k.parent::oid = v_rel THEN array_replace(k.parent_cols, quote_ident(v_old), quote_ident(v_new))
                            ELSE k.parent_cols END,
         child_cols = CASE WHEN k.child::oid = v_rel THEN array_replace(k.child_cols, quote_ident(v_old), quote_ident(v_new))
                           ELSE k.child_cols END,
         delete_set_cols = CASE WHEN k.child::oid = v_rel THEN array_replace(k.delete_set_cols, quote_ident(v_old), quote_ident(v_new))
                                ELSE k.delete_set_cols END
   WHERE (k.parent::oid = v_rel AND quote_ident(v_old) = ANY (k.parent_cols))
      OR (k.child::oid = v_rel AND quote_ident(v_old) = ANY (k.child_cols))
$$;

CREATE FUNCTION rowbranch.plain_parent_trigger(f rowbranch.foreign_keys, v_event text) RETURNS name LANGUAGE sql STABLE AS $$
  SELECT format('rowbranch_%s_%s', v_event, md5(c.relname || '.' || f.name))::name FROM pg_catalog.pg_class c WHERE c.oid = f.child
$$;

CREATE FUNCTION rowbranch.watch_plain_parent(f rowbranch.foreign_keys) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_child text := (SELECT c.relname FROM pg_class c WHERE c.oid = f.child);
BEGIN
  EXECUTE format('CREATE TRIGGER %I AFTER DELETE ON %s REFERENCING OLD TABLE AS rb_old FOR EACH STATEMENT '
                 'EXECUTE FUNCTION rowbranch.check_plain_parent_rows(%L, %L)', rowbranch.plain_parent_trigger(f, 'delete'), f.parent, v_child, f.name);
  EXECUTE format('CREATE TRIGGER %I AFTER UPDATE ON %s %s EXECUTE FUNCTION rowbranch.check_plain_parent_rows(%L, %L)',
                 rowbranch.plain_parent_trigger(f, 'update'), f.parent,
                 CASE WHEN f.on_update = 'r' THEN 'FOR EACH ROW' ELSE 'REFERENCING OLD TABLE AS rb_old FOR EACH STATEMENT' END, v_child, f.name);
  EXECUTE format('CREATE TRIGGER %I BEFORE TRUNCATE ON %s FOR EACH STATEMENT '
                 'EXECUTE FUNCTION rowbranch.refuse_plain_parent_truncate(%L)', rowbranch.plain_parent_trigger(f, 'truncate'), f.parent, v_child);
END $$;

CREATE FUNCTION rowbranch.unwatch_plain_parent(f rowbranch.foreign_keys) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_event text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = f.parent) THEN
    RETURN;
  END IF;
  FOREACH v_event IN ARRAY ARRAY['delete', 'update', 'truncate'] LOOP
    EXECUTE format('DROP TRIGGER %I ON %s', rowbranch.plain_parent_trigger(f, v_event), f.parent);
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.check_plain_parent_rows() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  f rowbranch.foreign_keys;
  v_restrict boolean;
  v_query text;
  v_bad text[];
BEGIN
  SELECT * INTO f FROM rowbranch.foreign_keys k WHERE k.child = format('rowbranch.%I', TG_ARGV[0])::regclass AND k.name = TG_ARGV[1];
  IF NOT FOUND OR NOT f.parent_on THEN
    RETURN NULL;
  END IF;
  v_restrict := CASE TG_OP WHEN 'DELETE' THEN f.on_delete = 'r' ELSE f.on_update = 'r' END;
  v_query := format($q$
    SELECT ARRAY[n.name, concat_ws(', ', %1$s)]
      FROM (SELECT DISTINCT %2$s FROM %3$s o WHERE %4$s) v CROSS JOIN rowbranch.branch_names n
     WHERE %5$s AND %6$s
     LIMIT 1$q$,
    (SELECT string_agg(format('rowbranch.value_text(v.k%s)', j), ', ' ORDER BY j) FROM generate_subscripts(f.parent_cols, 1) j),
    (SELECT string_agg(format('o.%s AS k%s', c, j), ', ' ORDER BY j) FROM unnest(f.parent_cols) WITH ORDINALITY u(c, j)),
    CASE WHEN TG_LEVEL = 'ROW' THEN '(SELECT ($1).*)' ELSE 'rb_old' END,
    (SELECT string_agg(format('o.%s IS NOT NULL', c), ' AND ') FROM unnest(f.parent_cols) c)
      || CASE WHEN TG_LEVEL = 'ROW'
              THEN format(' AND NOT EXISTS (SELECT 1 FROM (SELECT ($2).*) x WHERE %s)',
                          (SELECT string_agg(rowbranch.op_sql(f.pp_ops[j], 'x.' || c, 'o.' || c), ' AND ' ORDER BY j)
                             FROM unnest(f.parent_cols) WITH ORDINALITY u(c, j)))
              ELSE '' END,
    CASE WHEN v_restrict THEN 'true'
         ELSE format('NOT EXISTS (SELECT 1 FROM %s d WHERE %s)', TG_RELID::regclass, rowbranch.key_match(f.parent_cols, f.pp_ops, 'd', 'v', false)) END,
    rowbranch.visible_sql(f.child, rowbranch.key_match(f.child_cols, f.pf_ops, 'd', 'v', true),
                          'rowbranch.chain_of(n.layer, 9223372036854775807)'));
  IF TG_LEVEL = 'ROW' THEN
    EXECUTE v_query INTO v_bad USING OLD, NEW;
  ELSE
    EXECUTE v_query INTO v_bad;
  END IF;
  IF v_bad IS NOT NULL AND v_restrict THEN
    RAISE EXCEPTION 'update or delete on table "%" violates RESTRICT setting of foreign key constraint "%" on table "%"',
      TG_TABLE_NAME, f.name, rowbranch.user_name(f.child)
      USING ERRCODE = 'restrict_violation', CONSTRAINT = f.name,
            DETAIL = rowbranch.key_detail(f.parent, f.parent_cols, v_bad[2],
                                          format('is referenced from table "%s".', rowbranch.user_name(f.child))),
            SCHEMA = rowbranch.user_schema(f.child), TABLE = rowbranch.user_name(f.child);
  END IF;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'update or delete on table "%" violates foreign key constraint "%" on table "%"', TG_TABLE_NAME, f.name, rowbranch.user_name(f.child)
      USING ERRCODE = 'foreign_key_violation', CONSTRAINT = f.name,
            DETAIL = rowbranch.key_detail(f.parent, f.parent_cols, v_bad[2],
                                          format('is still referenced from table "%s" on branch "%s".', rowbranch.user_name(f.child), v_bad[1])),
            SCHEMA = rowbranch.user_schema(f.child), TABLE = rowbranch.user_name(f.child);
  END IF;
  RETURN NULL;
END $$;

CREATE FUNCTION rowbranch.refuse_plain_parent_truncate() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
BEGIN
  RAISE EXCEPTION 'cannot truncate a table referenced in a foreign key constraint' USING ERRCODE = 'feature_not_supported',
    DETAIL = format('Table "%s" references "%s".', rowbranch.user_name(format('rowbranch.%I', TG_ARGV[0])::regclass), TG_TABLE_NAME);
END $$;

CREATE FUNCTION rowbranch.plain_parent_values_sql(e rowbranch.enabled, f rowbranch.foreign_keys, v_rows text, v_into text) RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT format('SELECT array_agg(ARRAY[%s])%s FROM (SELECT DISTINCT %s FROM %s WHERE p.op <> 3 AND %s AND (p.op = 1 OR %s)) v',
                (SELECT string_agg(format('rowbranch.value_text(v.k%s)', j), ', ' ORDER BY j) FROM generate_subscripts(v.side, 1) j),
                v_into,
                (SELECT string_agg(format('p.n%s AS k%s', s, j), ', ' ORDER BY j) FROM unnest(v.side) WITH ORDINALITY u(s, j)),
                v_rows,
                rowbranch.key_held_sql(ARRAY(SELECT format('p.n%s', s) FROM unnest(v.side) WITH ORDINALITY u(s, j) ORDER BY j), f.match_full),
                rowbranch.changed_sql(v.side, f.ff_ops))
    FROM (SELECT ARRAY(SELECT array_position(e.cols, c) FROM unnest(f.child_cols) WITH ORDINALITY u(c, j) ORDER BY j) AS side) v
$$;

CREATE FUNCTION rowbranch.missing_plain_parent(f rowbranch.foreign_keys, v_vals text[]) RETURNS text LANGUAGE plpgsql
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  v_bad text;
BEGIN
  EXECUTE format($q$
    SELECT concat_ws(', ', %1$s) FROM (SELECT %2$s FROM generate_subscripts($1, 1) i) v
     WHERE NOT EXISTS (SELECT 1 FROM %3$s d WHERE %4$s FOR KEY SHARE OF d)
     LIMIT 1$q$,
    (SELECT string_agg(format('rowbranch.value_text(v.k%s)', j), ', ' ORDER BY j) FROM generate_subscripts(f.child_cols, 1) j),
    (SELECT string_agg(format('$1[i][%s]::%s AS k%s', u.j, format_type(a.atttypid, a.atttypmod), u.j), ', ' ORDER BY u.j)
       FROM unnest(f.child_cols) WITH ORDINALITY u(c, j)
       JOIN pg_attribute a ON a.attrelid = f.child AND quote_ident(a.attname) = u.c AND NOT a.attisdropped),
    f.parent, rowbranch.key_match(f.parent_cols, f.pf_ops, 'd', 'v', false))
    INTO v_bad USING v_vals;
  RETURN v_bad;
END $$;

CREATE FUNCTION rowbranch.check_plain_parent(v_child oid, v_name name, v_vals text[]) RETURNS void LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, pg_temp AS $$
DECLARE
  f rowbranch.foreign_keys;
  v_bad text;
BEGIN
  SELECT * INTO STRICT f FROM rowbranch.foreign_keys k WHERE k.child = v_child AND k.name = v_name;
  v_bad := rowbranch.missing_plain_parent(f, v_vals);
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'insert or update on table "%" violates foreign key constraint "%"', rowbranch.user_name(f.child), f.name
      USING ERRCODE = 'foreign_key_violation', CONSTRAINT = f.name,
            DETAIL = rowbranch.key_detail(f.child, f.child_cols, v_bad, format('is not present in table "%s".', rowbranch.user_name(f.parent))),
            SCHEMA = rowbranch.user_schema(f.child), TABLE = rowbranch.user_name(f.child);
  END IF;
END $$;
REVOKE EXECUTE ON FUNCTION rowbranch.check_plain_parent(oid, name, text[]) FROM PUBLIC;

CREATE FUNCTION rowbranch.forget_plain_child(v_child oid) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  v_parent regclass;
BEGIN
  FOR v_parent IN WITH gone AS (DELETE FROM rowbranch.foreign_keys k
                                 WHERE k.child::oid = v_child
                                   AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel = k.child)
                                RETURNING k.parent)
                  SELECT DISTINCT g.parent FROM gone g LOOP
    PERFORM rowbranch.build_foreign_keys(v_parent);
  END LOOP;
END $$;

CREATE FUNCTION rowbranch.forget_dropped_keys(v_tables oid[], v_table_names text[], v_column_rels oid[], v_columns text[],
                                              v_cascade boolean) RETURNS void LANGUAGE plpgsql
SET search_path = pg_catalog AS $$
DECLARE
  f rowbranch.foreign_keys;
  v_rel oid;
  v_gone name[];
BEGIN
  FOR v_rel IN SELECT DISTINCT k.child::oid FROM rowbranch.foreign_keys k
                WHERE k.child::oid = ANY (v_tables) AND NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = k.child)
                ORDER BY 1 LOOP
    PERFORM rowbranch.forget_plain_child(v_rel);
  END LOOP;
  FOR f IN SELECT * FROM rowbranch.foreign_keys k
            WHERE k.parent::oid = ANY (v_tables) AND NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = k.parent)
              AND EXISTS (SELECT 1 FROM rowbranch.enabled e JOIN pg_class c ON c.oid = e.data_rel WHERE e.data_rel = k.child)
            ORDER BY k.child, k.name LOOP
    IF NOT v_cascade THEN
      RAISE EXCEPTION 'cannot drop table % because other objects depend on it', v_table_names[array_position(v_tables, f.parent::oid)]
        USING ERRCODE = 'dependent_objects_still_exist',
              DETAIL = format('constraint %s on table %s depends on table %s', f.name, rowbranch.user_name(f.child),
                              v_table_names[array_position(v_tables, f.parent::oid)]),
              HINT = 'Use DROP ... CASCADE to drop the dependent objects too.';
    END IF;
    RAISE NOTICE 'drop cascades to constraint % on table %', f.name, rowbranch.user_name(f.child);
    PERFORM rowbranch.drop_foreign_key(f.child, f.name);
  END LOOP;
  FOR v_rel, v_gone IN SELECT d.rel, array_agg(DISTINCT d.col::name) FROM unnest(v_column_rels, v_columns) d(rel, col)
                        WHERE EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = d.rel)
                          AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.data_rel::oid = d.rel)
                          AND NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = d.rel AND a.attname = d.col AND NOT a.attisdropped)
                          AND EXISTS (SELECT 1 FROM rowbranch.foreign_keys k
                                       WHERE (k.child::oid = d.rel AND quote_ident(d.col) = ANY (k.child_cols))
                                          OR (k.parent::oid = d.rel AND quote_ident(d.col) = ANY (k.parent_cols)))
                        GROUP BY d.rel ORDER BY d.rel LOOP
    PERFORM rowbranch.drop_column_keys(v_rel::regclass, v_gone, v_cascade);
  END LOOP;
END $$;
