\echo Use "CREATE EXTENSION pg_rowbranch" to load this file. \quit

CREATE SCHEMA rowbranch_storage;

CREATE SEQUENCE rowbranch.write_seq CACHE 1;

CREATE VIEW rowbranch.enabled AS
SELECT tbl.oid::regclass AS relid,
       history.oid::regclass AS history,
       layer.oid::regclass AS layer,
       layer_history.oid::regclass AS layer_history
  FROM pg_class tbl
  JOIN pg_class layer ON layer.relname = 'layer_' || tbl.oid
  JOIN pg_class history ON history.relnamespace = layer.relnamespace AND history.relname = 'hist_' || tbl.oid
  JOIN pg_class layer_history ON layer_history.relnamespace = layer.relnamespace AND layer_history.relname = 'lhist_' || tbl.oid
 WHERE layer.relnamespace = 'rowbranch_storage'::regnamespace
   AND EXISTS (SELECT 1 FROM pg_depend bound
                WHERE bound.classid = 'pg_class'::regclass AND bound.objid = layer.oid
                  AND bound.refclassid = 'pg_class'::regclass AND bound.refobjid = tbl.oid AND bound.deptype = 'a');

CREATE FUNCTION rowbranch.bind_to_table(beside regclass, tbl regclass) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_bind_to_table';

CREATE FUNCTION rowbranch.unbind_from_table(beside regclass) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_unbind_from_table';

CREATE FUNCTION rowbranch.drop_beside(layer regclass, history regclass, layer_history regclass) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_drop_beside';

CREATE FUNCTION rowbranch.add_system_triggers(tbl regclass, history_name text, history_key_name text, beside regclass[]) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_add_system_triggers';

CREATE TABLE rowbranch.pins (
    seq bigint PRIMARY KEY,
    snapshot pg_snapshot NOT NULL,
    xid xid8 NOT NULL,
    taken_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    taken_by name NOT NULL
);

CREATE TABLE rowbranch.replaced (
    relid oid PRIMARY KEY,
    statement text NOT NULL
);

CREATE TABLE rowbranch.kept_beside (
    relid oid PRIMARY KEY
);

CREATE TABLE rowbranch.without_keys (
    copy oid NOT NULL
);
ALTER TABLE rowbranch.without_keys REPLICA IDENTITY FULL;

CREATE FUNCTION rowbranch.record_history() RETURNS trigger
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_record_history';

CREATE FUNCTION rowbranch.pin_reserve() RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_pin_reserve';

CREATE FUNCTION rowbranch.take_pin() RETURNS bigint
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_take_pin';

CREATE FUNCTION rowbranch.take_pin_of_a_tag(OUT pin bigint, OUT tables_enabled oid[]) RETURNS record
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_take_pin_of_a_tag';

CREATE FUNCTION rowbranch.oids_of_enabled_tables() RETURNS oid[]
LANGUAGE sql STABLE AS $$ SELECT ARRAY(SELECT e.relid::oid FROM rowbranch.enabled e) $$;

CREATE FUNCTION rowbranch.next_layer() RETURNS integer
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_next_layer';

CREATE FUNCTION rowbranch.leave_layer_behind(branch text, layer integer, newer_layer integer) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_leave_layer_behind';

CREATE FUNCTION rowbranch.refuse_rows_under_a_lock(layer integer) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_refuse_rows_under_a_lock';

CREATE FUNCTION rowbranch.pin_state(OUT newest_pin_seq bigint, OUT pins_being_taken integer) RETURNS record
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_pin_state';

CREATE FUNCTION rowbranch.record_truncate() RETURNS trigger
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_record_truncate';

CREATE FUNCTION rowbranch.enable(tbl regclass) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_enable';

CREATE FUNCTION rowbranch.columns_like(tbl regclass) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT string_agg(
               CASE WHEN a.attisdropped THEN format('rb_gone_%s integer', a.attnum)
                    ELSE format('%I %s', a.attname, format_type(a.atttypid, a.atttypmod))
                         || CASE WHEN a.attcollation <> 0 THEN ' COLLATE ' || a.attcollation::regcollation ELSE '' END
                         || CASE a.attgenerated WHEN 'v' THEN format(' GENERATED ALWAYS AS (NULL::%s) VIRTUAL', format_type(a.atttypid, a.atttypmod))
                                                WHEN 's' THEN format(' GENERATED ALWAYS AS (NULL::%s) STORED', format_type(a.atttypid, a.atttypmod))
                                                ELSE '' END
                         || CASE WHEN a.attnotnull THEN ' NOT NULL' ELSE '' END
               END, ', ' ORDER BY a.attnum)
      FROM pg_attribute a
     WHERE a.attrelid = tbl AND a.attnum > 0
$$;

CREATE FUNCTION rowbranch.wait_for_a_validation(tbl oid) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_wait_for_a_validation';

CREATE FUNCTION rowbranch.wait_for_validations(tbl regclass, shown text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    referencing oid;
BEGIN
    FOR referencing IN SELECT DISTINCT c.conrelid FROM pg_constraint c
                        WHERE c.contype = 'f' AND c.confrelid = tbl AND c.conrelid <> tbl AND c.conenforced AND NOT c.convalidated ORDER BY c.conrelid LOOP
        PERFORM rowbranch.wait_for_a_validation(referencing);
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.enable_body(tbl regclass, shown text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp SET default_tablespace = '' SET default_table_access_method = heap AS $$
DECLARE
    history_name text := 'hist_' || tbl::oid;
    layer_name text := 'layer_' || tbl::oid;
    layer_history_name text := 'lhist_' || tbl::oid;
    stamp_columns constant text := 'rb_born_xid xid8 NOT NULL, rb_born_seq bigint NOT NULL, rb_died_xid xid8 NOT NULL, rb_died_seq bigint NOT NULL, rb_absent boolean NOT NULL';
    key_columns text;
    key_count integer;
    table_columns text;
    last_made_as constant text := 'lhist_' || tbl::oid || '_making';
    left_by_a_dump regclass;
    placeholders integer[];
    loosened record;
    placeholder record;
    key_not_held name;
BEGIN
    IF EXISTS (SELECT 1 FROM rowbranch.enabled WHERE relid = tbl) THEN
        RAISE EXCEPTION 'table % is already enabled for branching', shown USING ERRCODE = 'RB400';
    END IF;
    IF (SELECT relkind = 'p' FROM pg_class WHERE oid = tbl) THEN
        RAISE EXCEPTION 'table % is partitioned, and neither it nor its partitions can have branches', shown USING ERRCODE = 'RB400';
    END IF;
    IF (SELECT relkind <> 'r' OR relpersistence <> 'p' FROM pg_class WHERE oid = tbl) THEN
        RAISE EXCEPTION '% is not an ordinary permanent table', shown USING ERRCODE = 'RB400';
    END IF;
    IF (SELECT relispartition FROM pg_class WHERE oid = tbl) THEN
        RAISE EXCEPTION 'table % is a partition, and a write through its parent would go around its branches', shown USING ERRCODE = 'RB400';
    END IF;
    IF EXISTS (SELECT 1 FROM pg_inherits WHERE inhparent = tbl) THEN
        RAISE EXCEPTION 'table % has inheritance children, whose rows its branches could not keep apart', shown USING ERRCODE = 'RB400';
    END IF;
    PERFORM rowbranch.refuse_columns_that_cannot_be_kept(tbl, shown);
    SELECT k.named INTO key_not_held FROM rowbranch.keys_over_periods_not_held(ARRAY[tbl]) AS k;
    IF key_not_held IS NOT NULL THEN
        RAISE EXCEPTION 'table % has the key "%" WITHOUT OVERLAPS, which its branches could not hold', shown, key_not_held
            USING ERRCODE = 'RB400', HINT = 'A branch holds one of fewer than 32 columns whose operator classes come with PostgreSQL or with an extension, such as btree_gist.';
    END IF;
    SELECT string_agg(quote_ident(a.attname), ', ' ORDER BY k.position), count(*)
      INTO key_columns, key_count
      FROM pg_index i
     CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, position)
      JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
     WHERE i.indrelid = tbl AND i.indisprimary AND k.position <= i.indnkeyatts;
    PERFORM rowbranch.refuse_left_behind(NULL);
    FOR left_by_a_dump IN SELECT c.oid FROM pg_class c
                           WHERE c.relnamespace = 'rowbranch_storage'::regnamespace AND c.relname IN (history_name, layer_name, layer_history_name) LOOP
        EXECUTE format('DROP TABLE %s', left_by_a_dump);
    END LOOP;
    table_columns := rowbranch.columns_like(tbl);
    placeholders := ARRAY(SELECT attnum::integer FROM pg_attribute WHERE attrelid = tbl AND attnum > 0 AND attgenerated <> '' ORDER BY attnum);
    EXECUTE format('CREATE TABLE rowbranch_storage.%I (%s, %s) WITH (fillfactor = 85)', history_name, stamp_columns, table_columns);
    PERFORM rowbranch.copy_generation_expression(tbl, placeholder_attnum, format('rowbranch_storage.%I', history_name)::regclass, 5)
       FROM unnest(placeholders) AS placeholder_attnum;
    EXECUTE format('CREATE INDEX %I ON rowbranch_storage.%I (%s, rb_died_seq DESC) WITH (deduplicate_items = off)', history_name || '_key', history_name, key_columns);
    PERFORM rowbranch.assume_that_keys_differ(tbl);
    EXECUTE format('CREATE TABLE rowbranch_storage.%I (rb_layer integer NOT NULL, rb_dead boolean NOT NULL DEFAULT false, %s)', layer_name, table_columns);
    PERFORM rowbranch.copy_generation_expression(tbl, placeholder_attnum, format('rowbranch_storage.%I', layer_name)::regclass, 2)
       FROM unnest(placeholders) AS placeholder_attnum;
    EXECUTE format('ALTER TABLE rowbranch_storage.%I ADD PRIMARY KEY (rb_layer, %s)', layer_name, key_columns);
    EXECUTE format('CREATE TABLE rowbranch_storage.%I (%s, rb_layer integer NOT NULL, rb_dead boolean NOT NULL, %s) WITH (fillfactor = 85)',
                   last_made_as, stamp_columns, table_columns);
    PERFORM rowbranch.copy_generation_expression(tbl, placeholder_attnum, format('rowbranch_storage.%I', last_made_as)::regclass, 7)
       FROM unnest(placeholders) AS placeholder_attnum;
    EXECUTE format('ALTER TABLE rowbranch_storage.%I RENAME TO %I', last_made_as, layer_history_name);
    EXECUTE format('CREATE INDEX %I ON rowbranch_storage.%I (rb_layer, %s%s', layer_history_name || '_key', layer_history_name, key_columns,
                   CASE WHEN key_count + 2 <= current_setting('max_index_keys')::integer THEN ', rb_died_seq DESC) WITH (deduplicate_items = off)' ELSE ')' END);
    EXECUTE format('ALTER TABLE rowbranch_storage.%I ALTER COLUMN rb_absent SET STATISTICS 0', history_name);
    EXECUTE format('ALTER TABLE rowbranch_storage.%I ALTER COLUMN rb_absent SET STATISTICS 0', layer_history_name);
    EXECUTE format('ALTER TABLE rowbranch_storage.%I ALTER COLUMN rb_layer SET STATISTICS 0', layer_name);
    EXECUTE format('ALTER TABLE rowbranch_storage.%I ALTER COLUMN rb_layer SET STATISTICS 0', layer_history_name);
    PERFORM pg_restore_attribute_stats('schemaname', 'rowbranch_storage', 'relname', layer_name, 'attname', 'rb_layer', 'inherited', false, 'null_frac', 0::real, 'avg_width', 4, 'n_distinct', 1::real);
    PERFORM pg_restore_attribute_stats('schemaname', 'rowbranch_storage', 'relname', layer_history_name, 'attname', 'rb_layer', 'inherited', false, 'null_frac', 0::real, 'avg_width', 4, 'n_distinct', 1::real);
    FOR loosened IN SELECT a.attrelid::regclass AS beside, a.attname
                      FROM pg_attribute a
                      JOIN pg_class c ON c.oid = a.attrelid
                     WHERE c.relnamespace = 'rowbranch_storage'::regnamespace AND c.relname IN (history_name, layer_history_name)
                       AND a.attnum > 0 AND a.attnotnull AND a.attname NOT LIKE 'rb\_%'
                       AND NOT EXISTS (SELECT 1
                                         FROM pg_index i
                                        CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, position)
                                         JOIN pg_attribute key_column ON key_column.attrelid = i.indrelid AND key_column.attnum = k.attnum
                                        WHERE i.indrelid = tbl AND i.indisprimary AND k.position <= i.indnkeyatts AND key_column.attname = a.attname) LOOP
        EXECUTE format('ALTER TABLE %s ALTER COLUMN %I DROP NOT NULL', loosened.beside, loosened.attname);
    END LOOP;
    FOR placeholder IN SELECT a.attrelid::regclass AS beside, a.attname
                         FROM pg_attribute a
                         JOIN pg_class c ON c.oid = a.attrelid
                        WHERE c.relnamespace = 'rowbranch_storage'::regnamespace AND c.relname IN (history_name, layer_name, layer_history_name)
                          AND a.attname LIKE 'rb\_gone\_%' AND NOT a.attisdropped LOOP
        EXECUTE format('ALTER TABLE %s DROP COLUMN %I', placeholder.beside, placeholder.attname);
    END LOOP;
    PERFORM rowbranch.add_system_triggers(tbl, format('rowbranch_storage.%I', history_name), format('rowbranch_storage.%I', history_name || '_key'),
                                          ARRAY(SELECT format('rowbranch_storage.%I', beside_name)::regclass
                                                  FROM unnest(ARRAY[history_name, layer_name, layer_history_name]) AS beside_name));
    EXECUTE format('CREATE TRIGGER rowbranch_history AFTER INSERT OR UPDATE ON rowbranch_storage.%I FOR EACH ROW EXECUTE FUNCTION rowbranch.record_history(%L, %L)',
                   layer_name, format('rowbranch_storage.%I', layer_history_name), format('rowbranch_storage.%I', layer_history_name || '_key'));
    EXECUTE format('ALTER TABLE rowbranch_storage.%I ENABLE ALWAYS TRIGGER rowbranch_history', layer_name);
    PERFORM rowbranch.bind_to_table(format('rowbranch_storage.%I', beside_name)::regclass, tbl)
       FROM unnest(ARRAY[history_name, layer_name, layer_history_name]) AS beside_name;
    INSERT INTO rowbranch.kept_beside VALUES (tbl) ON CONFLICT DO NOTHING;
END
$$;

CREATE FUNCTION rowbranch.refuse_columns_that_cannot_be_kept(tbl regclass, shown text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    is_enabled constant boolean := EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = tbl);
    code constant text := CASE WHEN is_enabled AND (EXISTS (SELECT 1 FROM rowbranch.branch_list)
                                                    OR current_setting('transaction_isolation') NOT IN ('read committed', 'read uncommitted')) THEN '0A000' ELSE 'RB400' END;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid = tbl AND contype = 'p' AND condeferrable) THEN
        RAISE EXCEPTION 'the primary key of table % is deferrable', shown USING ERRCODE = code;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = tbl AND i.indisprimary) THEN
        IF is_enabled THEN
            RAISE EXCEPTION 'table % has no primary key', shown
                USING ERRCODE = code, HINT = 'An enabled table keeps one. While there is no branch and no tag, a single ALTER TABLE can drop the key and add another.';
        END IF;
        RAISE EXCEPTION 'table % has no primary key', shown USING ERRCODE = code;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = tbl AND attnum > 0 AND attname LIKE 'rb\_%') THEN
        RAISE EXCEPTION 'table % has a column whose name starts with rb_', shown USING ERRCODE = code;
    END IF;
    IF rowbranch.has_column_made_from_tableoid(tbl) THEN
        RAISE EXCEPTION 'table % has a generated column that reads tableoid', shown USING ERRCODE = code;
    END IF;
END
$$;

CREATE FUNCTION rowbranch.assume_that_keys_differ(tbl regclass) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    history_name constant text := 'hist_' || tbl::oid;
BEGIN
    PERFORM pg_restore_attribute_stats('schemaname', 'rowbranch_storage', 'relname', history_name, 'attname', a.attname::text, 'inherited', false,
                                       'null_frac', 0::real, 'avg_width', CASE WHEN a.attlen > 0 THEN a.attlen::integer ELSE 32 END, 'n_distinct', -1::real)
       FROM pg_index i
      CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, position)
       JOIN pg_attribute a ON a.attrelid = format('rowbranch_storage.%I', history_name)::regclass AND a.attnum = k.attnum + 5
      WHERE i.indrelid = tbl AND i.indisprimary AND k.position <= i.indnkeyatts AND i.indnkeyatts = 1;
END
$$;

CREATE FUNCTION rowbranch.give_to_the_owner_of(tbl regclass, beside regclass) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    IF rowbranch.has_pending_trigger_events(beside) THEN
        RAISE EXCEPTION 'cannot ALTER TABLE "%" because it has pending trigger events', (SELECT c.relname FROM pg_class c WHERE c.oid = tbl) USING ERRCODE = '55006';
    END IF;
    EXECUTE format('ALTER TABLE %s OWNER TO %s', beside, (SELECT c.relowner::regrole FROM pg_class c WHERE c.oid = tbl));
    EXECUTE format('GRANT ALL ON TABLE %s TO %s', beside, (SELECT n.nspowner::regrole FROM pg_namespace n WHERE n.nspname = 'rowbranch'));
END
$$;

CREATE FUNCTION rowbranch.has_another_owner(beside regclass, tbl regclass) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_has_another_owner';

CREATE FUNCTION rowbranch.disable(tbl regclass) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_disable';

CREATE FUNCTION rowbranch.disable_and_follow(tbl regclass, shown text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    storage rowbranch.enabled;
BEGIN
    PERFORM rowbranch.disable_body(tbl, shown);
    FOR storage IN SELECT e.* FROM rowbranch.enabled e
                    WHERE EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype = 'f' AND c.conrelid = tbl AND c.confrelid = e.relid) LOOP
        CONTINUE WHEN NOT rowbranch.hold_if_free(storage.relid, storage.layer);
        CONTINUE WHEN NOT rowbranch.is_out_of_step(storage);
        PERFORM rowbranch.follow_triggers(storage, false);
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.disable_body(tbl regclass, shown text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    storage rowbranch.enabled;
    is_enabled boolean;
    left_behind regclass[];
    is_locked boolean := false;
BEGIN
    LOOP
        SELECT * INTO storage FROM rowbranch.enabled WHERE relid = tbl;
        is_enabled := FOUND;
        left_behind := ARRAY(SELECT c.oid::regclass FROM pg_class c
                              WHERE c.relnamespace = 'rowbranch_storage'::regnamespace AND c.relname IN ('hist_' || tbl::oid, 'layer_' || tbl::oid, 'lhist_' || tbl::oid)
                                AND EXISTS (SELECT 1 FROM rowbranch.kept_beside kept WHERE kept.relid = tbl));
        IF NOT is_enabled AND cardinality(left_behind) = 0 THEN
            RAISE EXCEPTION 'table % is not enabled for branching', shown USING ERRCODE = 'RB400';
        END IF;
        IF EXISTS (SELECT 1 FROM rowbranch.branch_list) THEN
            RAISE EXCEPTION 'table % cannot be disabled while a % exists', shown,
                CASE WHEN EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE NOT b.is_tag) THEN 'branch' ELSE 'tag' END USING ERRCODE = 'RB400',
                    HINT = coalesce(nullif(concat_ws(' ', 'Merge what is to be kept, and drop these branches in this order with rowbranch.drop_branch(): ' || rowbranch.names_to_drop(false) || '.',
                                                     'Drop these tags with rowbranch.drop_tag(): ' || rowbranch.names_to_drop(true) || '.'), ''),
                                    'A role that may call rowbranch.branches() and rowbranch.tags() can list and drop them.');
        END IF;
        EXIT WHEN is_locked;
        EXECUTE format('LOCK TABLE %s IN ACCESS EXCLUSIVE MODE', tbl);
        LOCK TABLE rowbranch.branch_list IN SHARE MODE;
        is_locked := true;
    END LOOP;
    IF is_enabled THEN
        PERFORM rowbranch.drop_beside(storage.layer, storage.history, storage.layer_history);
    ELSE
        EXECUTE format('DROP TABLE %s', array_to_string(left_behind, ', '));
    END IF;
    DELETE FROM rowbranch.kept_beside kept WHERE kept.relid = tbl;
END
$$;

CREATE FUNCTION rowbranch.names_to_drop(of_tags boolean) RETURNS text
LANGUAGE plpgsql STABLE AS $$
BEGIN
    IF NOT has_function_privilege(CASE current_setting('role') WHEN 'none' THEN session_user ELSE current_setting('role')::name END, CASE WHEN of_tags THEN 'rowbranch.tags()' ELSE 'rowbranch.branches()' END, 'EXECUTE') THEN
        RETURN NULL;
    END IF;
    RETURN (SELECT string_agg(format('"%s"', n.name), ', ' ORDER BY n.place) FILTER (WHERE n.place <= 10) || CASE WHEN count(*) > 10 THEN format(' and %s more', count(*) - 10) ELSE '' END
              FROM (SELECT b.name, row_number() OVER (ORDER BY cardinality(b.layers_under) DESC, b.name) AS place FROM rowbranch.branch_list b WHERE b.is_tag = of_tags) n);
END
$$;

CREATE FUNCTION rowbranch.has_column_made_from_tableoid(tbl regclass) RETURNS boolean
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_has_column_made_from_tableoid';

CREATE FUNCTION rowbranch.copy_check(held_by oid, layer regclass) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_copy_check';

CREATE FUNCTION rowbranch.check_is_copied(held_by oid, layer_check oid) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_check_is_copied';

CREATE FUNCTION rowbranch.generation_expression_is_copied(tbl regclass, table_attnum integer, beside regclass, fixed integer) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_generation_expression_is_copied';

CREATE FUNCTION rowbranch.is_cast_on_assignment(from_type oid, to_type oid) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_cast_on_assignment';

CREATE FUNCTION rowbranch.columns_out_of_step(tbl regclass, beside regclass, fixed integer)
RETURNS TABLE (attnum integer, table_name name, beside_name name, kind text)
LANGUAGE sql STABLE AS $$
    SELECT t.attnum::integer, t.attname, s.attname,
           CASE WHEN s.attnum IS NULL AND NOT t.attisdropped AND t.attname NOT LIKE 'rb\_%' THEN 'added'
                WHEN t.attisdropped AND NOT s.attisdropped THEN 'dropped'
                WHEN t.attname NOT LIKE 'rb\_%'
                     AND (t.atttypid, t.atttypmod, t.attcollation, t.attgenerated) = (s.atttypid, s.atttypmod, s.attcollation, s.attgenerated)
                     AND table_expression.is_that_of_beside THEN 'renamed'
                WHEN t.attname = s.attname AND t.attgenerated = 'v' AND s.attgenerated = 'v'
                     AND (t.atttypid, t.atttypmod, t.attcollation) = (s.atttypid, s.atttypmod, s.attcollation) THEN 'expression'
                WHEN t.attname = s.attname AND rowbranch.is_cast_on_assignment(s.atttypid, t.atttypid)
                     AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = t.attrelid AND i.indisprimary AND t.attnum = ANY (i.indkey::smallint[])) THEN 'retyped'
                ELSE 'other' END
      FROM pg_attribute t
      LEFT JOIN pg_attribute s ON s.attrelid = beside AND s.attnum = t.attnum + fixed
     CROSS JOIN LATERAL (
           SELECT t.attgenerated = ''
                  OR coalesce(rowbranch.generation_expression_is_copied(tbl, t.attnum, beside, fixed), false)
                  AS is_that_of_beside) table_expression
     WHERE t.attrelid = tbl AND t.attnum > 0
       AND (s.attnum IS NULL
            OR t.attisdropped <> s.attisdropped
            OR NOT t.attisdropped
               AND ((t.attname, t.atttypid, t.atttypmod, t.attcollation, t.attgenerated) <> (s.attname, s.atttypid, s.atttypmod, s.attcollation, s.attgenerated)
                    OR NOT table_expression.is_that_of_beside))
$$;

CREATE FUNCTION rowbranch.keys_out_of_step(tables rowbranch.enabled[]) RETURNS TABLE (relid regclass)
LANGUAGE sql STABLE AS $$
    SELECT e.relid
      FROM unnest(tables) e
      LEFT JOIN pg_index of_the_table ON of_the_table.indrelid = e.relid AND of_the_table.indisprimary AND of_the_table.indimmediate
      LEFT JOIN (pg_index of_the_history JOIN pg_class key_index ON key_index.oid = of_the_history.indexrelid)
             ON of_the_history.indrelid = e.history AND key_index.relname = 'hist_' || e.relid::oid || '_key'
     WHERE NOT coalesce(
           (SELECT string_agg((k.attnum + 5)::text, ' ' ORDER BY k.position) || CASE WHEN count(*) < of_the_history.indnkeyatts THEN ' 4' ELSE '' END
              FROM unnest(of_the_table.indkey) WITH ORDINALITY AS k(attnum, position)
             WHERE k.position <= of_the_table.indnkeyatts)
           =
           of_the_history.indkey::text,
           false)
$$;

CREATE FUNCTION rowbranch.copy_missing_value(tbl regclass, table_attnum integer, beside regclass, beside_attnum integer) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_copy_missing_value';

CREATE FUNCTION rowbranch.copy_generation_expression(tbl regclass, table_attnum integer, beside regclass, fixed integer) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_copy_generation_expression';

CREATE FUNCTION rowbranch.copy_index(of_the_table regclass, beside regclass, named name, unique_among_live_rows boolean, excludes_by name, for_writes boolean DEFAULT false) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_copy_index';

CREATE FUNCTION rowbranch.method_that_excludes(operators oid[], classes oidvector, access_method oid) RETURNS name
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_method_that_excludes';

CREATE FUNCTION rowbranch.is_kept_by_known_code(held_by regclass) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_kept_by_known_code';

CREATE FUNCTION rowbranch.drop_copy(tbl regclass, copy regclass) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_drop_copy';

CREATE FUNCTION rowbranch.hold_to_follow(layer regclass) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_hold_to_follow';

CREATE FUNCTION rowbranch.hold_if_free(tbl regclass, layer regclass) RETURNS boolean
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_hold_if_free';

CREATE FUNCTION rowbranch.table_is_held(tbl regclass) RETURNS boolean
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_table_is_held';

CREATE FUNCTION rowbranch.is_an_index_made_now(index regclass) RETURNS boolean
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_an_index_made_now';

CREATE FUNCTION rowbranch.columns_of_a_copy(held_by pg_index, typed regclass, fixed integer) RETURNS bigint
LANGUAGE sql STABLE AS $$
    SELECT held_by.indnatts + CASE WHEN held_by.indnullsnotdistinct AND NOT held_by.indimmediate
                                   THEN (SELECT count(*) FROM pg_attribute a JOIN pg_type t ON t.oid = a.atttypid
                                          WHERE a.attrelid = typed AND a.attnum - fixed = ANY ((held_by.indkey::smallint[])[0:held_by.indnkeyatts - 1]) AND t.typarray = 0)
                                   ELSE 0 END
$$;

CREATE FUNCTION rowbranch.name_of_a_copy(relation_beside name, copied text) RETURNS name
LANGUAGE sql STABLE AS $$
    SELECT (relation_beside || '_copy_' || substr(encode(sha256(convert_to(copied, 'UTF8')), 'hex'), 1, 32))::name
$$;

CREATE FUNCTION rowbranch.is_held_though_not_valid(not_valid pg_index, layer regclass) RETURNS boolean
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    held_as text := rowbranch.copy_that_holds(not_valid.indexrelid);
BEGIN
    RETURN not_valid.indisready
           AND EXISTS (SELECT 1 FROM pg_index i JOIN pg_class copy ON copy.oid = i.indexrelid WHERE i.indrelid = layer AND i.indisvalid AND copy.relname = held_as)
           AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = not_valid.indrelid AND i.indisvalid AND rowbranch.copy_that_holds(i.indexrelid) = held_as);
END
$$;

CREATE FUNCTION rowbranch.copies_wanted(tbl regclass, history regclass, layer regclass, layer_history regclass)
RETURNS TABLE (indexrelid oid, beside oid, named name, unique_among_live_rows boolean, excludes_by name, for_writes boolean)
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
    SELECT i.indexrelid, relation_beside.oid,
           rowbranch.name_of_a_copy(relation_beside.relname,
               concat_ws('/', i.indkey, i.indclass, i.indcollation, i.indoption, CASE WHEN NOT (held.on_a_branch AND relation_beside.oid = layer) THEN c.reloptions END, i.indexprs::text,
                         CASE WHEN held.on_a_branch AND relation_beside.oid = layer
                              THEN concat_ws('/', coalesce(held.excludes_by, 'unique'), i.indnullsnotdistinct, i.indpred::text, held.operators) END,
                         CASE WHEN held.on_a_branch AND relation_beside.oid = layer AND NOT i.indimmediate THEN 'deferrable' END,
                         CASE WHEN copied.for_writes THEN concat('for writes ', i.indpred::text) END)),
           held.on_a_branch AND relation_beside.oid = layer,
           CASE WHEN held.on_a_branch AND relation_beside.oid = layer THEN held.excludes_by END,
           copied.for_writes
      FROM pg_index i
      JOIN pg_class c ON c.oid = i.indexrelid
      JOIN pg_class relation_beside ON relation_beside.oid IN (history, layer, layer_history)
      LEFT JOIN LATERAL (SELECT rowbranch.method_that_excludes(k.conexclop, i.indclass, c.relam), k.conexclop::text
                           FROM pg_constraint k WHERE k.conrelid = tbl AND k.conindid = i.indexrelid
                                                          AND (k.contype = 'x' OR k.conexclop IS NOT NULL AND NOT k.condeferrable)) AS excluding(excludes_by, operators) ON i.indisexclusion
     CROSS JOIN LATERAL (SELECT (i.indisunique AND NOT i.indisexclusion OR excluding.excludes_by IS NOT NULL)
                                AND rowbranch.columns_of_a_copy(i, tbl, 0) < current_setting('max_index_keys')::integer
                                AND concat(i.indexprs::text, i.indpred::text) !~ ':varattno 0 ',
                                CASE WHEN i.indimmediate OR i.indisexclusion THEN excluding.excludes_by ELSE 'btree' END, excluding.operators) AS held(on_a_branch, excludes_by, operators)
     CROSS JOIN (VALUES (false), (true)) AS copied(for_writes)
     WHERE i.indrelid = tbl AND (NOT i.indisprimary OR i.indisexclusion) AND (i.indisvalid OR rowbranch.is_held_though_not_valid(i, layer))
       AND CASE WHEN copied.for_writes THEN held.on_a_branch AND relation_beside.oid <> layer AND (i.indexprs IS NOT NULL OR i.indpred IS NOT NULL)
                ELSE (i.indexprs IS NULL OR (held.on_a_branch AND relation_beside.oid = layer)) AND (i.indpred IS NULL OR held.on_a_branch) END
       AND rowbranch.is_kept_by_known_code(i.indexrelid)
$$;

CREATE FUNCTION rowbranch.keys_over_periods_not_held(tables regclass[]) RETURNS TABLE (relid regclass, named name)
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
    SELECT i.indrelid::regclass, c.relname
      FROM pg_index i
      JOIN pg_class c ON c.oid = i.indexrelid
     WHERE i.indrelid = ANY (tables) AND i.indisunique AND i.indisexclusion AND i.indimmediate
       AND CASE WHEN NOT EXISTS (SELECT 1 FROM rowbranch.copies_wanted(i.indrelid, i.indrelid, i.indrelid, i.indrelid) AS w WHERE w.indexrelid = i.indexrelid AND w.unique_among_live_rows)
                THEN pg_relation_filenode(i.indexrelid) IS NOT NULL END
     ORDER BY i.indexrelid LIMIT 1
$$;

CREATE FUNCTION rowbranch.copies_out_of_step(tbl regclass, history regclass, layer regclass, layer_history regclass)
RETURNS TABLE (to_copy regclass, beside regclass, named name, to_drop regclass, unique_among_live_rows boolean, excludes_by name, for_writes boolean)
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
    WITH wanted AS (
        SELECT * FROM rowbranch.copies_wanted(tbl, history, layer, layer_history)
    ), made AS (
        SELECT copy.oid, copy.relname, i.indrelid AS beside, i.indisvalid
          FROM pg_index i
          JOIN pg_class copy ON copy.oid = i.indexrelid
          JOIN pg_class relation_beside ON relation_beside.oid = i.indrelid
         WHERE i.indrelid IN (history, layer, layer_history) AND starts_with(copy.relname, relation_beside.relname || '_copy_')
    )
    SELECT NULL::regclass, made.beside::regclass, NULL::name, made.oid::regclass, NULL::boolean, NULL::name, NULL::boolean
      FROM made
     WHERE NOT EXISTS (SELECT 1 FROM wanted JOIN made AS copy ON copy.relname = wanted.named AND copy.indisvalid WHERE made.relname IN (wanted.named, wanted.named || '_rest'))
    UNION ALL
    SELECT wanted.indexrelid::regclass, wanted.beside::regclass, wanted.named, NULL::regclass, wanted.unique_among_live_rows, wanted.excludes_by, wanted.for_writes
      FROM wanted
     WHERE NOT EXISTS (SELECT 1 FROM made WHERE made.relname = wanted.named AND made.indisvalid)
     ORDER BY 4 NULLS LAST, 5 DESC, 1
$$;

CREATE FUNCTION rowbranch.alter_as_the_owner(beside regclass, change text) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_alter_as_the_owner';

CREATE FUNCTION rowbranch.rename_the_key_of_rows_written_back(storage rowbranch.enabled) RETURNS void
LANGUAGE sql VOLATILE AS $$
    UPDATE rowbranch.decisions d
       SET pk = (SELECT jsonb_object_agg(coalesce(renamed.to_name, k.key), k.value) FROM jsonb_each(d.pk) k LEFT JOIN unnest(renamed.from_names, renamed.to_names) AS renamed(from_name, to_name) ON renamed.from_name = k.key)
      FROM (SELECT array_agg(o.beside_name::text), array_agg(o.table_name::text) FROM rowbranch.columns_out_of_step(storage.relid, storage.history, 5) o WHERE o.kind = 'renamed') AS renamed(from_names, to_names)
     WHERE d.tbl = storage.relid AND (d.is_written_back OR d.is_refused) AND d.pk ?| renamed.from_names
$$;

CREATE FUNCTION rowbranch.follow_columns(storage rowbranch.enabled) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    beside record;
    change record;
    made_again name[];
BEGIN
    PERFORM rowbranch.rename_the_key_of_rows_written_back(storage);
    FOR beside IN SELECT * FROM (VALUES (storage.history, 5), (storage.layer, 2), (storage.layer_history, 7)) AS relation_beside(relid, fixed) LOOP
        FOR change IN SELECT string_agg(format('DROP COLUMN %I', o.beside_name), ', ' ORDER BY a.attgenerated = '') AS drops
                        FROM rowbranch.columns_out_of_step(storage.relid, beside.relid, beside.fixed) o
                        JOIN pg_attribute a ON a.attrelid = beside.relid AND a.attnum = o.attnum + beside.fixed
                       WHERE o.kind = 'dropped' HAVING count(*) > 0 LOOP
            PERFORM rowbranch.alter_as_the_owner(beside.relid, change.drops);
        END LOOP;
        FOR change IN SELECT * FROM rowbranch.columns_out_of_step(storage.relid, beside.relid, beside.fixed) o WHERE o.kind = 'renamed' LOOP
            EXECUTE format('ALTER TABLE %s RENAME COLUMN %I TO %I', beside.relid, change.beside_name, 'rb_moving_' || change.attnum);
        END LOOP;
        FOR change IN SELECT * FROM rowbranch.columns_out_of_step(storage.relid, beside.relid, beside.fixed) o WHERE o.kind = 'renamed' LOOP
            EXECUTE format('ALTER TABLE %s RENAME COLUMN %I TO %I', beside.relid, change.beside_name, change.table_name);
        END LOOP;
        FOR change IN SELECT o.*, base.type_name, a.attcollation, a.attgenerated
                        FROM rowbranch.columns_out_of_step(storage.relid, beside.relid, beside.fixed) o
                        JOIN pg_attribute a ON a.attrelid = storage.relid AND a.attnum = o.attnum
                        LEFT JOIN LATERAL (
                             WITH RECURSIVE below(type_oid, modifier) AS (
                                  SELECT a.atttypid, a.atttypmod
                                  UNION ALL
                                  SELECT d.typbasetype, d.typtypmod FROM below JOIN pg_type d ON d.oid = below.type_oid AND d.typtype = 'd')
                             SELECT format_type(below.type_oid, below.modifier) FROM below JOIN pg_type b ON b.oid = below.type_oid AND b.typtype <> 'd') AS base(type_name) ON true
                       WHERE o.beside_name IS NULL
                       ORDER BY o.attnum LOOP
            EXIT WHEN change.kind <> 'added';
            PERFORM rowbranch.alter_as_the_owner(beside.relid, format('ADD COLUMN %I %s%s%s', change.table_name, change.type_name,
                                                                        CASE WHEN change.attcollation <> 0 THEN ' COLLATE ' || change.attcollation::regcollation ELSE '' END,
                                                                        CASE WHEN change.attgenerated = 'v' THEN format(' GENERATED ALWAYS AS (NULL::%s) VIRTUAL', change.type_name) END));
            PERFORM rowbranch.copy_missing_value(storage.relid, change.attnum, beside.relid, change.attnum + beside.fixed);
        END LOOP;
        made_again := ARRAY(SELECT copy.relname
                              FROM pg_constraint k JOIN pg_index i ON i.indexrelid = k.conindid JOIN pg_class copy ON copy.oid = i.indexrelid
                             WHERE k.conrelid = beside.relid AND k.contype = 'x'
                               AND EXISTS (SELECT 1 FROM rowbranch.columns_out_of_step(storage.relid, beside.relid, beside.fixed) o
                                             JOIN pg_attribute a ON a.attrelid = storage.relid AND a.attnum = o.attnum
                                             JOIN pg_attribute s ON s.attrelid = beside.relid AND s.attnum = o.attnum + beside.fixed
                                            WHERE o.kind = 'retyped' AND s.attnum = ANY (i.indkey::smallint[])
                                              AND (SELECT typtype = 'e' FROM pg_type WHERE oid = s.atttypid) AND (SELECT typtype = 'd' FROM pg_type WHERE oid = a.atttypid)));
        PERFORM rowbranch.drop_copy(storage.relid, beside_it.oid) FROM unnest(made_again) AS named JOIN pg_class beside_it ON beside_it.relname IN (named, named || '_rest') AND beside_it.relnamespace = 'rowbranch_storage'::regnamespace;
        FOR change IN SELECT o.*, a.atttypid, a.atttypmod, a.attcollation
                        FROM rowbranch.columns_out_of_step(storage.relid, beside.relid, beside.fixed) o
                        JOIN pg_attribute a ON a.attrelid = storage.relid AND a.attnum = o.attnum
                       WHERE o.kind = 'retyped' LOOP
            BEGIN
                PERFORM rowbranch.alter_as_the_owner(beside.relid, format('ALTER COLUMN %I TYPE %s%s', change.table_name, format_type(change.atttypid, change.atttypmod),
                                                                            CASE WHEN change.attcollation <> 0 THEN ' COLLATE ' || change.attcollation::regcollation ELSE '' END));
            EXCEPTION WHEN SQLSTATE 'RB001' THEN
                NULL;
            END;
        END LOOP;
        IF made_again <> '{}' THEN
            PERFORM rowbranch.copy_index(c.to_copy, c.beside, c.named, c.unique_among_live_rows, c.excludes_by, c.for_writes)
               FROM rowbranch.copies_out_of_step(storage.relid, storage.history, storage.layer, storage.layer_history) AS c WHERE c.named = ANY (made_again);
        END IF;
        FOR change IN SELECT * FROM rowbranch.columns_out_of_step(storage.relid, beside.relid, beside.fixed) o WHERE o.kind = 'expression' LOOP
            PERFORM rowbranch.alter_as_the_owner(beside.relid, format('ALTER COLUMN %I DROP NOT NULL', change.table_name));
            PERFORM rowbranch.copy_generation_expression(storage.relid, change.attnum, beside.relid, beside.fixed);
        END LOOP;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.follow_columns_of(tbl regclass) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    PERFORM rowbranch.follow_columns(e) FROM rowbranch.enabled e WHERE e.relid = tbl;
END
$$;

CREATE FUNCTION rowbranch.follow_not_null(storage rowbranch.enabled, filled_in_every_row name[] DEFAULT '{}') RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    change record;
BEGIN
    FOR change IN SELECT * FROM rowbranch.not_null_out_of_step(storage.relid, storage.layer) LOOP
        IF NOT change.table_holds THEN
            PERFORM rowbranch.alter_as_the_owner(storage.layer, format('ALTER COLUMN %I DROP NOT NULL', change.layer_name));
            CONTINUE;
        END IF;
        IF change.layer_name <> ALL (filled_in_every_row) THEN
            PERFORM rowbranch.refuse_null_at_a_pin(storage.relid, change.layer_name);
        END IF;
        CONTINUE WHEN EXISTS (SELECT 1 FROM pg_attribute l WHERE l.attrelid = storage.layer AND l.attname = change.layer_name AND l.attgenerated = 'v');
        BEGIN
            PERFORM rowbranch.alter_as_the_owner(storage.layer, format('ALTER COLUMN %I SET NOT NULL', change.layer_name));
        EXCEPTION WHEN not_null_violation THEN NULL;
        END;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.not_null_out_of_step(tbl regclass, layer regclass) RETURNS TABLE (layer_name name, table_holds boolean)
LANGUAGE sql STABLE AS $$
    SELECT l.attname, t.attnotnull AND unproven.conrelid IS NULL
      FROM pg_attribute t
      JOIN pg_attribute l ON l.attrelid = layer AND l.attnum = t.attnum + 2
      LEFT JOIN pg_constraint unproven ON unproven.conrelid = tbl AND unproven.contype = 'n'
                                      AND unproven.conkey = ARRAY[t.attnum]
                                      AND NOT unproven.convalidated
     WHERE t.attrelid = tbl AND t.attnum > 0 AND (t.attnotnull AND unproven.conrelid IS NULL) <> l.attnotnull
       AND NOT EXISTS (SELECT 1 FROM pg_constraint c
                        WHERE c.conrelid = layer AND c.contype = 'c' AND c.conname = format('!rb_not_null_%s', lpad(t.attnum::text, 5, '0')))
     ORDER BY t.attnum
$$;

CREATE FUNCTION rowbranch.is_given_values_by_the_statement(column_name name) RETURNS boolean
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_given_values_by_the_statement';

CREATE FUNCTION rowbranch.refuse_null_at_a_pin(tbl regclass, column_name name) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    branch rowbranch.branch_list;
    layer constant regclass := (SELECT e.layer FROM rowbranch.enabled e WHERE e.relid = tbl);
    is_null_at_the_pin boolean;
    is_null_in_its_rows boolean;
    told text;
BEGIN
    IF current_setting('transaction_isolation') NOT IN ('read committed', 'read uncommitted') THEN
        RAISE EXCEPTION 'table %, enabled for branching, cannot have a column set NOT NULL in a transaction above READ COMMITTED', tbl USING ERRCODE = '0A000';
    END IF;
    LOCK TABLE rowbranch.branch_list IN SHARE MODE;
    FOR branch IN SELECT * FROM rowbranch.branch_list b WHERE tbl = ANY (b.tables_at_the_tag) IS NOT false ORDER BY cardinality(b.layers_under), b.name LOOP
        SELECT found.at_the_pin, found.in_its_rows INTO is_null_at_the_pin, is_null_in_its_rows
          FROM rowbranch.rows_as((SELECT c.relowner FROM pg_class c WHERE c.oid = tbl),
                                 format('SELECT EXISTS (SELECT 1 FROM (SELECT * FROM (%s) rb_read_at_the_pin OFFSET 0) at_the_pin WHERE at_the_pin.%I IS NOT DISTINCT FROM NULL)'
                                        ', EXISTS (SELECT 1 FROM (SELECT * FROM %s l WHERE l.rb_layer = %L AND NOT l.rb_dead OFFSET 0) of_the_branch WHERE of_the_branch.%2$I IS NOT DISTINCT FROM NULL)',
                                        rowbranch.read_sql(tbl, branch.pin, NULL, true, branch.layers_under, branch.pins_under, 'apart'), column_name, layer, branch.layer),
                                 'pg_catalog, pg_temp', true) AS found(at_the_pin boolean, in_its_rows boolean);
        IF is_null_at_the_pin OR is_null_in_its_rows THEN
            told := format('column "%s" of table %s is null in a row that %s', column_name, tbl,
                           CASE WHEN branch.is_tag THEN format('tag "%s" shows', branch.name) ELSE format('branch "%s" reads or changed', branch.name) END);
            IF NOT branch.is_tag AND rowbranch.is_given_values_by_the_statement(column_name) THEN
                RAISE EXCEPTION '%', told USING ERRCODE = '23502';
            END IF;
            RAISE EXCEPTION '%', told
                USING ERRCODE = '23502',
                      HINT = CASE WHEN branch.is_tag THEN format('Drop the tag with rowbranch.drop_tag(%L).', branch.name)
                                  WHEN NOT is_null_at_the_pin THEN format('In a session on "%s", change the rows where the column is NULL.', branch.name)
                                  WHEN is_null_in_its_rows THEN format('In a session on "%s", call rowbranch.merge_from(%L), and then change the rows where the column is still NULL.', branch.name, branch.source)
                                  ELSE format('In a session on "%s", call rowbranch.merge_from(%L): the NULL is in a row that the branch started from.', branch.name, branch.source) END;
        END IF;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.checks_out_of_step(tables rowbranch.enabled[], with_not_null boolean DEFAULT true) RETURNS TABLE (relid regclass, to_drop name, to_copy oid)
LANGUAGE sql STABLE AS $$
    WITH held AS (
        SELECT e.relid, c.oid, c.conname, c.convalidated
          FROM unnest(tables) e
          JOIN pg_constraint c ON c.conrelid = e.relid
         WHERE c.contype = 'c' AND c.conenforced AND 0 < ALL (coalesce(c.conkey, '{}'))
         UNION ALL
        SELECT e.relid, c.oid, format('!rb_not_null_%s', lpad(c.conkey[1]::text, 5, '0'))::name, c.convalidated
          FROM unnest(tables) e
          JOIN pg_constraint c ON c.conrelid = e.relid AND c.contype = 'n'
          JOIN pg_attribute l ON l.attrelid = e.layer AND l.attnum = c.conkey[1] + 2 AND NOT l.attnotnull
         WHERE with_not_null AND (l.attgenerated = '' OR rowbranch.generation_expression_is_copied(e.relid, c.conkey[1], e.layer, 2))
    ), made AS (
        SELECT e.relid, c.oid, c.conname, c.convalidated FROM unnest(tables) e JOIN pg_constraint c ON c.conrelid = e.layer WHERE c.contype = 'c'
    )
    SELECT coalesce(held.relid, made.relid), made.conname, held.oid
      FROM held
      FULL JOIN made ON made.relid = held.relid AND made.conname = held.conname AND made.convalidated = held.convalidated AND rowbranch.check_is_copied(held.oid, made.oid)
     WHERE held.oid IS NULL OR made.oid IS NULL
     ORDER BY held.conname
$$;

CREATE FUNCTION rowbranch.drop_checks_out_of_step(storage rowbranch.enabled) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    drops text := (SELECT string_agg(format('DROP CONSTRAINT %I', o.to_drop), ', ') FROM rowbranch.checks_out_of_step(ARRAY[storage]) o WHERE o.to_drop IS NOT NULL);
BEGIN
    IF drops IS NOT NULL THEN
        PERFORM rowbranch.alter_as_the_owner(storage.layer, drops);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.follow_checks(storage rowbranch.enabled) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    gained oid;
BEGIN
    PERFORM rowbranch.drop_checks_out_of_step(storage);
    FOREACH gained IN ARRAY ARRAY(SELECT o.to_copy FROM rowbranch.checks_out_of_step(ARRAY[storage]) o) LOOP
        PERFORM rowbranch.refuse_rows_that_break_a_check(storage, gained) FROM pg_constraint c WHERE c.oid = gained AND c.contype = 'c' AND c.convalidated;
        PERFORM rowbranch.copy_check(gained, storage.layer);
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.refuse_rows_that_break_a_check(storage rowbranch.enabled, held_by oid) RETURNS void
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET row_security = off SET search_path = pg_catalog, pg_temp SET enable_indexscan = on AS $$
DECLARE
    branch rowbranch.branch_list;
    near_main integer[];
    layer_compared integer;
    keys_not_yet_asked text;
    held record;
    is_broken boolean;
BEGIN
    LOCK TABLE rowbranch.branch_list IN SHARE MODE;
    IF pg_relation_size(storage.layer) = 0 AND pg_relation_size(storage.history) = 0 THEN
        RETURN;
    END IF;
    IF current_setting('transaction_isolation') NOT IN ('read committed', 'read uncommitted') THEN
        RAISE EXCEPTION 'table %, enabled for branching, cannot have a CHECK constraint added or validated in a transaction above READ COMMITTED', storage.relid
            USING ERRCODE = '0A000';
    END IF;
    SELECT c.conname, t.relname, n.nspname, t.relowner, pg_get_expr(c.conbin, c.conrelid) AS expression
      INTO held
      FROM pg_constraint c
      JOIN pg_class t ON t.oid = c.conrelid
      JOIN pg_namespace n ON n.oid = t.relnamespace
     WHERE c.oid = held_by;
    IF (SELECT NOT i.indcheckxmin AND NOT i.indisexclusion FROM pg_index i WHERE i.indrelid = storage.relid AND i.indisprimary) THEN
        SELECT array_agg(near.layer), min(near.compared) INTO near_main, layer_compared FROM rowbranch.branches_near_main(storage, true) AS near;
        SELECT format('SELECT %1$s FROM %2$s h WHERE %3$s UNION ALL SELECT %1$s FROM %4$s l WHERE l.rb_layer = %5$s',
                      rowbranch.key_list(storage.relid, '%I', ', '), storage.history, rowbranch.after_pin_sql('h', 'died', b.pin), storage.layer, b.layer)
          INTO keys_not_yet_asked
          FROM rowbranch.branch_list b
         WHERE b.layer = layer_compared;
    END IF;
    FOR branch IN SELECT * FROM rowbranch.branch_list b WHERE NOT b.is_tag ORDER BY b.name LOOP
        SELECT found.is_broken INTO is_broken
          FROM rowbranch.rows_as(held.relowner,
                                 format('SELECT EXISTS (SELECT 1 FROM (SELECT * FROM (%s) AS rb_all OFFSET 0) AS rb_read WHERE (%s) IS FALSE)',
                                        CASE WHEN branch.layer = ANY (near_main)
                                             THEN format('%s UNION ALL SELECT rb_same.* FROM (%s) AS rb_key CROSS JOIN LATERAL (SELECT * FROM (%s) AS rb_main WHERE %s OFFSET 0) AS rb_same',
                                                         rowbranch.read_sql(storage.relid, branch.pin, branch.layer, true, branch.layers_under, branch.pins_under, 'apart'), keys_not_yet_asked,
                                                         rowbranch.read_sql(storage.relid, branch.pin, branch.layer, true, branch.layers_under, branch.pins_under, 'in_main'),
                                                         rowbranch.key_list(storage.relid, 'rowbranch.same_key(rb_key.%1$I, rb_main.%1$I)', ' AND '))
                                             ELSE rowbranch.read_sql(storage.relid, branch.pin, branch.layer, true, branch.layers_under, branch.pins_under) END, held.expression),
                                 'pg_catalog, pg_temp', true) AS found(is_broken boolean);
        IF is_broken THEN
            RAISE EXCEPTION 'check constraint "%" of relation "%" is violated by some row', held.conname, held.relname
                USING ERRCODE = '23514', SCHEMA = held.nspname, TABLE = held.relname, CONSTRAINT = held.conname,
                      DETAIL = format('Branch "%s" reads such a row.', branch.name);
        END IF;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.is_fired(followed oid) RETURNS boolean
LANGUAGE c VOLATILE STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_fired';

CREATE FUNCTION rowbranch.is_fired_by_a_key_move(followed oid) RETURNS boolean
LANGUAGE c VOLATILE STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_fired_by_a_key_move';

CREATE FUNCTION rowbranch.fires_triggers() RETURNS boolean
LANGUAGE c VOLATILE AS 'MODULE_PATHNAME', 'rowbranch_fires_triggers';

CREATE FUNCTION rowbranch.relay_before() RETURNS trigger
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_relay_before';

CREATE FUNCTION rowbranch.relay_to_transition_tables() RETURNS trigger
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_relay_to_transition_tables';

CREATE FUNCTION rowbranch.relay_row() RETURNS trigger
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_relay_row';

CREATE FUNCTION rowbranch.relay_moved_key() RETURNS trigger
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_relay_moved_key';

CREATE FUNCTION rowbranch.add_layer_trigger(layer regclass, definition text, held_by oid) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_add_layer_trigger';

CREATE FUNCTION rowbranch.drop_layer_trigger(layer regclass, layer_trigger oid) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_drop_layer_trigger';

CREATE FUNCTION rowbranch.change_layer_trigger(layer regclass, layer_trigger oid, named name, is_deferred boolean, arguments bytea) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_change_layer_trigger';

CREATE FUNCTION rowbranch.keys_relayed() RETURNS TABLE (relid oid, held_by oid, is_asked_of_branches boolean)
LANGUAGE sql STABLE AS $$
    SELECT joined.relid, c.oid, c.convalidated AND (c.conrelid = joined.relid OR NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = c.conrelid OFFSET 0))
      FROM pg_constraint c
     CROSS JOIN LATERAL (VALUES (c.conrelid), (nullif(c.confrelid, c.conrelid))) AS joined(relid)
     WHERE c.contype = 'f' AND c.conparentid = 0 AND NOT c.conperiod
$$;

CREATE FUNCTION rowbranch.layer_triggers_wanted(tables rowbranch.enabled[])
RETURNS TABLE (relid regclass, relay text, followed oid, held_by oid, named name, is_deferred boolean, key_asked oid)
LANGUAGE sql STABLE AS $$
    WITH of_the_table AS (
           SELECT e.relid, t.*, k.held_by, CASE WHEN k.is_asked_of_branches THEN k.held_by ELSE 0 END AS key_asked,
                  t.tgtype & 1 <> 0 AS is_for_rows, t.tgtype & 2 <> 0 AS is_before
             FROM unnest(tables) e
             JOIN pg_trigger t ON t.tgrelid = e.relid
             LEFT JOIN rowbranch.keys_relayed() k ON k.relid = t.tgrelid AND k.held_by = t.tgconstraint
            WHERE k.held_by IS NOT NULL OR NOT t.tgisinternal
               OR (t.tgconstrindid <> 0 AND t.tgfoid = 'unique_key_recheck'::regproc
                   AND EXISTS (SELECT 1 FROM rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) w WHERE w.indexrelid = t.tgconstrindid AND w.unique_among_live_rows)))
    SELECT DISTINCT t.relid, 'relay_before', 0::oid, 0::oid, ('rb_relay_before_' || t.relid::oid)::name, false, 0::oid FROM of_the_table t WHERE t.is_for_rows AND t.is_before
    UNION ALL
    SELECT DISTINCT t.relid, 'relay_to_transition_tables', 0::oid, 0::oid, ('rb_relay_to_transition_tables_' || t.relid::oid)::name, false, 0::oid
      FROM of_the_table t WHERE num_nonnulls(t.tgoldtable, t.tgnewtable) > 0
    UNION ALL
    SELECT t.relid, 'relay_row', t.oid, CASE WHEN t.tgdeferrable THEN t.tgconstraint ELSE 0 END, t.tgname, t.tginitdeferred, t.key_asked
      FROM of_the_table t WHERE t.is_for_rows AND NOT t.is_before
    UNION ALL
    SELECT t.relid, 'relay_moved_key', t.oid, CASE WHEN t.tgdeferrable THEN t.tgconstraint ELSE 0 END, ('rb_moved_' || t.tgname)::name, t.tginitdeferred, t.key_asked
      FROM of_the_table t WHERE (t.held_by IS NOT NULL AND t.tgtype & 8 = 0 AND t.tgfoid <> '"RI_FKey_check_upd"'::regproc) OR t.tgfoid = 'unique_key_recheck'::regproc
$$;

CREATE FUNCTION rowbranch.layer_triggers_made(tables rowbranch.enabled[])
RETURNS TABLE (relid regclass, made oid, relay text, followed oid, held_by oid, named name, is_deferred boolean, key_asked oid)
LANGUAGE sql STABLE AS $$
    SELECT e.relid, t.oid, p.proname::text, argument.words[1]::oid, t.tgconstraint, t.tgname, t.tginitdeferred, argument.words[2]::oid
      FROM unnest(tables) e
      JOIN pg_trigger t ON t.tgrelid = e.layer
      JOIN pg_proc p ON p.oid = t.tgfoid
     CROSS JOIN LATERAL string_to_array(encode(substring(t.tgargs FOR CASE WHEN t.tgrelid = e.layer THEN octet_length(t.tgargs) - 1 END), 'escape'), ' ') AS argument(words)
     WHERE t.tgisinternal AND t.tgconstrindid = 0
$$;

CREATE FUNCTION rowbranch.layer_triggers_out_of_step(tables rowbranch.enabled[])
RETURNS TABLE (relid regclass, made oid, relay text, followed oid, held_by oid, named name, is_deferred boolean, key_asked oid)
LANGUAGE sql STABLE AS $$
    SELECT relid, m.made, w.relay, followed, held_by, w.named, w.is_deferred, w.key_asked
      FROM rowbranch.layer_triggers_wanted(tables) w
      FULL JOIN rowbranch.layer_triggers_made(tables) m USING (relid, relay, followed, held_by)
     WHERE (m.named, m.is_deferred, m.key_asked) IS DISTINCT FROM (w.named, w.is_deferred, w.key_asked)
$$;

CREATE FUNCTION rowbranch.layer_trigger_sql(layer regclass, relay text, followed oid, held_by oid, named name, is_deferred boolean, key_asked oid) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('CREATE %sTRIGGER %I %s INSERT OR UPDATE ON %s %s FOR EACH ROW WHEN (rowbranch.%s) EXECUTE FUNCTION rowbranch.%I(%L)', CASE WHEN held_by <> 0 THEN 'CONSTRAINT ' END,
                  named, CASE relay WHEN 'relay_before' THEN 'BEFORE' ELSE 'AFTER' END, layer,
                  CASE WHEN held_by <> 0 THEN 'DEFERRABLE INITIALLY ' || CASE WHEN is_deferred THEN 'DEFERRED' ELSE 'IMMEDIATE' END END,
                  CASE relay WHEN 'relay_row' THEN format('is_fired(%s)', followed)
                             WHEN 'relay_moved_key' THEN format('is_fired_by_a_key_move(%s)', followed)
                             ELSE 'fires_triggers()' END,
                  relay, followed || ' ' || key_asked)
$$;

CREATE FUNCTION rowbranch.keys_not_asked_yet(storage rowbranch.enabled) RETURNS TABLE (held_by oid)
LANGUAGE sql STABLE AS $$
    SELECT k.held_by
      FROM rowbranch.keys_relayed() k
     WHERE k.relid = storage.relid AND k.is_asked_of_branches AND NOT EXISTS (SELECT 1 FROM rowbranch.layer_triggers_made(ARRAY[storage]) m WHERE m.key_asked = k.held_by)
$$;

CREATE FUNCTION rowbranch.follow_triggers(storage rowbranch.enabled, may_add_a_key boolean) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    t record;
BEGIN
    PERFORM rowbranch.refuse_rows_that_break_a_key(k.held_by) FROM rowbranch.keys_not_asked_yet(storage) k WHERE may_add_a_key;
    PERFORM rowbranch.change_layer_trigger(storage.layer, o.made, ('rb_renamed_' || o.made)::name, o.is_deferred, convert_to(o.followed || ' ' || o.key_asked, 'UTF8') || '\x00')
       FROM rowbranch.layer_triggers_out_of_step(ARRAY[storage]) o
      WHERE o.relay IS NOT NULL AND o.made IS NOT NULL;
    FOR t IN SELECT * FROM rowbranch.layer_triggers_out_of_step(ARRAY[storage]) o ORDER BY o.relay IS NOT NULL, o.made IS NULL LOOP
        IF t.relay IS NULL THEN
            IF t.held_by <> 0 AND rowbranch.has_pending_trigger_events(storage.layer) THEN
                RAISE EXCEPTION 'cannot ALTER TABLE "%" because it has pending trigger events', (SELECT c.relname FROM pg_class c WHERE c.oid = storage.relid)
                    USING ERRCODE = '55006';
            END IF;
            PERFORM rowbranch.drop_layer_trigger(storage.layer, t.made);
        ELSIF t.made IS NOT NULL THEN
            PERFORM rowbranch.change_layer_trigger(storage.layer, t.made, t.named, t.is_deferred, convert_to(t.followed || ' ' || t.key_asked, 'UTF8') || '\x00');
        ELSE
            PERFORM rowbranch.add_layer_trigger(storage.layer, rowbranch.layer_trigger_sql(storage.layer, t.relay, t.followed, t.held_by, t.named, t.is_deferred, t.key_asked), t.held_by);
        END IF;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.refuse_rows_that_break_a_key(held_by oid, refused_at_an_old_snapshot text DEFAULT NULL) RETURNS void
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET row_security = off SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    branch rowbranch.branch_list;
    held pg_constraint;
    storage rowbranch.enabled;
    has_rows boolean := false;
    is_changed_on_no_branch boolean := true;
    referencing record;
    referenced record;
    shows_values boolean;
BEGIN
    LOCK TABLE rowbranch.branch_list IN SHARE MODE;
    SELECT * INTO held FROM pg_constraint c WHERE c.oid = held_by;
    FOR storage IN SELECT * FROM rowbranch.enabled e WHERE e.relid IN (held.conrelid, held.confrelid) ORDER BY e.relid LOOP
        PERFORM rowbranch.hold_to_follow(storage.layer);
        IF pg_relation_size(storage.layer) > 0 OR pg_relation_size(storage.history) > 0 THEN
            has_rows := true;
            is_changed_on_no_branch := is_changed_on_no_branch AND storage.relid <> held.conrelid;
        END IF;
    END LOOP;
    IF NOT has_rows THEN
        RETURN;
    END IF;
    IF current_setting('transaction_isolation') NOT IN ('read committed', 'read uncommitted') THEN
        RAISE EXCEPTION '% in a transaction above READ COMMITTED',
                        coalesce(refused_at_an_old_snapshot,
                                 format(CASE WHEN EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = held.conrelid) THEN 'table %s, enabled for branching, cannot have a foreign key added or validated'
                                             ELSE 'table %s, which references table %s, enabled for branching, cannot have a foreign key added or validated' END, held.conrelid::regclass, held.confrelid::regclass))
            USING ERRCODE = '0A000';
    END IF;
    SELECT c.relname, c.relowner INTO referencing FROM pg_class c WHERE c.oid = held.conrelid;
    SELECT c.relname INTO referenced FROM pg_class c WHERE c.oid = held.confrelid;
    shows_values := NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid IN (held.conrelid, held.confrelid) AND c.relrowsecurity AND (c.relforcerowsecurity OR c.relowner <> referencing.relowner));
    PERFORM rowbranch.refuse_broken_keys(rowbranch.find_broken_key(held, 'main', format('SELECT * FROM %s', held.conrelid::regclass), format('SELECT * FROM %s', held.confrelid::regclass), shows_values));
    FOR branch IN SELECT * FROM rowbranch.branch_list b WHERE NOT b.is_tag ORDER BY cardinality(b.layers_under), b.name LOOP
        PERFORM rowbranch.refuse_broken_keys(rowbranch.find_broken_key(
            held, branch.name, rowbranch.read_of_a_key_table_sql(held.conrelid, branch.pin, branch.layer, branch.layers_under, branch.pins_under),
            rowbranch.read_of_a_key_table_sql(held.confrelid, branch.pin, branch.layer, branch.layers_under, branch.pins_under), shows_values,
            way_on => format('In a session on "%s", call rowbranch.merge_from(%L) if the row of "%s" was inserted there since, or insert a row with that key%s.', branch.name, branch.source, referenced.relname,
                             CASE WHEN is_changed_on_no_branch THEN '' ELSE format(', or delete or change the rows of "%s" that reference it', referencing.relname) END)));
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.refuse_to_take_a_partition_off(piece oid, dropped oid) RETURNS void
LANGUAGE plpgsql SET constraint_exclusion = off SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    held_until_now oid := (WITH RECURSIVE above(key, held_by) AS (
                               SELECT c.oid, c.conparentid FROM pg_constraint c WHERE c.oid = dropped
                                UNION ALL
                               SELECT c.oid, c.conparentid FROM above a JOIN pg_constraint c ON c.oid = a.held_by)
                           SELECT a.key FROM above a WHERE a.held_by = 0);
    keys pg_constraint[] := ARRAY(SELECT c FROM pg_constraint c JOIN rowbranch.enabled e ON e.relid = c.conrelid
                                   WHERE c.contype = 'f' AND c.confrelid = piece AND (c.conparentid <> 0 OR c.oid = held_until_now) AND NOT c.conperiod);
    branch rowbranch.branch_list;
    held pg_constraint;
    storage rowbranch.enabled;
    rows_of_the_piece text;
BEGIN
    IF cardinality(keys) = 0 THEN
        RETURN;
    END IF;
    LOCK TABLE rowbranch.branch_list IN SHARE MODE;
    FOREACH held IN ARRAY keys LOOP
        SELECT * INTO storage FROM rowbranch.enabled e WHERE e.relid = held.conrelid;
        CONTINUE WHEN pg_relation_size(storage.layer) = 0 AND pg_relation_size(storage.history) = 0;
        IF current_setting('transaction_isolation') NOT IN ('read committed', 'read uncommitted') THEN
            RAISE EXCEPTION 'partition % cannot be detached in a transaction above READ COMMITTED, as table %, enabled for branching, references it', piece::regclass, held.conrelid::regclass
                USING ERRCODE = '0A000';
        END IF;
        rows_of_the_piece := (SELECT string_agg(format('SELECT %s FROM %s', k.columns, leaf.relid), ' UNION ALL ')
                                FROM pg_partition_tree(piece) leaf
                               CROSS JOIN (SELECT string_agg(quote_ident(a.attname), ', ') FROM pg_attribute a WHERE a.attrelid = piece AND a.attnum = ANY (held.confkey)) AS k(columns)
                               WHERE leaf.isleaf);
        CONTINUE WHEN rows_of_the_piece IS NULL;
        FOR branch IN SELECT * FROM rowbranch.branch_list b WHERE NOT b.is_tag ORDER BY b.name LOOP
            PERFORM rowbranch.refuse_broken_keys(rowbranch.find_broken_key(
                held, branch.name, rowbranch.read_of_a_key_table_sql(held.conrelid, branch.pin, branch.layer, branch.layers_under, branch.pins_under), rows_of_the_piece, takes_a_partition_off => true));
        END LOOP;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.valid_keys_of(piece oid) RETURNS oid[]
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
    SELECT ARRAY(SELECT c.oid FROM pg_constraint c WHERE c.contype = 'f' AND c.conrelid = piece AND c.convalidated)
$$;

CREATE FUNCTION rowbranch.refuse_rows_of_a_partition(piece oid, valid_before oid[], is_put_on boolean) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    PERFORM rowbranch.refuse_rows_that_break_a_key(c.oid, CASE WHEN is_put_on THEN format('table %s, which references table %s, enabled for branching, cannot be attached as a partition', piece::regclass, c.confrelid::regclass) END)
       FROM pg_constraint c
      WHERE c.contype = 'f' AND c.conrelid = piece AND c.convalidated AND NOT c.conperiod AND c.conparentid <> 0 AND c.oid <> ALL (valid_before)
        AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = c.confrelid);
END
$$;

CREATE FUNCTION rowbranch.read_of_a_key_table_sql(tbl regclass, pin bigint, layer_id integer, layers_under integer[], pins_under bigint[]) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = tbl)
                THEN rowbranch.read_sql(tbl, pin, layer_id, true, layers_under, pins_under)
                ELSE format('SELECT * FROM %s', tbl) END
$$;

CREATE FUNCTION rowbranch.same_key_values_sql(held pg_constraint, referencing text, referenced text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT string_agg(format('%s.%I%s OPERATOR(%I.%s) %s.%I%s%s', referenced, there.attname, CASE WHEN left_type.typtype = 'p' THEN '' ELSE format('::%s.%I', left_type.typnamespace::regnamespace, left_type.typname) END,
                             n.nspname, o.oprname, referencing, here.attname, CASE WHEN right_type.typtype = 'p' THEN '' ELSE format('::%s.%I', right_type.typnamespace::regnamespace, right_type.typname) END,
                             CASE WHEN there.attcollation <> 0 AND here.attcollation <> 0 THEN ' COLLATE ' || there.attcollation::regcollation ELSE '' END), ' AND ' ORDER BY k.position)
      FROM unnest(held.conkey, held.confkey, held.conpfeqop) WITH ORDINALITY AS k(here, there, equality, position)
      JOIN pg_attribute here ON here.attrelid = held.conrelid AND here.attnum = k.here
      JOIN pg_attribute there ON there.attrelid = held.confrelid AND there.attnum = k.there
      JOIN pg_operator o ON o.oid = k.equality
      JOIN pg_namespace n ON n.oid = o.oprnamespace
      JOIN pg_type left_type ON left_type.oid = o.oprleft
      JOIN pg_type right_type ON right_type.oid = o.oprright
$$;

CREATE TYPE rowbranch.broken_key AS (key_broken oid, code text, message text, told text, way_on text);

CREATE FUNCTION rowbranch.refuse_broken_keys(VARIADIC broken_keys rowbranch.broken_key[]) RETURNS void
LANGUAGE plpgsql STABLE AS $$
DECLARE
    first_one record;
    every_one record;
BEGIN
    SELECT f.code, f.message, c.conname, t.relname, t.relnamespace INTO first_one
      FROM unnest(broken_keys) WITH ORDINALITY AS f(key_broken, code, message, told, way_on, position) JOIN pg_constraint c ON c.oid = f.key_broken JOIN pg_class t ON t.oid = c.conrelid ORDER BY f.position LIMIT 1;
    IF FOUND THEN
        SELECT string_agg(f.told, E'\n' ORDER BY f.position) AS told, string_agg(f.way_on, E'\n' ORDER BY f.position) AS ways_on INTO every_one
          FROM unnest(broken_keys) WITH ORDINALITY AS f(key_broken, code, message, told, way_on, position);
        RAISE EXCEPTION USING MESSAGE = first_one.message, ERRCODE = first_one.code, SCHEMA = first_one.relnamespace::regnamespace::text, TABLE = first_one.relname, CONSTRAINT = first_one.conname,
                              DETAIL = every_one.told, HINT = every_one.ways_on;
    END IF;
END
$$;

CREATE FUNCTION rowbranch.rows_told(held pg_constraint, kept text, told_to oid, branch text, what_they_do text) RETURNS text
LANGUAGE plpgsql SET row_security = on AS $$
DECLARE
    child name := (SELECT c.relname FROM pg_class c WHERE c.oid = held.conrelid);
    names text := (SELECT string_agg(a.attname, ', ' ORDER BY k.position) FROM unnest(held.conkey) WITH ORDINALITY AS k(attnum, position)
                     JOIN pg_attribute a ON a.attrelid = held.conrelid AND a.attnum = k.attnum);
    values_of_the_key text := (SELECT string_agg(format('(x.rb_child).%I', a.attname), ', ' ORDER BY k.position) FROM unnest(held.conkey) WITH ORDINALITY AS k(attnum, position)
                                 JOIN pg_attribute a ON a.attrelid = held.conrelid AND a.attnum = k.attnum);
    key_of_the_row text := coalesce('jsonb_build_object(' || rowbranch.key_list(held.conrelid, '%1$L, (x.rb_child).%1$I', ', ') || ')', 'NULL::jsonb');
    may_be_shown boolean := NOT EXISTS (SELECT 1 FROM pg_attribute a LEFT JOIN pg_index i ON i.indrelid = a.attrelid AND i.indisprimary
                                         WHERE a.attrelid = held.conrelid AND (a.attnum = ANY (held.conkey) OR a.attnum = ANY (i.indkey)) AND NOT has_column_privilege(told_to, a.attrelid, a.attnum, 'SELECT'));
    told record;
BEGIN
    SELECT * INTO told FROM rowbranch.rows_as(told_to, format(
        'WITH found AS MATERIALIZED (SELECT %1$s AS place, CASE WHEN %5$s THEN concat(%1$s::text || '': '', format(%2$L, %3$s)) END AS shown FROM %4$I x),'
        ' first_ones AS (SELECT f.place, f.shown FROM found f WHERE f.shown IS NOT NULL ORDER BY f.place, f.shown LIMIT 10)'
        ' SELECT count(f.shown), bool_or(f.shown IS NULL), (SELECT string_agg(o.shown, E''\n'' ORDER BY o.place, o.shown) FROM first_ones o) FROM found f',
        key_of_the_row, format('(%s)=(%s)', replace(names, '%', '%%'), array_to_string(array_fill('%s'::text, ARRAY[cardinality(held.conkey)]), ', ')), values_of_the_key, kept,
        CASE WHEN may_be_shown THEN rowbranch.are_seen_sql(held.conrelid, told_to, ARRAY['x.rb_child']) ELSE 'false' END), 'pg_catalog, pg_temp', true, past_policies => true)
        AS counted(rows_seen bigint, hides_some boolean, first_ones text);
    IF told.rows_seen = 0 THEN
        RETURN format('On "%s", rows of "%s" that this role may not see %s.', branch, child, what_they_do);
    END IF;
    RETURN format(E'On "%s", %s row(s) of "%s" %s:\n%s', branch, told.rows_seen, child, what_they_do, told.first_ones)
           || CASE WHEN told.rows_seen > 10 THEN format(E'\nand %s more', told.rows_seen - 10) ELSE '' END
           || CASE WHEN told.hides_some THEN E'\nand rows that this role may not see' ELSE '' END;
END
$$;

CREATE FUNCTION rowbranch.find_broken_key(held pg_constraint, branch text, referencing_rows text, referenced_rows text, shows_values boolean DEFAULT false,
                                          looks_up_each_key boolean DEFAULT false, referenced_rows_gone text DEFAULT NULL, takes_a_partition_off boolean DEFAULT false,
                                          way_on text DEFAULT NULL, told_to oid DEFAULT NULL, what_they_do text DEFAULT NULL) RETURNS rowbranch.broken_key
LANGUAGE plpgsql SET enable_nestloop = on AS $$
DECLARE
    referencing_rows_given constant text := referencing_rows;
    condition text;
    told text;
    columns text := (SELECT string_agg(format('fk.%I', a.attname), ', ' ORDER BY k.position)
                       FROM unnest(held.conkey) WITH ORDINALITY AS k(attnum, position)
                       JOIN pg_attribute a ON a.attrelid = held.conrelid AND a.attnum = k.attnum);
    referencing_owner oid := (SELECT c.relowner FROM pg_class c WHERE c.oid = held.conrelid);
    referenced_owner oid := (SELECT c.relowner FROM pg_class c WHERE c.oid = held.confrelid);
    reads_both oid := (SELECT o.owner FROM (VALUES (referenced_owner, 1), (referencing_owner, 2)) AS o(owner, position)
                        WHERE NOT EXISTS (SELECT 1 FROM unnest(ARRAY[held.conrelid, held.confrelid]) AS t(tbl)
                                           WHERE NOT has_table_privilege(o.owner, t.tbl, 'SELECT') OR rowbranch.is_policed(t.tbl, o.owner))
                        ORDER BY o.position LIMIT 1);
    names text := (SELECT string_agg(a.attname, ', ' ORDER BY k.position)
                     FROM unnest(held.conkey) WITH ORDINALITY AS k(attnum, position)
                     JOIN pg_attribute a ON a.attrelid = held.conrelid AND a.attnum = k.attnum);
    broken_key text;
BEGIN
    IF reads_both IS NULL THEN
        referencing_rows := rowbranch.keep_rows(referencing_owner, format('SELECT %1$s FROM (%2$s) fk WHERE num_nonnulls(%1$s) > 0', columns, referencing_rows), 'pg_catalog, pg_temp', past_rights => true);
        referencing_rows := format('SELECT * FROM %I', referencing_rows);
    ELSIF referenced_rows_gone IS NOT NULL THEN
        PERFORM 1 FROM rowbranch.rows_as(reads_both, format('SELECT EXISTS (%s)', referenced_rows_gone), 'pg_catalog, pg_temp', true) AS gone(is_any boolean) WHERE gone.is_any;
        IF NOT FOUND THEN
            RETURN NULL;
        END IF;
    END IF;
    PERFORM set_config('enable_nestloop', looks_up_each_key::text, true);
    condition := format('num_nonnulls(%s) >= %s AND %s (SELECT 1 FROM (%s) pk WHERE %s%s)', columns, CASE WHEN held.confmatchtype = 'f' THEN 1 ELSE cardinality(held.conkey) END,
                        CASE WHEN takes_a_partition_off THEN 'EXISTS' ELSE 'NOT EXISTS' END, referenced_rows, rowbranch.same_key_values_sql(held, 'fk', 'pk'),
                        CASE WHEN looks_up_each_key THEN ' OFFSET 0' ELSE '' END);
    SELECT found.broken_key INTO broken_key
      FROM rowbranch.rows_as(coalesce(reads_both, referenced_owner),
                             format('SELECT CASE num_nulls(%2$s) WHEN 0 THEN format(%1$L, %2$s) END FROM (%3$s) fk WHERE %4$s LIMIT 1',
                                    array_to_string(array_fill('%s'::text, ARRAY[cardinality(held.conkey)]), ', '), columns, referencing_rows, condition),
                             'pg_catalog, pg_temp', true, past_policies => reads_both IS NULL, past_rights => takes_a_partition_off) AS found(broken_key text);
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF told_to IS NOT NULL THEN
        referencing_rows := format('SELECT ROW(%s)::%s AS rb_child FROM (%s) fk', rowbranch.column_list(held.conrelid, 'fk.%I', 'carried'), held.conrelid::regclass, referencing_rows_given);
        IF reads_both IS NULL THEN
            referencing_rows := format('TABLE %I', rowbranch.keep_rows(referencing_owner, referencing_rows, 'pg_catalog, pg_temp', past_rights => true));
        END IF;
        told := rowbranch.rows_told(held, rowbranch.keep_rows(coalesce(reads_both, referenced_owner), format('SELECT x.rb_child FROM (%s) x CROSS JOIN LATERAL (SELECT (x.rb_child).*) fk WHERE %s', referencing_rows, condition),
                                                              'pg_catalog, pg_temp', past_policies => reads_both IS NULL), told_to, branch, what_they_do);
    ELSIF shows_values AND broken_key IS NOT NULL THEN
        told := format('Key (%s)=(%s) is not present in table "%s" on branch "%s".', names, broken_key, (SELECT c.relname FROM pg_class c WHERE c.oid = held.confrelid), branch);
    ELSE
        told := format('Branch "%s" reads such a row.', branch);
    END IF;
    RETURN ROW(held.oid, '23503', format('%s "%s" violates foreign key constraint "%s"', CASE WHEN takes_a_partition_off THEN 'removing partition' ELSE 'insert or update on table' END,
                                (SELECT c.relname FROM pg_class c WHERE c.oid = CASE WHEN takes_a_partition_off THEN held.confrelid ELSE held.conrelid END), held.conname),
               told, coalesce(way_on, format('In a session on "%s", delete those rows of "%s" or let them reference another row.', branch,
                                             (SELECT c.relname FROM pg_class c WHERE c.oid = held.conrelid))))::rowbranch.broken_key;
END
$$;

CREATE FUNCTION rowbranch.has_pending_trigger_events(relation regclass) RETURNS boolean
LANGUAGE c VOLATILE STRICT AS 'MODULE_PATHNAME', 'rowbranch_has_pending_trigger_events';

CREATE FUNCTION rowbranch.keys_left_to_the_commit() RETURNS SETOF pg_constraint
LANGUAGE sql VOLATILE AS $$
    SELECT * FROM pg_constraint c WHERE c.contype = 'f' AND c.condeferrable AND NOT c.conperiod
       AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid IN (c.conrelid, c.confrelid)
                      AND (rowbranch.has_pending_trigger_events(e.relid) OR rowbranch.has_pending_trigger_events(e.layer))) ORDER BY c.oid
$$;

CREATE FUNCTION rowbranch.refuse_keys_left_to_the_commit(branch text, told_to oid DEFAULT NULL) RETURNS void
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET row_security = off SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    reader rowbranch.branch_list;
    held pg_constraint;
    broken_keys rowbranch.broken_key[];
BEGIN
    SELECT * INTO reader FROM rowbranch.branch_list b WHERE b.name = refuse_keys_left_to_the_commit.branch;
    FOR held IN SELECT * FROM rowbranch.keys_left_to_the_commit() c WHERE c.convalidated LOOP
        PERFORM rowbranch.hold(joined, false) FROM unnest(ARRAY[held.conrelid, held.confrelid]) AS joined;
        broken_keys := broken_keys || rowbranch.find_broken_key(
            held, reader.name, rowbranch.read_of_a_key_table_sql(held.conrelid, reader.pin, reader.layer, reader.layers_under, reader.pins_under),
            rowbranch.read_of_a_key_table_sql(held.confrelid, reader.pin, reader.layer, reader.layers_under, reader.pins_under), way_on => rowbranch.way_on_before_a_call(held),
            told_to => told_to, what_they_do => rowbranch.reference_no_row(held));
    END LOOP;
    PERFORM rowbranch.refuse_broken_keys(VARIADIC broken_keys);
END
$$;

CREATE FUNCTION rowbranch.reference_no_row(held pg_constraint) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('would reference a row of "%s" that is not there', c.relname) FROM pg_class c WHERE c.oid = held.confrelid
$$;

CREATE FUNCTION rowbranch.reference_a_row_gone(held pg_constraint, gone_on text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('reference a row of "%s" that "%s" deleted or whose key it changed', c.relname, gone_on) FROM pg_class c WHERE c.oid = held.confrelid
$$;

CREATE FUNCTION rowbranch.way_on_before_a_call(held pg_constraint) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('Before this call, write the missing row of "%s" on the branch that lacks it, or delete the rows of "%s" that reference it.', referenced.relname, referencing.relname)
      FROM pg_class referenced, pg_class referencing WHERE referenced.oid = held.confrelid AND referencing.oid = held.conrelid
$$;

CREATE FUNCTION rowbranch.refuse_values_held_twice(tbl regclass, held_by regclass) RETURNS void
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET row_security = off SET search_path = pg_catalog, pg_temp SET enable_nestloop = on SET enable_indexscan = on AS $$
DECLARE
    storage rowbranch.enabled;
    branch rowbranch.branch_list;
    near_main integer[];
    held record;
    twice text;
    beside text;
BEGIN
    SELECT * INTO storage FROM rowbranch.enabled WHERE relid = tbl;
    LOCK TABLE rowbranch.branch_list IN SHARE MODE;
    EXECUTE format('LOCK TABLE %s IN SHARE MODE', storage.layer);
    IF pg_relation_size(storage.layer) = 0 AND pg_relation_size(storage.history) = 0 THEN
        RETURN;
    END IF;
    IF current_setting('transaction_isolation') NOT IN ('read committed', 'read uncommitted') THEN
        RAISE EXCEPTION 'table %, enabled for branching, cannot have a unique index or an exclusion constraint made in a transaction above READ COMMITTED', tbl USING ERRCODE = '0A000';
    END IF;
    SELECT c.relname AS index_name, t.relowner AS table_owner, i.indisexclusion AS excludes,
           CASE WHEN i.indisexclusion AND i.indisunique THEN format('isempty(rb_v%s)', i.indnkeyatts) END AS is_empty,
           string_agg(format('rb_v%s', k), ', ' ORDER BY k) AS value_names,
           string_agg(format('CASE WHEN num_nulls(rb_v%1$s) = 0 THEN concat(rb_v%1$s) END', k), ', ' ORDER BY k) AS shown_values,
           string_agg(format('%%1$s.rb_v%s', k), ', ' ORDER BY k) AS named_values,
           string_agg(format('CASE WHEN num_nulls(%%1$s.rb_v%1$s) = 0 THEN concat(%%1$s.rb_v%1$s) ELSE ''null'' END', k), ', ' ORDER BY k) AS shown_side,
           string_agg(pg_get_indexdef(i.indexrelid, k, true), ', ' ORDER BY k) AS shown_names,
           CASE WHEN i.indnullsnotdistinct THEN '' ELSE string_agg(format(' AND rb_v%s IS NOT NULL', k), '' ORDER BY k) END AS and_not_null,
           string_agg(format('rowbranch.same_key(rb_inherited.rb_v%1$s, rb_new.rb_v%1$s)', k), ' AND ' ORDER BY k) AS same_values,
           NOT i.indcheckxmin AND NOT i.indnullsnotdistinct AND (i.indpred IS NULL OR i.indexprs IS NULL)
           AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = 'pg_class'::regclass AND d.objid = i.indexrelid
                                                       AND d.refclassid IN ('pg_proc'::regclass, 'pg_operator'::regclass, 'pg_type'::regclass)) AS finds_by_the_index
      INTO held
      FROM pg_index i
      JOIN pg_class c ON c.oid = i.indexrelid
      JOIN pg_class t ON t.oid = i.indrelid
     CROSS JOIN generate_series(1, i.indnkeyatts) AS k
     WHERE i.indexrelid = held_by
     GROUP BY c.relname, t.relowner, i.indexrelid;
    IF held.finds_by_the_index AND NOT held.excludes THEN
        near_main := ARRAY(SELECT near.layer FROM rowbranch.branches_near_main(storage, false) AS near);
    END IF;
    FOR branch IN SELECT * FROM rowbranch.branch_list b WHERE NOT b.is_tag ORDER BY b.name LOOP
        IF held.is_empty IS NOT NULL THEN
            PERFORM rowbranch.refuse_empty_period(held_by, branch.name)
               FROM rowbranch.rows_as(held.table_owner,
                                      format('SELECT 1 FROM (SELECT %s FROM (%s) AS rb_all) AS rb_read WHERE %s LIMIT 1', rowbranch.held_values_sql(held_by, true),
                                             rowbranch.read_sql(tbl, branch.pin, branch.layer, true, branch.layers_under, branch.pins_under), held.is_empty),
                                      'pg_catalog, pg_temp', true) AS found(one integer);
        END IF;
        IF held.excludes THEN
            SELECT found.one, found.another INTO twice, beside
              FROM rowbranch.rows_as(held.table_owner,
                                     format('WITH rb_read AS MATERIALIZED (SELECT rb_all.*, %1$s FROM (%2$s) AS rb_all),'
                                            ' rb_changed AS MATERIALIZED (SELECT * FROM rb_read WHERE rb_in AND NOT EXISTS (SELECT 1 FROM (SELECT rb_all.*, %1$s FROM %6$s AS rb_all) AS rb_main'
                                            ' WHERE rb_main.rb_in AND %7$s AND record_image_eq(ROW(%8$s), ROW(%9$s))))'
                                            ' SELECT concat_ws('', '', %3$s), concat_ws('', '', %4$s) FROM rb_changed AS rb_new CROSS JOIN LATERAL (SELECT rb_inherited.* FROM (SELECT rb_all.*, %1$s FROM (%2$s) AS rb_all) AS rb_inherited'
                                            ' WHERE rb_inherited.rb_in AND NOT (%10$s) AND %5$s LIMIT 1) AS rb_inherited LIMIT 1',
                                            rowbranch.held_values_sql(held_by, true),
                                            rowbranch.read_sql(tbl, branch.pin, branch.layer, true, branch.layers_under, branch.pins_under),
                                            format(held.shown_side, 'rb_new'), format(held.shown_side, 'rb_inherited'), rowbranch.same_values_sql(held_by), tbl,
                                            rowbranch.key_list(tbl, 'rowbranch.same_key(rb_main.%1$I, rb_read.%1$I)', ' AND '),
                                            format(held.named_values, 'rb_main'), format(held.named_values, 'rb_read'),
                                            rowbranch.key_list(tbl, 'rowbranch.same_key(rb_inherited.%1$I, rb_new.%1$I)', ' AND ')),
                                     'pg_catalog, pg_temp', true) AS found(one text, another text);
            IF twice IS NOT NULL THEN
                RAISE EXCEPTION 'could not create exclusion constraint "%"', held.index_name
                    USING ERRCODE = '23P01',
                          DETAIL = format('Key (%1$s)=(%2$s) conflicts with key (%1$s)=(%3$s) in the rows that branch "%4$s" reads.', held.shown_names, twice, beside, branch.name);
            END IF;
            CONTINUE;
        END IF;
        SELECT found.key INTO twice
          FROM rowbranch.rows_as(held.table_owner,
                                 CASE WHEN branch.layer = ANY (near_main)
                                      THEN format('WITH rb_new AS MATERIALIZED (SELECT %2$s FROM (%3$s) AS rb_all OFFSET 0)'
                                                  ' SELECT array_to_string(ARRAY[%5$s], '', '', ''null'') FROM ((SELECT %1$s FROM rb_new WHERE rb_in%4$s GROUP BY %1$s HAVING count(*) > 1)'
                                                  ' UNION ALL SELECT %1$s FROM rb_new WHERE rb_new.rb_in AND EXISTS (SELECT 1 FROM (SELECT %2$s FROM (%6$s) AS rb_all) AS rb_inherited WHERE rb_inherited.rb_in AND %7$s OFFSET 0)) AS rb_read LIMIT 1',
                                                  held.value_names, rowbranch.held_values_sql(held_by, false),
                                                  rowbranch.read_sql(tbl, branch.pin, branch.layer, true, branch.layers_under, branch.pins_under, 'apart'), held.and_not_null, held.shown_values,
                                                  rowbranch.read_sql(tbl, branch.pin, branch.layer, true, branch.layers_under, branch.pins_under, 'in_main'), held.same_values)
                                      ELSE format('SELECT array_to_string(ARRAY[%5$s], '', '', ''null'') FROM (SELECT %2$s FROM (%3$s) AS rb_all OFFSET 0) AS rb_read'
                                                  ' WHERE rb_in%4$s GROUP BY %1$s HAVING count(*) > 1 LIMIT 1',
                                                  held.value_names, rowbranch.held_values_sql(held_by, true),
                                                  rowbranch.read_sql(tbl, branch.pin, branch.layer, true, branch.layers_under, branch.pins_under), held.and_not_null, held.shown_values) END,
                                 'pg_catalog, pg_temp', true) AS found(key text);
        IF twice IS NOT NULL THEN
            RAISE EXCEPTION 'could not create unique index "%"', held.index_name
                USING ERRCODE = '23505',
                      DETAIL = format('Key (%s)=(%s) is duplicated in the rows that branch "%s" reads or changed.', held.shown_names, twice, branch.name);
        END IF;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.has_a_key(version record) RETURNS boolean
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_has_a_key';

CREATE FUNCTION rowbranch.compute_for_every_version(history regclass, held_by regclass) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    PERFORM read.rows
       FROM pg_class h
      CROSS JOIN LATERAL rowbranch.rows_as(h.relowner,
                                           format('SELECT count(rb_read) FROM (SELECT %s FROM %s WHERE NOT rb_absent%s OFFSET 0) AS rb_read', rowbranch.held_values_sql(held_by, true), history,
                                                  (SELECT ' AND NOT rb_dead' FROM pg_attribute a WHERE a.attrelid = history AND a.attname = 'rb_dead')),
                                           'pg_catalog, pg_temp', true) AS read(rows bigint)
      WHERE h.oid = history;
END
$$;

CREATE FUNCTION rowbranch.layers_left_out_of_a_copy(layer regclass, held_by regclass) RETURNS integer[]
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET row_security = off SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    inherited_from integer[] := ARRAY(SELECT unnest(b.layers_under) FROM rowbranch.branch_list b EXCEPT SELECT b.layer FROM rowbranch.branch_list b);
    held record;
    rows_held text;
BEGIN
    IF cardinality(inherited_from) = 0 THEN
        RETURN inherited_from;
    END IF;
    SELECT t.relowner AS table_owner, i.indisexclusion AS excludes, i.indnullsnotdistinct AS nulls_are_one_value,
           (SELECT string_agg(format('rb_v%s', k), ', ') FROM generate_series(1, i.indnkeyatts) AS k) AS value_names
      INTO held FROM pg_index i JOIN pg_class t ON t.oid = i.indrelid WHERE i.indexrelid = held_by;
    rows_held := format('(SELECT * FROM (SELECT rb_all.rb_layer, rb_all.ctid AS rb_place, %s FROM %s AS rb_all WHERE rb_all.rb_layer = ANY (%L) AND NOT rb_all.rb_dead) AS rb_kept WHERE rb_in)',
                        rowbranch.held_values_sql(held_by, true), layer, inherited_from);
    RETURN (SELECT coalesce(found.layers, '{}')
              FROM rowbranch.rows_as(held.table_owner,
                                     CASE WHEN held.excludes
                                          THEN format('SELECT array_agg(DISTINCT rb_new.rb_layer) FROM %1$s AS rb_new JOIN %1$s AS rb_inherited'
                                                      ' ON rb_inherited.rb_layer = rb_new.rb_layer AND rb_inherited.rb_place <> rb_new.rb_place AND %2$s', rows_held, rowbranch.same_values_sql(held_by))
                                          ELSE format('SELECT array_agg(DISTINCT rb_layer) FROM (SELECT rb_layer FROM %1$s AS rb_read WHERE %3$L OR num_nulls(%2$s) = 0 GROUP BY rb_layer, %2$s HAVING count(*) > 1) AS rb_twice',
                                                      rows_held, held.value_names, held.nulls_are_one_value) END,
                                     'pg_catalog, pg_temp', true) AS found(layers integer[]));
END
$$;

CREATE FUNCTION rowbranch.held_values_sql(held_by regclass, only_inside_the_predicate boolean) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT (SELECT string_agg(format(CASE WHEN only_inside_the_predicate AND i.indpred IS NOT NULL
                                          THEN 'CASE WHEN (%4$s) THEN %1$s%2$s END AS rb_v%3$s'
                                          ELSE '%1$s%2$s AS rb_v%3$s' END,
                                     pg_get_indexdef(i.indexrelid, k, false),
                                     (SELECT format(' COLLATE %I.%I', n.nspname, c.collname)
                                        FROM pg_collation c JOIN pg_namespace n ON n.oid = c.collnamespace
                                       WHERE c.oid = i.indcollation[k - 1]), k, held.predicate), ', ' ORDER BY k)
              FROM generate_series(1, i.indnkeyatts) AS k)
           || format(', (%s) AS rb_in', held.predicate)
      FROM pg_index i
     CROSS JOIN LATERAL (SELECT coalesce(pg_get_expr(i.indpred, i.indrelid, false), 'true')) AS held(predicate)
     WHERE i.indexrelid = held_by
$$;

CREATE FUNCTION rowbranch.refuse_beside_a_branch(tbl regclass, refused text, hint text DEFAULT '') RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    refusal text;
BEGIN
    IF current_setting('transaction_isolation') NOT IN ('read committed', 'read uncommitted') THEN
        RAISE EXCEPTION 'table %, enabled for branching, cannot % in a transaction above READ COMMITTED', tbl, refused USING ERRCODE = '0A000';
    END IF;
    LOCK TABLE rowbranch.branch_list IN SHARE MODE;
    IF EXISTS (SELECT 1 FROM rowbranch.branch_list) THEN
        refusal := format('table %s, enabled for branching, cannot %s while a %s exists', tbl, refused,
                          CASE WHEN EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE NOT b.is_tag) THEN 'branch' ELSE 'tag' END);
        IF hint <> '' THEN
            RAISE EXCEPTION USING MESSAGE = refusal, ERRCODE = '0A000', HINT = hint;
        END IF;
        RAISE EXCEPTION USING MESSAGE = refusal, ERRCODE = '0A000';
    END IF;
END
$$;

CREATE FUNCTION rowbranch.refuse_to_let_go_of_values(tbl regclass, retyped integer) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    held_by name;
    is_period_key boolean;
BEGIN
    SELECT held.relname, coalesce(k.conperiod, false) INTO held_by, is_period_key
      FROM rowbranch.enabled e
     CROSS JOIN LATERAL rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) AS w
      JOIN pg_class held ON held.oid = w.indexrelid
      LEFT JOIN pg_constraint k ON k.conindid = w.indexrelid AND k.conrelid = tbl
     WHERE e.relid = tbl AND w.unique_among_live_rows
       AND EXISTS (SELECT 1 FROM pg_depend d
                    WHERE (d.classid, d.objid) IN (('pg_class'::regclass, w.indexrelid), ('pg_constraint'::regclass, k.oid))
                      AND d.refclassid = 'pg_class'::regclass AND d.refobjid = tbl AND d.refobjsubid = retyped)
     ORDER BY held.relname LIMIT 1;
    IF held_by IS NOT NULL THEN
        PERFORM rowbranch.refuse_beside_a_branch(tbl, format('change the type of a column under "%s" to one that is not PostgreSQL''s own', held_by),
                                                 CASE WHEN is_period_key THEN 'This is refused only while a branch or a tag exists.'
                                                      ELSE 'A unique index or an exclusion constraint does not hold on a branch for every type that is not PostgreSQL''s own.' END);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.copy_that_holds(held_by regclass) RETURNS text
LANGUAGE sql SET search_path = pg_catalog, pg_temp AS $$
    SELECT coalesce(min(rowbranch.name_of_a_copy(format('layer_%s', i.indrelid::oid),
                            concat_ws('/', i.indkey, i.indclass, i.indcollation, i.indoption,
                                      i.indexprs::text, CASE WHEN i.indisexclusion THEN rowbranch.method_that_excludes(k.conexclop, i.indclass, c.relam) WHEN i.indimmediate THEN 'unique' ELSE 'btree' END,
                                      i.indnullsnotdistinct, i.indpred::text, k.conexclop::text, CASE WHEN NOT i.indimmediate THEN 'deferrable' END))::text), '')
      FROM pg_index i
      JOIN pg_class c ON c.oid = i.indexrelid
      LEFT JOIN pg_constraint k ON k.conrelid = i.indrelid AND k.conindid = i.indexrelid AND k.contype = 'x'
     WHERE i.indexrelid = held_by AND (i.indisunique OR i.indisexclusion) AND NOT i.indisprimary
$$;

CREATE FUNCTION rowbranch.what_copies_are_lost_to(made_again oid[]) RETURNS text[]
LANGUAGE sql SET search_path = pg_catalog, pg_temp AS $$
    SELECT array_agg(CASE WHEN i.indexrelid = ANY (held.by_a_branch) OR (one.index_oid <> 0 AND i.indexrelid IS NULL) THEN ''
                          WHEN EXISTS (SELECT 1 FROM unnest(i.indclass::oid[]) AS taken(class)
                                        WHERE taken.class >= 16384 AND NOT (i.indisexclusion AND EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = 'pg_opclass'::regclass AND d.objid = taken.class AND d.deptype = 'e'))) THEN 'class'
                          WHEN current_setting('max_index_keys')::integer <= rowbranch.columns_of_a_copy(i, i.indrelid, 0) THEN 'columns'
                          ELSE 'another' END ORDER BY one.place)
      FROM unnest(made_again) WITH ORDINALITY AS one(index_oid, place)
     CROSS JOIN (SELECT ARRAY(SELECT w.indexrelid
                                FROM (SELECT DISTINCT indrelid FROM pg_index WHERE indexrelid = ANY (made_again)) AS altered
                               CROSS JOIN LATERAL rowbranch.copies_wanted(altered.indrelid, NULL, to_regclass(format('rowbranch_storage.layer_%s', altered.indrelid)), NULL) AS w
                               WHERE w.unique_among_live_rows)) AS held(by_a_branch)
      LEFT JOIN pg_index i ON i.indexrelid = one.index_oid
$$;

CREATE FUNCTION rowbranch.pins_read(tbl regclass) RETURNS TABLE (name text, is_tag boolean, layer integer, layer_read integer, seq bigint, xid xid8, snapshot pg_snapshot)
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
    SELECT b.name, b.is_tag, b.layer, place.layer, p.seq, p.xid, p.snapshot
      FROM rowbranch.branch_list b
     CROSS JOIN LATERAL (
           SELECT coalesce(b.layers_under[level], 0), (b.pin || b.pins_under)[level] FROM generate_series(1, cardinality(b.layers_under) + 1) AS level
           UNION ALL
           SELECT b.layer, b.common_pin WHERE b.common_pin IS NOT NULL) AS place(layer, pin)
      JOIN rowbranch.pins p ON p.seq = place.pin
     WHERE tbl = ANY (b.tables_at_the_tag) IS NOT false
     ORDER BY b.layer
$$;

CREATE FUNCTION rowbranch.make_way_for_a_rewrite(tbl regclass, computed_again integer[]) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    storage rowbranch.enabled;
    loosened text;
BEGIN
    SELECT * INTO storage FROM rowbranch.enabled e WHERE e.relid = tbl;
    PERFORM rowbranch.drop_copy(tbl, i.indexrelid)
       FROM (VALUES (storage.history, 5), (storage.layer, 2), (storage.layer_history, 7)) AS relation_beside(relid, fixed)
       JOIN pg_index i ON i.indrelid = relation_beside.relid
       JOIN pg_class copy ON copy.oid = i.indexrelid
      WHERE starts_with(copy.relname, (SELECT c.relname FROM pg_class c WHERE c.oid = relation_beside.relid) || '_copy_')
        AND EXISTS (SELECT 1 FROM pg_depend held
                      LEFT JOIN pg_constraint k ON k.conindid = i.indexrelid AND k.conrelid = i.indrelid
                     WHERE (held.classid, held.objid) IN (('pg_class'::regclass, i.indexrelid), ('pg_constraint'::regclass, k.oid))
                       AND held.refclassid = 'pg_class'::regclass AND held.refobjid = i.indrelid
                       AND held.refobjsubid - relation_beside.fixed = ANY (computed_again));
    SELECT string_agg(change, ', ') INTO loosened
      FROM (SELECT format('DROP CONSTRAINT %I', c.conname) FROM pg_constraint c
             WHERE c.conrelid = storage.layer AND c.contype = 'c' AND EXISTS (SELECT 1 FROM unnest(c.conkey) AS read(attnum) WHERE read.attnum - 2 = ANY (computed_again))
            UNION ALL
            SELECT format('ALTER COLUMN %I DROP NOT NULL', a.attname) FROM pg_attribute a
             WHERE a.attrelid = storage.layer AND a.attnotnull AND a.attnum - 2 = ANY (computed_again)
               AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = storage.layer AND i.indisprimary AND a.attnum = ANY (i.indkey))) AS held(change);
    IF loosened IS NOT NULL THEN
        PERFORM rowbranch.alter_as_the_owner(storage.layer, loosened);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.changes_decided_about(tbl regclass, keys_kept text DEFAULT NULL) RETURNS TABLE (taker text, giver text, changes text, row_of_the_giver text)
LANGUAGE sql STABLE AS $$
    SELECT pair.taker, pair.giver, read_as.changes, CASE WHEN found.from_the_source THEN 'rb_parent' ELSE 'rb_now' END
      FROM (SELECT DISTINCT d.taker, d.giver FROM rowbranch.decisions d WHERE d.tbl = changes_decided_about.tbl) AS pair
     CROSS JOIN LATERAL (SELECT rowbranch.direction_between(pair.taker, pair.giver) = 'from the source') AS found(from_the_source)
     CROSS JOIN LATERAL (SELECT rowbranch.branch_under_a_parent(CASE WHEN found.from_the_source THEN pair.taker ELSE pair.giver END) AS branch OFFSET 0) AS compared
     CROSS JOIN LATERAL (SELECT CASE WHEN keys_kept IS NULL
                                     THEN format('%s IN (SELECT d.pk FROM rowbranch.decisions d WHERE d.tbl = %s AND d.taker = %L AND d.giver = %L AND NOT d.is_written_back)',
                                                 rowbranch.recorded_key_sql(tbl, 'rb_changed'), tbl::oid, pair.taker, pair.giver)
                                     ELSE format('EXISTS (SELECT 1 FROM (%s) k WHERE %s)', format(keys_kept, pair.taker, pair.giver), rowbranch.key_list(tbl, 'rowbranch.same_key(k.%1$I, rb_changed.%1$I)', ' AND ')) END) AS known(is_decided)
     CROSS JOIN LATERAL (SELECT rowbranch.changes_sql(tbl, compared.branch, true, only_where => known.is_decided)
                         UNION ALL
                         SELECT rowbranch.changes_of_a_side_sql(tbl, compared.branch, (compared.branch).source, NULL, NULL,
                                                                format('SELECT rb_changed.* FROM (%s) rb_changed WHERE %s OFFSET 0', rowbranch.keys_the_giver_changed_sql(tbl, compared.branch, (compared.branch).source), known.is_decided))
                          WHERE EXISTS (SELECT 1 FROM rowbranch.keys_that_take_rows_along() c WHERE c.conrelid = tbl)
                         UNION ALL
                         SELECT rowbranch.changes_of_the_giver_sql(tbl, compared.branch, pair.giver, coalesce(format(keys_kept, pair.taker, pair.giver), rowbranch.keys_decided_sql(tbl, pair.taker, pair.giver, false, are_refused => true)))
                          WHERE rowbranch.has_refused_rows(tbl, pair.taker, pair.giver)) AS read_as(changes)
$$;

CREATE FUNCTION rowbranch.keep_the_rows_written_back(tbl regclass, caller oid) RETURNS text
LANGUAGE sql VOLATILE AS $$
    SELECT rowbranch.keep_rows(caller, format('SELECT d.taker AS rb_taker, d.giver AS rb_giver, d.pk AS rb_pk, %s FROM rowbranch.decisions d CROSS JOIN LATERAL jsonb_to_record(d.pk) AS k(%s)'
                                              ' WHERE d.tbl = %s AND (d.is_written_back OR d.is_refused)', key.by_number, key.typed, tbl::oid), 'pg_catalog, pg_temp', past_rights => true)
      FROM (SELECT string_agg(format('k.%I AS rb_key_%s', a.attname, a.attnum), ', '), string_agg(format('%I %s', a.attname, format_type(a.atttypid, a.atttypmod)), ', ')
              FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum = ANY (rowbranch.columns_of_the_key(tbl))) AS key(by_number, typed)
     WHERE EXISTS (SELECT 1 FROM rowbranch.decisions d WHERE d.tbl = keep_the_rows_written_back.tbl AND (d.is_written_back OR d.is_refused))
$$;

CREATE FUNCTION rowbranch.renew_the_rows_written_back(tbl regclass, kept text, key_in_its_new_type text, caller oid) RETURNS void
LANGUAGE sql VOLATILE AS $$
    WITH renewed AS MATERIALIZED (
        SELECT f.* FROM rowbranch.rows_as(caller, format('SELECT k.rb_taker, k.rb_giver, k.rb_pk, %s FROM (SELECT rb_taker, rb_giver, rb_pk, %s FROM %I) k',
                                                         rowbranch.recorded_key_sql(tbl, 'k'), key_in_its_new_type, kept), 'pg_catalog, pg_temp', true)
                     AS f(taker text, giver text, pk jsonb, new_pk jsonb)
    ), taken_out AS (
        DELETE FROM rowbranch.decisions d USING renewed f
         WHERE d.tbl = renew_the_rows_written_back.tbl AND (d.is_written_back OR d.is_refused) AND (d.taker, d.giver, d.pk) = (f.taker, f.giver, f.pk) AND f.pk <> f.new_pk
        RETURNING d.taker, d.giver, f.new_pk, d.seen_image, d.is_written_back, d.was_changed_by_the_giver, d.columns_taken, d.is_refused
    )
    INSERT INTO rowbranch.decisions (taker, giver, tbl, pk, seen_image, is_written_back, was_changed_by_the_giver, columns_taken, is_refused)
    SELECT o.taker, o.giver, tbl::oid, o.new_pk, o.seen_image, o.is_written_back, o.was_changed_by_the_giver, o.columns_taken, o.is_refused FROM taken_out o ON CONFLICT ON CONSTRAINT decisions_pkey DO NOTHING
$$;

CREATE FUNCTION rowbranch.numbers_of_columns_sql(tbl regclass, names text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('ARRAY(SELECT rb_a.attnum FROM (VALUES %s) AS rb_a(attnum, attname) WHERE rb_a.attname = ANY ((SELECT %s)::text[]))', string_agg(format('(%s::smallint, %L::text)', a.attnum, a.attname), ', ' ORDER BY a.attnum), names)
      FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped
$$;

CREATE FUNCTION rowbranch.columns_clashing_sql(tbl regclass) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT rowbranch.numbers_of_columns_sql(tbl, rowbranch.clash_sql(tbl, '(x.rb_parent).%I', '(x.rb_was).%I', '(x.rb_now).%I'))
$$;

CREATE FUNCTION rowbranch.keep_the_decisions(tbl regclass, given_other_values integer[], caller oid, caller_path text) RETURNS text
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    key_by_number text := (SELECT string_agg(format('x.%I AS rb_key_%s', a.attname, a.attnum), ', ')
                             FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum = ANY (rowbranch.columns_of_the_key(tbl)));
    may_be_not_seen smallint[] := ARRAY(SELECT r.attnum FROM rowbranch.merge_rule_list r WHERE r.tbl = keep_the_decisions.tbl AND r.rule = 'mine') || given_other_values::smallint[];
    kept text := rowbranch.keep_rows(caller, (
        SELECT string_agg(format('SELECT %L::text AS rb_taker, %L::text AS rb_giver, %s AS rb_pk, %s AS rb_not_seen, %s, %s AS rb_clashed FROM (%s) x WHERE CASE WHEN %s THEN true ELSE false END',
                                 c.taker, c.giver, rowbranch.recorded_key_sql(tbl, 'x'),
                                 CASE WHEN may_be_not_seen = '{}' THEN '''{}''::smallint[]'
                                      ELSE format('CASE WHEN %s THEN ''{}'' ELSE %L::smallint[] END', rowbranch.is_decided_sql(c.taker, c.giver, tbl, 'x', c.row_of_the_giver, goes_by_the_rules => false, clashing => NULL), may_be_not_seen) END, key_by_number, rowbranch.columns_clashing_sql(tbl), c.changes, rowbranch.is_decided_sql(c.taker, c.giver, tbl, 'x', c.row_of_the_giver, clashing => NULL)), ' UNION ALL ')
          FROM rowbranch.changes_decided_about(tbl) c), caller_path, past_rights => true);
    written_back text := rowbranch.keep_the_rows_written_back(tbl, caller);
BEGIN
    UPDATE rowbranch.decisions d SET seen_image = rowbranch.image_of(ROW()) WHERE d.tbl = keep_the_decisions.tbl AND NOT d.is_written_back;
    RETURN CASE WHEN kept IS NULL AND written_back IS NULL THEN '' ELSE concat(kept, ' ', written_back) END;
END
$$;

CREATE FUNCTION rowbranch.renew_the_decisions(tbl regclass, kept_before text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp SET enable_nestloop = off AS $$
DECLARE
    kept text := split_part(kept_before, ' ', 1);
    written_back text := split_part(kept_before, ' ', 2);
    key_in_its_new_type text := (SELECT string_agg(format('rb_key_%s::%s AS %I', a.attnum, format_type(a.atttypid, a.atttypmod), a.attname), ', ')
                                   FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum = ANY (rowbranch.columns_of_the_key(tbl)));
    renewed text := rowbranch.keep_rows(caller, (
        SELECT string_agg(format('SELECT k.rb_taker, k.rb_giver, k.rb_pk, %1$s AS rb_new_pk, to_jsonb(x.%2$I) AS rb_seen, x.%2$I AS rb_row, k.rb_not_seen, k.rb_clashed, %10$s AS rb_clashing'
                                 ' FROM (SELECT rb_taker, rb_giver, rb_pk, rb_not_seen, rb_clashed, %3$s FROM %4$I WHERE rb_taker = %5$L AND rb_giver = %6$L) k JOIN (%7$s) x ON %8$s = %1$s AND %9$s',
                                 rowbranch.recorded_key_sql(tbl, 'x'), c.row_of_the_giver, key_in_its_new_type, kept, c.taker, c.giver, c.changes,
                                 rowbranch.recorded_key_sql(tbl, 'k'), rowbranch.key_list(tbl, 'rowbranch.same_key(k.%1$I, x.%1$I)', ' AND '), rowbranch.columns_clashing_sql(tbl)), ' UNION ALL ')
          FROM (SELECT WHERE kept <> '') AS asked
         CROSS JOIN LATERAL rowbranch.changes_decided_about(tbl, replace(format('SELECT %s FROM %I', key_in_its_new_type, kept), '%', '%%') || ' WHERE rb_taker = %L AND rb_giver = %L') c), caller_path, past_rights => true);
BEGIN
    IF renewed IS NOT NULL THEN
        UPDATE rowbranch.decisions d SET pk = f.new_pk, seen = f.seen, seen_image = f.seen_image, not_seen = f.not_seen,
                                         columns_decided = d.columns_decided || CASE WHEN f.clashed <@ d.columns_decided THEN f.clashing END
          FROM rowbranch.rows_as(current_user::regrole, format('SELECT rb_taker, rb_giver, rb_pk, rb_new_pk, rb_seen, rowbranch.image_of(rb_row), rb_not_seen, rb_clashed, rb_clashing FROM %I', renewed), caller_path, true)
            AS f(taker text, giver text, pk jsonb, new_pk jsonb, seen jsonb, seen_image rowbranch.row_image, not_seen smallint[], clashed smallint[], clashing smallint[])
         WHERE d.tbl = renew_the_decisions.tbl AND (d.taker, d.giver, d.pk) = (f.taker, f.giver, f.pk) AND rowbranch.is_row_of_image(d.seen_image, ROW(), '{}')
           AND NOT EXISTS (SELECT 1 FROM rowbranch.decisions o WHERE (o.taker, o.giver, o.tbl, o.pk) = (f.taker, f.giver, d.tbl, f.new_pk) AND o.pk <> f.pk);
    END IF;
    UPDATE rowbranch.decisions d SET seen_image = rowbranch.image_of(ROW(NULL)) WHERE d.tbl = renew_the_decisions.tbl AND d.is_refused AND rowbranch.is_row_of_image(d.seen_image, ROW(), '{}');
    DELETE FROM rowbranch.decisions d WHERE d.tbl = renew_the_decisions.tbl AND rowbranch.is_row_of_image(d.seen_image, ROW(), '{}');
    IF written_back <> '' THEN
        PERFORM rowbranch.renew_the_rows_written_back(tbl, written_back, key_in_its_new_type, caller);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.note_rows_without_history() RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_note_rows_without_history';

CREATE FUNCTION rowbranch.expressions_are_copied(of_table pg_node_tree, of_history pg_node_tree, of_layer pg_node_tree, of_layer_history pg_node_tree) RETURNS boolean
LANGUAGE c IMMUTABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_expressions_are_copied';

CREATE FUNCTION rowbranch.expressions_out_of_step(tables rowbranch.enabled[]) RETURNS TABLE (relid regclass)
LANGUAGE sql STABLE SET enable_seqscan = off AS $$
    WITH of_table AS MATERIALIZED (
        SELECT d.adrelid, d.adnum, d.adbin FROM pg_attrdef d WHERE d.adrelid = ANY (ARRAY(SELECT e.relid::oid FROM unnest(tables) e))
    ), relation AS MATERIALIZED (
        SELECT e.relid, r.oid, r.fixed
          FROM unnest(tables) e
         CROSS JOIN LATERAL (VALUES (e.history::oid, 5), (e.layer::oid, 2), (e.layer_history::oid, 7)) AS r(oid, fixed)
         WHERE e.relid = ANY (ARRAY(SELECT t.adrelid FROM of_table t))
    ), expression AS (
        SELECT t.adrelid AS relid, t.adnum, 0 AS fixed, t.adbin FROM of_table t
         UNION ALL
        SELECT r.relid, d.adnum - r.fixed, r.fixed, d.adbin
          FROM pg_attrdef d
          JOIN relation r ON r.oid = d.adrelid
         WHERE d.adrelid = ANY (ARRAY(SELECT oid FROM relation))
    )
    SELECT x.relid
      FROM expression x
     GROUP BY x.relid, x.adnum
    HAVING NOT rowbranch.expressions_are_copied(any_value(x.adbin) FILTER (WHERE x.fixed = 0), any_value(x.adbin) FILTER (WHERE x.fixed = 5),
                                                any_value(x.adbin) FILTER (WHERE x.fixed = 2), any_value(x.adbin) FILTER (WHERE x.fixed = 7))
$$;

CREATE FUNCTION rowbranch.look_at_columns(relation regclass, fixed integer, OUT columns bigint, OUT not_null bigint, OUT generated boolean) RETURNS record
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_look_at_columns';

CREATE FUNCTION rowbranch.tables_to_look_at(tables rowbranch.enabled[]) RETURNS SETOF rowbranch.enabled
LANGUAGE sql STABLE AS $$
    SELECT e.*
      FROM unnest(tables) e
     CROSS JOIN LATERAL (
           SELECT min(seen.columns) <> max(seen.columns) OR bit_xor(seen.not_null) FILTER (WHERE relation.fixed IN (0, 2)) <> 0, bool_or(seen.generated)
             FROM (VALUES (e.relid, 0), (e.history, 5), (e.layer, 2), (e.layer_history, 7)) AS relation(relid, fixed)
            CROSS JOIN LATERAL rowbranch.look_at_columns(relation.relid, relation.fixed) AS seen(columns, not_null, generated)) AS columns(differ, generated)
     WHERE columns.differ
        OR e.relid IN (SELECT c.conrelid FROM pg_constraint c WHERE c.contype = 'n' AND NOT c.convalidated)
        OR columns.generated AND e.relid IN (SELECT o.relid FROM rowbranch.expressions_out_of_step(tables) o)
        OR e.relid IN (SELECT o.relid FROM rowbranch.keys_out_of_step(tables) o)
        OR e.relid IN (SELECT o.relid FROM rowbranch.checks_out_of_step(tables, with_not_null => false) o)
        OR e.relid IN (SELECT o.relid FROM rowbranch.layer_triggers_out_of_step(tables) o)
$$;

CREATE FUNCTION rowbranch.is_out_of_step(storage rowbranch.enabled) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT EXISTS (
           SELECT 1
             FROM rowbranch.enabled e
            WHERE e.relid = storage.relid AND e = storage
              AND (EXISTS (SELECT 1 FROM rowbranch.keys_out_of_step(ARRAY[storage]))
                   OR EXISTS (SELECT 1
                                FROM (VALUES (storage.history, 5), (storage.layer, 2), (storage.layer_history, 7)) AS relation_beside(relid, fixed)
                               CROSS JOIN LATERAL rowbranch.columns_out_of_step(storage.relid, relation_beside.relid, relation_beside.fixed))
                   OR EXISTS (SELECT 1 FROM rowbranch.not_null_out_of_step(storage.relid, storage.layer))
                   OR EXISTS (SELECT 1 FROM rowbranch.checks_out_of_step(ARRAY[storage]))
                   OR EXISTS (SELECT 1 FROM rowbranch.layer_triggers_out_of_step(ARRAY[storage]))))
$$;

CREATE FUNCTION rowbranch.is_asked_of_the_branches(storage rowbranch.enabled, may_add_a_key boolean) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT may_add_a_key AND EXISTS (SELECT 1 FROM rowbranch.keys_not_asked_yet(storage))
           OR (SELECT count(o.to_copy) > 0 FROM rowbranch.checks_out_of_step(ARRAY[storage]) o)
           OR EXISTS (SELECT 1 FROM rowbranch.not_null_out_of_step(storage.relid, storage.layer) o WHERE o.table_holds)
           OR EXISTS (SELECT 1 FROM rowbranch.keys_out_of_step(ARRAY[storage]))
           OR EXISTS (SELECT 1 FROM rowbranch.columns_out_of_step(storage.relid, storage.layer, 2) o WHERE o.kind = 'other')
$$;

CREATE FUNCTION rowbranch.bring_in_step(ahead_of_a_branch boolean, may_add_a_key boolean) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp SET plan_cache_mode = force_generic_plan AS $$
DECLARE
    tables rowbranch.enabled[];
    has_lost_its_storage boolean;
    unlogged regclass;
    not_held record;
    out_of_step rowbranch.enabled[];
    storage rowbranch.enabled;
    filled_in_every_row name[];
BEGIN
    WITH enabled AS MATERIALIZED (SELECT * FROM rowbranch.enabled_tables())
    SELECT ARRAY(SELECT ROW(e.*)::rowbranch.enabled FROM enabled e),
           EXISTS (SELECT 1 FROM pg_trigger recording
                    WHERE recording.tgfoid = 'rowbranch.record_history'::regproc AND recording.tgrelid NOT IN (SELECT unnest(ARRAY[e.relid, e.layer]) FROM enabled e)
                      AND (SELECT recorded.relnamespace FROM pg_class recorded WHERE recorded.oid = recording.tgrelid) <> 'rowbranch_storage'::regnamespace),
           (SELECT c.oid FROM pg_class c WHERE c.oid = ANY (ARRAY(SELECT e.relid::oid FROM enabled e)) AND c.relpersistence <> 'p' LIMIT 1)
      INTO tables, has_lost_its_storage, unlogged;
    IF has_lost_its_storage THEN
        RAISE EXCEPTION 'a relation that pg_rowbranch keeps beside a table cannot be dropped, renamed or moved on its own'
            USING ERRCODE = '2BP01', HINT = 'rowbranch.disable() of the table drops it.';
    END IF;
    IF unlogged IS NOT NULL THEN
        RAISE EXCEPTION 'table %, enabled for branching, cannot be made unlogged', unlogged USING ERRCODE = '0A000';
    END IF;
    SELECT * INTO not_held FROM rowbranch.keys_over_periods_not_held(ARRAY(SELECT e.relid FROM unnest(tables) e));
    IF FOUND THEN
        RAISE EXCEPTION 'table %, enabled for branching, cannot have the key "%" WITHOUT OVERLAPS, which its branches could not hold', not_held.relid, not_held.named
            USING ERRCODE = '0A000', HINT = 'A branch holds one of fewer than 32 columns whose operator classes come with PostgreSQL or with an extension, such as btree_gist.';
    END IF;
    out_of_step := ARRAY(SELECT e FROM rowbranch.tables_to_look_at(tables) e);
    IF cardinality(out_of_step) > 0 THEN
        out_of_step := ARRAY(SELECT e FROM unnest(out_of_step) e WHERE rowbranch.is_out_of_step(e) ORDER BY e.relid::oid);
        IF NOT ahead_of_a_branch AND EXISTS (SELECT 1 FROM unnest(out_of_step) e WHERE rowbranch.is_asked_of_the_branches(e, may_add_a_key)) THEN
            LOCK TABLE rowbranch.branch_list IN SHARE MODE;
        END IF;
        PERFORM rowbranch.hold_to_follow(e.layer) FROM unnest(out_of_step) e;
    END IF;
    FOREACH storage IN ARRAY out_of_step LOOP
        CONTINUE WHEN NOT rowbranch.is_out_of_step(storage);
        PERFORM rowbranch.drop_checks_out_of_step(storage);
        PERFORM rowbranch.drop_copy(storage.relid, s.to_drop)
           FROM rowbranch.copies_out_of_step(storage.relid, storage.history, storage.layer, storage.layer_history) AS s WHERE s.to_drop IS NOT NULL;
        filled_in_every_row := ARRAY(SELECT a.attname FROM rowbranch.columns_out_of_step(storage.relid, storage.layer, 2) o JOIN pg_attribute a ON a.attrelid = storage.relid AND a.attnum = o.attnum
                                      WHERE o.kind = 'added' AND a.atthasmissing);
        PERFORM rowbranch.follow_columns(storage);
        IF EXISTS (SELECT 1 FROM rowbranch.keys_out_of_step(ARRAY[storage]))
           OR EXISTS (SELECT 1
                        FROM (VALUES (storage.history, 5), (storage.layer, 2), (storage.layer_history, 7)) AS relation_beside(relid, fixed)
                       CROSS JOIN LATERAL rowbranch.columns_out_of_step(storage.relid, relation_beside.relid, relation_beside.fixed)) THEN
            IF ahead_of_a_branch THEN
                RAISE EXCEPTION 'table %, enabled for branching, was changed in a way that cannot be followed, and a branch cannot be made until another DDL statement has made its history again', storage.relid USING ERRCODE = '0A000';
            END IF;
            PERFORM rowbranch.refuse_columns_that_cannot_be_kept(storage.relid, storage.relid::text);
            PERFORM rowbranch.refuse_beside_a_branch(storage.relid, 'have its columns or its key changed this way',
                                                     'Merge the branches whose changes you want, drop every branch and every tag, and run the statement again.');
            PERFORM rowbranch.disable_body(storage.relid, storage.relid::text);
            PERFORM rowbranch.enable_body(storage.relid, storage.relid::text);
            PERFORM rowbranch.note_rows_without_history();
            tables := ARRAY(SELECT e FROM rowbranch.enabled_tables() e);
            SELECT e.* INTO storage FROM unnest(tables) e WHERE e.relid = storage.relid;
        END IF;
        PERFORM rowbranch.follow_not_null(storage, filled_in_every_row);
        PERFORM rowbranch.follow_checks(storage);
        PERFORM rowbranch.follow_triggers(storage, may_add_a_key);
    END LOOP;
    PERFORM rowbranch.give_to_the_owner_of(e.relid, beside.relid)
       FROM unnest(tables) e
      CROSS JOIN LATERAL unnest(ARRAY[e.history, e.layer, e.layer_history]) AS beside(relid)
      WHERE rowbranch.has_another_owner(beside.relid, e.relid);
    PERFORM rowbranch.refuse_values_held_twice(e.relid, out_of_step.to_copy)
       FROM unnest(tables) e
      CROSS JOIN LATERAL rowbranch.copies_out_of_step(e.relid, e.history, e.layer, e.layer_history) AS out_of_step
      WHERE out_of_step.unique_among_live_rows AND rowbranch.table_is_held(e.relid);
    PERFORM rowbranch.refuse_values_held_twice(e.relid, i.indexrelid)
       FROM unnest(tables) e
       JOIN pg_index i ON i.indrelid = e.relid AND (i.indisunique OR i.indisexclusion)
      WHERE rowbranch.is_an_index_made_now(i.indexrelid)
        AND EXISTS (SELECT 1
                      FROM rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) AS w
                      JOIN pg_class copy ON copy.relname = w.named
                      JOIN pg_index left_over ON left_over.indexrelid = copy.oid AND left_over.indrelid = e.layer AND left_over.indisvalid
                     WHERE w.indexrelid = i.indexrelid AND w.unique_among_live_rows AND NOT rowbranch.is_an_index_made_now(left_over.indexrelid));
    PERFORM CASE WHEN out_of_step.to_drop IS NULL
                 THEN rowbranch.copy_index(out_of_step.to_copy, out_of_step.beside, out_of_step.named, out_of_step.unique_among_live_rows, out_of_step.excludes_by, out_of_step.for_writes)
                 ELSE rowbranch.drop_copy(e.relid, out_of_step.to_drop) END
       FROM unnest(tables) e
      CROSS JOIN LATERAL rowbranch.copies_out_of_step(e.relid, e.history, e.layer, e.layer_history) AS out_of_step
      WHERE rowbranch.table_is_held(e.relid);
    PERFORM rowbranch.leave_applied_rows_out();
    PERFORM rowbranch.follow_columns_under_a_rule();
END
$$;

CREATE FUNCTION rowbranch.refuse_what_changed_meanwhile() RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    changed regclass;
BEGIN
    SELECT e.relid INTO changed
      FROM rowbranch.enabled_tables() e
     WHERE rowbranch.is_out_of_step(e)
        OR rowbranch.table_is_held(e.relid) AND EXISTS (SELECT 1 FROM rowbranch.copies_out_of_step(e.relid, e.history, e.layer, e.layer_history))
     ORDER BY e.relid::oid LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'table %, enabled for branching, was changed by a function that ran while the branches followed another statement', changed
            USING ERRCODE = '0A000', HINT = 'Change the table in a statement of its own, not in a function that an index, a constraint or a column calls.';
    END IF;
END
$$;

CREATE FUNCTION rowbranch.leave_applied_row_out() RETURNS trigger
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_leave_applied_row_out';

CREATE FUNCTION rowbranch.leave_applied_rows_out() RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    relation regclass;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_subscription s JOIN pg_database d ON d.oid = s.subdbid WHERE d.datname = current_database()) THEN
        RETURN;
    END IF;
    FOR relation IN SELECT c.oid FROM pg_class c
                     WHERE c.relkind = 'r' AND c.relnamespace IN ('rowbranch'::regnamespace, 'rowbranch_storage'::regnamespace)
                       AND NOT EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = c.oid AND t.tgfoid = 'rowbranch.leave_applied_row_out'::regproc) LOOP
        EXECUTE format('CREATE TRIGGER rowbranch_applied BEFORE INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW EXECUTE FUNCTION rowbranch.leave_applied_row_out()', relation);
        EXECUTE format('ALTER TABLE %s ENABLE ALWAYS TRIGGER rowbranch_applied', relation);
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.keep_in_step() RETURNS event_trigger
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_keep_in_step';

CREATE FUNCTION rowbranch.note_a_partition_taken_off() RETURNS event_trigger
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_note_a_partition_taken_off';

CREATE FUNCTION rowbranch.keep_what_is_beside_a_table() RETURNS event_trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_event_trigger_dropped_objects() AS dropped
                 JOIN pg_class tbl ON tbl.relname = dropped.address_names[2]
                 JOIN pg_namespace n ON n.oid = tbl.relnamespace AND n.nspname = dropped.address_names[1]
                WHERE dropped.object_type = 'trigger' AND dropped.address_names[3] = 'rowbranch_history_' || dropped.objid
                  AND pg_relation_filenode(tbl.oid) IS NOT NULL) THEN
        RAISE EXCEPTION 'a relation that pg_rowbranch keeps beside a table cannot be dropped, renamed or moved on its own'
            USING ERRCODE = '2BP01', HINT = 'rowbranch.disable() of the table drops it.';
    END IF;
END
$$;

CREATE FUNCTION rowbranch.keep_rewrites_from_branches() RETURNS event_trigger
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_keep_rewrites_from_branches';

CREATE FUNCTION rowbranch.forget_plans(layer_relation regclass) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_forget_plans';

CREATE FUNCTION rowbranch.raise_check_of_view(view_name text) RETURNS boolean
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_raise_check_of_view';

CREATE FUNCTION rowbranch.in_place_of_a_dropped_column(attlen smallint, attalign "char", attnum smallint) RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
    SELECT coalesce((SELECT filler FROM (VALUES (-1, 'i', $f$''::text$f$), (-1, 'd', $f$'{}'::bigint[]$f$), (1, 'c', 'false'), (2, 's', '0::smallint'), (4, 'i', '0'), (8, 'd', '0::bigint'),
                                                (16, 'c', $f$'00000000000000000000000000000000'::uuid$f$), (16, 'd', $f$'0'::interval$f$), (12, 'd', $f$'0:0+0'::timetz$f$), (64, 'c', $f$''::name$f$),
                                                (6, 'i', $f$'00:00:00:00:00:00'::macaddr$f$), (8, 'i', $f$'00:00:00:00:00:00:00:00'::macaddr8$f$), (6, 's', $f$'(0,0)'::tid$f$), (24, 'd', $f$'<(0,0),0>'::circle$f$),
                                                (32, 'd', $f$'(0,0),(0,0)'::box$f$)) AS fillers(width, alignment, filler)
                      WHERE width = attlen AND alignment = attalign::text), '0') || format(' AS rb_gone_%s', attnum);
$$;

CREATE FUNCTION rowbranch.read_sql(tbl regclass, pin bigint, layer_id integer, with_own_rows boolean DEFAULT true,
                                   layers_under integer[] DEFAULT '{}', pins_under bigint[] DEFAULT '{}', kept text DEFAULT 'all') RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    storage rowbranch.enabled;
    pins bigint[] := pin || pins_under;
    levels integer := cardinality(layers_under);
    table_columns text;
    history_columns text;
    layer_columns text;
    under_columns text;
    under_history_columns text;
    main_key text := rowbranch.key_list(tbl, 'rb_main.%I', ', ');
    history_key text := rowbranch.key_list(tbl, 'h.%I', ', ');
    under_key text := rowbranch.key_list(tbl, 'u.%I', ', ');
    under_history_key text := rowbranch.key_list(tbl, 'uh.%I', ', ');
    above_main text := '';
    above_history text := '';
    above_under text := '';
    above_under_history text := '';
    main_rows text;
    arms text[] := '{}';
BEGIN
    SELECT * INTO storage FROM rowbranch.enabled WHERE relid = tbl;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'table % is not enabled for branching', tbl USING ERRCODE = '55000';
    END IF;
    SELECT string_agg(CASE WHEN attisdropped THEN rowbranch.in_place_of_a_dropped_column(attlen, attalign, attnum) ELSE format('rb_main.%I', attname) END, ', ' ORDER BY attnum),
           string_agg(CASE WHEN attisdropped THEN rowbranch.in_place_of_a_dropped_column(attlen, attalign, attnum) ELSE format('h.%I', attname) END, ', ' ORDER BY attnum),
           string_agg(CASE WHEN attisdropped THEN rowbranch.in_place_of_a_dropped_column(attlen, attalign, attnum) ELSE format('l.%I', attname) END, ', ' ORDER BY attnum),
           string_agg(CASE WHEN attisdropped THEN rowbranch.in_place_of_a_dropped_column(attlen, attalign, attnum) ELSE format('u.%I', attname) END, ', ' ORDER BY attnum),
           string_agg(CASE WHEN attisdropped THEN rowbranch.in_place_of_a_dropped_column(attlen, attalign, attnum) ELSE format('uh.%I', attname) END, ', ' ORDER BY attnum)
      INTO table_columns, history_columns, layer_columns, under_columns, under_history_columns
      FROM pg_attribute
     WHERE attrelid = tbl AND attnum > 0;
    IF layer_id IS NOT NULL THEN
        IF with_own_rows THEN
            arms := arms || format('SELECT %s FROM %s l WHERE l.rb_layer = %s AND NOT l.rb_dead', layer_columns, storage.layer, layer_id);
        END IF;
        IF levels > 0 THEN
            above_main := ' AND ' || rowbranch.is_inherited_sql(NULL, NULL, storage.layer, layer_id, NULL, false, main_key);
        END IF;
        above_history := ' AND ' || rowbranch.is_inherited_sql(NULL, NULL, storage.layer, layer_id, NULL, false, history_key);
        above_under := ' AND ' || rowbranch.is_inherited_sql(NULL, NULL, storage.layer, layer_id, NULL, false, under_key);
        above_under_history := ' AND ' || rowbranch.is_inherited_sql(NULL, NULL, storage.layer, layer_id, NULL, false, under_history_key);
    END IF;
    FOR level IN 1 .. levels LOOP
        arms := arms || format('SELECT %s FROM %s u WHERE u.rb_layer = %s AND NOT u.rb_dead AND %s%s', under_columns, storage.layer, layers_under[level],
                               rowbranch.is_inherited_sql(storage.layer_history, layers_under[level], NULL, NULL, pins[level], false, under_key), above_under)
                     || format('SELECT %s FROM %s uh WHERE uh.rb_layer = %s AND %s AND NOT %s AND NOT uh.rb_absent AND NOT uh.rb_dead%s', under_history_columns, storage.layer_history,
                               layers_under[level], rowbranch.after_pin_sql('uh', 'died', pins[level]), rowbranch.after_pin_sql('uh', 'born', pins[level]), above_under_history);
        above_main := above_main || ' AND ' || rowbranch.is_inherited_sql(storage.layer_history, layers_under[level], storage.layer, layers_under[level], pins[level], true, main_key);
        above_history := above_history || ' AND ' || rowbranch.is_inherited_sql(storage.layer_history, layers_under[level], storage.layer, layers_under[level], pins[level], true, history_key);
        above_under := above_under || ' AND ' || rowbranch.is_inherited_sql(storage.layer_history, layers_under[level], storage.layer, layers_under[level], pins[level], true, under_key);
        above_under_history := above_under_history || ' AND ' || rowbranch.is_inherited_sql(storage.layer_history, layers_under[level], storage.layer, layers_under[level], pins[level], true, under_history_key);
    END LOOP;
    main_rows := format('SELECT %s FROM %s rb_main WHERE %s%s', table_columns, tbl,
                        rowbranch.is_inherited_sql(storage.history, NULL, CASE WHEN levels = 0 AND layer_id IS NOT NULL THEN storage.layer END, layer_id, pins[levels + 1], false, main_key), above_main);
    IF kept = 'in_main' THEN
        RETURN main_rows;
    END IF;
    IF kept = 'all' THEN
        arms := arms || main_rows;
    END IF;
    arms := arms || format('SELECT %s FROM %s h WHERE %s AND NOT %s AND NOT h.rb_absent%s', history_columns, storage.history,
                           rowbranch.after_pin_sql('h', 'died', pins[levels + 1]), rowbranch.after_pin_sql('h', 'born', pins[levels + 1]), above_history);
    RETURN array_to_string(arms, ' UNION ALL ');
END
$$;

CREATE FUNCTION rowbranch.after_pin_sql(record_alias text, stamp text, pin bigint) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    stored_pin rowbranch.pins;
BEGIN
    SELECT * INTO stored_pin FROM rowbranch.pins WHERE seq = pin;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'pin % does not exist', pin USING ERRCODE = '42704';
    END IF;
    RETURN format('(%1$s.rb_%2$s_seq > %3$s OR (%1$s.rb_%2$s_xid <> %4$L::xid8 AND NOT pg_visible_in_snapshot(%1$s.rb_%2$s_xid, %5$L::pg_snapshot)))',
                  record_alias, stamp, stored_pin.seq, stored_pin.xid, stored_pin.snapshot);
END
$$;

CREATE FUNCTION rowbranch.as_of_sql(tbl regclass, pin bigint) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT * FROM rowbranch.rows_as(%s, %L, ''pg_catalog, pg_temp'', true) AS as_of(%s)', quote_ident(current_user)::regrole::oid,
                  format('SELECT %s FROM (%s) AS as_of', string_agg(quote_ident(attname), ', ' ORDER BY attnum), rowbranch.read_sql(tbl, pin, NULL)),
                  string_agg(format('%I %s', attname, format_type(atttypid, atttypmod)), ', ' ORDER BY attnum))
      FROM pg_attribute
     WHERE attrelid = tbl AND attnum > 0 AND NOT attisdropped
$$;

CREATE SEQUENCE rowbranch.layer_seq;

CREATE TABLE rowbranch.branch_list (
    name text PRIMARY KEY,
    layer integer NOT NULL UNIQUE,
    source text NOT NULL,
    pin bigint NOT NULL,
    is_tag boolean NOT NULL DEFAULT false,
    layers_under integer[] NOT NULL DEFAULT '{}',
    pins_under bigint[] NOT NULL DEFAULT '{}',
    common_pin bigint,
    made_in_cluster bigint NOT NULL DEFAULT (pg_control_system()).system_identifier,
    tables_at_the_tag oid[],
    CHECK (is_tag = (tables_at_the_tag IS NOT NULL))
);

CREATE FUNCTION rowbranch.refuse_left_behind(branch text) RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    left_behind rowbranch.branch_list;
    kind text;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM rowbranch.kept_beside kept JOIN pg_class layer ON layer.relname = 'layer_' || kept.relid
                    WHERE layer.relnamespace = 'rowbranch_storage'::regnamespace AND kept.relid NOT IN (SELECT storage.relid FROM rowbranch.enabled_tables() storage)) THEN
        RETURN;
    END IF;
    SELECT * INTO left_behind
      FROM rowbranch.branch_list b
     WHERE b.name = coalesce(refuse_left_behind.branch, b.name) AND b.made_in_cluster <> (SELECT system_identifier FROM pg_control_system())
     ORDER BY EXISTS (SELECT 1 FROM rowbranch.branch_list made_from_it WHERE made_from_it.source = b.name), b.layer DESC LIMIT 1;
    IF FOUND THEN
        kind := CASE WHEN left_behind.is_tag THEN 'tag' ELSE 'branch' END;
        RAISE EXCEPTION '% "%" did not come through pg_upgrade', kind, left_behind.name
            USING ERRCODE = '55000', HINT = format('Drop it with rowbranch.drop_%s(%L), after the branches made from it, and enable the tables again.', kind, left_behind.name);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.branches_near_main(storage rowbranch.enabled, beside_another boolean) RETURNS TABLE (layer integer, compared integer)
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    rows_worth_a_lookup constant integer := 8;
    rows_worth_a_longer_question constant integer := 5000;
    branches bigint := (SELECT count(*) FROM rowbranch.branch_list b WHERE NOT b.is_tag);
    table_owner oid := (SELECT c.relowner FROM pg_class c WHERE c.oid = storage.relid);
BEGIN
    IF rows_worth_a_lookup * (pg_relation_size(storage.history) + pg_relation_size(storage.layer) + pg_relation_size(storage.layer_history)) > branches * pg_relation_size(storage.relid) THEN
        RETURN;
    END IF;
    RETURN QUERY
    WITH pinned AS MATERIALIZED (
        SELECT p.seq, p.xid, p.snapshot, row_number() OVER (ORDER BY p.seq) AS place
          FROM rowbranch.pins p
         WHERE p.seq IN (SELECT (b.pin || b.pins_under)[cardinality(b.pins_under) + 1] FROM rowbranch.branch_list b WHERE NOT b.is_tag)
    ), counted AS MATERIALIZED (
        SELECT c.*
          FROM (SELECT array_agg(p.seq ORDER BY p.place) AS seqs, array_agg(p.snapshot ORDER BY p.place) AS snapshots FROM pinned p) AS every
         CROSS JOIN LATERAL rowbranch.rows_as(table_owner,
                                              format('SELECT 1, d.pins_before, CASE WHEN NOT pg_visible_in_snapshot(d.rb_died_xid, p.snapshot) THEN d.rb_died_xid END, count(*)'
                                                     ' FROM (SELECT h.rb_died_xid, width_bucket(h.rb_died_seq - 1, %1$L::bigint[]) AS pins_before FROM %3$s h) AS d'
                                                     ' LEFT JOIN unnest(%2$L::pg_snapshot[]) WITH ORDINALITY AS p(snapshot, place) ON p.place = d.pins_before + 1 GROUP BY 2, 3'
                                                     ' UNION ALL SELECT 2, l.rb_layer, NULL, count(*) FROM %4$s l GROUP BY 2', every.seqs, every.snapshots, storage.history, storage.layer),
                                              'pg_catalog, pg_temp', true) AS c(kind integer, place integer, not_seen_by_the_next_pin xid8, held bigint)
    ), after_each_pin AS (
        SELECT p.seq, coalesce(sum(c.held), 0) AS held
          FROM pinned p
          LEFT JOIN counted c ON c.kind = 1 AND (c.place >= p.place OR c.not_seen_by_the_next_pin <> p.xid AND NOT pg_visible_in_snapshot(c.not_seen_by_the_next_pin, p.snapshot))
         GROUP BY p.seq
    ), apart AS (
        SELECT b.layer, b.layers_under, p.held + coalesce((SELECT sum(c.held) FROM counted c WHERE c.kind = 2 AND c.place = ANY (b.layer || b.layers_under)), 0) AS held
          FROM rowbranch.branch_list b
          JOIN after_each_pin p ON p.seq = (b.pin || b.pins_under)[cardinality(b.pins_under) + 1]
         WHERE NOT b.is_tag
    ), main AS MATERIALIZED (
        SELECT found.held
          FROM rowbranch.rows_as(table_owner,
                                 format('SELECT count(*) FROM (SELECT FROM %s LIMIT %s) AS rb_main', storage.relid,
                                        (SELECT rows_worth_a_lookup * 2 * max(a.held) + rows_worth_a_longer_question FROM apart a)),
                                 'pg_catalog, pg_temp', true) AS found(held bigint)
    ), nearest AS (
        SELECT a.layer, a.held FROM apart a WHERE beside_another AND a.layers_under = '{}' ORDER BY a.held, a.layer LIMIT 1
    )
    SELECT a.layer, n.layer
      FROM apart a CROSS JOIN main m LEFT JOIN nearest n ON true
     WHERE (NOT beside_another OR a.layer <> n.layer) AND rows_worth_a_lookup * (a.held + coalesce(n.held, 0)) + rows_worth_a_longer_question <= m.held;
END
$$;

CREATE TYPE rowbranch.row_image;

CREATE FUNCTION rowbranch.refuse_a_written_image(cstring) RETURNS rowbranch.row_image
LANGUAGE c IMMUTABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_refuse_a_written_image';

CREATE FUNCTION rowbranch.show_image(rowbranch.row_image) RETURNS cstring
LANGUAGE internal IMMUTABLE STRICT AS 'byteaout';

CREATE TYPE rowbranch.row_image (
    INPUT = rowbranch.refuse_a_written_image,
    OUTPUT = rowbranch.show_image,
    ALIGNMENT = double,
    STORAGE = extended
);

CREATE FUNCTION rowbranch.image_of(record) RETURNS rowbranch.row_image
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_image_of';

CREATE FUNCTION rowbranch.is_row_of_image(image rowbranch.row_image, row_now record, columns_left_out text[]) RETURNS boolean
LANGUAGE c STABLE STRICT PARALLEL SAFE AS 'MODULE_PATHNAME', 'rowbranch_is_row_of_image';

CREATE FUNCTION rowbranch.is_row_shown(row_now record, shown jsonb, columns_left_out text[]) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_row_shown';

CREATE FUNCTION rowbranch.same_values(record, record) RETURNS boolean
LANGUAGE c STABLE STRICT PARALLEL SAFE AS 'MODULE_PATHNAME', 'rowbranch_same_values';

CREATE FUNCTION rowbranch.key_under_fixed_settings(record) RETURNS jsonb
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_key_under_fixed_settings';

CREATE FUNCTION rowbranch.row_as_listed(record) RETURNS jsonb
LANGUAGE c STABLE STRICT PARALLEL SAFE AS 'MODULE_PATHNAME', 'rowbranch_row_as_listed';

CREATE FUNCTION rowbranch.row_as_seen(record) RETURNS jsonb
LANGUAGE c STABLE STRICT PARALLEL SAFE AS 'MODULE_PATHNAME', 'rowbranch_row_as_seen';

CREATE FUNCTION rowbranch.recorded_key_sql(tbl regclass, read_as text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('rowbranch.key_under_fixed_settings((SELECT rb_key FROM (SELECT %s) AS rb_key))', rowbranch.key_list(tbl, read_as || '.%1$I', ', '))
$$;

CREATE TABLE rowbranch.decisions (
    taker text,
    giver text,
    tbl oid,
    pk jsonb,
    seen jsonb,
    seen_image rowbranch.row_image,
    not_seen smallint[] NOT NULL DEFAULT '{}',
    is_written_back boolean DEFAULT false,
    was_changed_by_the_giver boolean,
    columns_taken smallint[],
    columns_decided smallint[],
    was_gone_here boolean,
    is_refused boolean NOT NULL DEFAULT false,
    PRIMARY KEY (taker, giver, tbl, pk, is_written_back)
);

CREATE TABLE rowbranch.merge_rule_list (
    tbl oid,
    attnum smallint,
    schema_name name NOT NULL,
    table_name name NOT NULL,
    column_name name NOT NULL,
    rule text NOT NULL,
    PRIMARY KEY (tbl, attnum)
);
GRANT SELECT ON rowbranch.merge_rule_list TO PUBLIC;
SELECT pg_extension_config_dump('rowbranch.merge_rule_list', '');

CREATE FUNCTION rowbranch.find_the_column_of_a_rule() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    SELECT a.attrelid, a.attnum INTO NEW.tbl, NEW.attnum
      FROM pg_attribute a
      JOIN pg_class c ON c.oid = a.attrelid
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = NEW.schema_name AND c.relname = NEW.table_name AND a.attname = NEW.column_name;
    RETURN CASE WHEN FOUND THEN NEW END;
END
$$;

CREATE TRIGGER find_the_column BEFORE INSERT ON rowbranch.merge_rule_list
    FOR EACH ROW EXECUTE FUNCTION rowbranch.find_the_column_of_a_rule();

CREATE FUNCTION rowbranch.follow_columns_under_a_rule() RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    DELETE FROM rowbranch.merge_rule_list r
     WHERE NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = r.tbl AND a.attnum = r.attnum AND NOT a.attisdropped);
    UPDATE rowbranch.merge_rule_list r
       SET schema_name = n.nspname, table_name = c.relname, column_name = a.attname
      FROM pg_attribute a
      JOIN pg_class c ON c.oid = a.attrelid
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE a.attrelid = r.tbl AND a.attnum = r.attnum AND (r.schema_name, r.table_name, r.column_name) <> (n.nspname, c.relname, a.attname);
END
$$;

CREATE FUNCTION rowbranch.set_merge_rule(tbl regclass, column_name name, rule text) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.set_merge_rule_body(tbl regclass, column_name name, rule text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    ruled record;
BEGIN
    IF pg_has_role(caller, (SELECT c.relowner FROM pg_class c WHERE c.oid = tbl), 'USAGE') IS NOT TRUE THEN
        RAISE EXCEPTION 'must be owner of table %', coalesce((SELECT c.relname::text FROM pg_class c WHERE c.oid = tbl), tbl::text, 'NULL') USING ERRCODE = '42501';
    END IF;
    IF rule NOT IN ('mine', 'sum') THEN
        RAISE EXCEPTION 'merge rule "%" does not exist', rule
            USING ERRCODE = 'RB400', HINT = 'The rules are ''mine'' and ''sum''. NULL takes the rule of a column away.';
    END IF;
    EXECUTE format('LOCK TABLE %s IN SHARE UPDATE EXCLUSIVE MODE', tbl);
    LOCK TABLE rowbranch.merge_rule_list IN EXCLUSIVE MODE;
    IF NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = tbl) THEN
        RAISE EXCEPTION 'table % is not enabled for branching', tbl USING ERRCODE = 'RB400';
    END IF;
    SELECT n.nspname, c.relname, a.attnum, a.attgenerated <> '' AS is_generated,
           EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = tbl AND i.indisprimary AND a.attnum = ANY ((i.indkey::smallint[])[0:i.indnkeyatts - 1])) AS is_in_the_key
      INTO ruled
      FROM pg_attribute a
      JOIN pg_class c ON c.oid = a.attrelid
      JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE a.attrelid = tbl AND a.attnum > 0 AND a.attname = set_merge_rule_body.column_name;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'column "%" of table % does not exist', set_merge_rule_body.column_name, tbl USING ERRCODE = '42703';
    END IF;
    IF ruled.is_in_the_key THEN
        RAISE EXCEPTION 'column "%" is in the primary key of table %, which a merge finds the rows by', set_merge_rule_body.column_name, tbl USING ERRCODE = 'RB400';
    END IF;
    IF ruled.is_generated THEN
        RAISE EXCEPTION 'column "%" of table % is generated, and a merge computes it from the merged row', set_merge_rule_body.column_name, tbl USING ERRCODE = 'RB400';
    END IF;
    IF rule = 'sum' AND rowbranch.what_keeps_from_adding_up(tbl, ruled.attnum) IS NOT NULL THEN
        RAISE EXCEPTION 'a merge cannot add up column "%" of table %', set_merge_rule_body.column_name, tbl
            USING ERRCODE = 'RB400', DETAIL = rowbranch.what_keeps_from_adding_up(tbl, ruled.attnum);
    END IF;
    DELETE FROM rowbranch.merge_rule_list r WHERE r.tbl = set_merge_rule_body.tbl AND r.attnum = ruled.attnum;
    IF rule IS NOT NULL THEN
        INSERT INTO rowbranch.merge_rule_list (schema_name, table_name, column_name, rule) VALUES (ruled.nspname, ruled.relname, set_merge_rule_body.column_name, rule);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.merge_rules() RETURNS TABLE (tbl regclass, column_name name, rule text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
    SELECT a.attrelid::regclass, a.attname, r.rule
      FROM rowbranch.merge_rule_list r
      JOIN pg_attribute a ON a.attrelid = r.tbl AND a.attnum = r.attnum AND NOT a.attisdropped
$$;

CREATE TYPE rowbranch.bound_role;

CREATE FUNCTION rowbranch.bound_role_in(cstring) RETURNS rowbranch.bound_role
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_bound_role_in';

CREATE FUNCTION rowbranch.bound_role_out(rowbranch.bound_role) RETURNS cstring
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_bound_role_out';

CREATE TYPE rowbranch.bound_role (
    INPUT = rowbranch.bound_role_in,
    OUTPUT = rowbranch.bound_role_out,
    ALIGNMENT = int4,
    STORAGE = plain
);

CREATE FUNCTION rowbranch.as_bound_role(role oid) RETURNS rowbranch.bound_role
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_as_bound_role';

CREATE FUNCTION rowbranch.role_of(role rowbranch.bound_role) RETURNS oid
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_role_of';

CREATE FUNCTION rowbranch.goes_by_name(role rowbranch.bound_role) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_goes_by_name';

CREATE TABLE rowbranch.role_bindings (
    role rowbranch.bound_role NOT NULL,
    branch text NOT NULL
);
ALTER TABLE rowbranch.role_bindings REPLICA IDENTITY FULL;
GRANT SELECT ON rowbranch.role_bindings TO PUBLIC;
SELECT pg_extension_config_dump('rowbranch.role_bindings', '');

CREATE FUNCTION rowbranch.forget_bindings() RETURNS trigger
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_forget_bindings';

CREATE TRIGGER forget_bindings AFTER INSERT OR UPDATE OR DELETE OR TRUNCATE ON rowbranch.role_bindings
    FOR EACH STATEMENT EXECUTE FUNCTION rowbranch.forget_bindings();
ALTER TABLE rowbranch.role_bindings ENABLE ALWAYS TRIGGER forget_bindings;

CREATE FUNCTION rowbranch.bind_role(role regrole, branch text) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.bind_role_body(role regrole, branch text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    is_superuser boolean := (SELECT r.rolsuper FROM pg_roles r WHERE r.oid = bind_role_body.role);
    is_tag boolean := (SELECT b.is_tag FROM rowbranch.branch_list b WHERE b.name = bind_role_body.branch);
BEGIN
    IF is_superuser IS NULL THEN
        RAISE EXCEPTION 'role % does not exist', coalesce(role::text, 'NULL') USING ERRCODE = '42704';
    END IF;
    IF is_superuser THEN
        RAISE EXCEPTION 'role % is a superuser, which cannot be bound to a branch', role USING ERRCODE = 'RB400';
    END IF;
    IF is_tag THEN
        RAISE EXCEPTION 'tag "%" cannot be written, so no role can be bound to it', branch USING ERRCODE = 'RB400';
    END IF;
    IF is_tag IS NULL AND branch IS DISTINCT FROM 'main' THEN
        RAISE EXCEPTION 'branch "%" does not exist', coalesce(branch, 'NULL') USING ERRCODE = 'RB404';
    END IF;
    LOCK TABLE rowbranch.role_bindings IN SHARE ROW EXCLUSIVE MODE;
    DELETE FROM rowbranch.role_bindings b WHERE rowbranch.role_of(b.role) = bind_role_body.role;
    UPDATE rowbranch.role_bindings b SET role = rowbranch.as_bound_role(rowbranch.role_of(b.role)) WHERE NOT rowbranch.goes_by_name(b.role);
    INSERT INTO rowbranch.role_bindings VALUES (rowbranch.as_bound_role(bind_role_body.role), bind_role_body.branch);
END
$$;

CREATE FUNCTION rowbranch.unbind_role(role regrole) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.unbind_role_body(role regrole, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    DELETE FROM rowbranch.role_bindings b WHERE rowbranch.role_of(b.role) = unbind_role_body.role;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'role % is not bound to a branch', coalesce(role::text, 'NULL') USING ERRCODE = 'RB400';
    END IF;
END
$$;

CREATE FUNCTION rowbranch.unbind_role_by_name(role name) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.unbind_role_by_name_body(role name, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    DELETE FROM rowbranch.role_bindings b WHERE rowbranch.goes_by_name(b.role) AND b.role::text = unbind_role_by_name_body.role::text;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'no binding goes by the name "%"', coalesce(role, 'NULL') USING ERRCODE = 'RB400';
    END IF;
END
$$;

CREATE FUNCTION rowbranch.bound_roles() RETURNS TABLE (role name, branch text, goes_by_name boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
    SELECT b.role::text::name, b.branch, rowbranch.goes_by_name(b.role)
      FROM rowbranch.role_bindings b
     ORDER BY 1, 2, 3
$$;

CREATE FUNCTION rowbranch.is_decided_sql(taker text, giver text, tbl regclass, read_as text, row_of_the_giver text, goes_by_the_rules boolean DEFAULT true, clashing text DEFAULT 'rb_clash', refused_too boolean DEFAULT true) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('EXISTS (SELECT 1 FROM rowbranch.decisions rb_d WHERE NOT rb_d.is_written_back AND rb_d.taker = %L AND rb_d.giver = %L AND rb_d.tbl = %s'
                  ' AND rb_d.pk = %s AND rb_d.not_seen <@ %8$L::smallint[] AND CASE WHEN rb_d.is_refused THEN %10$s ELSE (rb_d.seen_image IS NULL'
                  ' OR rowbranch.is_row_of_image(rb_d.seen_image, %5$s.%6$s, %7$L))%9$s END OFFSET 0)',
                  taker, giver, tbl::oid, rowbranch.recorded_key_sql(tbl, read_as), read_as, row_of_the_giver, left_out.names,
                  ARRAY(SELECT a.attnum FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum > 0 AND (a.attisdropped OR a.attname = ANY (left_out.names))),
                  CASE WHEN clashing IS NOT NULL THEN format(' AND CASE WHEN %1$s.%2$s IS NULL THEN rb_d.was_gone_here = (%1$s.%3$s IS NOT DISTINCT FROM NULL)'
                         ' ELSE %4$s <@ rb_d.columns_decided END',
                         read_as, clashing, CASE row_of_the_giver WHEN 'rb_now' THEN 'rb_parent' ELSE 'rb_now' END, rowbranch.numbers_of_columns_sql(tbl, read_as || '.' || clashing)) END,
                  CASE WHEN refused_too THEN rowbranch.is_still_the_row_refused_sql(read_as || '.' || row_of_the_giver) ELSE 'false' END)
      FROM (SELECT CASE WHEN goes_by_the_rules THEN rowbranch.columns_by_rule(tbl, true) ELSE '{}' END) AS left_out(names)
$$;

CREATE FUNCTION rowbranch.keep_in_step_ahead_of_a_branch() RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_keep_in_step_ahead_of_a_branch';

CREATE FUNCTION rowbranch.make_view_of_a_branch(layer_id integer) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_make_view_of_a_branch';

CREATE FUNCTION rowbranch.create_branch(branch text, source text DEFAULT 'main') RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.create_branch_body(branch text, source text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    layer_id integer := rowbranch.next_layer();
    parent rowbranch.branch_list;
    layers_of_the_source integer[] := '{}';
    pins_of_the_source bigint[] := '{}';
BEGIN
    IF branch IS NULL OR branch = '' THEN
        RAISE EXCEPTION 'a branch name cannot be empty or NULL' USING ERRCODE = 'RB400';
    END IF;
    IF branch = 'main' OR EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.name = branch) THEN
        RAISE EXCEPTION 'branch "%" already exists', branch USING ERRCODE = 'RB400';
    END IF;
    PERFORM pg_current_xact_id();
    IF pg_snapshot_xmin(pg_current_snapshot()) = pg_current_xact_id() AND NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE NOT b.is_tag) THEN
        DELETE FROM rowbranch.without_keys noted WHERE noted.ctid = ANY (ARRAY(SELECT free.ctid FROM rowbranch.without_keys free FOR UPDATE SKIP LOCKED));
    END IF;
    PERFORM rowbranch.keep_in_step_ahead_of_a_branch();
    IF create_branch_body.source <> 'main' THEN
        UPDATE rowbranch.branch_list b SET name = b.name WHERE b.name = create_branch_body.source RETURNING * INTO parent;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'branch "%" does not exist', create_branch_body.source USING ERRCODE = 'RB404';
        END IF;
        IF parent.is_tag THEN
            RAISE EXCEPTION 'a branch at a tag is not supported yet' USING ERRCODE = '0A000';
        END IF;
        PERFORM rowbranch.refuse_left_behind(create_branch_body.source);
        layers_of_the_source := parent.layer || parent.layers_under;
        pins_of_the_source := parent.pin || parent.pins_under;
    END IF;
    INSERT INTO rowbranch.branch_list (name, layer, source, pin, layers_under, pins_under)
    VALUES (branch, layer_id, create_branch_body.source, rowbranch.take_pin(), layers_of_the_source, pins_of_the_source);
    PERFORM rowbranch.make_view_of_a_branch(layer_id);
    PERFORM rowbranch.bind_to_table(format('rowbranch.branch_%s', layer_id)::regclass, 'rowbranch.branch_list'::regclass);
    PERFORM rowbranch.refuse_keys_left_to_the_commit(create_branch_body.branch);
    PERFORM rowbranch.refuse_values_left_to_the_commit(create_branch_body.branch);
END
$$;

CREATE FUNCTION rowbranch.drop_view_of_a_branch(layer_id integer) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_drop_view_of_a_branch';

CREATE FUNCTION rowbranch.drop_branch(branch text) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.drop_branch_body(branch text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    dropped rowbranch.branch_list;
    storage rowbranch.enabled;
BEGIN
    IF branch = 'main' THEN
        RAISE EXCEPTION 'main cannot be dropped' USING ERRCODE = 'RB400';
    END IF;
    SELECT * INTO dropped FROM rowbranch.branch_list b WHERE b.name = branch;
    FOR storage IN SELECT * FROM rowbranch.enabled_tables() LOOP
        CONTINUE WHEN rowbranch.has_rows_of(storage.layer, dropped.layer) IS NOT TRUE;
        CONTINUE WHEN NOT rowbranch.has_changes_read_by_a_drop(storage.relid, caller);
        PERFORM rowbranch.hold(storage.relid, false);
    END LOOP;
    PERFORM rowbranch.lock_branches_of_one_branch_of_main(branch);
    SELECT * INTO dropped FROM rowbranch.branch_list b WHERE b.name = branch FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'branch "%" does not exist', branch USING ERRCODE = 'RB404';
    END IF;
    IF dropped.is_tag THEN
        RAISE EXCEPTION 'there is no branch "%", but a tag of that name', branch USING ERRCODE = 'RB404';
    END IF;
    EXECUTE format('LOCK TABLE rowbranch.branch_%s IN ACCESS EXCLUSIVE MODE', dropped.layer);
    PERFORM rowbranch.refuse_rows_newer_than_the_snapshot(branch, dropped.layer);
    PERFORM rowbranch.require_the_rights_to_drop(dropped, caller, caller_path);
    IF EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.source = branch) THEN
        RAISE EXCEPTION 'branch "%" has branches made from it', branch USING ERRCODE = 'RB400';
    END IF;
    DELETE FROM rowbranch.branch_list b WHERE b.name = branch;
    PERFORM rowbranch.unbind_from_table(format('rowbranch.branch_%s', dropped.layer)::regclass);
    PERFORM rowbranch.drop_view_of_a_branch(dropped.layer);
    DELETE FROM rowbranch.decisions d WHERE branch IN (d.taker, d.giver);
    PERFORM rowbranch.drop_what_no_branch_reads(dropped.layer || dropped.layers_under, array_remove(dropped.common_pin || (dropped.pin || dropped.pins_under), NULL));
END
$$;

CREATE FUNCTION rowbranch.has_changes_read_by_a_drop(tbl oid, caller oid) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT rowbranch.is_policed(tbl, caller) OR NOT has_table_privilege(caller, tbl, 'DELETE') OR NOT has_schema_privilege(caller, (SELECT c.relnamespace FROM pg_class c WHERE c.oid = tbl), 'USAGE')
$$;

CREATE FUNCTION rowbranch.refuse_rows_newer_than_the_snapshot(branch text, layer_id integer) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_refuse_rows_newer_than_the_snapshot';

CREATE FUNCTION rowbranch.require_the_rights_to_drop(dropped rowbranch.branch_list, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    held rowbranch.enabled;
    is_refused boolean;
BEGIN
    PERFORM set_config('rowbranch.branch', dropped.name, true);
    FOR held IN SELECT * FROM rowbranch.held_tables(dropped, caller, 'drop_branch') LOOP
        CONTINUE WHEN rowbranch.is_only_locked(held.relid, dropped, caller, caller_path);
        IF NOT has_schema_privilege(caller, (SELECT c.relnamespace FROM pg_class c WHERE c.oid = held.relid), 'USAGE') THEN
            RAISE EXCEPTION 'permission denied for schema %', (SELECT n.nspname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.oid = held.relid)
                USING ERRCODE = '42501', DETAIL = format('drop_branch(%L) would delete rows of a table in this schema.', dropped.name);
        END IF;
        IF NOT has_table_privilege(caller, held.relid::oid, 'DELETE') THEN
            RAISE EXCEPTION 'permission denied for table %', (SELECT c.relname FROM pg_class c WHERE c.oid = held.relid)
                USING ERRCODE = '42501', DETAIL = format('drop_branch(%L) would delete rows of this table.', dropped.name);
        END IF;
        CONTINUE WHEN NOT rowbranch.is_policed(held.relid, caller);
        SELECT found.is_any INTO is_refused
          FROM rowbranch.rows_as(caller, format('SELECT EXISTS (SELECT 1 FROM (%s) x WHERE NOT x.rb_gone AND NOT %s)',
                                                CASE WHEN NOT rowbranch.may_read(held.relid, caller)
                                                     THEN format('SELECT l.rb_dead AS rb_gone, ROW(%s)::%s AS rb_now FROM %s l WHERE l.rb_layer = %s',
                                                                 rowbranch.column_list(held.relid, 'l.%I', 'carried'), held.relid, held.layer, dropped.layer)
                                                     ELSE rowbranch.changes_sql(held.relid, dropped, false) END,
                                                rowbranch.passes_sql(held.relid, caller, 'dropped', '(x.rb_now).%I')), caller_path, true, past_rights => true) AS found(is_any boolean);
        IF is_refused THEN
            PERFORM rowbranch.refuse_rows_kept_from_the_role(held.relid, format('drop_branch(%L) would delete', dropped.name));
        END IF;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.lock_branches_of_one_branch_of_main(branch text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    first_under_main text;
    locked text;
BEGIN
    LOOP
        WITH RECURSIVE line AS (
            SELECT b.name, b.source FROM rowbranch.branch_list b WHERE b.name = branch
            UNION ALL
            SELECT up.name, up.source FROM line JOIN rowbranch.branch_list up ON up.name = line.source)
        SELECT line.name INTO first_under_main FROM line WHERE line.source = 'main';
        EXIT WHEN first_under_main IS NULL OR first_under_main = locked;
        UPDATE rowbranch.branch_list b SET name = b.name WHERE b.name = first_under_main;
        locked := first_under_main;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.delete_versions_not_read() RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_delete_versions_not_read';

CREATE FUNCTION rowbranch.drop_what_no_branch_reads(layers integer[], pins bigint[]) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    unread_layer integer;
BEGIN
    FOR unread_layer IN SELECT l.layer FROM unnest(layers) AS l(layer)
                         WHERE NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.layer = l.layer OR l.layer = ANY (b.layers_under)) LOOP
        PERFORM rowbranch.empty_layer(unread_layer);
    END LOOP;
    DELETE FROM rowbranch.pins p
     WHERE p.seq = ANY (pins)
       AND NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.pin = p.seq OR p.seq = ANY (b.pins_under));
    PERFORM rowbranch.delete_versions_not_read();
END
$$;

CREATE FUNCTION rowbranch.hold(relation regclass, to_write boolean) RETURNS boolean
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_hold';

CREATE FUNCTION rowbranch.snapshot_is_outdated() RETURNS boolean
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_snapshot_is_outdated';

CREATE FUNCTION rowbranch.has_rows_of(layer regclass, layer_id integer) RETURNS boolean
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_has_rows_of';

CREATE FUNCTION rowbranch.has_rows_died_after(history regclass, layer_id integer, seq bigint, xid xid8, snapshot pg_snapshot) RETURNS boolean
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_has_rows_died_after';

CREATE FUNCTION rowbranch.enabled_tables() RETURNS SETOF rowbranch.enabled
LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_enabled_tables';

CREATE FUNCTION rowbranch.hold_changed_tables(branch text, by_the_source_too boolean, to_write boolean) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    storage rowbranch.enabled;
    changed rowbranch.branch_list;
    parent rowbranch.branch_list;
    changed_tables regclass[] := '{}';
BEGIN
    SELECT * INTO changed FROM rowbranch.branch_list b WHERE b.name = hold_changed_tables.branch;
    SELECT * INTO parent FROM rowbranch.branch_list b WHERE b.name = changed.source;
    FOR storage IN SELECT * FROM rowbranch.enabled_tables() LOOP
        IF rowbranch.has_rows_of(storage.layer, changed.layer)
           OR (by_the_source_too AND rowbranch.is_changed_under(storage, changed, 0, parent.layer || parent.layers_under, parent.pin || parent.pins_under)) THEN
            PERFORM rowbranch.hold(storage.relid, to_write);
            changed_tables := changed_tables || storage.relid;
        END IF;
    END LOOP;
    PERFORM rowbranch.hold_tables_below(changed_tables);
END
$$;

CREATE FUNCTION rowbranch.hold_tables_below(tables regclass[]) RETURNS void
LANGUAGE sql STABLE AS $$
    WITH RECURSIVE below(tbl) AS (
        SELECT tbl::oid FROM unnest(tables) AS tbl UNION SELECT c.conrelid FROM below JOIN rowbranch.keys_that_take_rows_along() c ON c.confrelid = below.tbl)
    SELECT rowbranch.hold(tbl, false) FROM below WHERE tbl <> ALL (tables)
$$;

CREATE FUNCTION rowbranch.held_tables(changed rowbranch.branch_list, caller oid, call text, among regclass[] DEFAULT NULL) RETURNS SETOF rowbranch.enabled
LANGUAGE plpgsql STABLE AS $$
DECLARE
    storage rowbranch.enabled;
    writes_the_table boolean := call IN ('merge', 'merge_from');
BEGIN
    FOR storage IN SELECT * FROM rowbranch.enabled_tables() LOOP
        CONTINUE WHEN storage.relid <> ALL (among) OR NOT rowbranch.has_rows_of(storage.layer, changed.layer);
        IF call = 'drop_branch' THEN
            PERFORM rowbranch.refuse_a_key_compared_by_names(storage.relid, caller);
        END IF;
        CONTINUE WHEN call = 'drop_branch' AND NOT rowbranch.has_changes_read_by_a_drop(storage.relid, caller);
        CONTINUE WHEN NOT rowbranch.hold(storage.relid, writes_the_table);
        IF call IN ('diff', 'conflicts', 'conflicts_from') AND rowbranch.snapshot_is_outdated() THEN
            RETURN NEXT storage;
            CONTINUE;
        END IF;
        PERFORM rowbranch.refuse_a_key_compared_by_names(storage.relid, caller);
        IF call NOT IN ('diff', 'drop_branch') THEN
            PERFORM rowbranch.refuse_a_sum_that_cannot_be_made(storage.relid);
        END IF;
        RETURN NEXT storage;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.refuse_a_key_compared_by_names(tbl regclass, caller oid) RETURNS void
LANGUAGE plpgsql STABLE AS $$
BEGIN
    IF rowbranch.is_read_past(tbl, caller)
       AND (SELECT bool_or(rowbranch.is_compared_by_names(a.atttypid)) FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum = ANY (rowbranch.columns_of_the_key(tbl))) THEN
        PERFORM rowbranch.refuse_the_key(tbl);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.refuse_keys_compared_by_names_beside(tbl regclass, caller oid, taker text, deletes boolean, inserts boolean, updated text[]) RETURNS void
LANGUAGE plpgsql STABLE AS $$
DECLARE
    reached record;
BEGIN
    FOR reached IN
        WITH RECURSIVE written(relid, change, columns, fires_triggers) AS (
            SELECT tbl::oid, 'deleted', '{}'::smallint[], false WHERE deletes
             UNION ALL
            SELECT tbl::oid, 'inserted', '{}', false WHERE inserts
             UNION ALL
            SELECT tbl::oid, 'updated', ARRAY(SELECT a.attnum FROM pg_attribute a WHERE a.attrelid = tbl AND a.attname = ANY (updated)), false WHERE cardinality(updated) > 0
             UNION
            SELECT c.conrelid, 'updated', c.conkey, true
              FROM written w JOIN pg_constraint c ON c.contype = 'f' AND c.confrelid = w.relid
             WHERE w.change = 'updated' AND c.confupdtype NOT IN ('a', 'r') AND rowbranch.may_set_one_of(w.relid, w.columns, c.confkey, w.fires_triggers)
        ), asked(relid, columns, operators, acts) AS (
            SELECT c.conrelid, c.conkey, c.conpfeqop, w.change = 'deleted' AND c.confdeltype <> 'a' OR w.change = 'updated' AND c.confupdtype <> 'a'
              FROM written w JOIN pg_constraint c ON c.contype = 'f' AND c.confrelid = w.relid
             WHERE w.change = 'deleted' OR w.change = 'updated' AND rowbranch.may_set_one_of(w.relid, w.columns, c.confkey, w.fires_triggers)
             UNION ALL
            SELECT c.confrelid, c.confkey, c.conpfeqop, false
              FROM written w JOIN pg_constraint c ON c.contype = 'f' AND c.conrelid = w.relid
             WHERE w.change = 'inserted' OR w.change = 'updated' AND rowbranch.may_set_one_of(w.relid, w.columns, c.conkey, w.fires_triggers)
        )
        SELECT a.relid, a.columns, a.operators, (a.acts OR taker <> 'main') AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = a.relid) AS compares_the_whole_key
          FROM asked a WHERE rowbranch.is_read_past(a.relid, caller)
    LOOP
        IF reached.compares_the_whole_key THEN
            PERFORM rowbranch.refuse_a_key_compared_by_names(reached.relid, caller);
        ELSIF EXISTS (SELECT 1 FROM unnest(reached.columns, reached.operators) AS k(attnum, operator) JOIN pg_attribute a ON a.attrelid = reached.relid AND a.attnum = k.attnum
                       WHERE k.attnum = ANY (rowbranch.columns_of_the_key(reached.relid))
                         AND (rowbranch.is_compared_by_names(a.atttypid) OR rowbranch.is_given_to_names_by(a.atttypid, k.operator))) THEN
            PERFORM rowbranch.refuse_the_key(reached.relid);
        END IF;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.refuse_the_key(tbl regclass) RETURNS void
LANGUAGE plpgsql STABLE AS $$
BEGIN
    RAISE EXCEPTION 'the key of table "%" cannot be compared for this role', (SELECT c.relname FROM pg_class c WHERE c.oid = tbl)
        USING ERRCODE = '0A000', DETAIL = 'Row-level security applies to the role, or it lacks SELECT, INSERT, UPDATE or DELETE on the table, and the function that compares a type in the key is written neither in C nor internal: it could call one that the role made.',
              HINT = 'A superuser can make this call, or a role with SELECT, INSERT, UPDATE and DELETE on the table to which no policy applies.';
END
$$;

CREATE FUNCTION rowbranch.is_read_past(tbl regclass, caller oid) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT rowbranch.is_policed(tbl, caller) OR NOT has_table_privilege(caller, tbl, 'SELECT') OR NOT has_table_privilege(caller, tbl, 'INSERT')
           OR NOT has_table_privilege(caller, tbl, 'UPDATE') OR NOT has_table_privilege(caller, tbl, 'DELETE')
$$;

CREATE FUNCTION rowbranch.path_where_keys_are_compared(tables regclass[], caller oid, caller_path text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN EXISTS (SELECT 1 FROM unnest(tables) AS compared(tbl) WHERE rowbranch.is_read_past(compared.tbl, caller)) THEN 'pg_catalog, pg_temp' ELSE caller_path END
$$;

CREATE FUNCTION rowbranch.columns_of_the_key(tbl regclass) RETURNS smallint[]
LANGUAGE sql STABLE AS $$
    SELECT ARRAY(SELECT k.attnum FROM pg_index i CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, position)
                  WHERE i.indrelid = tbl AND i.indisprimary AND k.position <= i.indnkeyatts)
$$;

CREATE FUNCTION rowbranch.may_set_one_of(tbl regclass, assigned smallint[], columns smallint[], fires_triggers boolean) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT assigned && columns
           OR EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum = ANY (columns) AND a.attgenerated = 's')
           OR fires_triggers AND EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = tbl AND NOT t.tgisinternal AND t.tgenabled <> 'D' AND t.tgtype & 19 = 19)
$$;

CREATE FUNCTION rowbranch.is_compared_by_names(compared_type oid) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_compared_by_names';

CREATE FUNCTION rowbranch.is_given_to_names_by(operand_type oid, operator oid) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_given_to_names_by';

CREATE FUNCTION rowbranch.may_read(tbl regclass, caller oid) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT has_schema_privilege(caller, c.relnamespace, 'USAGE')
           AND NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped AND NOT has_column_privilege(caller, tbl, a.attnum, 'SELECT'))
      FROM pg_class c WHERE c.oid = tbl
$$;

CREATE FUNCTION rowbranch.is_only_locked(tbl regclass, changed rowbranch.branch_list, caller oid, caller_path text) RETURNS boolean
LANGUAGE plpgsql STABLE AS $$
BEGIN
    IF NOT rowbranch.may_read(tbl, caller) THEN
        RETURN false;
    END IF;
    RETURN (SELECT NOT found.is_any FROM rowbranch.rows_as(caller, format('SELECT EXISTS (%s)', rowbranch.changes_sql(tbl, changed, false)), caller_path, true, past_policies => true) AS found(is_any boolean));
END
$$;

CREATE FUNCTION rowbranch.is_policed(tbl oid, checked_role oid) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_policed';

CREATE FUNCTION rowbranch.passes_sql(tbl regclass, caller oid, asked text, column_of_the_row text, column_added_up text DEFAULT NULL) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN rowbranch.is_policed(tbl, caller)
                THEN format('EXISTS (SELECT 1 FROM (SELECT %s) AS "rb_policed %s %s")',
                            (SELECT string_agg(CASE WHEN a.attisdropped THEN rowbranch.in_place_of_a_dropped_column(a.attlen, a.attalign, a.attnum)
                                                    WHEN column_added_up IS NOT NULL AND a.attname = ANY (rowbranch.columns_added_up(tbl)) THEN format(column_added_up, a.attname, format_type(a.atttypid, a.atttypmod))
                                                    ELSE format(column_of_the_row, a.attname) END, ', ' ORDER BY a.attnum)
                               FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum > 0), asked, tbl::oid)
                ELSE 'true' END
$$;

CREATE FUNCTION rowbranch.are_seen_sql(tbl regclass, caller oid, versions text[]) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT string_agg(format('(%s IS NOT DISTINCT FROM NULL OR %s)', shown.version, rowbranch.passes_sql(tbl, caller, 'seen', '(' || shown.version || ').%I')), ' AND ') FROM unnest(versions) AS shown(version)
$$;

CREATE FUNCTION rowbranch.refuse_rows_kept_from_the_role(tbl regclass, would text) RETURNS void
LANGUAGE plpgsql STABLE AS $$
BEGIN
    RAISE EXCEPTION 'permission denied for table %', (SELECT c.relname FROM pg_class c WHERE c.oid = tbl)
        USING ERRCODE = '42501', DETAIL = format('%s rows of this table that its row-level security policies keep from this role.', would);
END
$$;

CREATE FUNCTION rowbranch.rows_as(running_role oid, statement text, path text, read_only boolean, checks_keys_later boolean DEFAULT false,
                                  past_policies boolean DEFAULT false, past_rights boolean DEFAULT false, way_on text DEFAULT NULL) RETURNS SETOF record
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_rows_as';

CREATE FUNCTION rowbranch.keep_rows(running_role oid, statement text, path text, past_policies boolean DEFAULT false, past_rights boolean DEFAULT false,
                                    read_only boolean DEFAULT false) RETURNS text
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_keep_rows';

CREATE FUNCTION rowbranch.delete_rows_of(beside regclass, layer_id integer, but_those_that_died_now boolean DEFAULT false) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_delete_rows_of';

CREATE FUNCTION rowbranch.empty_layer(layer_id integer) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    storage rowbranch.enabled;
BEGIN
    PERFORM rowbranch.refuse_rows_under_a_lock(layer_id);
    FOR storage IN SELECT * FROM rowbranch.enabled_tables() LOOP
        CONTINUE WHEN NOT rowbranch.hold(storage.layer, true);
        PERFORM rowbranch.delete_rows_of(storage.layer, layer_id);
        PERFORM rowbranch.delete_rows_of(storage.layer_history, layer_id);
        PERFORM rowbranch.forget_plans(storage.layer);
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.branch_sql(tbl regclass, branch text) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    read_branch rowbranch.branch_list;
BEGIN
    SELECT * INTO read_branch FROM rowbranch.branch_list b WHERE b.name = branch;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'branch "%" does not exist', branch USING ERRCODE = 'RB404';
    END IF;
    IF tbl <> ALL (read_branch.tables_at_the_tag) THEN
        RAISE EXCEPTION 'table % was enabled for branching after tag "%" was made', tbl, branch
            USING ERRCODE = '55000', DETAIL = 'What it held at the tag was not kept.';
    END IF;
    RETURN rowbranch.read_sql(tbl, read_branch.pin, CASE WHEN NOT read_branch.is_tag THEN read_branch.layer END, true,
                              read_branch.layers_under, read_branch.pins_under);
END
$$;

CREATE FUNCTION rowbranch.branch_pin(branch text) RETURNS bigint
LANGUAGE sql STABLE AS $$
    SELECT b.pin FROM rowbranch.branch_list b WHERE b.name = branch
$$;

CREATE FUNCTION rowbranch.branches() RETURNS TABLE (name text, parent text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
    SELECT 'main'::text, NULL::text
    UNION ALL
    SELECT b.name, b.source FROM rowbranch.branch_list b WHERE NOT b.is_tag
$$;

CREATE FUNCTION rowbranch.create_tag(tag text) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.create_tag_body(tag text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    IF tag IS NULL OR tag = '' THEN
        RAISE EXCEPTION 'a tag name cannot be empty or NULL' USING ERRCODE = 'RB400';
    END IF;
    IF tag = 'main' OR EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.name = tag) THEN
        RAISE EXCEPTION '"%" already names a branch or a tag', tag USING ERRCODE = 'RB400';
    END IF;
    PERFORM rowbranch.keep_in_step_ahead_of_a_branch();
    INSERT INTO rowbranch.branch_list (name, layer, source, pin, is_tag, tables_at_the_tag)
    SELECT tag, rowbranch.next_layer(), 'main', taken.pin, true, taken.tables_enabled FROM rowbranch.take_pin_of_a_tag() AS taken;
END
$$;

CREATE FUNCTION rowbranch.drop_tag(tag text) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.drop_tag_body(tag text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    dropped rowbranch.branch_list;
BEGIN
    DELETE FROM rowbranch.branch_list b WHERE b.name = tag AND b.is_tag RETURNING * INTO dropped;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'tag "%" does not exist', tag USING ERRCODE = 'RB404';
    END IF;
    DELETE FROM rowbranch.pins WHERE seq = dropped.pin;
    PERFORM rowbranch.delete_versions_not_read();
    PERFORM rowbranch.forget_plans(e.history) FROM rowbranch.enabled e;
END
$$;

CREATE FUNCTION rowbranch.tags() RETURNS TABLE (name text, taken_at timestamptz, taken_by name)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, pg_temp AS $$
    SELECT b.name, p.taken_at, p.taken_by
      FROM rowbranch.branch_list b
      JOIN rowbranch.pins p ON p.seq = b.pin
     WHERE b.is_tag
     ORDER BY b.pin
$$;

CREATE FUNCTION rowbranch.prune(tbl regclass) RETURNS bigint
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_prune';

CREATE FUNCTION rowbranch.prune() RETURNS bigint
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_prune_every_table';

CREATE FUNCTION rowbranch.history(tbl regclass, pk jsonb) RETURNS TABLE (tag text, taken_at timestamptz, taken_by name, row_seen jsonb)
LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_rows_of_body';

CREATE FUNCTION rowbranch.history_body(tbl regclass, pk jsonb, caller oid, caller_path text)
RETURNS TABLE (tag text, taken_at timestamptz, taken_by name, row_seen jsonb)
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    storage rowbranch.enabled;
    key_definitions text;
    superseded_after_the_pin text;
    row_in_the_history text;
BEGIN
    IF NOT rowbranch.hold(tbl, false) THEN
        RAISE EXCEPTION 'relation with OID % does not exist', tbl::oid USING ERRCODE = '42P01';
    END IF;
    IF rowbranch.snapshot_is_outdated() THEN
        RETURN;
    END IF;
    SELECT * INTO storage FROM rowbranch.enabled e WHERE e.relid = tbl;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'table % is not enabled for branching', tbl USING ERRCODE = '55000';
    END IF;
    PERFORM rowbranch.refuse_a_key_compared_by_names(tbl, caller);
    PERFORM rowbranch.refuse_a_key_of_other_columns(tbl, ARRAY[pk], 'history');
    SELECT string_agg(format('%I %s', a.attname, format_type(a.atttypid, a.atttypmod))
                      || CASE WHEN a.attcollation <> 0 THEN ' COLLATE ' || a.attcollation::regcollation ELSE '' END, ', ' ORDER BY k.position)
      INTO key_definitions
      FROM pg_index i
     CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, position)
      JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
     WHERE i.indrelid = tbl AND i.indisprimary AND k.position <= i.indnkeyatts;
    superseded_after_the_pin := format(
        'EXISTS (SELECT 1 FROM %s h WHERE %s AND (h.rb_died_seq > p.seq OR (h.rb_died_xid <> p.xid AND NOT pg_visible_in_snapshot(h.rb_died_xid, p.snapshot))))',
        storage.history, rowbranch.key_list(tbl, 'rowbranch.same_key(h.%1$I, rb_key.%1$I)', ' AND '));
    row_in_the_history := format(
        'SELECT rowbranch.row_as_seen(ROW(%s)::%s) FROM %s h WHERE %s'
        ' AND (h.rb_died_seq > p.seq OR (h.rb_died_xid <> p.xid AND NOT pg_visible_in_snapshot(h.rb_died_xid, p.snapshot)))'
        ' AND NOT (h.rb_born_seq > p.seq OR (h.rb_born_xid <> p.xid AND NOT pg_visible_in_snapshot(h.rb_born_xid, p.snapshot)))'
        ' AND NOT h.rb_absent AND %s',
        rowbranch.column_list(tbl, 'h.%I', 'carried'), tbl, storage.history, rowbranch.key_list(tbl, 'rowbranch.same_key(h.%1$I, rb_key.%1$I)', ' AND '),
        rowbranch.passes_sql(tbl, caller, 'seen', 'h.%I'));
    RETURN QUERY SELECT listed.c1, listed.c2, listed.c3, listed.c4 FROM rowbranch.rows_as(caller, format(
        'SELECT seen.name, seen.taken_at, seen.taken_by, seen.row_seen FROM ('
        'SELECT b.name, p.taken_at, p.taken_by, p.seq, CASE WHEN %1$s THEN (%2$s) ELSE (SELECT rowbranch.row_as_seen(ROW(%9$s)::%3$s) FROM (SELECT * FROM %3$s rb_main) rb_main WHERE %4$s AND %8$s) END AS row_seen'
        ' FROM rowbranch.branch_list b JOIN rowbranch.pins p ON p.seq = b.pin'
        ' CROSS JOIN jsonb_to_record(%5$L::jsonb) AS rb_key(%6$s) WHERE %7$s = ANY (b.tables_at_the_tag)'
        ' UNION ALL'
        ' SELECT NULL, NULL, NULL, NULL, (SELECT rowbranch.row_as_seen(ROW(%9$s)::%3$s) FROM (SELECT * FROM %3$s rb_main) rb_main WHERE %4$s AND %8$s)'
        ' FROM jsonb_to_record(%5$L::jsonb) AS rb_key(%6$s)'
        ') seen ORDER BY seen.seq NULLS LAST',
        superseded_after_the_pin, row_in_the_history, tbl, rowbranch.key_list(tbl, 'rowbranch.same_key(rb_main.%1$I, rb_key.%1$I)', ' AND '), pk, key_definitions, tbl::oid,
        rowbranch.passes_sql(tbl, caller, 'seen', 'rb_main.%I'), rowbranch.column_list(tbl, 'rb_main.%I', 'carried')),
        caller_path, true, past_policies => true) AS listed(c1 text, c2 timestamptz, c3 name, c4 jsonb);
END
$$;

CREATE FUNCTION rowbranch.refuse_a_key_of_other_columns(tbl regclass, pks jsonb[], call text) RETURNS void
LANGUAGE plpgsql STABLE AS $$
DECLARE
    key_names text[] := ARRAY(SELECT a.attname::text FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum = ANY (rowbranch.columns_of_the_key(tbl)) ORDER BY a.attname::text COLLATE "C");
    given record;
BEGIN
    SELECT asked.pk INTO given FROM unnest(pks) AS asked(pk)
     WHERE CASE WHEN jsonb_typeof(asked.pk) = 'object' THEN ARRAY(SELECT key.name FROM jsonb_object_keys(asked.pk) AS key(name) ORDER BY key.name COLLATE "C") <> key_names ELSE true END
     ORDER BY asked.pk LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'the key % given to rowbranch.%() has to be a JSON object with the key columns of table %: %', given.pk, call, tbl, array_to_string(key_names, ', ') USING ERRCODE = 'RB400';
    END IF;
END
$$;

CREATE FUNCTION rowbranch.key_names(held_by regclass, keys integer) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    names text;
BEGIN
    FOR place IN 1..keys LOOP
        names := pg_catalog.concat_ws(', ', names, pg_catalog.pg_get_indexdef(held_by, place, true));
    END LOOP;
    RETURN names;
END
$$;

CREATE FUNCTION rowbranch.taken_value(held_by regclass, shown text[], existing text[], key_names text) RETURNS boolean
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    held record;
    refusal text;
    code text;
    detail text;
BEGIN
    SELECT c.relname AS index_name, t.relname AS table_name, n.nspname AS schema_name, i.indisexclusion AS excludes,
           i.indisexclusion AND i.indisunique AND shown[i.indnkeyatts] IN ('empty', '{}') AS is_empty,
           NOT row_security_active(t.oid)
           AND (has_table_privilege(t.oid, 'SELECT')
                OR NOT EXISTS (SELECT 1 FROM generate_series(0, i.indnkeyatts - 1) AS place
                                WHERE i.indkey[place] = 0 OR NOT has_column_privilege(t.oid, i.indkey[place], 'SELECT'))) AS shows_the_key
      INTO held
      FROM pg_index i
      JOIN pg_class c ON c.oid = i.indexrelid
      JOIN pg_class t ON t.oid = i.indrelid
      JOIN pg_namespace n ON n.oid = t.relnamespace
     WHERE i.indexrelid = held_by;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'could not serialize access due to an index made since this transaction began' USING ERRCODE = '40001';
    END IF;
    IF held.is_empty THEN
        PERFORM rowbranch.refuse_empty_period(held_by);
    END IF;
    IF held.excludes THEN
        existing := coalesce(existing, shown);
    END IF;
    IF existing IS NULL THEN
        code := '23505';
        refusal := format('duplicate key value violates unique constraint "%s"', held.index_name);
        detail := format('Key (%s)=(%s) already exists.', key_names, array_to_string(shown, ', ', 'null'));
    ELSE
        code := '23P01';
        refusal := format('conflicting key value violates exclusion constraint "%s"', held.index_name);
        detail := CASE WHEN held.shows_the_key
                       THEN format('Key (%1$s)=(%2$s) conflicts with existing key (%1$s)=(%3$s).', key_names, array_to_string(shown, ', ', 'null'), array_to_string(existing, ', ', 'null'))
                       ELSE 'Key conflicts with existing key.' END;
    END IF;
    IF held.shows_the_key OR existing IS NOT NULL THEN
        RAISE EXCEPTION USING MESSAGE = refusal, ERRCODE = code, DETAIL = detail, CONSTRAINT = held.index_name, TABLE = held.table_name, SCHEMA = held.schema_name;
    END IF;
    RAISE EXCEPTION USING MESSAGE = refusal, ERRCODE = code, CONSTRAINT = held.index_name, TABLE = held.table_name, SCHEMA = held.schema_name;
END
$$;

CREATE FUNCTION rowbranch.refuse_empty_period(held_by regclass, branch text DEFAULT '') RETURNS boolean
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    refusal text;
BEGIN
    SELECT format('empty WITHOUT OVERLAPS value found in column "%s" in relation "%s"', a.attname, c.relname)
      INTO refusal
      FROM pg_index i
      JOIN pg_class c ON c.oid = i.indrelid
      JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = i.indkey[i.indnkeyatts - 1]
     WHERE i.indexrelid = held_by;
    IF branch <> '' THEN
        RAISE EXCEPTION USING MESSAGE = refusal, ERRCODE = '23514', DETAIL = format('Branch "%s" reads such a row.', branch);
    END IF;
    RAISE EXCEPTION USING MESSAGE = refusal, ERRCODE = '23514';
END
$$;

CREATE FUNCTION rowbranch.rows_holding(shape anyelement, held_by oid, stored_in oid[], layers integer[], VARIADIC given "any") RETURNS SETOF anyelement
LANGUAGE c STABLE ROWS 1 COST 100 AS 'MODULE_PATHNAME', 'rowbranch_rows_holding';

CREATE FUNCTION rowbranch.has_every_key_stored(held_by regclass) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT NOT EXISTS (SELECT 1 FROM rowbranch.without_keys noted
                        WHERE (SELECT bool_or(copy.relname = w.named) FROM pg_class copy, rowbranch.enabled e
                                CROSS JOIN LATERAL rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) w
                                WHERE copy.oid = noted.copy AND e.relid = i.indrelid AND w.indexrelid = held_by))
           AND NOT EXISTS (SELECT 1 FROM rowbranch.enabled e CROSS JOIN LATERAL rowbranch.copies_out_of_step(e.relid, e.history, e.layer, e.layer_history) missing
                            WHERE e.relid = i.indrelid AND missing.to_copy = held_by)
      FROM pg_index i WHERE i.indexrelid = held_by
$$;

CREATE FUNCTION rowbranch.is_found_by_what_is_stored(held_by regclass) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT (i.indexprs IS NOT NULL OR i.indpred IS NOT NULL) AND i.indisvalid AND rowbranch.has_every_key_stored(held_by)
      FROM pg_index i WHERE i.indexrelid = held_by
$$;

CREATE FUNCTION rowbranch.reads_every_row(tbl regclass) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_require_a_reader_of_every_row';

CREATE FUNCTION rowbranch.is_held_among_rows_of_a_branch(held_by regclass) RETURNS boolean
LANGUAGE plpgsql STABLE STRICT SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    RAISE EXCEPTION 'index "%" is not held on a branch until its copy on the rows of the branches is made', (SELECT relname FROM pg_class WHERE oid = held_by)
        USING ERRCODE = '0A000', HINT = format('If no statement is making the index any more, run REINDEX INDEX CONCURRENTLY %1$s. Where that names a value that a branch reads twice, delete one of the two rows on that branch first, or drop the index.', held_by);
END
$$;

CREATE FUNCTION rowbranch.copy_on_the_layers_of(held_by regclass) RETURNS name
LANGUAGE sql STABLE AS $$
    SELECT w.named
      FROM pg_index i
      JOIN rowbranch.enabled e ON e.relid = i.indrelid
     CROSS JOIN LATERAL rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) w
     WHERE i.indexrelid = held_by AND w.indexrelid = held_by AND w.unique_among_live_rows
$$;

CREATE FUNCTION rowbranch.read_for_an_index_sql(held_by regclass, read text, copy_on_the_layers name) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN copy_on_the_layers IS NOT NULL
                     AND NOT EXISTS (SELECT 1 FROM pg_class copy JOIN pg_index made ON made.indexrelid = copy.oid
                                      WHERE copy.relname = copy_on_the_layers AND copy.relnamespace = 'rowbranch_storage'::regnamespace AND made.indisvalid)
                THEN format('SELECT rb_open.* FROM (%s) AS rb_open WHERE rowbranch.is_held_among_rows_of_a_branch(%L::regclass)', read, held_by)
                WHEN (i.indexprs IS NOT NULL OR i.indpred IS NOT NULL) AND NOT rowbranch.is_found_by_what_is_stored(held_by)
                THEN format('SELECT rb_open.* FROM (%s) AS rb_open WHERE rowbranch.reads_every_row(%L::regclass)', read, i.indrelid::regclass)
                ELSE read END
      FROM pg_index i WHERE i.indexrelid = held_by
$$;

CREATE FUNCTION rowbranch.rows_holding_sql(held_by regclass, layers integer[], given text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('rowbranch.rows_holding(NULL::%1$s, %2$s::oid, %3$L::oid[], %4$L::integer[], %5$s)', e.relid, i.indexrelid,
                  i.indexrelid || ARRAY(SELECT to_regclass(format('%s.%I', beside.relnamespace::regnamespace, w.named))::oid
                                          FROM rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) w
                                          JOIN pg_class beside ON beside.oid = w.beside
                                         WHERE w.indexrelid = i.indexrelid AND (w.for_writes OR w.beside = e.layer) AND (w.beside = e.history OR cardinality(layers) > 0))
                  || ARRAY(SELECT rest.oid
                             FROM rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) w
                             JOIN pg_class beside ON beside.oid = w.beside
                             JOIN pg_class rest ON rest.relname = w.named || '_rest' AND rest.relnamespace = beside.relnamespace
                            WHERE w.indexrelid = i.indexrelid AND w.unique_among_live_rows AND cardinality(layers) > 0),
                  layers, (SELECT string_agg(format(given, k), ', ' ORDER BY k) FROM generate_series(1, i.indnkeyatts) AS k))
      FROM pg_index i
      JOIN rowbranch.enabled e ON e.relid = i.indrelid
     WHERE i.indexrelid = held_by
$$;

CREATE FUNCTION rowbranch.is_the_row_held_sql(held_by regclass, read_as text, held_as text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('%s AND record_image_eq(ROW(%s), ROW(%s))',
                  rowbranch.key_list(i.indrelid, format('rowbranch.same_key(%s.%%1$I, %s.%%1$I)', read_as, held_as), ' AND '),
                  string_agg(format('%s.%I', read_as, a.attname), ', ' ORDER BY a.attnum), string_agg(format('%s.%I', held_as, a.attname), ', ' ORDER BY a.attnum))
      FROM pg_index i
      JOIN pg_attribute a ON a.attrelid = i.indrelid
       AND (a.attnum = ANY ((i.indkey::smallint[])[0:i.indnkeyatts - 1])
            OR EXISTS (SELECT 1 FROM pg_depend d WHERE d.classid = 'pg_class'::regclass AND d.objid = i.indexrelid AND d.refclassid = 'pg_class'::regclass AND d.refobjid = i.indrelid AND d.refobjsubid = a.attnum))
     WHERE i.indexrelid = held_by
     GROUP BY i.indrelid
$$;

CREATE FUNCTION rowbranch.rows_met_by_a_value_sql(held_by regclass, told text, read_as text, layers integer[], given text, and_also text DEFAULT '') RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT %1$s FROM %2$s%3$s AS rb_held CROSS JOIN LATERAL (SELECT rb_all.*%4$s FROM (SELECT * FROM %5$s AS rb_all WHERE %6$s OFFSET 0) AS rb_all) AS rb_inherited WHERE %7$s%8$s',
                  told, '(SELECT ' || rowbranch.held_values_sql(held_by, true) || given || ') AS rb_new CROSS JOIN LATERAL ', rowbranch.rows_holding_sql(held_by, layers, 'rb_new.rb_v%s'),
                  CASE WHEN i.indisexclusion THEN ', ' || rowbranch.held_values_sql(held_by, false) ELSE '' END, read_as, rowbranch.is_the_row_held_sql(held_by, 'rb_all', 'rb_held'),
                  concat_ws(' AND ', 'rb_new.rb_in', CASE WHEN i.indisexclusion THEN rowbranch.same_values_sql(held_by) END), and_also)
      FROM pg_index i
     WHERE i.indexrelid = held_by
$$;

CREATE FUNCTION rowbranch.values_held_twice_sql(held_by regclass, read_as text, asked_of text, layers integer[] DEFAULT NULL) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT ARRAY[%1$s], rb_met.existing, rowbranch.key_names(%2$L::regclass, %3$s) FROM (SELECT rb_all.*, %4$s FROM %6$s) AS rb_new'
                  ' CROSS JOIN LATERAL (%8$s AND NOT (%7$s) LIMIT 1) AS rb_met(existing) WHERE rb_new.rb_in',
                  held.given, held_by, i.indnkeyatts, rowbranch.held_values_sql(held_by, true), read_as, asked_of,
                  rowbranch.key_list(i.indrelid, 'rowbranch.same_key(rb_inherited.%1$I, rb_new.%1$I)', ' AND '),
                  CASE WHEN layers IS NOT NULL AND rowbranch.is_found_by_what_is_stored(held_by)
                       THEN rowbranch.rows_met_by_a_value_sql(held_by, held.told, read_as, layers, NULL)
                       ELSE format('SELECT %1$s FROM (SELECT rb_all.*, %2$s FROM %3$s AS rb_all) AS rb_inherited WHERE rb_inherited.rb_in AND %4$s',
                                   held.told, rowbranch.held_values_sql(held_by, false),
                                   CASE WHEN layers IS NULL THEN read_as ELSE format('(%s)', rowbranch.read_for_an_index_sql(held_by, 'SELECT * FROM ' || read_as, rowbranch.copy_on_the_layers_of(held_by))) END, rowbranch.same_values_sql(held_by)) END)
      FROM pg_index i
     CROSS JOIN LATERAL (SELECT string_agg(format('CASE WHEN num_nulls(rb_new.rb_v%1$s) = 0 THEN concat(rb_new.rb_v%1$s) END', k), ', ' ORDER BY k),
                                CASE WHEN i.indisexclusion THEN format('ARRAY[%s]', string_agg(format('concat(rb_inherited.rb_v%s)', k), ', ' ORDER BY k)) ELSE 'NULL::text[]' END
                           FROM generate_series(1, i.indnkeyatts) AS k) AS held(given, told)
     WHERE i.indexrelid = held_by
$$;

CREATE FUNCTION rowbranch.question_about_a_value(held_by regclass) RETURNS TABLE (question text, copy oid, refusal oid)
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp AS $$
    SELECT rowbranch.values_held_twice_sql(held_by, format('ONLY %s', i.indrelid::regclass), format('(SELECT ($1::%s).*) AS rb_all', i.indrelid::regclass),
                                           (SELECT b.layer || b.layers_under FROM rowbranch.branch_list b WHERE b.name = rowbranch.session_branch())),
           (SELECT copy.oid FROM pg_class copy JOIN pg_class layer ON layer.oid = e.layer
              JOIN rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) w ON w.indexrelid = held_by AND w.unique_among_live_rows
             WHERE copy.relname = w.named AND copy.relnamespace = layer.relnamespace),
           'rowbranch.taken_value'::regproc::oid
      FROM pg_index i
      JOIN rowbranch.enabled e ON e.relid = i.indrelid
     WHERE i.indexrelid = held_by
$$;

CREATE FUNCTION rowbranch.refuse_values_left_to_the_commit(branch text) RETURNS void
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET row_security = off SET search_path = pg_catalog, pg_temp SET enable_nestloop = on AS $$
DECLARE
    reader rowbranch.branch_list;
    held record;
BEGIN
    SELECT * INTO reader FROM rowbranch.branch_list b WHERE b.name = refuse_values_left_to_the_commit.branch;
    FOR held IN SELECT e.relid, c.conindid, c.conname, c.contype, t.relname, t.relowner, t.relnamespace::regnamespace::text AS schema_name
                  FROM rowbranch.enabled e
                  JOIN pg_class t ON t.oid = e.relid
                  JOIN pg_constraint c ON c.conrelid = e.relid AND c.contype IN ('u', 'x') AND c.condeferrable
                 WHERE (rowbranch.has_pending_trigger_events(e.relid) OR rowbranch.has_pending_trigger_events(e.layer))
                   AND EXISTS (SELECT 1 FROM rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) w WHERE w.indexrelid = c.conindid AND w.unique_among_live_rows)
                 ORDER BY c.oid LOOP
        PERFORM rowbranch.hold(held.relid, false);
        PERFORM 1 FROM rowbranch.rows_as(held.relowner,
                                         (SELECT format('SELECT 1 FROM (%s LIMIT 1) AS rb_twice', rowbranch.values_held_twice_sql(held.conindid, format('(%s)', read_as), format('(%s) AS rb_all', read_as)))
                                            FROM rowbranch.read_sql(held.relid, reader.pin, reader.layer, true, reader.layers_under, reader.pins_under) AS read_as),
                                         'pg_catalog, pg_temp', true, past_policies => true) AS found(one integer);
        IF FOUND THEN
            RAISE EXCEPTION USING MESSAGE = format(CASE held.contype WHEN 'u' THEN 'duplicate key value violates unique constraint "%s"' ELSE 'conflicting key value violates exclusion constraint "%s"' END, held.conname),
                                  ERRCODE = CASE held.contype WHEN 'u' THEN '23505' ELSE '23P01' END,
                                  DETAIL = format('Branch "%s" would read such rows.', reader.name),
                                  HINT = 'Two rows would hold one value. Delete or change one of them before this call, on the branch it is on.',
                                  SCHEMA = held.schema_name, TABLE = held.relname, CONSTRAINT = held.conname;
        END IF;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.values_are_asked_about_later(tbl regclass) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_values_are_asked_about_later';

CREATE FUNCTION rowbranch.is_to_be_asked_about(tbl regclass) RETURNS boolean
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_to_be_asked_about';

CREATE FUNCTION rowbranch.has_left_its_source(layer regclass, layer_number integer, VARIADIC key "any") RETURNS boolean
LANGUAGE c VOLATILE AS 'MODULE_PATHNAME', 'rowbranch_has_left_its_source';

CREATE FUNCTION rowbranch.free_values_sql(tbl regclass, inherited_read text, layers_under integer[], read_for_deferrable_ones text DEFAULT NULL, layers_for_deferrable_ones integer[] DEFAULT NULL, layer_written integer DEFAULT NULL) RETURNS text
LANGUAGE sql STABLE SET enable_indexscan = on AS $$
    SELECT coalesce(string_agg(format(CASE WHEN i.indisexclusion
                                           THEN ', CASE WHEN (SELECT rowbranch.values_are_asked_about_later(%13$L::regclass) OR rowbranch.taken_value(%4$L::regclass, rb_met.given, rb_met.existing, rowbranch.key_names(%4$L::regclass, %7$s))'
                                                ' FROM (%15$s OFFSET 0) AS rb_met(given, existing, has_left) WHERE NOT rb_met.has_left LIMIT 1) THEN true%14$s ELSE true END AS %6$I'
                                           ELSE ', CASE WHEN EXISTS (' || CASE WHEN asked_of.is_stored
                                      THEN 'SELECT 1 FROM (%15$s OFFSET 0) AS rb_met(given, existing, has_left) WHERE NOT rb_met.has_left' ELSE 'SELECT 1 FROM %11$s(SELECT rb_all.*, %1$s FROM (%2$s) AS rb_all) AS rb_inherited,'
                                      ' (SELECT %1$s FROM (SELECT rb_row.*) AS rb_one) AS rb_new'
                                      ' WHERE rb_new.rb_in AND rb_inherited.rb_in AND %3$s%12$s' END || ')'
                                      ' THEN rowbranch.values_are_asked_about_later(%13$L::regclass) OR rowbranch.taken_value(%4$L::regclass, (SELECT ARRAY[%5$s] FROM (SELECT rb_row.*) AS rb_one), NULL,'
                                      ' rowbranch.key_names(%4$L::regclass, %7$s))'
                                      ' ELSE true END AS %6$I' END,
                                      rowbranch.held_values_sql(w.indexrelid, false), asked_of.read, rowbranch.same_values_sql(w.indexrelid) || asked_of.another_row,
                                      w.indexrelid, held.shown, w.indexrelid::text || ' ' || w.named, i.indnkeyatts, held.inherited, held.given, coalesce(leaves.asked, 'false'),
                                      '(SELECT ' || leaves.asked || ' FROM ', CASE WHEN leaves.asked IS NOT NULL THEN ' OFFSET 0) AS rb_met(has_left) WHERE NOT rb_met.has_left' END, tbl,
                                      CASE WHEN i.indisunique AND i.indisexclusion THEN format(' WHEN (SELECT isempty(rb_new.rb_v%1$s) FROM (SELECT %2$s FROM (SELECT rb_row.*) AS rb_one) AS rb_new) THEN rowbranch.refuse_empty_period(%3$L::regclass)',
                                                                          i.indnkeyatts, rowbranch.held_values_sql(w.indexrelid, false), w.indexrelid) END,
                                      CASE WHEN asked_of.is_stored
                                           THEN rowbranch.rows_met_by_a_value_sql(w.indexrelid, format(CASE WHEN i.indisexclusion THEN 'ARRAY[%1$s], ARRAY[%2$s], %3$s' ELSE 'NULL, NULL, %3$s' END, held.given, held.inherited, coalesce(leaves.asked, 'false')),
                                                                                  format('(%s)', asked_of.read), asked_of.layers, ' FROM (SELECT rb_row.*) AS rb_one', asked_of.another_row)
                                           ELSE rowbranch.rows_of_same_values_sql(w.indexrelid, format('SELECT ARRAY[%1$s], ARRAY[%2$s], %3$s FROM (SELECT rb_all.*, %4$s FROM (%5$s) AS rb_all) AS rb_inherited, (SELECT %4$s FROM (SELECT rb_row.*) AS rb_one) AS rb_new',
                                                                                             held.given, held.inherited, coalesce(leaves.asked, 'false'), rowbranch.held_values_sql(w.indexrelid, false), asked_of.read), asked_of.another_row) END),
                               '' ORDER BY w.indexrelid), '')
      FROM rowbranch.enabled e
     CROSS JOIN LATERAL rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) AS w
      JOIN pg_index i ON i.indexrelid = w.indexrelid
     CROSS JOIN LATERAL (SELECT string_agg(format('CASE WHEN num_nulls(%1$s) = 0 THEN concat(%1$s) END', pg_get_indexdef(i.indexrelid, k, false)), ', ' ORDER BY k),
                                string_agg(format('CASE WHEN num_nulls(rb_inherited.rb_v%1$s) = 0 THEN concat(rb_inherited.rb_v%1$s) END', k), ', ' ORDER BY k),
                                string_agg(format('CASE WHEN num_nulls(rb_new.rb_v%1$s) = 0 THEN concat(rb_new.rb_v%1$s) END', k), ', ' ORDER BY k)
                           FROM generate_series(1, i.indnkeyatts) AS k) AS held(shown, inherited, given)
     CROSS JOIN LATERAL (SELECT rowbranch.read_for_an_index_sql(w.indexrelid, CASE WHEN i.indimmediate THEN inherited_read ELSE read_for_deferrable_ones END, w.named),
                                CASE WHEN i.indimmediate THEN '' ELSE format(' AND NOT (%s)', rowbranch.key_list(tbl, 'rowbranch.same_key(rb_inherited.%1$I, rb_row.%1$I)', ' AND ')) END,
                                CASE WHEN i.indimmediate THEN layers_under ELSE layers_for_deferrable_ones END, rowbranch.is_found_by_what_is_stored(w.indexrelid)) AS asked_of(read, another_row, layers, is_stored)
     CROSS JOIN LATERAL (SELECT CASE WHEN layer_written IS NOT NULL
                                     THEN format('rowbranch.has_left_its_source(%L::regclass, %s, %s)', e.layer, layer_written, rowbranch.key_list(tbl, 'rb_inherited.%I', ', ')) END) AS leaves(asked)
     WHERE e.relid = tbl AND w.unique_among_live_rows AND (i.indimmediate OR read_for_deferrable_ones IS NOT NULL)
$$;

CREATE FUNCTION rowbranch.claim_sql(tbl regclass, branch text) RETURNS text
LANGUAGE sql STABLE AS $$ SELECT rowbranch.claim_of_reached_rows_sql(tbl, branch, false) $$;

CREATE FUNCTION rowbranch.claim_with_own_rows_sql(tbl regclass, branch text) RETURNS text
LANGUAGE sql STABLE AS $$ SELECT rowbranch.claim_of_reached_rows_sql(tbl, branch, true) $$;

CREATE FUNCTION rowbranch.refuse_another_row(tbl regclass) RETURNS boolean
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    RAISE EXCEPTION 'a row of table % has the value of another row of the branch under a unique index that is being dropped or made', tbl
        USING ERRCODE = '23505', HINT = format('If no statement is dropping an index of the table any more, change the value of that other row in a statement of its own. Or drop the index, where the table has it, and run REINDEX TABLE CONCURRENTLY %s.', tbl);
END
$$;

CREATE FUNCTION rowbranch.is_met_by_its_key_sql(tbl regclass) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('CASE WHEN %s THEN true ELSE rowbranch.refuse_another_row(%L::regclass) END',
                  rowbranch.key_list(tbl, 'rowbranch.same_key(rb_claim.%1$I, excluded.%1$I)', ' AND '), tbl)
$$;

CREATE FUNCTION rowbranch.claim_of_reached_rows_sql(tbl regclass, branch text, with_own_rows boolean) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    written rowbranch.branch_list;
    storage rowbranch.enabled;
    table_columns text;
    key_columns text;
    is_own_row text;
BEGIN
    SELECT * INTO written FROM rowbranch.branch_list b WHERE b.name = branch;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'branch "%" does not exist', branch USING ERRCODE = 'RB404';
    END IF;
    SELECT * INTO storage FROM rowbranch.enabled WHERE relid = tbl;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'table % is not enabled for branching', tbl USING ERRCODE = '55000';
    END IF;
    SELECT string_agg(quote_ident(attname), ', ' ORDER BY attnum)
      INTO table_columns
      FROM pg_attribute
     WHERE attrelid = tbl AND attnum > 0 AND NOT attisdropped AND attgenerated = '';
    SELECT string_agg(quote_ident(a.attname), ', ' ORDER BY k.position),
           format('EXISTS (SELECT 1 FROM %s rb_own WHERE rb_own.rb_layer = %s AND %s OFFSET 0)', storage.layer, written.layer,
                  string_agg(format('rowbranch.same_key(rb_own.%1$I, rb_inherited.%1$I)', a.attname), ' AND '))
      INTO key_columns, is_own_row
      FROM pg_index i
     CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, position)
      JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
     WHERE i.indrelid = tbl AND i.indisprimary AND k.position <= i.indnkeyatts;
    RETURN format('INSERT INTO %1$s AS rb_claim (rb_layer, rb_dead, %2$s) SELECT %3$s, %6$s, %2$s FROM (%4$s) AS rb_inherited ON CONFLICT (rb_layer, %5$s) DO UPDATE SET rb_dead = rb_claim.rb_dead WHERE %8$s%7$s',
                  storage.layer, table_columns, written.layer,
                  rowbranch.read_sql(tbl, written.pin, written.layer, with_own_rows, written.layers_under, written.pins_under), key_columns,
                  CASE WHEN with_own_rows THEN is_own_row ELSE 'false' END, CASE WHEN with_own_rows THEN ' AND NOT excluded.rb_dead' END, rowbranch.is_met_by_its_key_sql(tbl));
END
$$;

CREATE FUNCTION rowbranch.given_columns_sql(tbl regclass, generated_ones_of_the_key_only boolean) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT string_agg(quote_ident(a.attname), ', ' ORDER BY a.attgenerated <> '', a.attnum)
      FROM pg_attribute a
     WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped
       AND (a.attgenerated = '' OR (a.attgenerated = 's' AND NOT generated_ones_of_the_key_only)
            OR EXISTS (SELECT 1 FROM pg_index i
                        WHERE i.indrelid = tbl AND i.indisprimary AND a.attnum = ANY ((i.indkey::smallint[])[0:i.indnkeyatts - 1])))
$$;

CREATE FUNCTION rowbranch.claim_given_sql(tbl regclass, branch text) RETURNS text
LANGUAGE sql STABLE AS $$ SELECT rowbranch.claim_of_given_rows_sql(tbl, branch, false, false) $$;

CREATE FUNCTION rowbranch.claim_given_with_own_rows_sql(tbl regclass, branch text) RETURNS text
LANGUAGE sql STABLE AS $$ SELECT rowbranch.claim_of_given_rows_sql(tbl, branch, false, true) $$;

CREATE FUNCTION rowbranch.claim_given_values_sql(tbl regclass, branch text) RETURNS text
LANGUAGE sql STABLE AS $$ SELECT rowbranch.claim_of_given_rows_sql(tbl, branch, true, false) $$;

CREATE FUNCTION rowbranch.claim_given_values_with_own_rows_sql(tbl regclass, branch text) RETURNS text
LANGUAGE sql STABLE AS $$ SELECT rowbranch.claim_of_given_rows_sql(tbl, branch, true, true) $$;

CREATE FUNCTION rowbranch.claim_of_given_rows_sql(tbl regclass, branch text, by_values_too boolean, with_own_rows boolean) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    written rowbranch.branch_list;
    storage rowbranch.enabled;
    table_columns text;
    inherited_columns text;
    key_columns text;
    same_key text;
    key_order text;
    own_rows text := '';
    found_by_values text := '';
    stored_columns text;
    asks_the_policies boolean;
BEGIN
    SELECT * INTO written FROM rowbranch.branch_list b WHERE b.name = branch;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'branch "%" does not exist', branch USING ERRCODE = 'RB404';
    END IF;
    SELECT * INTO storage FROM rowbranch.enabled WHERE relid = tbl;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'table % is not enabled for branching', tbl USING ERRCODE = '55000';
    END IF;
    SELECT string_agg(quote_ident(attname), ', ' ORDER BY attnum),
           string_agg(format('rb_inherited.%I', attname), ', ' ORDER BY attnum)
      INTO table_columns, inherited_columns
      FROM pg_attribute
     WHERE attrelid = tbl AND attnum > 0 AND NOT attisdropped AND attgenerated = '';
    SELECT string_agg(quote_ident(a.attname), ', ' ORDER BY k.position),
           string_agg(format('rowbranch.same_key(rb_read.%1$I, rb_key.%1$I)', a.attname), ' AND '),
           string_agg(format('rb_key.%I', a.attname), ', ' ORDER BY k.position)
      INTO key_columns, same_key, key_order
      FROM pg_index i
     CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, position)
      JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
     WHERE i.indrelid = tbl AND i.indisprimary AND k.position <= i.indnkeyatts;
    SELECT relrowsecurity INTO asks_the_policies FROM pg_class WHERE oid = tbl;
    SELECT coalesce(string_agg(format(', %I', attname), '' ORDER BY attnum), '')
      INTO stored_columns
      FROM pg_attribute
     WHERE attrelid = tbl AND attnum > 0 AND NOT attisdropped AND attgenerated = 's';
    IF by_values_too THEN
        found_by_values := rowbranch.keys_met_by_values_sql(tbl, rowbranch.read_sql(tbl, written.pin, CASE WHEN with_own_rows THEN written.layer END, with_own_rows, written.layers_under, written.pins_under),
                                                            CASE WHEN with_own_rows THEN written.layer || written.layers_under ELSE written.layers_under END, key_columns, asks_the_policies);
    END IF;
    IF with_own_rows THEN
        own_rows := format(' UNION ALL SELECT true, %s FROM %s AS rb_read WHERE rb_read.rb_layer = %s AND %s', table_columns || stored_columns || CASE WHEN asks_the_policies THEN ', NULL::integer' ELSE '' END, storage.layer, written.layer, same_key);
    END IF;
    RETURN format('WITH rb_given AS (SELECT %8$s FROM %1$s WHERE false)'
                  ' INSERT INTO %1$s AS rb_claim (rb_layer, rb_dead, %2$s) SELECT %3$s, rb_inherited.rb_is_own, %6$s'
                  ' FROM (' || CASE WHEN by_values_too AND asks_the_policies THEN 'SELECT %5$s, array_agg(rb_met_by) AS rb_met_by FROM (SELECT %5$s, NULL::oid AS rb_met_by FROM rb_given%9$s) AS rb_met GROUP BY %5$s'
                                    ELSE 'SELECT DISTINCT %5$s FROM (SELECT %5$s FROM rb_given%9$s) AS rb_met' END || ') AS rb_key'
                  ' CROSS JOIN LATERAL (SELECT false AS rb_is_own, %2$s%13$s' || CASE WHEN asks_the_policies THEN ', NULL::integer AS rb_refused_by' ELSE '' END || ' FROM (%4$s) AS rb_read WHERE %7$s%10$s OFFSET 0) AS rb_inherited ORDER BY %11$s'
                  ' ON CONFLICT (rb_layer, %5$s) DO UPDATE SET rb_dead = rb_claim.rb_dead WHERE %14$s%12$s',
                  storage.layer, table_columns, written.layer,
                  rowbranch.read_sql(tbl, written.pin, written.layer, false, written.layers_under, written.pins_under), key_columns, inherited_columns, same_key,
                  rowbranch.given_columns_sql(tbl, false), found_by_values, own_rows, key_order, CASE WHEN with_own_rows THEN ' AND NOT excluded.rb_dead' END, stored_columns, rowbranch.is_met_by_its_key_sql(tbl));
END
$$;

CREATE FUNCTION rowbranch.keys_met_by_values_sql(tbl regclass, inherited_read text, layers integer[], key_columns text, tells_the_index boolean) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT coalesce(string_agg(format(' UNION ALL SELECT rb_found.* FROM rb_given AS rb_one CROSS JOIN LATERAL'
                                      ' (%s OFFSET 0) AS rb_found',
                                      CASE WHEN rowbranch.is_found_by_what_is_stored(w.indexrelid)
                                           THEN rowbranch.rows_met_by_a_value_sql(w.indexrelid, concat(rowbranch.key_list(tbl, 'rb_inherited.%I', ', '), CASE WHEN tells_the_index THEN format(', %L::oid', copy.oid) END),
                                                                                  format('(%s)', inherited_read), layers, '')
                                           ELSE rowbranch.rows_of_same_values_sql(w.indexrelid, format('SELECT %1$s%4$s FROM (SELECT rb_all.*, %2$s FROM (%3$s) AS rb_all) AS rb_inherited, (SELECT %2$s) AS rb_new',
                                                                                             key_columns, rowbranch.held_values_sql(w.indexrelid, false), rowbranch.read_for_an_index_sql(w.indexrelid, inherited_read, w.named),
                                                                                             CASE WHEN tells_the_index THEN format(', %L::oid', copy.oid) END)) END),
                               '' ORDER BY w.indexrelid), '')
      FROM rowbranch.enabled e
     CROSS JOIN LATERAL rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) AS w
      JOIN pg_index i ON i.indexrelid = w.indexrelid AND i.indimmediate
      JOIN pg_class layer ON layer.oid = e.layer
      LEFT JOIN pg_class copy ON copy.relname = w.named AND copy.relnamespace = layer.relnamespace
     WHERE e.relid = tbl AND w.unique_among_live_rows
$$;

CREATE FUNCTION rowbranch.write_sql(tbl regclass, branch text) RETURNS text
LANGUAGE sql STABLE AS $$ SELECT rowbranch.layer_write_sql(tbl, branch, false) $$;

CREATE FUNCTION rowbranch.move_sql(tbl regclass, branch text) RETURNS text
LANGUAGE sql STABLE AS $$ SELECT rowbranch.layer_write_sql(tbl, branch, true) $$;

CREATE FUNCTION rowbranch.key_is_in_the_way(layer regclass, given record, key_is_the_target boolean) RETURNS boolean
LANGUAGE c VOLATILE STRICT AS 'MODULE_PATHNAME', 'rowbranch_key_is_in_the_way';

CREATE FUNCTION rowbranch.passes_the_policies(layer regclass, place tid, nth_check integer) RETURNS boolean
LANGUAGE c VOLATILE STRICT AS 'MODULE_PATHNAME', 'rowbranch_passes_the_policies';

CREATE FUNCTION rowbranch.layer_write_sql(tbl regclass, branch text, of_moved_rows boolean) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    written rowbranch.branch_list;
    storage rowbranch.enabled;
    table_columns text;
    null_columns text;
    given_rows text;
    taken_columns text;
    key_index oid;
    key_columns text;
    refused_key text;
    written_key text;
    inherits_key text;
    inherited_read text;
BEGIN
    SELECT * INTO written FROM rowbranch.branch_list b WHERE b.name = branch;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'branch "%" does not exist', branch USING ERRCODE = 'RB404';
    END IF;
    SELECT * INTO storage FROM rowbranch.enabled WHERE relid = tbl;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'table % is not enabled for branching', tbl USING ERRCODE = '55000';
    END IF;
    inherited_read := rowbranch.read_sql(tbl, written.pin, written.layer, false, written.layers_under, written.pins_under);
    SELECT string_agg(quote_ident(attname), ', ' ORDER BY attnum),
           string_agg(format('NULL::%s', format_type(atttypid, atttypmod)), ', ' ORDER BY attnum),
           string_agg(format('%1$I = excluded.%1$I', attname), ', ' ORDER BY attnum)
      INTO table_columns, null_columns, taken_columns
      FROM pg_attribute
     WHERE attrelid = tbl AND attnum > 0 AND NOT attisdropped AND attgenerated = '';
    SELECT min(i.indexrelid), string_agg(quote_ident(a.attname), ', ' ORDER BY k.position),
           string_agg(format('concat(excluded.%I)', a.attname), ', ' ORDER BY k.position),
           string_agg(format('concat(rb_row.%I)', a.attname), ', ' ORDER BY k.position),
           string_agg(format('rowbranch.same_key(rb_inherited.%1$I, rb_row.%1$I)', a.attname), ' AND ')
      INTO key_index, key_columns, refused_key, written_key, inherits_key
      FROM pg_index i
     CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, position)
      JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
     WHERE i.indrelid = tbl AND i.indisprimary AND k.position <= i.indnkeyatts;
    given_rows := CASE WHEN of_moved_rows
                       THEN format('SELECT %1$s, CASE WHEN count(*) OVER (PARTITION BY %2$s) > 1 THEN rowbranch.taken_value(%3$L::regclass, ARRAY[%5$s], NULL, %2$L) ELSE false END, %4$s FROM rb_moved AS rb_row',
                                   written.layer, key_columns, key_index, table_columns, written_key)
                       ELSE format('SELECT %1$s, false, %2$s', written.layer, null_columns) END;
    RETURN format(CASE WHEN of_moved_rows THEN 'WITH rb_moved AS (SELECT %11$s FROM %1$s WHERE false) ' ELSE '' END ||
                  'INSERT INTO %1$s AS rb_row (rb_layer, rb_dead, %2$s) %4$s'
                  ' ON CONFLICT (rb_layer, %5$s) DO UPDATE SET rb_dead = false, %6$s'
                  ' WHERE CASE WHEN rb_row.rb_dead THEN true%12$s ELSE rowbranch.taken_value(%7$L::regclass, ARRAY[%13$s], NULL, %5$L) END'
                  ' RETURNING CASE WHEN EXISTS (SELECT 1 FROM (SELECT rowbranch.has_left_its_source(%1$L::regclass, %3$s, %15$s) FROM (%8$s) AS rb_inherited WHERE %9$s OFFSET 0) AS rb_met(has_left) WHERE NOT rb_met.has_left) THEN rowbranch.taken_value(%7$L::regclass, ARRAY[%14$s], NULL, %5$L) ELSE true END,'
                  ' rb_row.rb_layer = %3$s AND NOT rb_row.rb_dead%10$s',
                  storage.layer, table_columns, written.layer, given_rows, key_columns, taken_columns, key_index,
                  inherited_read, inherits_key, rowbranch.free_values_sql(tbl, inherited_read, written.layers_under, layer_written => written.layer), rowbranch.given_columns_sql(tbl, true),
                  CASE WHEN of_moved_rows THEN '' ELSE rowbranch.met_values_sql(tbl) END, refused_key, written_key, rowbranch.key_list(tbl, 'rb_inherited.%I', ', '));
END
$$;

CREATE FUNCTION rowbranch.met_values_sql(tbl regclass) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT coalesce(string_agg(format(' WHEN EXISTS (SELECT 1 FROM (SELECT %1$s FROM (SELECT rb_row.*) AS rb_one) AS rb_inherited,'
                                      ' (SELECT %1$s FROM (SELECT excluded.*) AS rb_one) AS rb_new'
                                      ' WHERE rb_new.rb_in AND rb_inherited.rb_in AND %2$s) THEN true',
                                      rowbranch.held_values_sql(w.indexrelid, false), rowbranch.same_values_sql(w.indexrelid)), '' ORDER BY w.indexrelid), '')
      FROM rowbranch.enabled e
     CROSS JOIN LATERAL rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) AS w
      JOIN pg_index i ON i.indexrelid = w.indexrelid AND i.indimmediate
     WHERE e.relid = tbl AND w.unique_among_live_rows
$$;

CREATE FUNCTION rowbranch.rows_met_sql(tbl regclass, layer_index oid, asked_about oid) RETURNS text
LANGUAGE sql STABLE SET search_path = pg_catalog, pg_temp SET enable_indexscan = on AS $$
    SELECT format(CASE WHEN asked_about = 0 THEN 'SELECT FROM %1$s AS "rb_only_inherited "%6$s WHERE %2$s%3$s FOR NO KEY UPDATE OF "rb_only_inherited "'
                       ELSE 'SELECT %4$s, false, %5$s FROM %1$s AS "rb_only_inherited "%6$s WHERE %2$s%3$s' END, tbl,
                  CASE WHEN found_by.what_is_stored THEN 'rb_new.rb_in AND ' || rowbranch.is_the_row_held_sql(i.indexrelid, '"rb_only_inherited "', 'rb_held') || CASE WHEN i.indisexclusion THEN ' AND ' ELSE '' END ELSE '' END
                  || CASE WHEN found_by.what_is_stored AND NOT i.indisexclusion THEN '' ELSE string_agg(format(CASE WHEN i.indnullsnotdistinct THEN '(%2$s OR (%1$s IS NULL AND %3$s IS NULL))' ELSE '%2$s' END,
                                    met.value,
                                    format(CASE o.oid WHEN 'pg_catalog.=(anyenum, anyenum)'::regoperator THEN 'rowbranch.same_key(%1$s, %4$s)'
                                                      WHEN 'pg_catalog.<>(anyenum, anyenum)'::regoperator THEN 'NOT rowbranch.same_key(%1$s, %4$s)'
                                                      ELSE '%1$s OPERATOR(%2$I.%3$s) %4$s' END, met.value, n.nspname, o.oprname, format(given.pattern, held.value)),
                                    format(given.pattern, held.value)), ' AND ' ORDER BY k) END,
                  (SELECT format(' AND (%s) AND %s', p.predicate, format(given.pattern, p.predicate)) FROM pg_get_expr(i.indpred, tbl) AS p(predicate) WHERE i.indpred IS NOT NULL AND NOT found_by.what_is_stored),
                  rowbranch.passes_sql(tbl, asked_about, 'seen', '"rb_only_inherited ".%I'),
                  (SELECT string_agg(CASE WHEN a.attisdropped OR a.attgenerated = 'v' THEN 'NULL' ELSE format('"rb_only_inherited ".%I', a.attname) END, ', ' ORDER BY a.attnum)
                     FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum > 0),
                  CASE WHEN found_by.what_is_stored
                       THEN format(', (SELECT %s FROM (SELECT ($1).*) AS rb_one) AS rb_new CROSS JOIN LATERAL %s AS rb_held', rowbranch.held_values_sql(i.indexrelid, true),
                                   rowbranch.rows_holding_sql(i.indexrelid, (SELECT b.layers_under FROM rowbranch.branch_list b WHERE b.name = rowbranch.session_branch()), 'rb_new.rb_v%s')) END)
      FROM (VALUES ('(SELECT %s FROM (SELECT ($1).*) AS rb_new)')) AS given(pattern)
     CROSS JOIN pg_index i
     CROSS JOIN LATERAL rowbranch.is_found_by_what_is_stored(i.indexrelid) AS found_by(what_is_stored)
     CROSS JOIN LATERAL generate_series(1, i.indnkeyatts) AS k
     CROSS JOIN LATERAL (SELECT pg_get_indexdef(i.indexrelid, k, false)
                                || coalesce((SELECT format(' COLLATE %I.%I', n.nspname, c.collname) FROM pg_collation c JOIN pg_namespace n ON n.oid = c.collnamespace WHERE c.oid = i.indcollation[k - 1]), ''),
                                coalesce((SELECT c.conexclop[k] FROM pg_constraint c WHERE c.conrelid = tbl AND c.conindid = i.indexrelid AND c.conexclop IS NOT NULL),
                                         (SELECT a.amopopr FROM pg_opclass opc JOIN pg_amop a ON a.amopfamily = opc.opcfamily AND a.amoplefttype = opc.opcintype AND a.amoprighttype = opc.opcintype
                                           WHERE opc.oid = i.indclass[k - 1] AND a.amopstrategy = 3))) AS held(value, operator)
     CROSS JOIN LATERAL (SELECT format(CASE WHEN found_by.what_is_stored THEN '(SELECT %s FROM (SELECT "rb_only_inherited ".*) AS rb_one)' ELSE '%s' END, held.value)) AS met(value)
      JOIN pg_operator o ON o.oid = held.operator
      JOIN pg_namespace n ON n.oid = o.oprnamespace
     WHERE i.indexrelid = coalesce((SELECT min(w.indexrelid)
                                      FROM rowbranch.enabled e
                                     CROSS JOIN LATERAL rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) AS w
                                      JOIN pg_class copy ON copy.oid = layer_index AND copy.relname = w.named
                                     WHERE e.relid = tbl),
                                   (SELECT p.indexrelid FROM pg_index p WHERE p.indrelid = tbl AND p.indisprimary))
     GROUP BY given.pattern, i.indexrelid, found_by.what_is_stored
$$;

CREATE FUNCTION rowbranch.rows_of_same_values_sql(held_by regclass, read text, and_also text DEFAULT '') RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('%1$s WHERE rb_new.rb_in AND rb_inherited.rb_in AND %2$s%3$s', read, rowbranch.same_values_sql(held_by, false), and_also)
           || CASE WHEN i.indisexclusion AND i.indnullsnotdistinct
                   THEN format(' UNION ALL %1$s WHERE num_nulls(%2$s) > 0 AND rb_new.rb_in AND rb_inherited.rb_in AND %3$s', read,
                               (SELECT string_agg(format('rb_new.rb_v%s', k), ', ') FROM generate_series(1, i.indnkeyatts) AS k), rowbranch.same_values_sql(held_by))
                   ELSE '' END
      FROM pg_index i
     WHERE i.indexrelid = held_by
$$;

CREATE FUNCTION rowbranch.same_values_sql(held_by regclass, null_excludes_null boolean DEFAULT true) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT string_agg(format(CASE WHEN i.indnullsnotdistinct AND null_excludes_null AND o.oid = 'pg_catalog.=(anyenum, anyenum)'::regoperator
                                  THEN '(rowbranch.same_key(rb_inherited.rb_v%1$s, rb_new.rb_v%1$s) OR (rb_inherited.rb_v%1$s IS NULL AND rb_new.rb_v%1$s IS NULL))'
                                  WHEN o.oid = 'pg_catalog.=(anyenum, anyenum)'::regoperator THEN 'rowbranch.same_key(rb_inherited.rb_v%1$s, rb_new.rb_v%1$s)'
                                  WHEN o.oid = 'pg_catalog.<>(anyenum, anyenum)'::regoperator THEN 'NOT rowbranch.same_key(rb_inherited.rb_v%1$s, rb_new.rb_v%1$s)'
                                  WHEN i.indisexclusion AND i.indnullsnotdistinct AND null_excludes_null
                                  THEN '(rb_inherited.rb_v%1$s OPERATOR(%2$I.%3$s) rb_new.rb_v%1$s OR (rb_inherited.rb_v%1$s IS NULL AND rb_new.rb_v%1$s IS NULL))'
                                  WHEN i.indisexclusion THEN 'rb_inherited.rb_v%1$s OPERATOR(%2$I.%3$s) rb_new.rb_v%1$s'
                                  WHEN i.indnullsnotdistinct AND NOT i.indimmediate
                                       AND EXISTS (SELECT 1 FROM pg_attribute a JOIN pg_type t ON t.oid = a.atttypid WHERE a.attrelid = i.indrelid AND a.attnum = i.indkey[k - 1] AND t.typarray <> 0)
                                  THEN 'ARRAY[rb_inherited.rb_v%1$s] OPERATOR(pg_catalog.=) ARRAY[rb_new.rb_v%1$s]'
                                       ' AND (rowbranch.same_value(rb_inherited.rb_v%1$s, rb_new.rb_v%1$s) OR (rb_inherited.rb_v%1$s IS NULL AND rb_new.rb_v%1$s IS NULL))'
                                  WHEN i.indnullsnotdistinct
                                  THEN '(rowbranch.same_value(rb_inherited.rb_v%1$s, rb_new.rb_v%1$s) OR (rb_inherited.rb_v%1$s IS NULL AND rb_new.rb_v%1$s IS NULL))'
                                  ELSE 'rowbranch.same_value(rb_inherited.rb_v%1$s, rb_new.rb_v%1$s)' END, k, n.nspname, o.oprname), ' AND ' ORDER BY k)
      FROM pg_index i CROSS JOIN LATERAL generate_series(1, i.indnkeyatts) AS k
      LEFT JOIN pg_constraint c ON c.conrelid = i.indrelid AND c.conindid = i.indexrelid AND c.conexclop IS NOT NULL
      LEFT JOIN pg_operator o ON o.oid = c.conexclop[k]
      LEFT JOIN pg_namespace n ON n.oid = o.oprnamespace
     WHERE i.indexrelid = held_by
$$;

CREATE FUNCTION rowbranch.diff(branch text) RETURNS TABLE (tbl regclass, pk jsonb, op text, old_row jsonb, new_row jsonb)
LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_rows_of_body';

CREATE FUNCTION rowbranch.diff_body(branch text, caller oid, caller_path text)
RETURNS TABLE (tbl regclass, pk jsonb, op text, old_row jsonb, new_row jsonb)
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    compared rowbranch.branch_list := rowbranch.branch_under_a_parent(diff_body.branch);
    storage rowbranch.enabled;
BEGIN
    FOR storage IN SELECT * FROM rowbranch.held_tables(compared, caller, 'diff') LOOP
        EXIT WHEN rowbranch.snapshot_is_outdated();
        RETURN QUERY SELECT * FROM rowbranch.rows_as(caller, format(
            'SELECT %L::regclass, jsonb_build_object(%s),'
            ' CASE WHEN x.rb_new THEN ''insert'' WHEN x.rb_gone THEN ''delete'' ELSE ''update'' END,'
            ' rowbranch.row_as_listed(x.rb_was), rowbranch.row_as_listed(x.rb_now) FROM (%s) x WHERE %s',
            storage.relid::oid, rowbranch.key_list(storage.relid, '%1$L, x.%1$I', ', '),
            rowbranch.changes_sql(storage.relid, compared, false), rowbranch.are_seen_sql(storage.relid, caller, ARRAY['x.rb_was', 'x.rb_now'])), caller_path, true, past_policies => true)
            AS listed(c1 regclass, c2 jsonb, c3 text, c4 jsonb, c5 jsonb);
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.conflicts(branch text) RETURNS TABLE (tbl regclass, pk jsonb, base_row jsonb, branch_row jsonb, parent_row jsonb, columns text[])
LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_rows_of_body';

CREATE FUNCTION rowbranch.conflicts_body(branch text, caller oid, caller_path text)
RETURNS TABLE (tbl regclass, pk jsonb, base_row jsonb, branch_row jsonb, parent_row jsonb, columns text[])
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    compared rowbranch.branch_list := rowbranch.branch_under_a_parent(conflicts_body.branch);
    conflicting record;
BEGIN
    FOR conflicting IN SELECT * FROM rowbranch.rows_in_conflict(compared, NULL, NULL, caller, caller_path, 'conflicts') LOOP
        RETURN QUERY SELECT * FROM rowbranch.rows_as(caller, format(
            'SELECT %L::regclass, jsonb_build_object(%s), rowbranch.row_as_listed(x.rb_was), rowbranch.row_as_listed(x.rb_now), rowbranch.row_as_listed(x.rb_parent), x.rb_clash FROM %I x WHERE CASE WHEN %s THEN %s ELSE false END',
            conflicting.relid::oid, rowbranch.key_list(conflicting.relid, '%1$L, x.%1$I', ', '),
            conflicting.kept, rowbranch.are_seen_sql(conflicting.relid, caller, ARRAY['x.rb_was', 'x.rb_now', 'x.rb_parent']),
            CASE WHEN conflicting.is_refused THEN 'NOT ' || rowbranch.is_decided_sql(compared.source, compared.name, conflicting.relid, 'x', 'rb_now') ELSE 'true' END),
            caller_path, true, past_policies => true)
            AS listed(c1 regclass, c2 jsonb, c3 jsonb, c4 jsonb, c5 jsonb, c6 text[]);
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.rows_in_conflict(compared rowbranch.branch_list, taker text, giver text, caller oid, caller_path text, call text, only_of regclass DEFAULT NULL, only_rows jsonb[] DEFAULT NULL,
                                           left_deleted_too boolean DEFAULT false)
RETURNS TABLE (relid regclass, kept text, is_refused boolean)
LANGUAGE plpgsql STABLE AS $$
DECLARE
    storage rowbranch.enabled;
    along record;
    asked regclass[];
    tables regclass[] := '{}';
    clashing text[] := '{}';
    refused_in regclass[] := '{}';
    refused text[] := '{}';
    found text;
    place integer;
BEGIN
    IF only_of IS NOT NULL THEN
        asked := ARRAY(SELECT rowbranch.tables_above(only_of));
        IF EXISTS (SELECT 1 FROM rowbranch.keys_that_take_rows_along() c WHERE c.confrelid = only_of AND c.conrelid = ANY (asked)) THEN
            only_rows := NULL;
        END IF;
    END IF;
    FOR storage IN SELECT * FROM rowbranch.held_tables(compared, caller, call, asked) LOOP
        IF call <> 'resolve' AND rowbranch.snapshot_is_outdated() THEN
            RETURN;
        END IF;
        tables := tables || storage.relid;
        found := rowbranch.keep_rows(caller, format(
            'SELECT %s, x.rb_was, x.rb_now, x.rb_parent, x.rb_clash FROM (%s) x WHERE NOT x.rb_parent_is_base AND NOT x.rb_parent_is_branch AND cardinality(x.rb_clash) IS DISTINCT FROM 0',
            rowbranch.key_list(storage.relid, 'x.%I', ', '), rowbranch.changes_sql(storage.relid, compared, true, only_rows => CASE storage.relid WHEN only_of THEN only_rows END)),
            caller_path, past_policies => true, past_rights => storage.relid <> only_of IS TRUE, read_only => only_of IS NULL);
        clashing := clashing || found;
    END LOOP;
    PERFORM rowbranch.hold_tables_below(tables);
    IF call <> 'resolve' AND rowbranch.snapshot_is_outdated() THEN
        RETURN;
    END IF;
    FOR along IN SELECT * FROM rowbranch.rows_taken_along(compared, taker, giver, caller, tables, clashing, asked => asked, only_of => only_of, only_rows => only_rows,
                                                               left_deleted_too => left_deleted_too) LOOP
        CONTINUE WHEN along.relid <> only_of;
        IF NOT rowbranch.may_read(along.relid, caller) THEN
            RAISE EXCEPTION 'permission denied for table %', (SELECT c.relname FROM pg_class c WHERE c.oid = along.relid) USING ERRCODE = '42501';
        END IF;
        place := array_position(tables, along.relid);
        IF place IS NULL THEN
            tables := tables || along.relid;
            clashing := clashing || along.kept;
        ELSE
            clashing[place] := rowbranch.keep_rows(caller, format('SELECT x.* FROM %I x WHERE NOT EXISTS (SELECT 1 FROM %I a WHERE %s) UNION ALL TABLE %2$I', clashing[place], along.kept,
                                                                  rowbranch.key_list(along.relid, 'rowbranch.same_key(a.%1$I, x.%1$I)', ' AND ')), caller_path, read_only => only_of IS NULL);
        END IF;
    END LOOP;
    IF only_of IS NULL THEN
        FOR storage IN SELECT e.* FROM rowbranch.enabled_tables() e WHERE rowbranch.has_refused_rows(e.relid, coalesce(taker, compared.source), coalesce(giver, compared.name)) LOOP
            CONTINUE WHEN NOT rowbranch.hold(storage.relid, false);
            IF call <> 'resolve' AND rowbranch.snapshot_is_outdated() THEN
                RETURN;
            END IF;
            PERFORM rowbranch.refuse_a_key_compared_by_names(storage.relid, caller);
            PERFORM rowbranch.refuse_a_sum_that_cannot_be_made(storage.relid);
            place := array_position(tables, storage.relid);
            refused_in := refused_in || storage.relid;
            found := rowbranch.changes_of_the_giver_sql(storage.relid, compared, coalesce(giver, compared.name),
                                                        rowbranch.keys_decided_sql(storage.relid, coalesce(taker, compared.source), coalesce(giver, compared.name), false, are_refused => true));
            refused := refused || rowbranch.keep_rows(caller, CASE WHEN place IS NULL THEN found ELSE format(
                'SELECT %1$s, z.rb_was, z.rb_now, z.rb_parent, z.rb_clash FROM (SELECT DISTINCT ON (%1$s) z.* FROM (SELECT c.*, false AS rb_alone FROM %2$I c UNION ALL SELECT x.*, true FROM (%3$s) x) z ORDER BY %1$s, z.rb_alone) z WHERE z.rb_alone',
                rowbranch.key_list(storage.relid, 'z.%I', ', '), clashing[place], found) END,
                caller_path, past_policies => true, read_only => true);
        END LOOP;
    END IF;
    RETURN QUERY SELECT listed.* FROM (SELECT c.*, false FROM unnest(tables, clashing) AS c UNION ALL SELECT r.*, true FROM unnest(refused_in, refused) AS r) AS listed(tbl, rows_listed, are_refused)
                  WHERE only_of IS NULL OR listed.tbl = only_of ORDER BY listed.tbl::oid, listed.are_refused;
END
$$;

CREATE FUNCTION rowbranch.has_refused_rows(tbl regclass, taker text, giver text) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT EXISTS (SELECT 1 FROM rowbranch.decisions d WHERE d.tbl = has_refused_rows.tbl AND d.taker = has_refused_rows.taker AND d.giver = has_refused_rows.giver AND d.is_refused)
$$;

CREATE FUNCTION rowbranch.changes_of_the_giver_sql(tbl regclass, compared rowbranch.branch_list, giver text, keys text, source_pin bigint DEFAULT NULL, with_the_recorded_key boolean DEFAULT false) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT y.*, %s AS rb_clash FROM (SELECT %s, CASE WHEN rb_was.rb_there THEN ROW(%s)::%s END AS rb_was, CASE WHEN rb_mine.rb_there THEN ROW(%5$s)::%4$s END AS rb_now, CASE WHEN rb_source.rb_there THEN ROW(%6$s)::%4$s END AS rb_parent'
                  ' FROM %7$s WHERE NOT %8$s AND NOT %9$s OFFSET 0) y',
                  rowbranch.columns_the_giver_changed_sql('y', CASE giver WHEN compared.name THEN 'rb_now' ELSE 'rb_parent' END), rowbranch.key_list(tbl, 'k.%I', ', ') || CASE WHEN with_the_recorded_key THEN ', k.rb_pk' ELSE '' END, rowbranch.column_list(tbl, 'rb_was.%I', 'carried'), tbl,
                  rowbranch.column_list(tbl, 'rb_mine.%I', 'carried'), rowbranch.column_list(tbl, 'rb_source.%I', 'carried'),
                  rowbranch.sides_of_a_key_sql(tbl, keys, compared, NULL, NULL, NULL, rowbranch.rows_of_the_source_sql(tbl, compared, source_pin)),
                  rowbranch.is_same_side_sql(tbl, CASE giver WHEN compared.name THEN 'rb_mine' ELSE 'rb_source' END, 'rb_was'),
                  '(' || rowbranch.is_same_side_sql(tbl, 'rb_mine', 'rb_source') || rowbranch.but_for_sums_sql(tbl, 'rb_mine.%I', 'rb_was.%I', 'rb_source.%I') || ')')
$$;

CREATE FUNCTION rowbranch.columns_the_giver_changed_sql(read_as text, row_of_the_giver text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT format('CASE WHEN %1$s.rb_was IS DISTINCT FROM NULL AND %1$s.rb_now IS DISTINCT FROM NULL AND %1$s.rb_parent IS DISTINCT FROM NULL'
                  ' THEN coalesce((SELECT rowbranch.changed_columns(o.one, o.other) FROM (VALUES (%1$s.%2$s, %1$s.rb_was)) AS o(one, other)), ''{}'') END', read_as, row_of_the_giver)
$$;

CREATE FUNCTION rowbranch.keys_the_giver_changed_sql(tbl regclass, compared rowbranch.branch_list, giver text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE giver WHEN compared.name THEN format('SELECT %s FROM %s l WHERE l.rb_layer = %s', rowbranch.key_list(tbl, 'l.%I', ', '), e.layer, compared.layer)
                      ELSE rowbranch.keys_changed_under_sql(e, compared, 0, parent.layer || parent.layers_under, parent.pin || parent.pins_under) END
      FROM rowbranch.enabled e LEFT JOIN rowbranch.branch_list parent ON parent.name = compared.source AND compared.source <> 'main' WHERE e.relid = tbl
$$;

CREATE FUNCTION rowbranch.tables_above(tbl regclass) RETURNS SETOF regclass
LANGUAGE sql STABLE AS $$
    WITH RECURSIVE above(tbl) AS (SELECT tables_above.tbl::oid UNION SELECT c.confrelid FROM above JOIN rowbranch.keys_that_take_rows_along() c ON c.conrelid = above.tbl)
    SELECT above.tbl::regclass FROM above
$$;

CREATE FUNCTION rowbranch.keys_that_take_rows_along() RETURNS SETOF pg_constraint
LANGUAGE sql STABLE AS $$
    SELECT c.* FROM pg_constraint c
     WHERE c.contype = 'f' AND c.conenforced AND c.confdeltype IN ('c', 'n', 'd')
       AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = c.conrelid) AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = c.confrelid)
     ORDER BY c.oid
$$;

CREATE FUNCTION rowbranch.rows_taken_along(compared rowbranch.branch_list, taker text, giver text, caller oid, tables regclass[], clashing text[], source_pin bigint DEFAULT NULL,
                                           asked regclass[] DEFAULT NULL, only_of regclass DEFAULT NULL, only_rows jsonb[] DEFAULT NULL, left_deleted_too boolean DEFAULT false)
RETURNS TABLE (relid regclass, kept text)
LANGUAGE plpgsql STABLE AS $$
DECLARE
    of_decisions boolean := clashing IS NULL;
    gone_from regclass[] := '{}';
    gone_on text[] := '{}';
    kept_by text[] := '{}';
    rows_gone text[] := '{}';
    deleted record;
    held pg_constraint;
    place text;
    changes_of jsonb := '{}';
    parts_of jsonb := '{}';
    found text;
    nth integer := 1;
BEGIN
    FOR deleted IN SELECT roots.tbl, roots.side, roots.found, NULL AS kept_by FROM rowbranch.rows_deleted_in_a_conflict(compared, taker, giver, tables, clashing, source_pin, left_deleted_too) AS roots
                   UNION ALL
                   SELECT * FROM rowbranch.rows_deleted_beside_a_conflict(compared, source_pin, asked, only_of, only_rows) LOOP
        found := rowbranch.keep_rows(caller, deleted.found, 'pg_catalog, pg_temp', past_rights => true, read_only => NOT of_decisions);
        IF rowbranch.has_kept_rows(caller, found) THEN
            gone_from := gone_from || deleted.tbl;
            gone_on := gone_on || deleted.side;
            kept_by := array_append(kept_by, deleted.kept_by);
            rows_gone := rows_gone || found;
        END IF;
    END LOOP;
    WHILE nth <= cardinality(rows_gone) LOOP
        FOR held IN SELECT * FROM rowbranch.keys_that_take_rows_along() c WHERE c.confrelid = gone_from[nth] LOOP
            CONTINUE WHEN held.conrelid <> ALL (asked);
            place := format('%s %s', held.conrelid::oid, gone_on[nth]);
            IF NOT changes_of ? place THEN
                changes_of := changes_of || jsonb_build_object(place, rowbranch.keep_rows(
                    caller, rowbranch.changes_of_a_side_sql(held.conrelid, compared, gone_on[nth], source_pin, CASE held.conrelid WHEN only_of THEN only_rows END), 'pg_catalog, pg_temp', past_rights => true, read_only => NOT of_decisions));
            END IF;
            CONTINUE WHEN changes_of ->> place IS NULL;
            found := rowbranch.keep_rows(caller, format('SELECT x.* FROM (%s) x%s', rowbranch.children_taken_along_sql(held, changes_of ->> place, rows_gone[nth], CASE gone_on[nth] WHEN compared.name THEN 'rb_now' ELSE 'rb_parent' END,
                                                                                    CASE gone_on[nth] WHEN compared.name THEN 'rb_parent' ELSE 'rb_now' END,
                                                                                    CASE WHEN kept_by[nth] IS NULL THEN ARRAY(SELECT jsonb_array_elements_text(parts_of -> held.conrelid::oid::text)) END),
                                                 CASE WHEN kept_by[nth] IS NOT NULL THEN ' WHERE ' || rowbranch.is_decided_sql(kept_by[nth], gone_on[nth], held.conrelid, 'x', CASE gone_on[nth] WHEN compared.name THEN 'rb_now' ELSE 'rb_parent' END, clashing => 'rb_columns', refused_too => false) END),
                                         'pg_catalog, pg_temp', past_rights => true, read_only => NOT of_decisions);
            CONTINUE WHEN NOT rowbranch.has_kept_rows(caller, found);
            parts_of := parts_of || jsonb_build_object(held.conrelid::oid::text, coalesce(parts_of -> held.conrelid::oid::text, '[]') || to_jsonb(found));
            CONTINUE WHEN of_decisions AND gone_on[nth] <> giver;
            found := rowbranch.keep_rows(caller, format('SELECT x.rb_was FROM %I x WHERE x.rb_columns IS NULL AND %s %s', found, CASE WHEN NOT of_decisions THEN 'NOT' END,
                                                                         CASE WHEN of_decisions OR gone_on[nth] = taker AND NOT left_deleted_too THEN rowbranch.is_decided_sql(taker, giver, held.conrelid, 'x', CASE giver WHEN compared.name THEN 'rb_now' ELSE 'rb_parent' END, clashing => 'rb_columns')
                                                                                           ELSE 'false' END), 'pg_catalog, pg_temp', past_rights => true, read_only => NOT of_decisions);
            gone_from := gone_from || held.conrelid::regclass;
            gone_on := gone_on || gone_on[nth];
            rows_gone := rows_gone || found;
        END LOOP;
        nth := nth + 1;
    END LOOP;
    FOR place IN SELECT * FROM jsonb_object_keys(parts_of) LOOP
        relid := place::oid::regclass;
        kept := rowbranch.keep_rows(caller, rowbranch.clashes_of_children_sql(relid, ARRAY(SELECT jsonb_array_elements_text(parts_of -> place))), 'pg_catalog, pg_temp', past_rights => true,
                                    read_only => NOT of_decisions);
        RETURN NEXT;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.has_kept_rows(caller oid, kept text) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT found.is_any FROM rowbranch.rows_as(caller, format('SELECT EXISTS (SELECT 1 FROM %I)', kept), 'pg_catalog, pg_temp', true) AS found(is_any boolean)
$$;

CREATE FUNCTION rowbranch.rows_deleted_in_a_conflict(compared rowbranch.branch_list, taker text, giver text, tables regclass[], clashing text[], source_pin bigint, left_deleted_too boolean) RETURNS TABLE (tbl regclass, side text, found text)
LANGUAGE sql STABLE AS $$
    SELECT c.tbl, gone.side, format('SELECT x.rb_was FROM %I x WHERE x.rb_was IS DISTINCT FROM NULL AND x.%s IS NOT DISTINCT FROM NULL AND NOT %s', c.clashing, gone.here,
                                    CASE WHEN gone.side = taker AND NOT left_deleted_too THEN rowbranch.is_decided_sql(taker, giver, c.tbl, 'x', gone.there) ELSE 'false' END)
      FROM unnest(tables, clashing) AS c(tbl, clashing) CROSS JOIN (VALUES (compared.name, 'rb_now', 'rb_parent'), (compared.source, 'rb_parent', 'rb_now')) AS gone(side, here, there)
     WHERE c.tbl IN (SELECT held.confrelid FROM rowbranch.keys_that_take_rows_along() held)
    UNION ALL
    SELECT d.tbl, d.taker, format('SELECT ROW(%s)::%s AS rb_was FROM %s WHERE rb_was.rb_there AND NOT CASE WHEN k.rb_changed THEN %s OR %s ELSE %6$s.rb_there IS NULL AND %5$s END', rowbranch.column_list(d.tbl, 'rb_was.%I', 'carried'), d.tbl,
                                 rowbranch.sides_of_a_key_sql(d.tbl, format(
                                     'SELECT k.*, d.was_changed_by_the_giver AS rb_changed FROM rowbranch.decisions d CROSS JOIN LATERAL jsonb_to_record(d.pk) AS k(%s) WHERE d.tbl = %s AND d.taker = %L AND d.giver = %L AND d.was_changed_by_the_giver IS NOT NULL',
                                     (SELECT string_agg(format('%I %s', a.attname, format_type(a.atttypid, a.atttypmod)), ', ')
                                        FROM pg_index i JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY ((i.indkey::smallint[])[0:i.indnkeyatts - 1]) WHERE i.indrelid = d.tbl AND i.indisprimary),
                                     d.tbl::oid, d.taker, d.giver), compared, NULL, NULL, NULL, rowbranch.rows_of_the_source_sql(d.tbl, compared, source_pin)),
                                 rowbranch.is_set_back_sql(d.tbl, sides.of_the_taker || '.%I') || ' AND NOT '
                                 || rowbranch.is_set_back_sql(d.tbl, sides.of_the_taker || '.%I', sides.of_the_giver || '.%I', 'coalesce(rb_was.%1$I, ' || sides.of_the_giver || '.%1$I)'), rowbranch.is_set_back_sql(d.tbl, sides.of_the_giver || '.%I'), sides.of_the_taker)
      FROM (SELECT DISTINCT d.tbl::regclass AS tbl, d.taker, d.giver
              FROM rowbranch.decisions d
             WHERE d.is_written_back AND (d.taker, d.giver) IN ((compared.name, compared.source), (compared.source, compared.name))
               AND d.tbl IN (SELECT held.confrelid FROM rowbranch.keys_that_take_rows_along() held)) AS d
     CROSS JOIN LATERAL (SELECT CASE d.taker WHEN compared.name THEN 'rb_mine' ELSE 'rb_source' END, CASE d.taker WHEN compared.name THEN 'rb_source' ELSE 'rb_mine' END) AS sides(of_the_taker, of_the_giver)
    UNION ALL
    SELECT d.tbl, giver, format('SELECT x.rb_was FROM (%s) x WHERE x.rb_was IS DISTINCT FROM NULL AND NOT x.rb_parent_is_base AND NOT x.rb_parent_is_branch AND cardinality(x.rb_clash) IS DISTINCT FROM 0'
                                ' AND x.%s IS NOT DISTINCT FROM NULL AND %s',
                                rowbranch.changes_sql(d.tbl, compared, true, rowbranch.rows_of_the_source_sql(d.tbl, compared, source_pin)),
                                sides.of_the_giver, rowbranch.is_decided_sql(taker, giver, d.tbl, 'x', sides.of_the_giver))
      FROM (SELECT DISTINCT d.tbl::regclass AS tbl
              FROM rowbranch.decisions d
             WHERE NOT d.is_written_back AND d.seen_image IS NULL AND d.taker = rows_deleted_in_a_conflict.taker AND d.giver = rows_deleted_in_a_conflict.giver
               AND d.tbl IN (SELECT held.confrelid FROM rowbranch.keys_that_take_rows_along() held)) AS d
     CROSS JOIN (SELECT CASE giver WHEN compared.name THEN 'rb_now' ELSE 'rb_parent' END AS of_the_giver) AS sides
     WHERE clashing IS NULL
$$;

CREATE FUNCTION rowbranch.rows_deleted_beside_a_conflict(compared rowbranch.branch_list, source_pin bigint, asked regclass[], only_of regclass, only_rows jsonb[])
RETURNS TABLE (tbl regclass, side text, found text, kept_by text)
LANGUAGE sql STABLE AS $$
    WITH decided AS (
        SELECT DISTINCT d.tbl::regclass AS tbl, d.taker, d.giver, d.is_written_back FROM rowbranch.decisions d WHERE (d.taker, d.giver) IN ((compared.name, compared.source), (compared.source, compared.name)))
    SELECT d.tbl, d.giver, format('SELECT ROW(%s)::%s AS rb_was FROM %s WHERE rb_was.rb_there AND %s.rb_there IS NULL', rowbranch.column_list(d.tbl, 'rb_was.%I', 'carried'), d.tbl,
                                  rowbranch.sides_of_a_key_sql(d.tbl, rowbranch.keys_decided_sql(d.tbl, d.taker, d.giver, true), compared, NULL, NULL, NULL, rowbranch.rows_of_the_source_sql(d.tbl, compared, source_pin)),
                                  CASE d.taker WHEN compared.name THEN 'rb_mine' ELSE 'rb_source' END), NULL
      FROM decided d
     WHERE d.is_written_back AND d.tbl IN (SELECT held.confrelid FROM rowbranch.keys_that_take_rows_along() held)
    UNION ALL
    SELECT held.confrelid, d.giver, format('SELECT ROW(%s)::%s AS rb_was FROM (%s) k CROSS JOIN LATERAL (SELECT * FROM (%s) o WHERE %s OFFSET 0) fk CROSS JOIN LATERAL (SELECT * FROM (%s) p WHERE %s OFFSET 0) pk'
                                           ' WHERE NOT EXISTS (SELECT 1 FROM (%s) g WHERE %s OFFSET 0) OR NOT EXISTS (SELECT 1 FROM (%s) g WHERE %s OFFSET 0)', rowbranch.column_list(held.confrelid, 'pk.%I', 'carried'), held.confrelid::regclass,
                                           rowbranch.keys_decided_sql(d.tbl, d.taker, d.giver, false) || rowbranch.is_one_of_the_rows_sql(d.tbl, 'k', CASE d.tbl WHEN only_of THEN only_rows END), rowbranch.common_point_sql(d.tbl, compared), rowbranch.key_list(d.tbl, 'rowbranch.same_key(o.%1$I, k.%1$I)', ' AND '),
                                           rowbranch.common_point_sql(held.confrelid, compared), rowbranch.same_key_values_sql(held, 'fk', 'p'),
                                           of_the_giver.parents, rowbranch.key_list(held.confrelid, 'rowbranch.same_key(g.%1$I, pk.%1$I)', ' AND '),
                                           of_the_giver.children, rowbranch.key_list(d.tbl, 'rowbranch.same_key(g.%1$I, k.%1$I)', ' AND ')), d.taker
      FROM decided d CROSS JOIN rowbranch.keys_that_take_rows_along() held
     CROSS JOIN LATERAL (SELECT CASE d.giver WHEN compared.name THEN rowbranch.branch_sql(held.confrelid, compared.name) ELSE rowbranch.rows_of_the_source_sql(held.confrelid, compared, source_pin) END,
                                CASE d.giver WHEN compared.name THEN rowbranch.branch_sql(d.tbl, compared.name) ELSE rowbranch.rows_of_the_source_sql(d.tbl, compared, source_pin) END) AS of_the_giver(parents, children)
     WHERE NOT d.is_written_back AND held.conrelid = d.tbl AND held.conrelid <> ALL (asked) IS NOT TRUE
$$;

CREATE FUNCTION rowbranch.keys_decided_sql(tbl regclass, taker text, giver text, are_written_back boolean, are_refused boolean DEFAULT false) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT k.*%s FROM rowbranch.decisions d CROSS JOIN LATERAL jsonb_to_record(d.pk) AS k(%s) WHERE d.tbl = %s AND d.taker = %L AND d.giver = %L AND d.is_written_back = %L%s',
                  CASE WHEN are_refused THEN ', d.pk AS rb_pk' END, string_agg(format('%I %s', a.attname, format_type(a.atttypid, a.atttypmod)), ', '), tbl::oid, taker, giver, are_written_back, CASE WHEN are_refused THEN ' AND d.is_refused' END)
      FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum = ANY (rowbranch.columns_of_the_key(tbl))
$$;

CREATE FUNCTION rowbranch.is_set_back_sql(tbl regclass, of_the_side text, of_the_common_row text DEFAULT 'rb_was.%I', of_a_sum text DEFAULT NULL) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('rowbranch.same_values(ROW(%s), ROW(%s))', rowbranch.column_list(tbl, of_the_side, 'compared', without_a_rule.names), rowbranch.column_list(tbl, of_the_common_row, 'compared', without_a_rule.names, of_a_sum))
      FROM rowbranch.columns_by_rule(tbl, false) AS without_a_rule(names)
$$;

CREATE FUNCTION rowbranch.rows_of_the_source_sql(tbl regclass, compared rowbranch.branch_list, source_pin bigint) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN source_pin IS NOT NULL THEN rowbranch.read_sql(tbl, source_pin, NULL, true, array_remove(parent.layer || parent.layers_under, NULL), array_remove(parent.pin || parent.pins_under, NULL))
                WHEN compared.source = 'main' THEN format('SELECT * FROM %s rb_main', tbl) ELSE rowbranch.branch_sql(tbl, compared.source) END
      FROM (VALUES (compared.source)) AS of_the_source(name) LEFT JOIN rowbranch.branch_list parent ON parent.name = of_the_source.name AND parent.name <> 'main'
$$;

CREATE FUNCTION rowbranch.changes_of_a_side_sql(tbl regclass, compared rowbranch.branch_list, side text, source_pin bigint, only_rows jsonb[], only_keys text DEFAULT NULL) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    storage rowbranch.enabled;
    parent rowbranch.branch_list;
    layers integer[] := '{}';
    pins bigint[] := '{}';
    rows_of_the_source text := rowbranch.rows_of_the_source_sql(tbl, compared, source_pin);
BEGIN
    IF compared.source <> 'main' THEN
        SELECT * INTO parent FROM rowbranch.branch_list b WHERE b.name = compared.source;
        layers := parent.layer || parent.layers_under;
        pins := parent.pin || parent.pins_under;
    END IF;
    IF side = compared.name THEN
        RETURN format('SELECT %s, x.rb_was, x.rb_now, x.rb_parent FROM (%s) x WHERE NOT x.rb_new', rowbranch.key_list(tbl, 'x.%I', ', '), rowbranch.changes_sql(tbl, compared, true, rows_of_the_source, only_rows => only_rows));
    END IF;
    SELECT * INTO storage FROM rowbranch.enabled e WHERE e.relid = tbl;
    RETURN format('SELECT %1$s, ROW(%2$s)::%5$s AS rb_was, CASE WHEN rb_mine.rb_there THEN ROW(%3$s)::%5$s END AS rb_now, CASE WHEN rb_source.rb_there THEN ROW(%4$s)::%5$s END AS rb_parent FROM %6$s WHERE rb_was.rb_there',
                  rowbranch.key_list(tbl, 'k.%I', ', '), rowbranch.column_list(tbl, 'rb_was.%I', 'carried'), rowbranch.column_list(tbl, 'rb_mine.%I', 'carried'), rowbranch.column_list(tbl, 'rb_source.%I', 'carried'), tbl,
                  rowbranch.sides_of_a_key_sql(tbl, (SELECT format('SELECT * FROM (%s) k WHERE true%s', changed.keys, rowbranch.is_one_of_the_rows_sql(tbl, 'k', only_rows))
                                                                       FROM coalesce(only_keys, rowbranch.keys_changed_under_sql(storage, compared, coalesce(source_pin, 0), layers, pins)) AS changed(keys) WHERE changed.keys IS NOT NULL), compared, source_pin, layers, pins, rows_of_the_source));
END
$$;

CREATE FUNCTION rowbranch.children_taken_along_sql(held pg_constraint, changes text, rows_gone text, here text, there text, found_before text[]) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT x.*, CASE WHEN %1$s THEN NULL::text[] ELSE %2$L END AS rb_columns FROM %3$I x CROSS JOIN LATERAL (SELECT (x.rb_was).*) fk'
                  ' WHERE x.%4$s IS DISTINCT FROM NULL AND CASE WHEN %1$s THEN %5$s ELSE %6$s AND NOT %7$s END AND EXISTS (SELECT 1 FROM (SELECT (n.rb_was).* FROM %8$I n) pk WHERE %9$s)%10$s',
                  format('x.%s IS NOT DISTINCT FROM NULL', here), acted.names, changes, there, (held.confdeltype IN ('c', 'd'))::text,
                  CASE held.confdeltype WHEN 'c' THEN 'false' WHEN 'n' THEN acted.are_null ELSE rowbranch.differs_in_columns_sql(held.conrelid, acted.columns, '(x.' || here || ').%I', '(x.rb_was).%I') END,
                  rowbranch.differs_in_columns_sql(held.conrelid, held.conkey, '(x.' || there || ').%I', '(x.rb_was).%I'), rows_gone, rowbranch.same_key_values_sql(held, 'fk', 'pk'),
                  (SELECT string_agg(format(' AND NOT EXISTS (SELECT 1 FROM %I f WHERE f.rb_columns IS NULL AND %s)', before, rowbranch.key_list(held.conrelid, 'rowbranch.same_key(f.%1$I, x.%1$I)', ' AND ')), '')
                     FROM unnest(found_before) AS before))
      FROM (SELECT set_by.columns, array_agg(a.attname::text ORDER BY a.attnum) AS names, string_agg(format('(x.%s).%I IS NULL', here, a.attname), ' AND ') AS are_null
              FROM (SELECT CASE WHEN cardinality(held.confdelsetcols) > 0 THEN held.confdelsetcols ELSE held.conkey END AS columns) AS set_by
              JOIN pg_attribute a ON a.attrelid = held.conrelid AND a.attnum = ANY (set_by.columns) GROUP BY set_by.columns) AS acted
$$;

CREATE FUNCTION rowbranch.clashes_of_children_sql(tbl regclass, parts text[]) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT %1$s, x.rb_was, x.rb_now, x.rb_parent, CASE WHEN x.rb_now IS DISTINCT FROM NULL AND x.rb_parent IS DISTINCT FROM NULL THEN'
                  ' (SELECT array_agg(a.attname::text ORDER BY a.attnum) FROM pg_attribute a WHERE a.attrelid = %2$s AND NOT a.attisdropped AND a.attname = ANY (%3$s || x.rb_columns)) END AS rb_clash'
                  ' FROM (SELECT %4$s, (array_agg(y.rb_was))[1] AS rb_was, (array_agg(y.rb_now))[1] AS rb_now, (array_agg(y.rb_parent))[1] AS rb_parent, array_agg(u.name) AS rb_columns'
                  ' FROM (%5$s) y LEFT JOIN LATERAL unnest(y.rb_columns) AS u(name) ON true GROUP BY %4$s) x',
                  rowbranch.key_list(tbl, 'x.%I', ', '), tbl::oid, rowbranch.clash_sql(tbl, '(x.rb_parent).%I', '(x.rb_was).%I', '(x.rb_now).%I'), rowbranch.key_list(tbl, 'y.%I', ', '),
                  (SELECT string_agg(format('TABLE %I', part), ' UNION ALL ') FROM unnest(parts) AS part))
$$;

CREATE FUNCTION rowbranch.where_conflicts_are_listed(giver text, beside_it text, hides_some boolean) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT format('rowbranch.conflicts_from(%L) lists %s%s.', giver, CASE WHEN hides_some THEN 'those that this role may see' ELSE 'them' END, ' in a session on "' || beside_it || '"')
           || CASE WHEN hides_some THEN ' Row-level security hides others from it: a role that sees them has to decide them and merge.' ELSE '' END
$$;

CREATE FUNCTION rowbranch.decided_rows_taken_along(compared rowbranch.branch_list, taker text, giver text, caller oid, caller_path text, source_pin bigint DEFAULT NULL)
RETURNS TABLE (relid regclass, kept text)
LANGUAGE plpgsql STABLE AS $$
DECLARE
    refused text;
    hides_some boolean;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM rowbranch.decisions d WHERE (d.taker, d.giver) IN ((compared.name, compared.source), (compared.source, compared.name))) THEN
        RETURN;
    END IF;
    FOR relid, kept, refused IN
        SELECT coalesce(along.relid, turned_down.relid), along.kept, turned_down.keys
          FROM rowbranch.rows_taken_along(compared, taker, giver, caller, NULL, NULL, source_pin) WITH ORDINALITY AS along(relid, kept, place)
          FULL JOIN (SELECT e.relid, rowbranch.keys_decided_sql(e.relid, taker, giver, false, are_refused => true) AS keys FROM rowbranch.enabled e WHERE rowbranch.has_refused_rows(e.relid, taker, giver)) turned_down
            ON turned_down.relid::oid = along.relid::oid
         ORDER BY along.place, turned_down.relid::oid LOOP
        IF kept IS NOT NULL THEN
            SELECT undecided.hides_some INTO hides_some
              FROM rowbranch.rows_as(caller, format('SELECT bool_or(NOT x.rb_seen) FROM (SELECT x.*, %s AS rb_seen FROM %I x OFFSET 0) x WHERE CASE WHEN x.rb_seen THEN NOT %s ELSE true END',
                                                    rowbranch.are_seen_sql(relid, caller, ARRAY['x.rb_was', 'x.rb_now', 'x.rb_parent']), kept,
                                                    rowbranch.is_decided_sql(taker, giver, relid, 'x', CASE giver WHEN compared.name THEN 'rb_now' ELSE 'rb_parent' END)),
                                     caller_path, true, past_policies => true) AS undecided(hides_some boolean);
            IF hides_some IS NOT NULL THEN
                RAISE EXCEPTION 'branch "%" changed rows that its parent changed differently', compared.name
                    USING ERRCODE = 'RB409', DETAIL = format('Rows of table "%s" that a foreign key deleted or changed with a row in conflict are not decided.', (SELECT c.relname FROM pg_class c WHERE c.oid = relid)),
                          HINT = rowbranch.where_conflicts_are_listed(giver, CASE giver WHEN compared.name THEN taker END, hides_some);
            END IF;
        END IF;
        IF refused IS NOT NULL THEN
            PERFORM rowbranch.refuse_a_key_compared_by_names(relid, caller);
            refused := rowbranch.keep_rows(caller, rowbranch.changes_of_the_giver_sql(relid, compared, giver, refused, source_pin, with_the_recorded_key => true), rowbranch.path_where_keys_are_compared(ARRAY[relid], caller, caller_path), past_rights => true);
            PERFORM rowbranch.refuse_rows_changed_since_they_were_refused(relid, refused, CASE giver WHEN compared.name THEN 'rb_now' ELSE 'rb_parent' END, taker, giver, caller, caller_path);
            kept := rowbranch.keep_rows(caller, format('SELECT %s, x.rb_was, x.rb_now, x.rb_parent, %L::text[] AS rb_clash FROM %I x', rowbranch.key_list(relid, 'x.%I', ', '),
                                                       ARRAY(SELECT a.attname FROM pg_attribute a WHERE a.attrelid = relid AND a.attnum > 0 AND NOT a.attisdropped), refused)
                                                || CASE WHEN kept IS NULL THEN ''
                                                        ELSE format(' UNION ALL SELECT x.* FROM %I x WHERE NOT EXISTS (SELECT 1 FROM %I r WHERE %s)', kept, refused, rowbranch.key_list(relid, 'rowbranch.same_key(r.%1$I, x.%1$I)', ' AND ')) END,
                                        'pg_catalog, pg_temp', past_rights => true);
        END IF;
        RETURN NEXT;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.refuse_rows_changed_since_they_were_refused(tbl regclass, refused text, theirs text, taker text, giver text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql STABLE AS $$
DECLARE
    hides_some boolean := (
        SELECT undecided.hides_some
          FROM rowbranch.rows_as(caller, format('SELECT bool_or(NOT (%s)) FROM (SELECT x.* FROM %I x WHERE NOT EXISTS (SELECT 1 FROM rowbranch.decisions rb_d WHERE NOT rb_d.is_written_back AND (rb_d.taker, rb_d.giver, rb_d.tbl, rb_d.pk) = (%L, %L, %s, x.rb_pk) AND %s) OFFSET 0) x',
                                                rowbranch.are_seen_sql(tbl, caller, ARRAY['x.rb_was', 'x.rb_now', 'x.rb_parent']), refused, taker, giver, tbl::oid, rowbranch.is_still_the_row_refused_sql('x.' || theirs)),
                                 caller_path, true, past_policies => true) AS undecided(hides_some boolean));
BEGIN
    IF hides_some IS NOT NULL THEN
        RAISE EXCEPTION '"%" changed rows again that "%" had refused', giver, taker
            USING ERRCODE = 'RB409', DETAIL = format('Rows of table "%s" are to be decided again.', (SELECT c.relname FROM pg_class c WHERE c.oid = tbl)),
                  HINT = rowbranch.where_conflicts_are_listed(giver, taker, hides_some);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.is_still_the_row_refused_sql(row_of_the_giver text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT format('CASE WHEN rb_d.seen_image IS NULL THEN %1$s IS NOT DISTINCT FROM NULL ELSE rowbranch.is_row_of_image(rb_d.seen_image, %1$s, ''{}'') END', row_of_the_giver)
$$;

CREATE FUNCTION rowbranch.merge(branch text) RETURNS bigint
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.give_from(branch text, leaves_some_out boolean) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_give_from';

CREATE FUNCTION rowbranch.has_run_an_action() RETURNS boolean
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_has_run_an_action';

CREATE FUNCTION rowbranch.keys_broken(OUT held oid, OUT lacks_its_parent boolean, OUT is_restricted boolean, OUT children text) RETURNS SETOF record
LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_keys_broken';

CREATE FUNCTION rowbranch.was_a_child_of_the_row(tbl oid, place tid, written_by xid) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_was_a_child_of_the_row';

CREATE FUNCTION rowbranch.was_a_child_of_the_row(table_and_key record) RETURNS boolean
LANGUAGE c STABLE STRICT AS 'MODULE_PATHNAME', 'rowbranch_was_a_child_by_its_key';

CREATE FUNCTION rowbranch.refuse_values_inherited_too(storage rowbranch.enabled, pin bigint, layer integer, layers_under integer[], pins_under bigint[], caller oid, caller_path text, way_on text, with_deferrable_ones boolean DEFAULT false) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM 1 FROM rowbranch.rows_as(caller, format(
        'SELECT count(rb_checked) FROM (SELECT rb_row.*%s FROM (SELECT %s FROM %s l WHERE l.rb_layer = %s AND NOT l.rb_dead) AS rb_row) AS rb_checked',
        rowbranch.free_values_sql(storage.relid, rowbranch.read_sql(storage.relid, pin, refuse_values_inherited_too.layer, false, layers_under, pins_under), layers_under,
                                  read_for_deferrable_ones => CASE WHEN with_deferrable_ones THEN rowbranch.read_sql(storage.relid, pin, refuse_values_inherited_too.layer, true, layers_under, pins_under) END,
                                  layers_for_deferrable_ones => refuse_values_inherited_too.layer || layers_under),
        rowbranch.column_list(storage.relid, 'l.%I', 'carried'), storage.layer, refuse_values_inherited_too.layer),
        rowbranch.path_over_hidden_rows(storage.relid, caller, caller_path), false, past_policies => true, way_on => way_on) AS checked(c1 bigint);
END
$$;

CREATE FUNCTION rowbranch.note_rows_not_written(due bigint, written bigint) RETURNS bigint
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_note_rows_not_written';

CREATE FUNCTION rowbranch.way_on_where_values_meet(changed_on text, source text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT format('A row that "%s" inserted or changed and a row of "%s" would both hold that value. Delete or change one of the two in a session on the branch it is on, and merge again.', changed_on, source)
$$;

CREATE FUNCTION rowbranch.take_from_branch(branch text, call text, caller oid, caller_path text, OUT listed bigint, OUT applied bigint, OUT changed regclass[], OUT kept_of text[], OUT with_keys boolean) RETURNS record
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    merged rowbranch.branch_list := rowbranch.branch_under_a_parent(take_from_branch.branch);
    held rowbranch.enabled[];
    asks_policies boolean;
    writes text;
    asked_first text;
    keeps_rows_from_the_role regclass;
    hides_some boolean := false;
    due bigint := 0;
    unwritable bigint := 0;
    changed_differently bigint := 0;
    written bigint;
    due_before bigint;
    parent rowbranch.branch_list;
    parents_of record;
    along record;
    tables_along regclass[];
    kept_along text[];
    changes_left_out bigint := 0;
    rows_held_first text;
BEGIN
    listed := 0;
    applied := 0;
    PERFORM rowbranch.lock_branches_of_one_branch_of_main(take_from_branch.branch);
    PERFORM 1 FROM rowbranch.branch_list b WHERE b.name = take_from_branch.branch FOR UPDATE;
    merged := rowbranch.branch_under_a_parent(take_from_branch.branch);
    EXECUTE format('LOCK TABLE rowbranch.branch_%s IN SHARE ROW EXCLUSIVE MODE', merged.layer);
    IF merged.source <> 'main' THEN
        SELECT * INTO parent FROM rowbranch.branch_list b WHERE b.name = merged.source;
    END IF;
    held := ARRAY(SELECT e FROM rowbranch.held_tables(merged, caller, call) e);
    held := ARRAY(SELECT e FROM unnest(held) e WHERE NOT (rowbranch.is_policed(e.relid, caller) AND rowbranch.is_only_locked(e.relid, merged, caller, caller_path)));
    asks_policies := EXISTS (SELECT 1 FROM unnest(held) e WHERE rowbranch.is_policed(e.relid, caller));
    PERFORM set_config('rowbranch.branch', merged.source, true);
    FOR along IN SELECT * FROM rowbranch.decided_rows_taken_along(merged, merged.source, merged.name, caller, caller_path) LOOP
        tables_along := tables_along || along.relid;
        kept_along := kept_along || along.kept;
        changes_left_out := changes_left_out + rowbranch.count_changes_left_out(along.relid, along.kept, caller);
    END LOOP;
    SELECT 'WITH ' || string_agg(format('c_%s AS MATERIALIZED (%s)', e.relid::oid, answered.changes), ', ' ORDER BY e.relid)
           || format(', asked AS MATERIALIZED (SELECT count(*) AS clashing FROM (%s) c)', string_agg(format('SELECT 1 FROM c_%s WHERE rb_answer = ''clashing''', e.relid::oid), ' UNION ALL '))
           || string_agg(', ' || rowbranch.merge_sql(e.relid, e.relid::oid, needed.deletes, needed.inserts, needed.updated), '' ORDER BY e.relid)
           || format(' SELECT c.listed, c.due, rowbranch.note_rows_not_written(c.due, c.written), c.unwritable, c.clashing FROM (SELECT %s AS listed, %s AS due, %s AS written, %s AS unwritable, (SELECT clashing FROM asked) AS clashing OFFSET 0) c',
                     string_agg(format('(SELECT count(*) FROM c_%s c WHERE c.rb_answer <> ''hidden'')', e.relid::oid), ' + '),
                     string_agg(format('(SELECT count(*) FROM c_%s c WHERE c.rb_answer = ''written'')', e.relid::oid), ' + '),
                     string_agg(format('(SELECT count(*) FROM d_%1$s) + (SELECT count(*) FROM u_%1$s) + (SELECT count(*) FROM v_%1$s) + (SELECT count(*) FROM i_%1$s)', e.relid::oid), ' + '),
                     string_agg(format('(SELECT count(*) FROM c_%s c WHERE %s)', e.relid::oid, rowbranch.changes_identity_sql(e.relid)), ' + ')),
           CASE WHEN asks_policies
                THEN format('SELECT count(*) FILTER (WHERE rb_answer = ''clashing''), min(rb_tbl) FILTER (WHERE rb_answer = ''forbidden''), coalesce(bool_or(NOT rb_seen) FILTER (WHERE rb_answer = ''clashing''), false) FROM (%s) rb_asked',
                            string_agg(format('SELECT %s::oid AS rb_tbl, c.rb_answer, c.rb_seen FROM (%s) c', e.relid::oid, answered.changes), ' UNION ALL ')) END,
           array_agg(e.relid), array_agg(kept.changes),
           CASE WHEN NOT asks_policies AND bool_or(needed.updated && rowbranch.columns_added_up(e.relid))
                THEN 'SELECT ' || string_agg(format('(SELECT count(*) FROM (SELECT 1 FROM %s m, %I x WHERE %s FOR NO KEY UPDATE OF m) held)', e.relid, kept.changes, rowbranch.key_list(e.relid, 'rowbranch.same_key(m.%1$I, x.%1$I)', ' AND ')), ' + ' ORDER BY e.relid)
                                 FILTER (WHERE cardinality(needed.updated) > 0) END
      INTO writes, asked_first, changed, kept_of, rows_held_first
      FROM unnest(held) e
     CROSS JOIN LATERAL (SELECT CASE WHEN asks_policies
                                     THEN rowbranch.answered_changes_sql(e.relid, rowbranch.changes_sql(e.relid, merged, true, left_out => kept_along[array_position(tables_along, e.relid)]), merged.source, merged.name, caller, rowbranch.computes_from_rows(e.relid))
                                     ELSE rowbranch.changes_sql(e.relid, merged, false, left_out => kept_along[array_position(tables_along, e.relid)]) END) compared(changes)
     CROSS JOIN LATERAL rowbranch.keep_rows(caller, compared.changes, caller_path, past_policies => true) kept(changes)
     CROSS JOIN LATERAL rowbranch.needed_writes(kept.changes, CASE WHEN asks_policies THEN 'x.rb_seen OR x.rb_answer = ''written''' ELSE 'true' END, caller, caller_path) needed
     CROSS JOIN LATERAL rowbranch.require_the_rights_to_write(e.relid, caller, needed.deletes, needed.inserts, needed.updated, format('%s(%L)', call, merged.name), CASE call WHEN 'merge_from' THEN merged.source END)
     CROSS JOIN LATERAL rowbranch.refuse_keys_compared_by_names_beside(e.relid, caller, merged.source, needed.deletes, needed.inserts, needed.updated)
     CROSS JOIN LATERAL rowbranch.rows_as(caller, format('SELECT %L AND rowbranch.refuse_code_without_a_path_of(%s)', needed.inserts OR cardinality(needed.updated) > 0, e.relid::oid), caller_path, true) AS asked(is_computed boolean)
     CROSS JOIN LATERAL (SELECT CASE WHEN asks_policies THEN format('TABLE %I', kept.changes)
                                     ELSE rowbranch.answered_changes_sql(e.relid, rowbranch.kept_changes_sql(e.relid, kept.changes, merged.source = 'main'), merged.source, merged.name, caller, false)
                                     END) answered(changes)
     WHERE asks_policies OR needed.deletes OR needed.inserts OR cardinality(needed.updated) > 0;
    with_keys := EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype = 'f' AND (c.conrelid = ANY (changed) OR c.confrelid = ANY (changed)));
    PERFORM rowbranch.refuse_to_change_rows_refused(c, format('SELECT (a.rb_parent).* FROM %I a WHERE a.rb_clash @> %L::text[]', kept_along[array_position(tables_along, c.conrelid)],
                                                              ARRAY(SELECT a.attname FROM pg_attribute a WHERE a.attrelid = c.conrelid AND a.attnum = ANY (c.conkey))),
                                                    format('SELECT (x.rb_was).* FROM %I x WHERE NOT x.rb_new AND NOT x.rb_gone AND %s', kept_of[array_position(changed, c.confrelid)],
                                                           rowbranch.differs_in_columns_sql(c.confrelid, c.confkey, '(x.rb_was).%I', '(x.rb_now).%I')), merged.source, caller, caller_path)
       FROM rowbranch.keys_that_change_rows_with_an_update(tables_along, changed) c;
    IF with_keys THEN
        SELECT * INTO parents_of FROM rowbranch.parents_before_merging(merged, changed, kept_of);
    END IF;
    PERFORM rowbranch.give_from(merged.name, EXISTS (SELECT 1 FROM rowbranch.decisions d WHERE d.taker = merged.source AND d.giver = merged.name AND NOT (d.is_written_back AND d.was_changed_by_the_giver IS NULL)));
    IF writes IS NOT NULL THEN
        IF rows_held_first IS NOT NULL THEN
            PERFORM 1 FROM rowbranch.rows_as(caller, rows_held_first, caller_path, false, past_policies => true) AS locked(c1 bigint);
        END IF;
        LOOP
            IF asked_first IS NOT NULL THEN
                SELECT asked.c1, asked.c2, asked.c3 INTO changed_differently, keeps_rows_from_the_role, hides_some
                  FROM rowbranch.rows_as(caller, asked_first, caller_path, false, past_policies => true) AS asked(c1 bigint, c2 oid, c3 boolean);
            END IF;
            IF changed_differently = 0 AND keeps_rows_from_the_role IS NOT NULL THEN
                PERFORM rowbranch.refuse_rows_kept_from_the_role(keeps_rows_from_the_role, format('%s(%L) would write or delete', call, take_from_branch.branch));
            END IF;
            IF changed_differently = 0 THEN
                SELECT counted.c1, counted.c2, counted.c3, counted.c4, counted.c5 INTO listed, due, written, unwritable, changed_differently
                  FROM rowbranch.rows_as(caller, writes, caller_path, false, past_policies => true, way_on => rowbranch.way_on_where_values_meet(merged.name, merged.source)) AS counted(c1 bigint, c2 bigint, c3 bigint, c4 bigint, c5 bigint);
            END IF;
            EXIT WHEN unwritable > 0;
            IF changed_differently > 0 THEN
                RAISE EXCEPTION 'branch "%" changed rows that its parent changed differently', take_from_branch.branch
                    USING ERRCODE = 'RB409', HINT = rowbranch.where_conflicts_are_listed(take_from_branch.branch, merged.source, hides_some);
            END IF;
            applied := applied + written;
            EXIT WHEN written = due;
            IF asks_policies OR rows_held_first IS NOT NULL THEN
                RAISE EXCEPTION 'rowbranch.%() could not write % row(s) of branch "%": another transaction changed them, or a rule of the table kept them out', call, due - written, take_from_branch.branch
                    USING ERRCODE = CASE WHEN EXISTS (SELECT 1 FROM pg_rewrite r WHERE r.ev_class = ANY (changed) AND r.is_instead AND r.ev_enabled <> 'D') THEN '09000' ELSE '40001' END;
            END IF;
            IF due >= due_before THEN
                RAISE EXCEPTION 'rowbranch.%() could not write % row(s) of branch "%": a rule of the table kept them out', call, due, take_from_branch.branch
                    USING ERRCODE = '09000';
            END IF;
            due_before := due;
        END LOOP;
    END IF;
    listed := listed + changes_left_out;
    IF unwritable > 0 THEN
        RAISE EXCEPTION 'branch "%" changed a GENERATED ALWAYS identity column in % row(s), which rowbranch.%() does not write yet', take_from_branch.branch, unwritable, call
            USING ERRCODE = '0A000';
    END IF;
    IF merged.source <> 'main' THEN
        PERFORM set_config('rowbranch.branch', 'main', true);
        PERFORM rowbranch.refuse_values_inherited_too(e, parent.pin, parent.layer, parent.layers_under, parent.pins_under, caller, caller_path, rowbranch.way_on_where_values_meet(merged.name, merged.source))
           FROM rowbranch.enabled e WHERE rowbranch.is_to_be_asked_about(e.relid);
        PERFORM set_config('rowbranch.branch', merged.source, true);
    END IF;
    PERFORM rowbranch.refuse_keys_broken_by_the_writes(merged.source, merged.name, caller, 'merge again');
    IF with_keys THEN
        PERFORM rowbranch.refuse_children_of_another_parent(c, parents_of.children_of[nth], rowbranch.rows_of_sql(c.conrelid, merged.source), rowbranch.rows_of_sql(c.confrelid, merged.source), merged.name, caller, waits_for_others => true),
                rowbranch.refuse_children_of_another_parent(c, parents_of.giving_way_of[nth], rowbranch.rows_of_sql(c.conrelid, merged.source), rowbranch.rows_of_sql(c.confrelid, merged.source), merged.source, caller, waits_for_others => true),
                rowbranch.refuse_children_of_another_parent(c, parents_of.taken_of[nth], rowbranch.rows_of_sql(c.conrelid, merged.source), rowbranch.rows_of_sql(c.confrelid, merged.source), merged.name, caller, waits_for_others => true, way_on => rowbranch.way_on_from_a_child_taken(c.conrelid, merged.source))
           FROM generate_subscripts(parents_of.keys, 1) AS nth JOIN pg_constraint c ON c.oid = parents_of.keys[nth];
        IF call = 'merge' THEN
            PERFORM rowbranch.wait_for_rows_of_the_values_gone(c, kept_of[array_position(changed, c.confrelid)]) FROM rowbranch.keys_left_to_the_commit() c WHERE c.confrelid = ANY (changed);
        END IF;
    END IF;
END
$$;

CREATE FUNCTION rowbranch.refuse_keys_broken_by_the_writes(taker text, giver text, caller oid, at_last text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    broken record;
    held pg_constraint;
    broken_keys rowbranch.broken_key[];
    left_behind text;
    child name;
    parent name;
BEGIN
    FOR broken IN SELECT * FROM rowbranch.keys_broken() LOOP
        SELECT * INTO held FROM pg_constraint c WHERE c.oid = broken.held;
        IF broken.lacks_its_parent THEN
            SELECT b.children INTO left_behind FROM rowbranch.keys_broken() b WHERE b.held = broken.held AND NOT b.lacks_its_parent;
            IF FOUND THEN
                broken.children := rowbranch.keep_rows(caller, format('SELECT x.rb_child FROM %I x WHERE NOT EXISTS (SELECT 1 FROM %I gone WHERE %s)', broken.children, left_behind,
                    coalesce(rowbranch.key_list(held.conrelid, 'rowbranch.same_key((x.rb_child).%1$I, (gone.rb_child).%1$I)', ' AND '), 'rowbranch.same_values(x.rb_child, gone.rb_child)')),
                    'pg_catalog, pg_temp', past_policies => true);
                CONTINUE WHEN NOT rowbranch.has_kept_rows(caller, broken.children);
            END IF;
        END IF;
        SELECT referencing.relname, referenced.relname INTO child, parent FROM pg_class referencing, pg_class referenced WHERE referencing.oid = held.conrelid AND referenced.oid = held.confrelid;
        broken_keys := broken_keys || CASE WHEN broken.lacks_its_parent
            THEN ROW(held.oid, '23503', format('insert or update on table "%s" violates foreign key constraint "%s"', child, held.conname),
                     rowbranch.rows_told(held, broken.children, caller, taker, rowbranch.reference_no_row(held)),
                     format('On "%1$s" that row of "%2$s" was deleted, got another key, was not merged yet or is kept out by a decision. Write it there, take that decision back with rowbranch.resolve() and ''undecided'', keep the rows of "%4$s" that reference it out with ''refused'', or, in a session on "%3$s", delete them or let them reference another row, and %5$s.',
                            taker, parent, giver, child, at_last))::rowbranch.broken_key
            ELSE ROW(held.oid, CASE WHEN broken.is_restricted THEN '23001' ELSE '23503' END,
                     format('update or delete on table "%s" violates %sforeign key constraint "%s" on table "%s"', parent, CASE WHEN broken.is_restricted THEN 'RESTRICT setting of ' ELSE '' END, held.conname, child),
                     rowbranch.rows_told(held, broken.children, caller, taker, rowbranch.reference_a_row_gone(held, giver)),
                     format('Branch "%s" deleted that row of "%s" or changed its key. In a session on "%s", refuse that with rowbranch.resolve() and ''refused'', also for each row that was deleted or changed along with it, or delete the rows of "%s" that reference it, or let them reference another row, and %s.'
                            ' Where such a row was decided ''mine'' or ''refused'', rowbranch.resolve() with ''undecided'' takes that back.', giver, parent, taker, child, at_last))::rowbranch.broken_key END;
    END LOOP;
    PERFORM rowbranch.refuse_broken_keys(VARIADIC broken_keys);
END
$$;

CREATE FUNCTION rowbranch.keys_that_change_rows_with_an_update(children regclass[], parents regclass[]) RETURNS SETOF pg_constraint
LANGUAGE sql STABLE AS $$
    SELECT c.* FROM pg_constraint c
     WHERE c.contype = 'f' AND c.conenforced AND c.confupdtype IN ('c', 'n', 'd') AND c.conrelid = ANY (children) AND c.confrelid = ANY (parents) ORDER BY c.oid
$$;

CREATE FUNCTION rowbranch.refuse_to_change_rows_refused(held pg_constraint, rows_refused text, parents_before text, taker text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql STABLE AS $$
DECLARE
    child name := (SELECT c.relname FROM pg_class c WHERE c.oid = held.conrelid);
    parent name := (SELECT c.relname FROM pg_class c WHERE c.oid = held.confrelid);
BEGIN
    PERFORM 1 FROM rowbranch.rows_as(caller, format('SELECT EXISTS (SELECT 1 FROM (%s) fk JOIN (%s) pk ON %s)', rows_refused, parents_before, rowbranch.same_key_values_sql(held, 'fk', 'pk')),
                                     rowbranch.path_where_keys_are_compared(ARRAY[held.conrelid, held.confrelid], caller, caller_path), true, past_rights => true) AS followed(is_any boolean) WHERE followed.is_any;
    IF FOUND THEN
        RAISE EXCEPTION 'update or delete on table "%" violates foreign key constraint "%" on table "%"', parent, held.conname, child
            USING ERRCODE = '23503', DETAIL = format('A row of "%s" would get another key, and the foreign key would change rows of "%s" with it that a decision on "%s" keeps as they are.', parent, child, taker),
                  HINT = format('Decide that row of "%s" as ''refused'' too, or take the decisions about those rows of "%s" back with rowbranch.resolve() and ''undecided''.', parent, child);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.wait_for_rows_of_the_values_gone(held pg_constraint, changed_parents text) RETURNS void
LANGUAGE sql VOLATILE AS $$
    SELECT FROM pg_class c
     CROSS JOIN LATERAL rowbranch.rows_as(c.relowner, format(
           'SELECT count(*) FROM (SELECT 1 FROM %s fk WHERE EXISTS (SELECT 1 FROM (%s) pk WHERE %s) FOR KEY SHARE OF fk) l', held.conrelid::regclass,
           rowbranch.values_gone_sql(held, changed_parents), rowbranch.same_key_values_sql(held, 'fk', 'pk')), 'pg_catalog, pg_temp', false, past_rights => true) AS locked(c1 bigint)
     WHERE c.oid = held.conrelid
$$;

CREATE FUNCTION rowbranch.values_gone_sql(held pg_constraint, changed_parents text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT (x.rb_was).* FROM %I x WHERE NOT x.rb_new AND %s', changed_parents, rowbranch.differs_in_columns_sql(held.confrelid, held.confkey, '(x.rb_was).%I', '(x.rb_now).%I'))
$$;

CREATE FUNCTION rowbranch.count_changes_left_out(tbl regclass, kept text, caller oid) RETURNS bigint
LANGUAGE sql VOLATILE AS $$
    SELECT counted.c1 FROM rowbranch.rows_as(caller, format('SELECT count(*) FROM %s WHERE %s AND NOT (a.rb_now IS DISTINCT FROM NULL AND %s)', rowbranch.rows_without_their_clashes_sql(tbl, kept, 'a.rb_now'),
                                                            rowbranch.has_values_of_sql(tbl, 'a.rb_giver', 'a.rb_was'), rowbranch.has_values_of_sql(tbl, 'a.rb_now', 'a.rb_was')),
                                             'pg_catalog, pg_temp', true) AS counted(c1 bigint)
$$;

CREATE FUNCTION rowbranch.rows_of_sql(tbl regclass, reader text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE reader WHEN 'main' THEN format('SELECT * FROM %s', tbl) ELSE rowbranch.branch_sql(tbl, reader) END
$$;

CREATE FUNCTION rowbranch.keys_a_parent_can_hand_over(referencing regclass[], referenced regclass[]) RETURNS SETOF pg_constraint
LANGUAGE sql STABLE AS $$
    SELECT c.* FROM pg_constraint c
     WHERE c.contype = 'f' AND c.conenforced AND NOT c.conperiod AND c.conrelid = ANY (referencing) AND c.confrelid = ANY (referenced)
       AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = c.conrelid) AND EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = c.confrelid)
       AND EXISTS (SELECT 1 FROM pg_index i CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, position)
                    WHERE i.indrelid = c.confrelid AND i.indisprimary AND k.position <= i.indnkeyatts AND k.attnum <> ALL (c.confkey))
     ORDER BY c.oid
$$;

CREATE FUNCTION rowbranch.parents_before_merging(merged rowbranch.branch_list, changed regclass[], kept_of text[], OUT keys oid[], OUT children_of text[], OUT giving_way_of text[], OUT taken_of text[]) RETURNS record
LANGUAGE plpgsql AS $$
DECLARE
    held pg_constraint;
    every_table regclass[] := ARRAY(SELECT e.relid FROM rowbranch.enabled e);
    changed_parents text;
    locked_parents bigint;
    giving_way text;
BEGIN
    IF current_setting('session_replication_role') = 'replica' THEN
        RETURN;
    END IF;
    FOR held IN SELECT * FROM rowbranch.keys_a_parent_can_hand_over(every_table, every_table) c WHERE c.conrelid = ANY (changed) OR c.confrelid = ANY (changed) LOOP
        PERFORM rowbranch.hold(joined, false) FROM unnest(ARRAY[held.conrelid, held.confrelid]) AS joined;
        keys := keys || held.oid;
        children_of := children_of || CASE WHEN held.conrelid = ANY (changed) THEN
            rowbranch.keep_parents(held, rowbranch.children_and_parents_sql(held, format('SELECT (x.rb_now).* FROM %I x WHERE NOT x.rb_gone', kept_of[array_position(changed, held.conrelid)]),
                                                                            rowbranch.branch_sql(held.confrelid, merged.name), rowbranch.rows_of_sql(held.conrelid, merged.source))) END;
        giving_way := NULL;
        IF held.confrelid = ANY (changed) AND 'a' IN (held.confupdtype, held.confdeltype) THEN
            changed_parents := kept_of[array_position(changed, held.confrelid)];
            SELECT locked.c1 INTO locked_parents FROM rowbranch.rows_as((SELECT c.relowner FROM pg_class c WHERE c.oid = held.confrelid), format(
                        'SELECT count(*) FROM (%s ORDER BY %s FOR UPDATE OF pk) l', rowbranch.parents_giving_way_sql(held, changed_parents, held.confrelid::regclass::text),
                        rowbranch.key_list(held.confrelid, 'pk.%I', ', ')), 'pg_catalog, pg_temp', false, past_rights => true) AS locked(c1 bigint);
            IF locked_parents > 0 THEN
                giving_way := rowbranch.children_and_parents_sql(held, rowbranch.rows_of_sql(held.conrelid, merged.source),
                                                                 rowbranch.parents_giving_way_sql(held, changed_parents, '(' || rowbranch.rows_of_sql(held.confrelid, merged.source) || ')'),
                                                                 rowbranch.branch_sql(held.conrelid, merged.name));
            END IF;
        END IF;
        giving_way_of := giving_way_of || rowbranch.keep_parents(held, giving_way);
        taken_of := taken_of || CASE WHEN rowbranch.has_references_taken(held.conrelid, merged.source, merged.name) THEN rowbranch.keep_parents(held, rowbranch.children_and_parents_sql(
            held, rowbranch.rows_whose_reference_was_taken_sql(held, merged.source, merged.name, rowbranch.branch_sql(held.conrelid, merged.name)), rowbranch.parent_of_a_child_sql(held, rowbranch.branch_sql(held.confrelid, merged.name)))) END;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.parent_of_a_child_sql(held pg_constraint, parents text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT * FROM (%s) pk WHERE %s OFFSET 0', parents, rowbranch.same_key_values_sql(held, 'fk', 'pk'))
$$;

CREATE FUNCTION rowbranch.way_on_from_a_child_taken(child regclass, taker text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('A row of "%s" was taken from there with rowbranch.resolve(). In a session on "%s", delete it or let it reference another row, decide it once more where it is in conflict again, and merge again.',
                  (SELECT c.relname FROM pg_class c WHERE c.oid = child), taker)
$$;

CREATE FUNCTION rowbranch.has_references_taken(child regclass, by_the_taker text, from_the_giver text) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT EXISTS (SELECT 1 FROM rowbranch.decisions d WHERE d.tbl = child AND d.taker = by_the_taker AND d.giver = from_the_giver AND d.is_written_back)
$$;

CREATE FUNCTION rowbranch.columns_of_the_reference(held pg_constraint) RETURNS smallint[]
LANGUAGE sql STABLE AS $$
    SELECT held.conkey || ARRAY(SELECT read.refobjsubid::smallint FROM pg_attrdef d JOIN pg_depend read ON read.classid = 'pg_attrdef'::regclass AND read.objid = d.oid
                                 WHERE d.adrelid = held.conrelid AND d.adnum = ANY (held.conkey) AND read.refclassid = 'pg_class'::regclass AND read.refobjid = held.conrelid AND read.refobjsubid > 0)
$$;

CREATE FUNCTION rowbranch.rows_whose_reference_was_taken_sql(held pg_constraint, taker text, giver text, rows_of_the_giver text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT r.* FROM rowbranch.decisions d CROSS JOIN LATERAL jsonb_to_record(d.pk) AS k(%s) CROSS JOIN LATERAL (SELECT * FROM (%s) g WHERE %s OFFSET 0) r'
                  ' WHERE d.tbl = %s AND d.taker = %L AND d.giver = %L AND d.is_written_back AND d.columns_taken && %L',
                  (SELECT string_agg(format('%I %s', a.attname, format_type(a.atttypid, a.atttypmod)), ', ')
                     FROM pg_index i JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = ANY ((i.indkey::smallint[])[0:i.indnkeyatts - 1]) WHERE i.indrelid = held.conrelid AND i.indisprimary),
                  rows_of_the_giver, rowbranch.key_list(held.conrelid, 'rowbranch.same_key(g.%1$I, k.%1$I)', ' AND '), held.conrelid, taker, giver, rowbranch.columns_of_the_reference(held))
$$;

CREATE FUNCTION rowbranch.leave_the_decisions_behind(taker text, giver text) RETURNS void
LANGUAGE sql VOLATILE AS $$
    DELETE FROM rowbranch.decisions d
     WHERE NOT d.is_refused AND ((d.taker, d.giver) = (leave_the_decisions_behind.taker, leave_the_decisions_behind.giver)
                                 OR (d.taker, d.giver) = (leave_the_decisions_behind.giver, leave_the_decisions_behind.taker) AND d.columns_taken IS NULL);
    UPDATE rowbranch.decisions d SET was_changed_by_the_giver = NULL
     WHERE (d.taker, d.giver) = (leave_the_decisions_behind.giver, leave_the_decisions_behind.taker) AND d.was_changed_by_the_giver IS NOT NULL;
$$;

CREATE FUNCTION rowbranch.let_go_of_the_rows_refused(one text, other text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    refusals record;
BEGIN
    FOR refusals IN SELECT e.relid, pair.taker, pair.giver FROM rowbranch.enabled_tables() e CROSS JOIN (VALUES (one, other), (other, one)) AS pair(taker, giver)
                     WHERE rowbranch.has_refused_rows(e.relid, pair.taker, pair.giver) LOOP
        PERFORM rowbranch.refuse_a_key_compared_by_names(refusals.relid, caller);
        UPDATE rowbranch.decisions d SET seen = NULL, seen_image = rowbranch.image_of(ROW(NULL))
         WHERE d.ctid = ANY (ARRAY(SELECT gone.place FROM rowbranch.rows_as(caller, rowbranch.rows_refused_and_gone_sql(refusals.relid, refusals.taker, refusals.giver),
                                                                            rowbranch.path_where_keys_are_compared(ARRAY[refusals.relid], caller, caller_path), true, past_rights => true) AS gone(place tid)));
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.rows_refused_and_gone_sql(tbl regclass, taker text, giver text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT rb_d.ctid FROM rowbranch.decisions rb_d CROSS JOIN LATERAL jsonb_to_record(rb_d.pk) AS k(%s) LEFT JOIN LATERAL (SELECT r.*, true AS rb_there FROM (%s) r WHERE %s OFFSET 0) rb_now ON true'
                  ' WHERE rb_d.tbl = %s AND rb_d.taker = %L AND rb_d.giver = %L AND rb_d.is_refused AND (rb_d.seen IS NOT NULL OR rb_d.seen_image IS NULL) AND %s AND (%s) IS NOT TRUE',
                  string_agg(format('%I %s', a.attname, format_type(a.atttypid, a.atttypmod)), ', '), rowbranch.rows_of_sql(tbl, giver), rowbranch.key_list(tbl, 'rowbranch.same_key(r.%1$I, k.%1$I)', ' AND '),
                  tbl::oid, taker, giver,
                  string_agg(format('CASE WHEN jsonb_typeof(rb_d.pk -> %1$L) IN (''string'', ''number'', ''boolean'') THEN JSON_VALUE(rb_d.pk -> %1$L, ''$'' RETURNING %2$s NULL ON ERROR) IS NOT NULL ELSE true END', a.attname, format_type(a.atttypid, a.atttypmod)), ' AND '),
                  rowbranch.is_still_the_row_refused_sql(format('CASE WHEN rb_now.rb_there THEN ROW(%s)::%s END', rowbranch.column_list(tbl, 'rb_now.%I', 'carried'), tbl)))
      FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum = ANY (rowbranch.columns_of_the_key(tbl))
$$;

CREATE FUNCTION rowbranch.keep_parents(held pg_constraint, statement text) RETURNS text
LANGUAGE sql VOLATILE STRICT AS $$
    SELECT format('TABLE %I', found.kept) FROM pg_class c CROSS JOIN LATERAL rowbranch.keep_rows(c.relowner, statement, 'pg_catalog, pg_temp', past_rights => true) AS found(kept)
     WHERE c.oid = held.conrelid AND rowbranch.has_kept_rows(c.relowner, found.kept)
$$;

CREATE FUNCTION rowbranch.children_and_parents_sql(held pg_constraint, children text, parents text, children_of_the_other_side text DEFAULT '') RETURNS text
LANGUAGE sql STABLE STRICT AS $$
    SELECT format('SELECT ROW(%s)::%s AS rb_child, ROW(%s)::%s AS rb_parent FROM (%s) fk JOIN LATERAL (%s) pk ON %s',
                  rowbranch.column_list(held.conrelid, 'fk.%I', 'carried'), held.conrelid::regclass, rowbranch.column_list(held.confrelid, 'pk.%I', 'carried'), held.confrelid::regclass,
                  children, parents, rowbranch.same_key_values_sql(held, 'fk', 'pk'))
           || CASE children_of_the_other_side WHEN '' THEN '' ELSE format(' WHERE NOT EXISTS (SELECT 1 FROM (%s) o WHERE %s AND NOT %s)', children_of_the_other_side,
                  rowbranch.key_list(held.conrelid, 'rowbranch.same_key(o.%1$I, fk.%1$I)', ' AND '), rowbranch.differs_in_columns_sql(held.conrelid, held.conkey, 'o.%I', 'fk.%I')) END
$$;

CREATE FUNCTION rowbranch.parents_giving_way_sql(held pg_constraint, kept_changes text, parents text, or_where text DEFAULT 'false') RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT pk.* FROM %I x JOIN %s pk ON %s WHERE NOT x.rb_gone AND (%s OR %s) AND NOT (%s)', kept_changes, parents,
                  (SELECT string_agg(format('rowbranch.same_key((x.rb_now).%1$I, pk.%1$I)', a.attname), ' AND ') FROM pg_attribute a WHERE a.attrelid = held.confrelid AND a.attnum = ANY (held.confkey)),
                  or_where, rowbranch.differs_in_columns_sql(held.confrelid, held.confkey, '(x.rb_was).%I', '(x.rb_now).%I'),
                  rowbranch.key_list(held.confrelid, 'rowbranch.same_key(pk.%1$I, (x.rb_now).%1$I)', ' AND '))
$$;

CREATE FUNCTION rowbranch.refuse_children_of_another_parent(held pg_constraint, children_and_parents text, children text, parents text, side text, caller oid, waits_for_others boolean DEFAULT false,
                                                            way_on text DEFAULT NULL) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    child name := (SELECT c.relname FROM pg_class c WHERE c.oid = held.conrelid);
    parent name := (SELECT c.relname FROM pg_class c WHERE c.oid = held.confrelid);
    owner oid := (SELECT c.relowner FROM pg_class c WHERE c.oid = held.conrelid);
    moved_to_another text := format(
        'SELECT ROW(%s)::%s AS rb_child FROM (%s) x CROSS JOIN LATERAL (SELECT * FROM (%s) r WHERE %s AND NOT %s OFFSET 0) fk CROSS JOIN LATERAL (SELECT * FROM (%s) pk WHERE %s OFFSET 0) pk WHERE NOT (%s)',
        rowbranch.column_list(held.conrelid, 'fk.%I', 'carried'), held.conrelid::regclass, children_and_parents, children, rowbranch.key_list(held.conrelid, 'rowbranch.same_key(r.%1$I, (x.rb_child).%1$I)', ' AND '),
        rowbranch.differs_in_columns_sql(held.conrelid, held.conkey, 'r.%I', '(x.rb_child).%I'), parents, rowbranch.same_key_values_sql(held, 'fk', 'pk'),
        rowbranch.key_list(held.confrelid, 'rowbranch.same_key(pk.%1$I, (x.rb_parent).%1$I)', ' AND '));
    is_one_moved text := format('SELECT EXISTS (%s)', moved_to_another);
BEGIN
    IF children_and_parents IS NULL THEN
        RETURN;
    END IF;
    PERFORM 1 FROM rowbranch.rows_as(owner, is_one_moved, 'pg_catalog, pg_temp', true, past_rights => true) AS found(is_any boolean) WHERE found.is_any;
    IF FOUND AND waits_for_others THEN
        PERFORM 1 FROM rowbranch.rows_as(owner, format('SELECT count(*) FROM (SELECT 1 FROM %s fk JOIN (%s) x ON %s FOR SHARE OF fk) l', held.conrelid::regclass, children_and_parents,
                                                       rowbranch.key_list(held.conrelid, 'rowbranch.same_key(fk.%1$I, (x.rb_child).%1$I)', ' AND ')), 'pg_catalog, pg_temp', false, past_rights => true) AS locked(c1 bigint);
        PERFORM 1 FROM rowbranch.rows_as(owner, is_one_moved, 'pg_catalog, pg_temp', true, past_rights => true) AS found(is_any boolean) WHERE found.is_any;
    END IF;
    IF FOUND THEN
        RAISE EXCEPTION 'update or delete on table "%" violates foreign key constraint "%" on table "%"', parent, held.conname, child
            USING ERRCODE = '23503', SCHEMA = (SELECT c.relnamespace::regnamespace::text FROM pg_class c WHERE c.oid = held.conrelid), TABLE = child, CONSTRAINT = held.conname,
                  DETAIL = rowbranch.rows_told(held, rowbranch.keep_rows(owner, moved_to_another, 'pg_catalog, pg_temp', past_rights => true), caller, side,
                                               format('reference a row of "%s" whose key another row took on the other side', parent)),
                  HINT = coalesce(way_on, format('In a session on "%s", delete the rows of "%s" that reference it, or let them reference another row, and merge again.', side, child));
    END IF;
END
$$;

CREATE FUNCTION rowbranch.answered_changes_sql(tbl regclass, changes_beside_the_taker text, taker text, giver text, caller oid, shows_inserted_rows boolean) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT c.*, CASE WHEN NOT c.rb_seen AND NOT c.rb_parent_is_base THEN CASE WHEN c.rb_gone AND c.rb_parent_is_branch THEN ''hidden'' ELSE ''clashing'' END'
                  ' WHEN %s AND NOT c.rb_seen THEN ''forbidden'''
                  ' WHEN c.rb_parent_is_branch THEN ''equal'''
                  ' WHEN NOT c.rb_parent_is_base AND cardinality(c.rb_clash) IS DISTINCT FROM 0 AND NOT %s THEN ''clashing'''
                  ' WHEN NOT c.rb_parent_is_base AND c.rb_only_branch IS NOT TRUE THEN ''kept'''
                  ' WHEN CASE WHEN c.rb_gone THEN %s WHEN c.rb_new THEN %s WHEN c.rb_parent_is_base THEN %s AND %s ELSE %5$s AND %7$s END THEN ''written'''
                  ' ELSE ''forbidden'' END AS rb_answer FROM (SELECT x.*, %8$s AND (x.rb_parent_is_base OR %9$s) AS rb_seen FROM (%10$s OFFSET 0) x OFFSET 0) c OFFSET 0',
                  CASE WHEN shows_inserted_rows OR NOT rowbranch.may_insert(tbl, caller) THEN 'c.rb_new' ELSE 'false' END, rowbranch.is_decided_sql(taker, giver, tbl, 'c', 'rb_now'),
                  rowbranch.passes_sql(tbl, caller, 'deleted', '(c.rb_parent).%I'), rowbranch.passes_sql(tbl, caller, 'inserted', '(c.rb_now).%I'),
                  rowbranch.passes_sql(tbl, caller, 'updated', '(c.rb_parent).%I'), rowbranch.passes_sql(tbl, caller, 'updated to', '(c.rb_now).%I'),
                  rowbranch.passes_sql(tbl, caller, 'combined to', rowbranch.combined_sql('(c.rb_parent).%1$I', '(c.rb_was).%1$I', '(c.rb_now).%1$I'),
                                       rowbranch.combined_sql('(c.rb_parent).%1$I', '(c.rb_was).%1$I', '(c.rb_now).%1$I', adds_up => true)),
                  rowbranch.are_seen_sql(tbl, caller, ARRAY['x.rb_was', 'x.rb_now']), rowbranch.are_seen_sql(tbl, caller, ARRAY['x.rb_parent']), changes_beside_the_taker)
$$;

CREATE FUNCTION rowbranch.computes_from_rows(tbl regclass) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = tbl AND a.attgenerated <> '')
           OR EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conrelid = tbl AND c.contype = 'c')
           OR EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = tbl AND (i.indexprs IS NOT NULL OR i.indpred IS NOT NULL))
$$;

CREATE FUNCTION rowbranch.merge_body(branch text, caller oid, caller_path text) RETURNS bigint
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    taken record;
    merged rowbranch.branch_list;
    leaves_checks_to_the_commit boolean := false;
    new_pin bigint;
    new_layer integer;
    parent rowbranch.branch_list;
BEGIN
    LOCK TABLE rowbranch.merge_rule_list IN ROW SHARE MODE;
    PERFORM rowbranch.hold_changed_tables(merge_body.branch, false, true);
    IF EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype = 'f' AND c.condeferrable) THEN
        leaves_checks_to_the_commit := EXISTS (SELECT 1 FROM rowbranch.keys_left_to_the_commit());
    END IF;
    taken := rowbranch.take_from_branch(merge_body.branch, 'merge', caller, caller_path);
    leaves_checks_to_the_commit := leaves_checks_to_the_commit OR rowbranch.has_run_an_action();
    merged := rowbranch.branch_under_a_parent(merge_body.branch);
    new_layer := merged.layer;
    IF merged.source <> 'main' THEN
        SELECT * INTO parent FROM rowbranch.branch_list b WHERE b.name = merged.source;
    END IF;
    IF EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE merged.layer = ANY (b.layers_under)) THEN
        new_layer := rowbranch.next_layer();
        PERFORM rowbranch.leave_layer_behind(merged.name, merged.layer, new_layer);
        PERFORM rowbranch.unbind_from_table(format('rowbranch.branch_%s', merged.layer)::regclass);
        PERFORM rowbranch.drop_view_of_a_branch(merged.layer);
        PERFORM rowbranch.make_view_of_a_branch(new_layer);
        PERFORM rowbranch.bind_to_table(format('rowbranch.branch_%s', new_layer)::regclass, 'rowbranch.branch_list'::regclass);
        PERFORM rowbranch.forget_plans(e.layer) FROM rowbranch.enabled e;
    ELSE
        PERFORM rowbranch.empty_layer(merged.layer);
    END IF;
    new_pin := rowbranch.take_pin();
    UPDATE rowbranch.branch_list b
       SET pin = new_pin, layer = new_layer,
           layers_under = CASE WHEN merged.source = 'main' THEN '{}' ELSE parent.layer || parent.layers_under END,
           pins_under = CASE WHEN merged.source = 'main' THEN '{}' ELSE parent.pin || parent.pins_under END,
           common_pin = NULL
     WHERE b.name = merge_body.branch;
    PERFORM rowbranch.refuse_values_left_to_the_commit(merged.name);
    IF taken.with_keys THEN
        PERFORM rowbranch.refuse_keys_broken_by_merging(merged, taken.changed, taken.kept_of, caller);
    END IF;
    IF leaves_checks_to_the_commit THEN
        PERFORM rowbranch.refuse_keys_left_to_the_commit(merged.name, caller);
    END IF;
    DELETE FROM rowbranch.decisions d WHERE (d.taker, d.giver) IN ((merged.source, merged.name), (merged.name, merged.source));
    PERFORM rowbranch.drop_what_no_branch_reads(merged.layers_under, array_remove(merged.common_pin || (merged.pin || merged.pins_under), NULL));
    RETURN taken.listed;
END
$$;

CREATE FUNCTION rowbranch.refuse_keys_broken_by_merging(merged rowbranch.branch_list, changed regclass[], kept_of text[], caller oid) RETURNS void
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET row_security = off AS $$
DECLARE
    reader rowbranch.branch_list;
    held pg_constraint;
    referencing_rows text;
    referenced_rows text;
    values_gone text;
    broken_keys rowbranch.broken_key[];
BEGIN
    SELECT * INTO reader FROM rowbranch.branch_list b WHERE b.name = merged.name;
    FOR held IN SELECT * FROM rowbranch.keys_left_to_the_commit() c WHERE c.conrelid = ANY (changed) OR c.confrelid = ANY (changed) LOOP
        referencing_rows := rowbranch.read_of_a_key_table_sql(held.conrelid, reader.pin, reader.layer, reader.layers_under, reader.pins_under);
        referenced_rows := rowbranch.read_of_a_key_table_sql(held.confrelid, reader.pin, reader.layer, reader.layers_under, reader.pins_under);
        IF held.conrelid = ANY (changed) THEN
            broken_keys := broken_keys || rowbranch.find_broken_key(held, merged.name, format(
                'SELECT fk.* FROM %I x CROSS JOIN LATERAL (SELECT * FROM (%s) rb_read WHERE %s OFFSET 0) fk WHERE x.rb_new OR %s', kept_of[array_position(changed, held.conrelid)], referencing_rows,
                rowbranch.key_list(held.conrelid, 'rowbranch.same_key(x.%1$I, rb_read.%1$I)', ' AND '), rowbranch.differs_in_columns_sql(held.conrelid, held.conkey, '(x.rb_was).%I', '(x.rb_now).%I')),
                referenced_rows, looks_up_each_key => true, way_on => rowbranch.way_on_before_a_call(held), told_to => caller, what_they_do => rowbranch.reference_no_row(held));
        END IF;
        IF held.confrelid = ANY (changed) THEN
            values_gone := rowbranch.values_gone_sql(held, kept_of[array_position(changed, held.confrelid)]);
            broken_keys := broken_keys || rowbranch.find_broken_key(held, merged.name, format(
                'SELECT fk.* FROM (%s) fk WHERE EXISTS (SELECT 1 FROM (%s) pk WHERE %s)', referencing_rows, values_gone, rowbranch.same_key_values_sql(held, 'fk', 'pk')),
                referenced_rows, referenced_rows_gone => values_gone, way_on => rowbranch.way_on_before_a_call(held), told_to => caller,
                what_they_do => rowbranch.reference_a_row_gone(held, merged.name));
        END IF;
    END LOOP;
    PERFORM rowbranch.refuse_broken_keys(VARIADIC broken_keys);
END
$$;

CREATE FUNCTION rowbranch.session_branch() RETURNS text
LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_session_branch';

CREATE FUNCTION rowbranch.merge_from(branch text) RETURNS bigint
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.merge_from_body(branch text, caller oid, caller_path text) RETURNS bigint
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    RETURN rowbranch.merge_between(rowbranch.session_branch(), merge_from_body.branch, caller, caller_path);
END
$$;

CREATE FUNCTION rowbranch.direction_between(taker text, giver text) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    listed rowbranch.branch_list;
BEGIN
    IF taker = giver THEN
        RAISE EXCEPTION 'branch "%" cannot be merged into itself', giver USING ERRCODE = 'RB400';
    END IF;
    IF giver <> 'main' THEN
        listed := rowbranch.branch_under_a_parent(giver);
        IF listed.source = taker THEN
            RETURN 'from a branch';
        END IF;
    END IF;
    IF taker <> 'main' THEN
        listed := rowbranch.branch_under_a_parent(taker);
        IF listed.source = giver THEN
            RETURN 'from the source';
        END IF;
    END IF;
    RAISE EXCEPTION 'neither of branches "%" and "%" was made from the other', taker, giver USING ERRCODE = 'RB400';
END
$$;

CREATE FUNCTION rowbranch.merge_between(taker text, giver text, caller oid, caller_path text) RETURNS bigint
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    taken bigint;
    given rowbranch.branch_list;
BEGIN
    LOCK TABLE rowbranch.merge_rule_list IN ROW SHARE MODE;
    IF rowbranch.direction_between(taker, giver) = 'from the source' THEN
        PERFORM rowbranch.keep_in_step_ahead_of_a_branch();
        PERFORM rowbranch.hold_changed_tables(taker, true, false);
    ELSE
        PERFORM rowbranch.hold_changed_tables(giver, false, true);
    END IF;
    PERFORM rowbranch.hold(e.relid, false) FROM rowbranch.enabled_tables() e WHERE rowbranch.has_refused_rows(e.relid, taker, giver) OR rowbranch.has_refused_rows(e.relid, giver, taker);
    PERFORM rowbranch.lock_branches_of_one_branch_of_main(CASE rowbranch.direction_between(taker, giver) WHEN 'from the source' THEN taker ELSE giver END);
    IF rowbranch.direction_between(taker, giver) = 'from the source' THEN
        RETURN rowbranch.take_from_source(taker, caller, caller_path);
    END IF;
    taken := (rowbranch.take_from_branch(giver, 'merge_from', caller, caller_path)).applied;
    SELECT * INTO given FROM rowbranch.branch_list b WHERE b.name = giver;
    UPDATE rowbranch.branch_list b SET common_pin = rowbranch.take_pin() WHERE b.name = giver;
    PERFORM rowbranch.drop_what_no_branch_reads('{}', array_remove(ARRAY[given.common_pin], NULL));
    PERFORM rowbranch.leave_the_decisions_behind(taker, giver);
    PERFORM rowbranch.let_go_of_the_rows_refused(taker, giver, caller, caller_path);
    RETURN taken;
END
$$;

CREATE FUNCTION rowbranch.differs_in_columns_sql(tbl regclass, columns smallint[], one text, other text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('NOT rowbranch.same_values(ROW(%s), ROW(%s))', string_agg(format(one, a.attname), ', ' ORDER BY a.attnum), string_agg(format(other, a.attname), ', ' ORDER BY a.attnum))
      FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum = ANY (columns)
$$;

CREATE FUNCTION rowbranch.refuse_keys_broken_by_taking(taker rowbranch.branch_list, pin bigint, layer_id integer, layers_under integer[], pins_under bigint[],
                                                       changed_by_the_taker regclass[], changed_by_the_source regclass[], kept_of text[], caller oid) RETURNS void
LANGUAGE plpgsql SET row_security = off AS $$
DECLARE
    held pg_constraint;
    storage rowbranch.enabled;
    referencing_rows text;
    referenced_rows text;
    own_rows text;
    has_index_beside boolean;
    one_by_one text;
    parents_gone text;
    left_behind rowbranch.broken_key;
    broken_keys rowbranch.broken_key[];
BEGIN
    FOR held IN SELECT * FROM pg_constraint c WHERE c.contype = 'f' AND c.conenforced AND NOT c.conperiod
                   AND (c.conrelid = ANY (changed_by_the_taker) AND (c.confrelid = ANY (changed_by_the_source)
                                                                     OR cardinality(c.conkey) > 1 AND c.conrelid = ANY (changed_by_the_source))
                        OR c.confrelid = ANY (changed_by_the_taker) AND (c.conrelid = ANY (changed_by_the_source) OR c.confrelid = ANY (changed_by_the_source))) ORDER BY c.oid LOOP
        referencing_rows := rowbranch.read_of_a_key_table_sql(held.conrelid, pin, layer_id, layers_under, pins_under);
        referenced_rows := rowbranch.read_of_a_key_table_sql(held.confrelid, pin, layer_id, layers_under, pins_under);
        has_index_beside := NOT EXISTS (SELECT 1 FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid = e.relid
                                         WHERE i.indexrelid = held.conindid AND NOT i.indisprimary
                                           AND NOT EXISTS (SELECT 1 FROM rowbranch.copies_wanted(e.relid, e.history, e.layer, e.layer_history) w WHERE w.indexrelid = i.indexrelid));
        one_by_one := CASE WHEN has_index_beside THEN ' OFFSET 0' ELSE '' END;
        left_behind := NULL;
        IF held.confrelid = ANY (changed_by_the_taker) THEN
            SELECT * INTO storage FROM rowbranch.enabled e WHERE e.relid = held.confrelid;
            parents_gone := format('SELECT 1 FROM (%s) pk JOIN %s l ON l.rb_layer = %s AND %s WHERE %s',
                rowbranch.read_sql(held.confrelid, pin, NULL, true, layers_under, pins_under), storage.layer, layer_id,
                rowbranch.key_list(held.confrelid, 'rowbranch.same_key(l.%1$I, pk.%1$I)', ' AND '), rowbranch.same_key_values_sql(held, 'fk', 'pk'));
            left_behind := rowbranch.find_broken_key(held, taker.name, format('SELECT fk.* FROM (%s) fk WHERE EXISTS (%s)', referencing_rows, parents_gone), referenced_rows,
                told_to => caller, what_they_do => rowbranch.reference_no_row(held), referenced_rows_gone => CASE WHEN has_index_beside THEN format(
                    'SELECT 1 FROM %s l CROSS JOIN LATERAL (SELECT * FROM (%s) rb_read WHERE %s OFFSET 0) gone WHERE l.rb_layer = %s AND NOT EXISTS (SELECT 1 FROM (%s) pk WHERE %s OFFSET 0)',
                    storage.layer, rowbranch.read_sql(held.confrelid, pin, NULL, true, layers_under, pins_under), rowbranch.key_list(held.confrelid, 'rowbranch.same_key(l.%1$I, rb_read.%1$I)', ' AND '),
                    layer_id, referenced_rows,
                    (SELECT string_agg(format('rowbranch.same_key(pk.%1$I, gone.%1$I)', a.attname), ' AND ') FROM pg_attribute a WHERE a.attrelid = held.confrelid AND a.attnum = ANY (held.confkey))) END,
                way_on => (SELECT format('Branch "%1$s" deleted that row of "%2$s", changed its key or decided to keep it out. Insert a row with that key there, take that decision back with rowbranch.resolve() and ''undecided'', keep the rows of "%4$s" that reference it out with ''refused'', after which a merge of "%1$s" undoes them on "%3$s", or, in a session on "%3$s", delete them or let them reference another row, and merge again.',
                                         taker.name, referenced.relname, taker.source, referencing.relname)
                             FROM pg_class referenced, pg_class referencing WHERE referenced.oid = held.confrelid AND referencing.oid = held.conrelid));
        END IF;
        IF held.conrelid = ANY (changed_by_the_taker) THEN
            SELECT * INTO storage FROM rowbranch.enabled e WHERE e.relid = held.conrelid;
            own_rows := format('SELECT l.* FROM %s l WHERE l.rb_layer = %s AND NOT l.rb_dead', storage.layer, layer_id);
            IF NOT held.convalidated THEN
                own_rows := format('SELECT fk.* FROM (%s) fk LEFT JOIN %I x ON %s WHERE EXISTS (SELECT 1 FROM (%s) pk WHERE %s%s) OR %s', own_rows,
                                   kept_of[array_position(changed_by_the_taker, held.conrelid)], rowbranch.key_list(held.conrelid, 'rowbranch.same_key(x.%1$I, fk.%1$I)', ' AND '),
                                   rowbranch.read_sql(held.confrelid, taker.pin, NULL, true, taker.layers_under, taker.pins_under), rowbranch.same_key_values_sql(held, 'fk', 'pk'), one_by_one,
                                   rowbranch.differs_in_columns_sql(held.conrelid, held.conkey, 'fk.%I', '(x.rb_now).%I'));
            END IF;
            IF left_behind.key_broken IS NOT NULL THEN
                own_rows := format('SELECT fk.* FROM (%s) fk WHERE NOT EXISTS (%s%s)', own_rows, parents_gone, one_by_one);
            END IF;
            broken_keys := broken_keys || rowbranch.find_broken_key(held, taker.name, own_rows, referenced_rows, looks_up_each_key => has_index_beside, told_to => caller, what_they_do => rowbranch.reference_no_row(held),
                way_on => format('In a session on "%1$s", delete those rows of "%2$s" or let them reference another row, or, where "%3$s" deleted the row they reference, refuse that with rowbranch.resolve() and ''refused'', and merge again.'
                                 ' Where such a row was decided ''mine'' or ''refused'', rowbranch.resolve() with ''undecided'' takes that back.',
                                 taker.name, (SELECT c.relname FROM pg_class c WHERE c.oid = held.conrelid), taker.source));
        END IF;
        broken_keys := broken_keys || left_behind;
    END LOOP;
    PERFORM rowbranch.refuse_broken_keys(VARIADIC broken_keys);
END
$$;

CREATE FUNCTION rowbranch.take_from_source(branch text, caller oid, caller_path text) RETURNS bigint
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    taker rowbranch.branch_list;
    parent rowbranch.branch_list;
    storage rowbranch.enabled;
    new_pin bigint;
    new_layer integer;
    new_layers integer[] := '{}';
    new_pins_under bigint[] := '{}';
    changed_keys text;
    kept text;
    found bigint;
    changed_differently bigint := 0;
    hides_some boolean := false;
    taken bigint := 0;
    holds_rows boolean;
    source_changed boolean;
    holding regclass[] := '{}';
    kept_of text[] := '{}';
    combined_of bigint[] := '{}';
    combined_columns_of text[] := '{}';
    changed_by_the_taker regclass[] := '{}';
    changed_by_the_source regclass[] := '{}';
    is_combined text := '(x.rb_only_parent AND (x.rb_only_branch OR cardinality(x.rb_clash) > 0 OR x.rb_keeps_by_rule))';
    holds_no_change text := '(cardinality(x.rb_clash) = 0 AND NOT x.rb_only_branch AND NOT x.rb_keeps_by_rule)';
    keeps_rows_from_the_role regclass;
    given record;
    beside record;
    with_keys boolean;
    held pg_constraint;
    handed_over oid[] := '{}';
    children_of text[] := '{}';
    giver_of text[] := '{}';
    way_on_of text[];
    along record;
    tables_along regclass[];
    kept_along text[];
    left_out text;
BEGIN
    PERFORM rowbranch.lock_branches_of_one_branch_of_main(take_from_source.branch);
    PERFORM 1 FROM rowbranch.branch_list b WHERE b.name = take_from_source.branch FOR UPDATE;
    taker := rowbranch.branch_under_a_parent(take_from_source.branch);
    EXECUTE format('LOCK TABLE rowbranch.branch_%s IN SHARE ROW EXCLUSIVE MODE', taker.layer);
    new_layer := taker.layer;
    IF taker.source <> 'main' THEN
        SELECT * INTO parent FROM rowbranch.branch_list b WHERE b.name = taker.source;
        new_layers := parent.layer || parent.layers_under;
        new_pins_under := parent.pin || parent.pins_under;
    END IF;
    new_pin := rowbranch.take_pin();
    PERFORM set_config('rowbranch.branch', taker.name, true);
    FOR along IN SELECT * FROM rowbranch.decided_rows_taken_along(taker, taker.name, taker.source, caller, caller_path, new_pin) LOOP
        tables_along := tables_along || along.relid;
        kept_along := kept_along || along.kept;
        PERFORM 1 FROM rowbranch.rows_as(caller, (
            SELECT format('WITH i AS (INSERT INTO %s (rb_layer, rb_dead, %s) SELECT %s, false, %s FROM %I a WHERE a.rb_now IS DISTINCT FROM NULL'
                          ' UNION ALL SELECT %3$s, true, %6$s FROM %5$I a WHERE %7$s ON CONFLICT (rb_layer, %8$s) DO NOTHING RETURNING 1) SELECT count(*) FROM i',
                          e.layer, rowbranch.column_list(e.relid, '%I', 'written'), taker.layer, rowbranch.column_list(e.relid, '(a.rb_now).%I', 'written'), along.kept,
                          rowbranch.column_list(e.relid, '(a.rb_parent).%I', 'written'), rowbranch.is_an_insert_refused_sql(), rowbranch.key_list(e.relid, '%I', ', '))
              FROM rowbranch.enabled e WHERE e.relid = along.relid), rowbranch.path_over_hidden_rows(along.relid, caller, caller_path), false, checks_keys_later => true) AS counted(c1 bigint);
    END LOOP;
    FOR storage IN SELECT * FROM rowbranch.enabled_tables() LOOP
        holds_rows := rowbranch.has_rows_of(storage.layer, taker.layer);
        source_changed := rowbranch.is_changed_under(storage, taker, new_pin, new_layers, new_pins_under);
        CONTINUE WHEN NOT holds_rows AND NOT source_changed;
        CONTINUE WHEN NOT rowbranch.hold(storage.relid, false);
        PERFORM rowbranch.refuse_a_key_compared_by_names(storage.relid, caller);
        PERFORM rowbranch.refuse_a_sum_that_cannot_be_made(storage.relid);
        IF holds_rows THEN
            PERFORM 1 FROM rowbranch.rows_as(caller, format('SELECT rowbranch.refuse_code_without_a_path_of(%s)', storage.relid::oid), caller_path, true) AS asked(is_computed boolean);
        END IF;
        IF source_changed THEN
            left_out := kept_along[array_position(tables_along, storage.relid)];
            changed_keys := rowbranch.keys_changed_under_sql(storage, taker, new_pin, new_layers, new_pins_under);
            SELECT * INTO given FROM rowbranch.count_rows_to_take(storage.relid, changed_keys, taker, new_pin, new_layers, new_pins_under, left_out, caller, caller_path);
            taken := taken + given.taken;
            changed_differently := changed_differently + given.clashing;
            hides_some := hides_some OR given.hides_some;
            IF given.forbidden > 0 THEN
                keeps_rows_from_the_role := storage.relid;
            END IF;
            changed_by_the_source := changed_by_the_source || storage.relid;
        END IF;
        CONTINUE WHEN NOT holds_rows;
        changed_by_the_taker := changed_by_the_taker || storage.relid;
        IF source_changed THEN
            holding := holding || storage.relid;
        END IF;
    END LOOP;
    IF changed_differently > 0 THEN
        RAISE EXCEPTION 'branch "%" changed rows that its parent changed differently', take_from_source.branch
            USING ERRCODE = 'RB409', HINT = rowbranch.where_conflicts_are_listed(taker.source, NULL, hides_some);
    END IF;
    IF keeps_rows_from_the_role IS NOT NULL THEN
        PERFORM rowbranch.refuse_rows_kept_from_the_role(keeps_rows_from_the_role, format('merge_from(%L) would write or delete', taker.source));
    END IF;
    FOR storage IN SELECT e.* FROM rowbranch.enabled e WHERE e.relid = ANY (changed_by_the_taker) ORDER BY array_position(changed_by_the_taker, e.relid) LOOP
        left_out := kept_along[array_position(tables_along, storage.relid)];
        kept := rowbranch.keep_rows(caller, format('SELECT x.* FROM (%s) x WHERE NOT x.rb_parent_is_branch' || rowbranch.rows_kept_from_the_source_sql(storage.relid, left_out),
                                                   rowbranch.changes_sql(storage.relid, taker, true,
                                                                         rowbranch.read_sql(storage.relid, new_pin, NULL, true, new_layers, new_pins_under))), caller_path, past_policies => true);
        SELECT found.c1 AS combined, found.c2 AS equal_to_the_source, found.c3 AS combined_columns, found.c4 AS counted_with_the_source INTO beside
          FROM rowbranch.rows_as(caller, format(
                   'SELECT count(*) FILTER (WHERE %2$s), count(*) FILTER (WHERE %3$s), coalesce(rowbranch.changed_columns(x.rb_parent, x.rb_was) FILTER (WHERE %2$s), ''{}''), count(*) FILTER (WHERE %2$s AND %4$s) FROM %1$I x',
                   kept, is_combined, holds_no_change, rowbranch.has_values_of_sql(storage.relid, 'x.rb_now', 'x.rb_was')), caller_path, true) AS found(c1 bigint, c2 bigint, c3 text[], c4 bigint);
        taken := taken - beside.counted_with_the_source + beside.combined + beside.equal_to_the_source;
        kept_of := kept_of || kept;
        combined_of := combined_of || beside.combined;
        combined_columns_of := combined_columns_of || beside.combined_columns::text;
    END LOOP;
    with_keys := EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype = 'f' AND (c.conrelid = ANY (changed_by_the_taker || changed_by_the_source) OR c.confrelid = ANY (changed_by_the_taker || changed_by_the_source)));
    FOR held IN SELECT c.* FROM (SELECT WHERE with_keys) AS asked
                 CROSS JOIN LATERAL rowbranch.keys_a_parent_can_hand_over(changed_by_the_taker || changed_by_the_source, changed_by_the_taker || changed_by_the_source) AS c LOOP
        SELECT rowbranch.read_sql(held.conrelid, taker.pin, taker.layer, true, taker.layers_under, taker.pins_under) AS children,
               rowbranch.read_sql(held.confrelid, taker.pin, taker.layer, true, taker.layers_under, taker.pins_under) AS parents,
               rowbranch.read_sql(held.conrelid, new_pin, NULL, true, new_layers, new_pins_under) AS children_of_the_source,
               rowbranch.read_sql(held.confrelid, new_pin, NULL, true, new_layers, new_pins_under) AS parents_of_the_source INTO given;
        IF held.conrelid = ANY (changed_by_the_taker) AND held.confrelid = ANY (changed_by_the_source) THEN
            handed_over := handed_over || held.oid;
            giver_of := giver_of || taker.name::text;
            children_of := children_of || rowbranch.keep_parents(held, rowbranch.children_and_parents_sql(
                held, format('SELECT (x.rb_now).* FROM %I x WHERE NOT x.rb_gone AND %s', kept_of[array_position(changed_by_the_taker, held.conrelid)],
                             rowbranch.differs_in_columns_sql(held.conrelid, held.conkey, '(x.rb_parent).%I', '(x.rb_now).%I')), given.parents));
        END IF;
        IF held.confrelid = ANY (changed_by_the_taker) AND held.conrelid = ANY (changed_by_the_source) THEN
            handed_over := handed_over || held.oid;
            giver_of := giver_of || taker.source::text;
            children_of := children_of || rowbranch.keep_parents(held, rowbranch.children_and_parents_sql(
                held, given.children_of_the_source, rowbranch.keep_parents(held, rowbranch.parents_giving_way_sql(
                    held, kept_of[array_position(changed_by_the_taker, held.confrelid)], '(' || given.parents_of_the_source || ')', or_where => 'x.rb_parent IS NOT DISTINCT FROM NULL')), given.children));
        END IF;
        IF rowbranch.has_references_taken(held.conrelid, taker.name, taker.source) THEN
            handed_over := handed_over || held.oid;
            giver_of := giver_of || taker.source::text;
            children_of := children_of || rowbranch.keep_parents(held, rowbranch.children_and_parents_sql(
                held, rowbranch.rows_whose_reference_was_taken_sql(held, taker.name, taker.source, given.children_of_the_source), rowbranch.parent_of_a_child_sql(held, given.parents_of_the_source)));
            way_on_of[cardinality(handed_over)] := rowbranch.way_on_from_a_child_taken(held.conrelid, taker.name);
        END IF;
    END LOOP;
    IF EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE taker.layer = ANY (b.layers_under)) THEN
        new_layer := rowbranch.next_layer();
        PERFORM rowbranch.leave_layer_behind(taker.name, taker.layer, new_layer);
    ELSE
        PERFORM rowbranch.refuse_rows_under_a_lock(taker.layer);
    END IF;
    PERFORM set_config('rowbranch.branch', 'main', true);
    FOR nth IN 1 .. cardinality(kept_of) LOOP
        SELECT * INTO storage FROM rowbranch.enabled e WHERE e.relid = changed_by_the_taker[nth];
        kept := kept_of[nth];
        IF new_layer = taker.layer OR combined_of[nth] > 0 THEN
            PERFORM 1 FROM rowbranch.rows_as(caller, format(
                CASE WHEN new_layer = taker.layer THEN 'WITH d AS (DELETE FROM %1$s l WHERE' ELSE 'WITH d AS (UPDATE %1$s l SET rb_dead = true WHERE NOT l.rb_dead AND' END
                || ' l.rb_layer = %2$s AND NOT EXISTS (SELECT 1 FROM %3$I x WHERE %4$s) RETURNING 1) SELECT count(*) FROM d',
                storage.layer, taker.layer, kept, rowbranch.key_list(storage.relid, 'rowbranch.same_key(x.%1$I, l.%1$I)', ' AND ') || format(' AND %s IS NOT TRUE', holds_no_change)), caller_path, false) AS counted(c1 bigint);
        END IF;
        IF new_layer = taker.layer THEN
            PERFORM rowbranch.delete_rows_of(storage.layer_history, taker.layer, but_those_that_died_now => true);
        END IF;
        IF combined_of[nth] > 0 THEN
            PERFORM set_config('rowbranch.branch', taker.name, true);
            PERFORM rowbranch.combine_rows_of_the_branch(storage.relid, kept, is_combined, combined_of[nth], combined_columns_of[nth]::text[], taker.name, caller,
                                                         CASE WHEN rowbranch.has_index_that_looks_names_up(storage.relid) THEN rowbranch.path_over_hidden_rows(storage.relid, caller, caller_path) ELSE caller_path END);
            PERFORM set_config('rowbranch.branch', 'main', true);
        END IF;
        IF new_layer <> taker.layer THEN
            PERFORM rowbranch.copy_rows(storage.layer, found.rows_kept, new_layer, caller, rowbranch.path_over_hidden_rows(storage.relid, caller, caller_path))
               FROM rowbranch.rows_as(caller, format('SELECT array_agg(l.ctid) FROM %s l WHERE l.rb_layer = %s AND EXISTS (SELECT 1 FROM %I x WHERE %s AND %s IS NOT TRUE)', storage.layer, taker.layer, kept,
                                                     rowbranch.key_list(storage.relid, 'rowbranch.same_key(x.%1$I, l.%1$I)', ' AND '), holds_no_change), caller_path, false) AS found(rows_kept tid[])
              WHERE found.rows_kept IS NOT NULL;
        END IF;
    END LOOP;
    FOR storage IN SELECT * FROM rowbranch.enabled e WHERE e.relid = ANY (holding) ORDER BY e.relid LOOP
        PERFORM rowbranch.refuse_values_inherited_too(storage, new_pin, new_layer, new_layers, new_pins_under, caller, caller_path, rowbranch.way_on_where_values_meet(taker.name, taker.source), with_deferrable_ones => true);
    END LOOP;
    IF with_keys THEN
        PERFORM rowbranch.refuse_keys_broken_by_taking(taker, new_pin, new_layer, new_layers, new_pins_under, changed_by_the_taker, changed_by_the_source, kept_of, caller);
    END IF;
    PERFORM rowbranch.refuse_children_of_another_parent(c, children_of[nth], rowbranch.read_sql(c.conrelid, new_pin, new_layer, true, new_layers, new_pins_under),
                                                        rowbranch.read_sql(c.confrelid, new_pin, new_layer, true, new_layers, new_pins_under), giver_of[nth], caller, way_on => way_on_of[nth])
       FROM generate_subscripts(handed_over, 1) AS nth JOIN pg_constraint c ON c.oid = handed_over[nth];
    IF new_layer <> taker.layer THEN
        PERFORM rowbranch.unbind_from_table(format('rowbranch.branch_%s', taker.layer)::regclass);
        PERFORM rowbranch.drop_view_of_a_branch(taker.layer);
        PERFORM rowbranch.make_view_of_a_branch(new_layer);
        PERFORM rowbranch.bind_to_table(format('rowbranch.branch_%s', new_layer)::regclass, 'rowbranch.branch_list'::regclass);
    END IF;
    PERFORM rowbranch.forget_plans(e.layer) FROM rowbranch.enabled e;
    UPDATE rowbranch.branch_list b
       SET pin = new_pin, layer = new_layer, layers_under = new_layers, pins_under = new_pins_under, common_pin = NULL
     WHERE b.name = take_from_source.branch;
    IF EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype = 'f' AND c.condeferrable) THEN
        PERFORM rowbranch.refuse_keys_left_to_the_commit(taker.name, caller);
    END IF;
    PERFORM rowbranch.refuse_values_left_to_the_commit(taker.name);
    PERFORM rowbranch.leave_the_decisions_behind(taker.name, taker.source);
    PERFORM rowbranch.let_go_of_the_rows_refused(taker.name, taker.source, caller, caller_path);
    PERFORM rowbranch.drop_what_no_branch_reads(CASE WHEN new_layer <> taker.layer THEN taker.layer || taker.layers_under ELSE taker.layers_under END,
                                                array_remove(taker.common_pin || (taker.pin || taker.pins_under), NULL));
    RETURN taken;
END
$$;

CREATE FUNCTION rowbranch.rows_kept_from_the_source_sql(tbl regclass, left_out text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN left_out IS NULL THEN '' ELSE replace(format(' AND NOT EXISTS (SELECT 1 FROM %I a WHERE a.rb_now IS DISTINCT FROM NULL AND %s) UNION ALL SELECT %s, false, false, a.rb_now, a.rb_was, a.rb_giver, %s, false, ARRAY[]::text[], true, %s, %s'
                                   ' FROM %s WHERE a.rb_now IS DISTINCT FROM NULL'
                                   ' UNION ALL SELECT %3$s, true, false, NULL::%8$s, a.rb_parent, a.rb_parent, true, false, NULL::text[], NULL::boolean, NULL::boolean, false FROM %1$I a WHERE %9$s',
                                   left_out, rowbranch.key_list(tbl, 'rowbranch.same_key(a.%1$I, x.%1$I)', ' AND '), rowbranch.key_list(tbl, 'a.%I', ', '), rowbranch.has_values_of_sql(tbl, 'a.rb_giver', 'a.rb_was'),
                                   rowbranch.takes_sql(tbl, '(a.rb_now).%I', '(a.rb_was).%I', '(a.rb_giver).%I'), rowbranch.keeps_by_rule_sql(tbl, '(a.rb_giver).%I', '(a.rb_was).%I', '(a.rb_now).%I'), rowbranch.rows_without_their_clashes_sql(tbl, left_out, 'a.rb_parent'),
                                   tbl, rowbranch.is_an_insert_refused_sql()), '%', '%%') END
$$;

CREATE FUNCTION rowbranch.is_an_insert_refused_sql() RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT 'a.rb_was IS NOT DISTINCT FROM NULL AND a.rb_now IS NOT DISTINCT FROM NULL AND a.rb_parent IS DISTINCT FROM NULL'
$$;

CREATE FUNCTION rowbranch.copy_rows(layer regclass, rows_kept tid[], newer_layer integer, caller oid, path text) RETURNS void
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_copy_rows';

CREATE FUNCTION rowbranch.refuse_code_without_a_path_of(tbl oid) RETURNS boolean
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_refuse_code_without_a_path_of';

CREATE FUNCTION rowbranch.path_over_hidden_rows(tbl regclass, caller oid, caller_path text) RETURNS text
LANGUAGE plpgsql STABLE AS $$
BEGIN
    IF NOT rowbranch.is_policed(tbl, caller) THEN
        RETURN caller_path;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_type t WHERE t.typnamespace = pg_my_temp_schema()) AND rowbranch.has_index_that_looks_names_up(tbl) THEN
        RAISE EXCEPTION 'the indexes of table "%" cannot be computed for rows that its row-level security policies may hide in a session with temporary tables or types',
            (SELECT c.relname FROM pg_class c WHERE c.oid = tbl)
            USING ERRCODE = '0A000', DETAIL = 'A function called by an expression or a predicate of a unique index could find them instead of what it names.',
                  HINT = 'Drop the temporary tables and types, or make this call from another session.';
    END IF;
    RETURN 'pg_catalog, pg_temp';
END
$$;

CREATE FUNCTION rowbranch.has_index_that_looks_names_up(tbl regclass) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT EXISTS (SELECT 1 FROM pg_index i
                     JOIN pg_depend d ON d.classid = 'pg_class'::regclass AND d.objid = i.indexrelid
                    WHERE i.indrelid = tbl AND (i.indisunique OR i.indisexclusion)
                      AND (d.refclassid IN ('pg_proc'::regclass, 'pg_operator'::regclass)
                           OR d.refclassid = 'pg_type'::regclass AND (SELECT t.typtype FROM pg_type t WHERE t.oid = d.refobjid) = 'd'))
$$;

CREATE FUNCTION rowbranch.combine_rows_of_the_branch(tbl regclass, kept text, is_combined text, due bigint, columns text[], branch text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    written bigint;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = tbl AND a.attidentity = 'a' AND a.attname = ANY (columns)) THEN
        RAISE EXCEPTION 'the rows of table % differ in a GENERATED ALWAYS identity column, which rowbranch.merge_from() does not write yet', tbl USING ERRCODE = '0A000';
    END IF;
    SELECT counted.c1 INTO written
      FROM rowbranch.rows_as(caller, format(
               'WITH w AS (UPDATE %1$s t SET %2$s FROM %3$I x WHERE %4$s AND %5$s RETURNING 1) SELECT count(*) FROM w', tbl,
               rowbranch.column_list(tbl, '%1$I = ' || rowbranch.combined_sql('t.%1$I', '(x.rb_was).%1$I', '(x.rb_parent).%1$I'), 'updated', columns,
                                     '%1$I = ' || rowbranch.combined_sql('t.%1$I', '(x.rb_was).%1$I', '(x.rb_parent).%1$I', adds_up => true)),
               kept, rowbranch.key_list(tbl, 'rowbranch.same_key(t.%1$I, x.%1$I)', ' AND '), is_combined), caller_path, false, true, past_policies => true) AS counted(c1 bigint);
    IF written <> due THEN
        RAISE EXCEPTION 'rowbranch.merge_from() could not write % row(s) of branch "%": a rule of the table kept them out', due - written, branch
            USING ERRCODE = '09000';
    END IF;
END
$$;

CREATE FUNCTION rowbranch.places_changed_under(taker rowbranch.branch_list, new_pin bigint, new_layers integer[], new_pins_under bigint[]) RETURNS TABLE (layer_id integer, after_pin bigint)
LANGUAGE plpgsql STABLE AS $$
DECLARE
    old_pins bigint[] := taker.pin || taker.pins_under;
    new_pins bigint[] := new_pin || new_pins_under;
    levels integer := cardinality(taker.layers_under);
BEGIN
    IF taker.common_pin IS NOT NULL THEN
        RETURN QUERY VALUES (taker.layer, NULL::bigint);
    END IF;
    FOR level IN 1 .. levels LOOP
        IF taker.layers_under[level] <> new_layers[level] THEN
            RETURN QUERY VALUES (taker.layers_under[level], NULL::bigint), (new_layers[level], NULL);
        ELSIF old_pins[level] <> new_pins[level] THEN
            RETURN QUERY VALUES (new_layers[level], old_pins[level]);
        END IF;
    END LOOP;
    IF old_pins[levels + 1] <> new_pins[levels + 1] THEN
        RETURN QUERY VALUES (NULL::integer, old_pins[levels + 1]);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.is_changed_under(storage rowbranch.enabled, taker rowbranch.branch_list, new_pin bigint, new_layers integer[], new_pins_under bigint[]) RETURNS boolean
LANGUAGE plpgsql AS $$
BEGIN
    RETURN EXISTS (SELECT 1
                     FROM rowbranch.places_changed_under(taker, new_pin, new_layers, new_pins_under) place
                     LEFT JOIN rowbranch.pins pinned ON pinned.seq = place.after_pin
                    WHERE CASE WHEN place.after_pin IS NULL THEN rowbranch.has_rows_of(storage.layer, place.layer_id)
                               ELSE coalesce(rowbranch.has_rows_died_after(CASE WHEN place.layer_id IS NULL THEN storage.history ELSE storage.layer_history END,
                                                                           coalesce(place.layer_id, 0), pinned.seq, pinned.xid, pinned.snapshot), true) END);
END
$$;

CREATE FUNCTION rowbranch.keys_changed_under_sql(storage rowbranch.enabled, taker rowbranch.branch_list, new_pin bigint, new_layers integer[], new_pins_under bigint[]) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT string_agg(CASE WHEN place.after_pin IS NULL
                           THEN format('SELECT %s FROM %s u WHERE u.rb_layer = %s', rowbranch.key_list(storage.relid, 'u.%I', ', '), storage.layer, place.layer_id)
                           WHEN place.layer_id IS NOT NULL
                           THEN format('SELECT %s FROM %s uh WHERE uh.rb_layer = %s AND %s', rowbranch.key_list(storage.relid, 'uh.%I', ', '), storage.layer_history, place.layer_id,
                                       rowbranch.after_pin_sql('uh', 'died', place.after_pin))
                           ELSE format('SELECT %s FROM %s h WHERE %s', rowbranch.key_list(storage.relid, 'h.%I', ', '), storage.history,
                                       rowbranch.after_pin_sql('h', 'died', place.after_pin)) END, ' UNION ALL ')
      FROM rowbranch.places_changed_under(taker, new_pin, new_layers, new_pins_under) place
$$;

CREATE FUNCTION rowbranch.count_rows_to_take(tbl regclass, changed_keys text, taker rowbranch.branch_list, new_pin bigint, new_layers integer[], new_pins_under bigint[],
                                             left_out text, caller oid, caller_path text, OUT taken bigint, OUT clashing bigint, OUT forbidden bigint, OUT hides_some boolean) RETURNS record
LANGUAGE plpgsql AS $$
DECLARE
    deletes boolean;
    inserts boolean;
    updated text[];
BEGIN
    SELECT found.c1, found.c2, found.c3, found.c4, found.c5, found.c6, found.c7 INTO taken, clashing, forbidden, deletes, inserts, updated, hides_some
      FROM rowbranch.rows_as(caller, format(
               'SELECT count(*) FILTER (WHERE x.rb_parent_is_base), count(*) FILTER (WHERE x.rb_answer = ''clashing''), count(*) FILTER (WHERE x.rb_answer = ''forbidden'')'
               ', coalesce(bool_or(x.rb_gone) FILTER (WHERE (x.rb_parent_is_base OR x.rb_only_branch) AND %1$s), false), coalesce(bool_or(x.rb_new) FILTER (WHERE x.rb_parent_is_base AND %1$s), false)'
               ', coalesce(rowbranch.changed_columns(x.rb_now, x.rb_parent) FILTER (WHERE NOT x.rb_keeps_by_rule AND (x.rb_parent_is_base OR cardinality(x.rb_clash) = 0 AND NOT x.rb_only_parent) AND %1$s), ''{}''), coalesce(bool_or(NOT x.rb_seen) FILTER (WHERE x.rb_answer = ''clashing''), false)'
               ' FROM (%2$s) x', '(x.rb_seen OR x.rb_answer = ''written'')',
               rowbranch.answered_changes_sql(tbl, rowbranch.changes_of_the_source_sql(tbl, changed_keys, taker, new_pin, new_layers, new_pins_under, left_out), taker.name, taker.source, caller, false)),
           caller_path, false, past_policies => true) AS found(c1 bigint, c2 bigint, c3 bigint, c4 boolean, c5 boolean, c6 text[], c7 boolean);
    PERFORM rowbranch.require_the_rights_to_write(tbl, caller, deletes, inserts, updated, format('merge_from(%L)', taker.source), taker.name);
END
$$;

CREATE FUNCTION rowbranch.sides_of_a_key_sql(tbl regclass, changed_keys text, taker rowbranch.branch_list, new_pin bigint, new_layers integer[], new_pins_under bigint[],
                                             rows_of_the_source text DEFAULT NULL) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    one text := ' LEFT JOIN LATERAL (SELECT r.*, true AS rb_there FROM (%s) r WHERE %s OFFSET 0) %s ON true';
    of_the_key text := rowbranch.key_list(tbl, 'rowbranch.same_key(r.%1$I, k.%1$I)', ' AND ');
BEGIN
    RETURN format('(SELECT DISTINCT * FROM (%s) rb_every) k%s%s%s', changed_keys,
                  format(one, rowbranch.common_point_sql(tbl, taker), of_the_key, 'rb_was'),
                  format(one, coalesce(rows_of_the_source, rowbranch.read_sql(tbl, new_pin, NULL, true, new_layers, new_pins_under)), of_the_key, 'rb_source'),
                  format(one, rowbranch.read_sql(tbl, taker.pin, taker.layer, true, taker.layers_under, taker.pins_under), of_the_key, 'rb_mine'));
END
$$;

CREATE FUNCTION rowbranch.is_same_side_sql(tbl regclass, one text, other text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('(CASE WHEN %1$s.rb_there IS NULL THEN %2$s.rb_there IS NULL WHEN %2$s.rb_there IS NULL THEN false'
                  ' ELSE rowbranch.same_values(ROW(%3$s), ROW(%4$s)) END)',
                  one, other, rowbranch.column_list(tbl, one || '.%I', 'compared'), rowbranch.column_list(tbl, other || '.%I', 'compared'))
$$;

CREATE FUNCTION rowbranch.changes_of_the_source_sql(tbl regclass, changed_keys text, taker rowbranch.branch_list, new_pin bigint, new_layers integer[], new_pins_under bigint[], left_out text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT rowbranch.both_changed_sql(tbl, CASE WHEN left_out IS NULL THEN listed.changes ELSE rowbranch.changes_but_those_left_out_sql(tbl, listed.changes, left_out, 'a.rb_parent', 'a.rb_now') END)
      FROM (SELECT format(
        'SELECT %1$s, rb_source.rb_there IS NULL AS rb_gone, rb_was.rb_there IS NULL AS rb_new'
        ', CASE WHEN rb_source.rb_there THEN ROW(%2$s)::%5$s END AS rb_now, CASE WHEN rb_was.rb_there THEN ROW(%3$s)::%5$s END AS rb_was'
        ', CASE WHEN rb_mine.rb_there THEN ROW(%4$s)::%5$s END AS rb_parent, %6$s AS rb_parent_is_base, %7$s AS rb_parent_is_branch FROM %8$s WHERE NOT %9$s',
        rowbranch.key_list(tbl, 'k.%I', ', '), rowbranch.column_list(tbl, 'rb_source.%I', 'carried'), rowbranch.column_list(tbl, 'rb_was.%I', 'carried'),
        rowbranch.column_list(tbl, 'rb_mine.%I', 'carried'), tbl, rowbranch.is_same_side_sql(tbl, 'rb_mine', 'rb_was'),
        rowbranch.is_same_side_sql(tbl, 'rb_mine', 'rb_source') || rowbranch.but_for_sums_sql(tbl, 'rb_mine.%I', 'rb_was.%I', 'rb_source.%I'),
        rowbranch.sides_of_a_key_sql(tbl, changed_keys, taker, new_pin, new_layers, new_pins_under), rowbranch.is_same_side_sql(tbl, 'rb_source', 'rb_was')) AS changes) AS listed
$$;

CREATE FUNCTION rowbranch.may_insert(tbl regclass, caller oid) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT NOT EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated = '' AND NOT has_column_privilege(caller, tbl, a.attnum, 'INSERT'))
$$;

CREATE FUNCTION rowbranch.require_the_rights_to_write(tbl regclass, caller oid, deletes boolean, inserts boolean, updated text[], call text, called_on text DEFAULT NULL) RETURNS void
LANGUAGE plpgsql STABLE AS $$
DECLARE
    right_missing text;
BEGIN
    IF deletes AND NOT has_table_privilege(caller, tbl, 'DELETE') THEN
        right_missing := 'delete rows of this table';
    ELSIF inserts AND NOT rowbranch.may_insert(tbl, caller) THEN
        right_missing := 'insert rows into this table';
    ELSE
        SELECT format('update column "%s" of this table', a.attname) INTO right_missing
          FROM pg_attribute a WHERE a.attrelid = tbl AND a.attname = ANY (updated) AND a.attgenerated = '' AND NOT has_column_privilege(caller, tbl, a.attnum, 'UPDATE') ORDER BY a.attnum LIMIT 1;
    END IF;
    IF right_missing IS NOT NULL THEN
        RAISE EXCEPTION 'permission denied for table %', (SELECT c.relname FROM pg_class c WHERE c.oid = tbl)
            USING ERRCODE = '42501', DETAIL = format('%s needs the right to %s.', call, right_missing),
                  HINT = 'Another role that has the right can make the call' || coalesce(', in a session on branch "' || called_on || '"', '') || '.';
    END IF;
END
$$;

CREATE FUNCTION rowbranch.conflicts_from(branch text) RETURNS TABLE (tbl regclass, pk jsonb, base_row jsonb, session_row jsonb, branch_row jsonb, columns text[])
LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_rows_of_body';

CREATE FUNCTION rowbranch.conflicts_from_body(branch text, caller oid, caller_path text)
RETURNS TABLE (tbl regclass, pk jsonb, base_row jsonb, session_row jsonb, branch_row jsonb, columns text[])
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    RETURN QUERY SELECT c.tbl, c.pk, c.base_row, c.session_row, c.branch_row, c.columns
                   FROM rowbranch.conflicts_between(rowbranch.session_branch(), conflicts_from_body.branch, caller, caller_path) c;
END
$$;

CREATE FUNCTION rowbranch.decided_from(branch text) RETURNS TABLE (tbl regclass, pk jsonb, base_row jsonb, session_row jsonb, branch_row jsonb, columns text[], decision text)
LANGUAGE c STABLE AS 'MODULE_PATHNAME', 'rowbranch_rows_of_body';

CREATE FUNCTION rowbranch.decided_from_body(branch text, caller oid, caller_path text)
RETURNS TABLE (tbl regclass, pk jsonb, base_row jsonb, session_row jsonb, branch_row jsonb, columns text[], decision text)
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    RETURN QUERY SELECT * FROM rowbranch.conflicts_between(rowbranch.session_branch(),
                                                           decided_from_body.branch, caller, caller_path, are_decided => true);
END
$$;

CREATE FUNCTION rowbranch.conflicts_between(taker text, giver text, caller oid, caller_path text, are_decided boolean DEFAULT false)
RETURNS TABLE (tbl regclass, pk jsonb, base_row jsonb, session_row jsonb, branch_row jsonb, columns text[], decision text)
LANGUAGE plpgsql STABLE SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    from_the_source boolean := rowbranch.direction_between(taker, giver) = 'from the source';
    compared rowbranch.branch_list := rowbranch.branch_under_a_parent(CASE WHEN from_the_source THEN taker ELSE giver END);
    mine text := CASE WHEN from_the_source THEN 'rb_now' ELSE 'rb_parent' END;
    theirs text := CASE WHEN from_the_source THEN 'rb_parent' ELSE 'rb_now' END;
    conflicting record;
BEGIN
    FOR conflicting IN SELECT * FROM rowbranch.rows_in_conflict(compared, taker, giver, caller, caller_path, 'conflicts_from') LOOP
        RETURN QUERY SELECT * FROM rowbranch.rows_as(caller, format(
            'SELECT %L::regclass, jsonb_build_object(%s), rowbranch.row_as_listed(x.rb_was), rowbranch.row_as_listed(x.%I), rowbranch.row_as_listed(x.%I), CASE said.word WHEN ''refused'' THEN %s ELSE x.rb_clash END, said.word'
            ' FROM (SELECT y.*, %s AS rb_seen FROM %I y OFFSET 0) x CROSS JOIN LATERAL (SELECT %s AS word) said WHERE CASE WHEN x.rb_seen THEN %s = %L ELSE false END',
            conflicting.relid::oid, rowbranch.key_list(conflicting.relid, '%1$L, x.%1$I', ', '), mine, theirs, rowbranch.columns_the_giver_changed_sql('x', theirs),
            rowbranch.are_seen_sql(conflicting.relid, caller, ARRAY['y.rb_was', 'y.rb_now', 'y.rb_parent']), conflicting.kept,
            CASE WHEN are_decided THEN rowbranch.word_of_the_decision_sql(taker, giver, conflicting.relid, 'x') ELSE 'NULL::text' END,
            rowbranch.is_decided_sql(taker, giver, conflicting.relid, 'x', theirs), are_decided), caller_path, true, past_policies => true)
            AS listed(c1 regclass, c2 jsonb, c3 jsonb, c4 jsonb, c5 jsonb, c6 text[], c7 text);
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.word_of_the_decision_sql(taker text, giver text, tbl regclass, read_as text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('(SELECT CASE WHEN rb_d.is_refused THEN ''refused'' ELSE ''mine'' END FROM rowbranch.decisions rb_d WHERE NOT rb_d.is_written_back AND rb_d.taker = %L AND rb_d.giver = %L AND rb_d.tbl = %s AND rb_d.pk = %s)',
                  taker, giver, tbl::oid, rowbranch.recorded_key_sql(tbl, read_as))
$$;

CREATE FUNCTION rowbranch.resolve(branch text, tbl regclass, pk jsonb, keep text) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.resolve_body(branch text, tbl regclass, pk jsonb, keep text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    PERFORM rowbranch.decide_between(rowbranch.session_branch(), branch, tbl, ARRAY[pk], keep, caller, caller_path);
END
$$;

CREATE FUNCTION rowbranch.resolve(branch text, tbl regclass, pk jsonb, keep text, session_row jsonb, branch_row jsonb) RETURNS void
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.resolve_body(branch text, tbl regclass, pk jsonb, keep text, session_row jsonb, branch_row jsonb, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    PERFORM rowbranch.decide_between(rowbranch.session_branch(), branch, tbl, ARRAY[pk], keep, caller, caller_path, ARRAY[session_row, branch_row]);
END
$$;

CREATE FUNCTION rowbranch.resolve_rows(branch text, tbl regclass, pks jsonb[], keep text) RETURNS bigint
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.resolve_rows_body(branch text, tbl regclass, pks jsonb[], keep text, caller oid, caller_path text) RETURNS bigint
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    each_once jsonb[] := ARRAY(SELECT DISTINCT unnest(pks));
BEGIN
    PERFORM rowbranch.decide_between(rowbranch.session_branch(), branch, tbl, each_once, keep, caller, caller_path, call => 'resolve_rows');
    RETURN cardinality(each_once);
END
$$;

CREATE FUNCTION rowbranch.resolve(branch text, keep text) RETURNS bigint
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_call_body';

CREATE FUNCTION rowbranch.resolve_body(branch text, keep text, caller oid, caller_path text) RETURNS bigint
LANGUAGE plpgsql SET search_path = pg_catalog, pg_temp AS $$
BEGIN
    RETURN rowbranch.decide_every_row_between(rowbranch.session_branch(), branch, keep, caller, caller_path);
END
$$;

CREATE FUNCTION rowbranch.is_side_shown_sql(tbl regclass, side text, shown jsonb) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('CASE WHEN %1$s IS NOT DISTINCT FROM NULL THEN %2$L::jsonb IS NULL ELSE coalesce(rowbranch.is_row_shown(%1$s, %2$L::jsonb, %3$L), false) END',
                  side, shown, rowbranch.columns_by_rule(tbl, true))
$$;

CREATE FUNCTION rowbranch.decide_between(taker text, giver text, tbl regclass, pks jsonb[], keep text, caller oid, caller_path text, rows_shown jsonb[] DEFAULT NULL, call text DEFAULT 'resolve') RETURNS void
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    from_the_source boolean := rowbranch.direction_between(taker, giver) = 'from the source';
    compared rowbranch.branch_list;
    mine text := CASE WHEN from_the_source THEN 'rb_now' ELSE 'rb_parent' END;
    theirs text := CASE WHEN from_the_source THEN 'rb_parent' ELSE 'rb_now' END;
    is_taken_along boolean;
    left_deleted_too boolean;
    conflicting text;
    left_over jsonb[] := pks;
    found_now text;
    kept text;
    keys_changed text;
    changed text;
    taken_back jsonb[];
    taken record;
    pk jsonb;
BEGIN
    IF keep IS NULL OR keep NOT IN ('mine', 'theirs', 'refused', 'undecided') THEN
        RAISE EXCEPTION 'a row is decided as ''mine'', ''theirs'' or ''refused'', or left ''undecided''' USING ERRCODE = 'RB400';
    END IF;
    compared := rowbranch.branch_held_to_decide(CASE WHEN from_the_source THEN taker ELSE giver END, keep);
    IF NOT EXISTS (SELECT 1 FROM rowbranch.enabled e WHERE e.relid = tbl) THEN
        RAISE EXCEPTION 'table % is not enabled for branching', tbl USING ERRCODE = 'RB400';
    END IF;
    IF NOT rowbranch.hold(tbl, keep = 'theirs') THEN
        RAISE EXCEPTION 'relation with OID % does not exist', tbl::oid USING ERRCODE = '42P01';
    END IF;
    PERFORM rowbranch.hold(above, false) FROM rowbranch.tables_above(tbl) AS above WHERE above <> tbl;
    PERFORM rowbranch.refuse_a_key_compared_by_names(tbl, caller);
    IF NOT has_any_column_privilege(caller, tbl, 'INSERT, UPDATE') AND NOT has_table_privilege(caller, tbl, 'DELETE') THEN
        RAISE EXCEPTION 'permission denied for table %', (SELECT c.relname FROM pg_class c WHERE c.oid = tbl) USING ERRCODE = '42501';
    END IF;
    PERFORM rowbranch.refuse_a_key_of_other_columns(tbl, pks, call);
    PERFORM rowbranch.refuse_a_sum_that_cannot_be_made(tbl);
    IF keep = 'undecided' AND NOT rowbranch.is_policed(tbl, caller) AND rows_shown IS NULL THEN
        SELECT array_agg(found.key_given) AS keys_given, array_agg(found.recorded_key) AS keys_recorded INTO taken
          FROM rowbranch.rows_as(caller, rowbranch.keys_as_read_sql(tbl, pks), caller_path, true) AS found(key_given jsonb, recorded_key jsonb, as_listed jsonb) WHERE found.as_listed = found.key_given;
        WITH deleted AS (
            DELETE FROM rowbranch.decisions d WHERE d.taker = decide_between.taker AND d.giver = decide_between.giver AND d.tbl = decide_between.tbl::oid AND d.pk = ANY (taken.keys_recorded) AND NOT d.is_written_back RETURNING d.pk)
        SELECT ARRAY(SELECT d.pk FROM deleted d) INTO taken_back;
        left_over := ARRAY(SELECT unnest(left_over) EXCEPT SELECT r.key_given FROM unnest(taken.keys_given, taken.keys_recorded) AS r(key_given, key_recorded) WHERE (r.key_recorded IN (SELECT unnest(taken_back))) IS TRUE);
        IF cardinality(left_over) = 0 THEN
            RETURN;
        END IF;
    END IF;
    PERFORM set_config('rowbranch.branch', taker, true);
    is_taken_along := EXISTS (SELECT 1 FROM rowbranch.keys_that_take_rows_along() c WHERE c.conrelid = tbl);
    FOREACH left_deleted_too IN ARRAY CASE WHEN is_taken_along THEN ARRAY[false, true] ELSE ARRAY[false] END LOOP
        IF is_taken_along THEN
            conflicting := (SELECT format('TABLE %I', c.kept) FROM rowbranch.rows_in_conflict(compared, taker, giver, caller, caller_path, 'resolve', only_of => tbl, only_rows => left_over,
                                                                                              left_deleted_too => left_deleted_too) c);
        END IF;
        found_now := rowbranch.keep_rows(caller, rowbranch.rows_to_decide_sql(tbl, rowbranch.each_row_asked_about_sql(tbl, left_over, caller,
                         coalesce(conflicting, format('SELECT y.* FROM (%s) y WHERE NOT y.rb_parent_is_base AND NOT y.rb_parent_is_branch AND cardinality(y.rb_clash) IS DISTINCT FROM 0',
                                                      rowbranch.changes_sql(tbl, compared, true, only_rows => CASE WHEN NOT rowbranch.is_policed(tbl, caller) THEN left_over END)))), keep, theirs),
                         caller_path, past_policies => true);
        CONTINUE WHEN NOT rowbranch.has_kept_rows(caller, found_now);
        left_over := rowbranch.rows_not_kept(left_over, tbl, found_now, caller, caller_path);
        kept := CASE WHEN kept IS NULL THEN found_now
                     ELSE rowbranch.keep_rows(caller, format('SELECT %s, x.rb_was, x.rb_now, x.rb_parent, x.rb_clash, x.rb_takes, row_number() OVER () AS rb_nth FROM (TABLE %I UNION ALL TABLE %I) x',
                                                             rowbranch.key_list(tbl, 'x.%I', ', '), kept, found_now), caller_path) END;
        EXIT WHEN cardinality(left_over) = 0;
    END LOOP;
    IF cardinality(left_over) > 0 THEN
        keys_changed := CASE keep WHEN 'refused' THEN rowbranch.keys_the_giver_changed_sql(tbl, compared, giver) ELSE rowbranch.keys_decided_sql(tbl, taker, giver, false, are_refused => true) END;
        IF keys_changed IS NOT NULL THEN
            changed := rowbranch.keep_rows(caller, rowbranch.rows_to_decide_sql(tbl, rowbranch.each_row_asked_about_sql(tbl, left_over, caller,
                           rowbranch.changes_of_the_giver_sql(tbl, compared, giver, format('SELECT * FROM (%s) k WHERE true%s', keys_changed,
                                                                                           rowbranch.is_one_of_the_rows_sql(tbl, 'k', CASE WHEN NOT rowbranch.is_policed(tbl, caller) THEN left_over END)))), keep, theirs),
                           caller_path, past_policies => true);
            IF rowbranch.has_kept_rows(caller, changed) THEN
                PERFORM rowbranch.decide_rows(compared, taker, giver, ARRAY[tbl], ARRAY[changed], keep, caller, caller_path, mine, theirs, pks[1], rows_shown, are_refused => true);
                left_over := rowbranch.rows_not_kept(left_over, tbl, changed, caller, caller_path);
            END IF;
        END IF;
    END IF;
    IF kept IS NOT NULL THEN
        PERFORM rowbranch.decide_rows(compared, taker, giver, ARRAY[tbl], ARRAY[kept], keep, caller, caller_path, mine, theirs, pks[1], rows_shown);
    END IF;
    IF cardinality(left_over) > 0 THEN
        PERFORM rowbranch.refuse_a_key_written_otherwise(tbl, left_over, caller, caller_path, call);
        SELECT array_agg(t.key_given) AS keys_given, array_agg(t.recorded_key) AS recorded_keys, bool_or(t.is_kept_from_the_role) AS is_kept_from_the_role INTO taken
          FROM rowbranch.rows_taken(tbl, compared, taker, giver, left_over, caller, caller_path, rows_shown) t WHERE keep = 'theirs';
        IF taken.is_kept_from_the_role THEN
            PERFORM rowbranch.refuse_rows_kept_from_the_role(tbl, format('resolve(%L) decides about', giver));
        ELSIF taken.recorded_keys IS NOT NULL THEN
            DELETE FROM rowbranch.decisions d WHERE d.taker = decide_between.taker AND d.giver = decide_between.giver AND d.tbl = decide_between.tbl::oid AND d.pk = ANY (taken.recorded_keys) AND NOT d.is_written_back;
            left_over := ARRAY(SELECT unnest(left_over) EXCEPT SELECT unnest(taken.keys_given));
        END IF;
    END IF;
    IF cardinality(left_over) > 0 THEN
        pk := (SELECT asked.key_given FROM unnest(left_over) AS asked(key_given) ORDER BY asked.key_given LIMIT 1);
        IF rows_shown IS NOT NULL THEN
            PERFORM rowbranch.decide_rows(compared, taker, giver, ARRAY[tbl], ARRAY[found_now], keep, caller, caller_path, mine, theirs, pk, rows_shown);
        ELSIF keep = 'refused' THEN
            RAISE EXCEPTION 'there is no change of row % of table % on "%" to refuse on "%"', pk, tbl, giver, taker USING ERRCODE = 'RB400';
        ELSIF keep = 'mine' THEN
            RAISE EXCEPTION 'row % of table % is not in conflict between "%" and "%"', pk, tbl, taker, giver USING ERRCODE = 'RB400', HINT = rowbranch.way_on_from_mine(giver);
        ELSE
            RAISE EXCEPTION 'row % of table % is not in conflict between "%" and "%"', pk, tbl, taker, giver USING ERRCODE = 'RB400';
        END IF;
    END IF;
END
$$;

CREATE FUNCTION rowbranch.keys_as_read_sql(tbl regclass, pks jsonb[]) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT rb_asked.pk, %s, jsonb_build_object(%s) FROM (SELECT every.pk FROM unnest(%L::jsonb[]) AS every(pk) WHERE %s OFFSET 0) AS rb_asked CROSS JOIN LATERAL jsonb_to_record(rb_asked.pk) AS rb_given(%s)',
                  rowbranch.recorded_key_sql(tbl, 'rb_given'), rowbranch.key_list(tbl, '%1$L, rb_given.%1$I', ', '), pks,
                  string_agg(format('CASE WHEN jsonb_typeof(every.pk -> %1$L) IN (''string'', ''number'', ''boolean''%3$s) THEN pg_input_is_valid(every.pk ->> %1$L, %2$L) ELSE true END', a.attname, format_type(a.atttypid, a.atttypmod),
                                    CASE WHEN t.typcategory NOT IN ('A', 'C') THEN ', ''array'', ''object''' END), ' AND '),
                  string_agg(format('%I %s', a.attname, format_type(a.atttypid, a.atttypmod)), ', '))
      FROM pg_attribute a JOIN pg_type t ON t.oid = a.atttypid WHERE a.attrelid = tbl AND a.attnum = ANY (rowbranch.columns_of_the_key(tbl))
$$;

CREATE FUNCTION rowbranch.refuse_a_key_written_otherwise(tbl regclass, pks jsonb[], caller oid, caller_path text, call text) RETURNS void
LANGUAGE plpgsql STABLE AS $$
DECLARE
    given record;
BEGIN
    SELECT asked.pk, found.as_listed INTO given
      FROM unnest(pks) AS asked(pk) LEFT JOIN rowbranch.rows_as(caller, rowbranch.keys_as_read_sql(tbl, pks), caller_path, true) AS found(pk jsonb, recorded_key jsonb, as_listed jsonb) USING (pk)
     WHERE found.as_listed IS DISTINCT FROM asked.pk ORDER BY asked.pk LIMIT 1;
    IF given.as_listed IS NOT NULL THEN
        RAISE EXCEPTION 'the key % given to rowbranch.%() for table % has to be written as it is listed: %', given.pk, call, tbl, given.as_listed USING ERRCODE = 'RB400';
    ELSIF FOUND THEN
        RAISE EXCEPTION 'the key % given to rowbranch.%() for table % has a value that its column does not take', given.pk, call, tbl USING ERRCODE = 'RB400';
    END IF;
END
$$;

CREATE FUNCTION rowbranch.each_row_asked_about_sql(tbl regclass, pks jsonb[], caller oid, rows_found text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT DISTINCT ON (jsonb_build_object(%1$s)) x.* FROM (%2$s) x WHERE CASE WHEN %3$s THEN jsonb_build_object(%1$s) = ANY (%4$L::jsonb[]) ELSE false END ORDER BY jsonb_build_object(%1$s), %5$s',
                  rowbranch.key_list(tbl, '%1$L, x.%1$I', ', '), rows_found, rowbranch.are_seen_sql(tbl, caller, ARRAY['x.rb_was', 'x.rb_now', 'x.rb_parent']), pks, rowbranch.key_list(tbl, 'x.%I', ', '))
$$;

CREATE FUNCTION rowbranch.rows_not_kept(asked jsonb[], tbl regclass, kept text, caller oid, caller_path text) RETURNS jsonb[]
LANGUAGE sql STABLE AS $$
    SELECT ARRAY(SELECT unnest(asked)
                 EXCEPT
                 SELECT found.pk FROM rowbranch.rows_as(caller, format('SELECT jsonb_build_object(%s) FROM %I x', rowbranch.key_list(tbl, '%1$L, x.%1$I', ', '), kept), caller_path, true) AS found(pk jsonb))
$$;

CREATE FUNCTION rowbranch.way_on_from_mine(giver text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT format('''mine'' decides the columns that clash. Where "%s" changed a row that is in no conflict, ''refused'' leaves that change out of a merge.', giver)
$$;

CREATE FUNCTION rowbranch.branch_held_to_decide(branch text, keep text) RETURNS rowbranch.branch_list
LANGUAGE plpgsql AS $$
BEGIN
    LOCK TABLE rowbranch.merge_rule_list IN ROW SHARE MODE;
    IF keep = 'theirs' THEN
        PERFORM 1 FROM rowbranch.branch_list b WHERE b.name = branch FOR NO KEY UPDATE;
    ELSE
        PERFORM 1 FROM rowbranch.branch_list b WHERE b.name = branch FOR KEY SHARE;
    END IF;
    RETURN rowbranch.branch_under_a_parent(branch);
END
$$;

CREATE FUNCTION rowbranch.decide_every_row_between(taker text, giver text, keep text, caller oid, caller_path text) RETURNS bigint
LANGUAGE plpgsql SET rowbranch.branch = 'main' SET search_path = pg_catalog, pg_temp AS $$
DECLARE
    from_the_source boolean := rowbranch.direction_between(taker, giver) = 'from the source';
    compared rowbranch.branch_list;
    mine text := CASE WHEN from_the_source THEN 'rb_now' ELSE 'rb_parent' END;
    theirs text := CASE WHEN from_the_source THEN 'rb_parent' ELSE 'rb_now' END;
    conflicting record;
    kept text;
    of_the_table bigint;
    tables regclass[] := '{}';
    rows_of text[] := '{}';
    number bigint := 0;
BEGIN
    IF keep IS NULL OR keep NOT IN ('mine', 'theirs', 'refused') THEN
        RAISE EXCEPTION 'every row that is listed is decided as ''mine'', ''theirs'' or ''refused''' USING ERRCODE = 'RB400', HINT = 'rowbranch.resolve() with a table and a key takes one decision back.';
    END IF;
    compared := rowbranch.branch_held_to_decide(CASE WHEN from_the_source THEN taker ELSE giver END, keep);
    PERFORM rowbranch.hold_changed_tables(compared.name, from_the_source AND keep = 'refused', keep = 'theirs');
    PERFORM set_config('rowbranch.branch', taker, true);
    IF keep = 'refused' THEN
        number := rowbranch.refuse_every_change(compared, taker, giver, caller, caller_path, mine, theirs);
    END IF;
    FOR conflicting IN SELECT * FROM rowbranch.rows_in_conflict(compared, taker, giver, caller, caller_path, 'resolve') LOOP
        kept := rowbranch.keep_rows(caller, rowbranch.rows_to_decide_sql(conflicting.relid, format(
            'SELECT y.* FROM (SELECT z.*, %s AS rb_seen FROM %I z OFFSET 0) y WHERE CASE WHEN y.rb_seen THEN NOT %s ELSE false END',
            rowbranch.are_seen_sql(conflicting.relid, caller, ARRAY['z.rb_was', 'z.rb_now', 'z.rb_parent']), conflicting.kept,
            rowbranch.is_decided_sql(taker, giver, conflicting.relid, 'y', theirs)), keep, theirs), caller_path, past_policies => true);
        of_the_table := (SELECT found.number FROM rowbranch.rows_as(caller, format('SELECT count(*) FROM %I', kept), 'pg_catalog, pg_temp', true) AS found(number bigint));
        CONTINUE WHEN of_the_table = 0;
        number := number + of_the_table;
        IF conflicting.is_refused THEN
            PERFORM rowbranch.decide_rows(compared, taker, giver, ARRAY[conflicting.relid], ARRAY[kept], keep, caller, caller_path, mine, theirs, are_refused => true);
            CONTINUE;
        END IF;
        tables := tables || conflicting.relid;
        rows_of := rows_of || kept;
    END LOOP;
    IF cardinality(tables) > 0 THEN
        PERFORM rowbranch.decide_rows(compared, taker, giver, tables, rows_of, keep, caller, caller_path, mine, theirs);
    END IF;
    RETURN number;
END
$$;

CREATE FUNCTION rowbranch.refuse_every_change(compared rowbranch.branch_list, taker text, giver text, caller oid, caller_path text, mine text, theirs text) RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE
    parent rowbranch.branch_list;
    storage rowbranch.enabled;
    kept text;
    of_the_table bigint;
    number bigint := 0;
BEGIN
    SELECT * INTO parent FROM rowbranch.branch_list b WHERE b.name = compared.source;
    FOR storage IN SELECT * FROM rowbranch.enabled_tables() LOOP
        CONTINUE WHEN NOT CASE giver WHEN compared.name THEN rowbranch.has_rows_of(storage.layer, compared.layer)
                                     ELSE rowbranch.is_changed_under(storage, compared, 0, parent.layer || parent.layers_under, parent.pin || parent.pins_under) END;
        CONTINUE WHEN NOT rowbranch.hold(storage.relid, false);
        PERFORM rowbranch.refuse_a_key_compared_by_names(storage.relid, caller);
        PERFORM rowbranch.refuse_a_sum_that_cannot_be_made(storage.relid);
        kept := rowbranch.keep_rows(caller, rowbranch.rows_to_decide_sql(storage.relid, format(
            'SELECT y.* FROM (SELECT z.*, %s AS rb_seen FROM (%s) z OFFSET 0) y WHERE CASE WHEN NOT y.rb_seen THEN false WHEN %s THEN %s <> ''refused'' ELSE true END',
            rowbranch.are_seen_sql(storage.relid, caller, ARRAY['z.rb_was', 'z.rb_now', 'z.rb_parent']),
            rowbranch.changes_of_the_giver_sql(storage.relid, compared, giver, rowbranch.keys_the_giver_changed_sql(storage.relid, compared, giver)),
            rowbranch.is_decided_sql(taker, giver, storage.relid, 'y', theirs), rowbranch.word_of_the_decision_sql(taker, giver, storage.relid, 'y')), 'refused', theirs), caller_path, past_policies => true);
        of_the_table := (SELECT found.number FROM rowbranch.rows_as(caller, format('SELECT count(*) FROM %I', kept), 'pg_catalog, pg_temp', true) AS found(number bigint));
        CONTINUE WHEN of_the_table = 0;
        PERFORM rowbranch.decide_rows(compared, taker, giver, ARRAY[storage.relid], ARRAY[kept], 'refused', caller, caller_path, mine, theirs);
        number := number + of_the_table;
    END LOOP;
    RETURN number;
END
$$;

CREATE FUNCTION rowbranch.rows_to_decide_sql(tbl regclass, rows_in_conflict text, keep text, theirs text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT %s, x.rb_was, x.rb_now, x.rb_parent, x.rb_clash, CASE WHEN x.rb_now IS DISTINCT FROM NULL AND x.rb_parent IS DISTINCT FROM NULL'
                  ' THEN coalesce(x.rb_clash, (SELECT rowbranch.changed_columns(y.one, y.other) FROM (VALUES (x.rb_now, x.rb_parent)) AS y(one, other)))%s END AS rb_takes, row_number() OVER () AS rb_nth FROM (%s) x',
                  rowbranch.key_list(tbl, 'x.%I', ', '), CASE keep WHEN 'refused' THEN ' || ' || rowbranch.columns_the_giver_changed_sql('x', theirs) END, rows_in_conflict)
$$;

CREATE FUNCTION rowbranch.decide_rows(compared rowbranch.branch_list, taker text, giver text, tables regclass[], rows_of text[], keep text, caller oid, caller_path text, mine text, theirs text,
                                      pk jsonb DEFAULT NULL, rows_shown jsonb[] DEFAULT NULL, are_refused boolean DEFAULT false) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    decided regclass;
    kept text;
    met record;
    keys_given jsonb[];
BEGIN
    FOR nth IN 1 .. cardinality(tables) LOOP
        decided := tables[nth];
        kept := rows_of[nth];
        SELECT found.c1 AS deletes, found.c2 AS inserts, found.c3 AS updated, found.c4 AS is_kept_from_the_role, found.c5 AS is_as_shown INTO met
          FROM rowbranch.rows_as(caller, format(
                   'SELECT coalesce(bool_or(rb_one.%1$s IS NULL), false), coalesce(bool_or(rb_one.%2$s IS NULL), false), ARRAY(SELECT DISTINCT u.name FROM %3$I y CROSS JOIN LATERAL unnest(y.rb_takes) AS u(name))'
                   ', bool_or(NOT CASE WHEN rb_one.%1$s IS NULL THEN %4$s WHEN rb_one.%2$s IS NULL THEN %5$s ELSE %6$s END), bool_and(%7$s) FROM %3$I rb_one', theirs, mine, kept,
                   rowbranch.passes_sql(decided, caller, 'deleted', '(rb_one.' || mine || ').%I'), rowbranch.passes_sql(decided, caller, 'inserted', '(rb_one.' || theirs || ').%I'),
                   rowbranch.passes_sql(decided, caller, 'updated', '(rb_one.' || mine || ').%I'),
                   CASE WHEN rows_shown IS NULL THEN 'true'
                        ELSE rowbranch.is_side_shown_sql(decided, 'rb_one.' || mine, rows_shown[1]) || ' AND ' || rowbranch.is_side_shown_sql(decided, 'rb_one.' || theirs, rows_shown[2]) END),
                   caller_path, true) AS found(c1 boolean, c2 boolean, c3 text[], c4 boolean, c5 boolean);
        PERFORM rowbranch.require_the_rights_to_write(decided, caller, met.deletes, met.inserts, met.updated, format('resolve(%L)', giver), taker);
        IF met.is_kept_from_the_role THEN
            PERFORM rowbranch.refuse_rows_kept_from_the_role(decided, format('resolve(%L) decides about', giver));
        END IF;
        IF rows_shown IS NOT NULL AND met.is_as_shown IS NOT TRUE THEN
            IF keep = 'refused' THEN
                RAISE EXCEPTION 'row % of table % is not changed on "%" with the rows given', pk, decided, giver
                    USING ERRCODE = 'RB412', HINT = format('Read the row on "%s" and on "%s" as it is now.', taker, giver);
            END IF;
            RAISE EXCEPTION 'row % of table % is not in conflict between "%" and "%" with the rows given', pk, decided, taker, giver
                USING ERRCODE = 'RB412', HINT = format('rowbranch.conflicts_from(%L) lists the rows in conflict as they are now.', giver) || CASE keep WHEN 'mine' THEN ' ' || rowbranch.way_on_from_mine(giver) ELSE '' END;
        END IF;
        IF keep IN ('mine', 'theirs') AND NOT are_refused AND cardinality(met.updated) > 0 THEN
            PERFORM rowbranch.refuse_rows_that_followed_the_row(decided, compared, kept, CASE keep WHEN 'mine' THEN giver ELSE taker END, keep, met.updated, caller);
        END IF;
        IF keep IN ('mine', 'refused') THEN
            INSERT INTO rowbranch.decisions AS rb_before (taker, giver, tbl, pk, seen, seen_image, columns_decided, was_gone_here, is_refused)
            SELECT decide_rows.taker, decide_rows.giver, decided::oid, given.recorded_key, given.seen, shown.image,
                   (SELECT array_agg(a.attnum) FROM pg_attribute a WHERE a.attrelid = decided AND a.attname = ANY (given.clashing)), given.is_gone_here, keep = 'refused'
              FROM rowbranch.rows_as(caller, format('SELECT rb_one.rb_nth, %s, to_jsonb(rb_one.%I), rb_one.rb_clash, rb_one.%I IS NULL FROM %I rb_one', rowbranch.recorded_key_sql(decided, 'rb_one'), theirs, mine, kept),
                                     caller_path, true) AS given(nth bigint, recorded_key jsonb, seen jsonb, clashing text[], is_gone_here boolean)
              JOIN rowbranch.rows_as(current_user::regrole, format('SELECT rb_one.rb_nth, rowbranch.image_of(rb_one.%I) FROM %I rb_one', theirs, kept), caller_path, true) AS shown(nth bigint, image rowbranch.row_image)
             USING (nth)
                ON CONFLICT ON CONSTRAINT decisions_pkey DO UPDATE SET seen = EXCLUDED.seen, seen_image = EXCLUDED.seen_image, not_seen = EXCLUDED.not_seen, columns_decided = EXCLUDED.columns_decided, was_gone_here = EXCLUDED.was_gone_here, is_refused = rb_before.is_refused OR EXCLUDED.is_refused;
            IF met.inserts THEN
                keys_given := ARRAY(SELECT given.recorded_key FROM rowbranch.rows_as(caller, format('SELECT %s FROM %I rb_one WHERE rb_one.%I IS NULL', rowbranch.recorded_key_sql(decided, 'rb_one'), kept, mine),
                                                                                     'pg_catalog, pg_temp', true) AS given(recorded_key jsonb));
                DELETE FROM rowbranch.decisions d WHERE d.taker = decide_rows.taker AND d.giver = decide_rows.giver AND d.tbl = decided::oid AND d.pk = ANY (keys_given) AND d.is_written_back AND d.was_changed_by_the_giver IS NOT NULL;
            END IF;
        ELSE
            keys_given := ARRAY(SELECT given.recorded_key FROM rowbranch.rows_as(caller, format('SELECT %s FROM %I rb_one', rowbranch.recorded_key_sql(decided, 'rb_one'), kept), caller_path, true) AS given(recorded_key jsonb));
            DELETE FROM rowbranch.decisions d WHERE d.taker = decide_rows.taker AND d.giver = decide_rows.giver AND d.tbl = decided::oid AND d.pk = ANY (keys_given) AND NOT d.is_written_back;
        END IF;
    END LOOP;
    IF keep = 'theirs' AND NOT are_refused THEN
        PERFORM rowbranch.take_rows_of_the_other(compared, taker, giver, tables, rows_of, caller, caller_path, mine, theirs, pk, rows_shown);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.take_rows_of_the_other(compared rowbranch.branch_list, taker text, giver text, tables regclass[], rows_of text[], caller oid, caller_path text, mine text, theirs text,
                                                 pk jsonb, rows_shown jsonb[]) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    along record;
    place integer;
    tbl regclass;
    kept text;
    met record;
    counted text[] := '{}';
    writes text := '';
    due bigint := 0;
    written bigint;
    parent rowbranch.branch_list;
    parents_of record;
    keys oid[] := '{}';
    children_of text[] := '{}';
    taken_of text[] := '{}';
BEGIN
    FOR along IN SELECT * FROM rowbranch.children_that_go_along(compared, taker, giver, tables, rows_of, caller, caller_path, mine, theirs) LOOP
        PERFORM rowbranch.refuse_rows_kept_from_the_role(along.relid, format('resolve(%L) would write or delete', giver))
           FROM rowbranch.rows_as(caller, format('SELECT EXISTS (SELECT 1 FROM %I x WHERE NOT (%s AND CASE WHEN x.rb_takes IS NULL THEN %s ELSE %s END))', along.kept,
                                                 rowbranch.are_seen_sql(along.relid, caller, ARRAY['x.rb_was', 'x.rb_now', 'x.rb_parent']), rowbranch.passes_sql(along.relid, caller, 'deleted', '(x.' || mine || ').%I'),
                                                 rowbranch.passes_sql(along.relid, caller, 'updated', '(x.' || mine || ').%I')), caller_path, true) AS found(is_kept boolean) WHERE found.is_kept;
        place := array_position(tables, along.relid);
        IF place IS NULL THEN
            tables := tables || along.relid;
            rows_of := rows_of || along.kept;
        ELSE
            rows_of[place] := rowbranch.keep_rows(caller, format(
                'SELECT %1$s, (array_agg(x.rb_was))[1] AS rb_was, (array_agg(x.rb_now))[1] AS rb_now, (array_agg(x.rb_parent))[1] AS rb_parent, NULL::text[] AS rb_clash'
                ', CASE WHEN bool_and(x.rb_takes IS NOT NULL) THEN array_agg(DISTINCT u.name) END AS rb_takes, 0::bigint AS rb_nth FROM (TABLE %2$I UNION ALL TABLE %3$I) x LEFT JOIN LATERAL unnest(x.rb_takes) AS u(name) ON true GROUP BY %1$s',
                rowbranch.key_list(along.relid, 'x.%I', ', '), rows_of[place], along.kept), caller_path, past_rights => true);
        END IF;
    END LOOP;
    FOR nth IN 1 .. cardinality(tables) LOOP
        tbl := tables[nth];
        kept := rows_of[nth];
        SELECT found.c1 AS deletes, found.c2 AS inserts, found.c3 AS updated, found.c4 AS due INTO met
          FROM rowbranch.rows_as(caller, format('SELECT coalesce(bool_or(x.%1$s IS NULL), false), coalesce(bool_or(x.%2$s IS NULL), false), ARRAY(SELECT DISTINCT u.name FROM %3$I y CROSS JOIN LATERAL unnest(y.rb_takes) AS u(name)), count(*) FROM %3$I x',
                                                theirs, mine, kept), caller_path, true) AS found(c1 boolean, c2 boolean, c3 text[], c4 bigint);
        PERFORM rowbranch.hold(tbl, true);
        PERFORM rowbranch.refuse_keys_compared_by_names_beside(tbl, caller, taker, met.deletes, met.inserts, met.updated);
        PERFORM 1 FROM rowbranch.rows_as(caller, format('SELECT %L AND rowbranch.refuse_code_without_a_path_of(%s)', met.inserts OR cardinality(met.updated) > 0, tbl::oid), caller_path, true) AS asked(is_computed boolean);
        PERFORM rowbranch.refuse_a_reference_with_a_period(tbl, met.inserts, met.updated);
        IF EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = tbl AND a.attidentity = 'a' AND a.attname = ANY (met.updated)) THEN
            RAISE EXCEPTION 'the two rows of table % differ in a GENERATED ALWAYS identity column, which rowbranch.resolve() does not write yet', tbl USING ERRCODE = '0A000';
        END IF;
        parents_of := rowbranch.parents_before_resolving(tbl, kept, mine, taker, giver, met.deletes, met.updated);
        keys := keys || parents_of.keys;
        children_of := children_of || parents_of.children_of;
        taken_of := taken_of || parents_of.taken_of;
        due := due + met.due;
        writes := writes || format(', c_%s AS MATERIALIZED (%s), ', tbl::oid, rowbranch.changes_of_a_decision_sql(tbl, kept, mine, theirs)) || rowbranch.merge_sql(tbl, tbl::oid, met.deletes, met.inserts, met.updated);
        counted := counted || format('(SELECT count(*) FROM d_%1$s) + (SELECT count(*) FROM u_%1$s) + (SELECT count(*) FROM v_%1$s) + (SELECT count(*) FROM i_%1$s)', tbl::oid);
    END LOOP;
    PERFORM rowbranch.refuse_to_change_rows_refused(c, format('SELECT (a.%I).* FROM (%s) a WHERE a.%1$I IS DISTINCT FROM NULL', mine,
                                                              rowbranch.changes_of_the_giver_sql(c.conrelid, compared, giver, rowbranch.keys_decided_sql(c.conrelid, taker, giver, false, are_refused => true))),
                                                    format('SELECT (x.%I).* FROM %I x WHERE x.rb_takes IS NOT NULL AND %s', mine, rows_of[array_position(tables, c.confrelid)],
                                                           rowbranch.differs_in_columns_sql(c.confrelid, c.confkey, '(x.' || mine || ').%I', '(x.' || theirs || ').%I')), taker, caller, caller_path)
       FROM rowbranch.keys_that_change_rows_with_an_update(ARRAY(SELECT e.relid FROM rowbranch.enabled e WHERE rowbranch.has_refused_rows(e.relid, taker, giver)), tables) c;
    PERFORM rowbranch.give_from(giver, false);
    SELECT wrote.number INTO written FROM rowbranch.rows_as(caller, format('WITH asked AS (SELECT 0 AS clashing)%s SELECT %s', writes, array_to_string(counted, ' + ')), caller_path, false) AS wrote(number bigint);
    IF written <> due THEN
        PERFORM set_config('rowbranch.branch', 'main', true);
        IF rows_shown IS NOT NULL AND NOT rowbranch.is_row_of_now(tables[1], taker, pk, rows_shown[1], caller, caller_path) THEN
            RAISE EXCEPTION 'row % of table % is not in conflict between "%" and "%" with the rows given', pk, tables[1], taker, giver
                USING ERRCODE = 'RB412', HINT = format('rowbranch.conflicts_from(%L) lists the rows in conflict as they are now.', giver);
        END IF;
        RAISE EXCEPTION 'rowbranch.resolve() could not write % of % rows of %: another transaction changed them, or a rule or a policy of the table kept them out', due - written, due,
            (SELECT string_agg(decided::text, ', ' ORDER BY nth) FROM unnest(tables) WITH ORDINALITY AS u(decided, nth)) USING ERRCODE = '09000';
    END IF;
    PERFORM set_config('rowbranch.branch', 'main', true);
    IF taker <> 'main' THEN
        SELECT * INTO parent FROM rowbranch.branch_list b WHERE b.name = taker;
        PERFORM rowbranch.refuse_values_inherited_too(e, parent.pin, parent.layer, parent.layers_under, parent.pins_under, caller, caller_path, NULL)
           FROM rowbranch.enabled e WHERE rowbranch.is_to_be_asked_about(e.relid);
    END IF;
    PERFORM set_config('rowbranch.branch', taker, true);
    PERFORM rowbranch.refuse_keys_broken_by_the_writes(taker, giver, caller, 'decide the row again');
    PERFORM set_config('rowbranch.branch', 'main', true);
    PERFORM rowbranch.refuse_children_of_another_parent(
                c, children_of[nth], rowbranch.rows_of_sql(c.conrelid, taker), rowbranch.rows_of_sql(c.confrelid, giver), taker, caller,
                way_on => format('Where a row of "%s" that references it is in conflict, decide that row first. Otherwise delete it, or let it reference another row, in a session on "%s", and decide this row again.',
                                 (SELECT t.relname FROM pg_class t WHERE t.oid = c.conrelid), taker)),
            rowbranch.refuse_children_that_lost_their_reference(c, taken_of[nth], rowbranch.rows_of_sql(c.conrelid, taker), taker, giver, caller)
       FROM generate_subscripts(keys, 1) AS nth JOIN pg_constraint c ON c.oid = keys[nth];
    FOR nth IN 1 .. cardinality(tables) LOOP
        PERFORM rowbranch.refuse_the_row_for_another_parent(tables[nth], compared, rows_of[nth], theirs, taker, giver, caller);
        PERFORM rowbranch.remember_rows_taken(tables[nth], rows_of[nth], mine, theirs, taker, giver, caller);
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.is_row_of_now(tbl regclass, reader text, pk jsonb, shown jsonb, caller oid, caller_path text) RETURNS boolean
LANGUAGE sql VOLATILE AS $$
    SELECT found.is_shown
      FROM rowbranch.rows_as(caller, format('SELECT coalesce(bool_and(%s), %L::jsonb IS NULL) FROM (SELECT ROW(%s)::%s AS rb_here FROM (%s) x WHERE jsonb_build_object(%s) = %L::jsonb) rb_one',
                                            rowbranch.is_side_shown_sql(tbl, 'rb_one.rb_here', shown), shown, rowbranch.column_list(tbl, 'x.%I', 'carried'), tbl, rowbranch.rows_of_sql(tbl, reader),
                                            rowbranch.key_list(tbl, '%1$L, x.%1$I', ', '), pk), caller_path, true) AS found(is_shown boolean)
$$;

CREATE FUNCTION rowbranch.changes_of_a_decision_sql(tbl regclass, kept text, mine text, theirs text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT %1$s, x.%2$I IS NOT DISTINCT FROM NULL AS rb_gone, x.%3$I IS NOT DISTINCT FROM NULL AS rb_new, CASE WHEN x.%2$I IS DISTINCT FROM NULL THEN ROW(%4$s)::%5$s END AS rb_now'
                  ', x.%3$I AS rb_was, x.%3$I AS rb_parent, true AS rb_parent_is_base, false AS rb_only_branch, ''written'' AS rb_answer FROM %6$I x', rowbranch.key_list(tbl, 'x.%I', ', '), theirs, mine,
                  rowbranch.column_list(tbl, format('CASE WHEN x.rb_takes IS NULL OR %%1$L = ANY (x.rb_takes) THEN (x.%I).%%1$I ELSE (x.%I).%%1$I END', theirs, mine), 'carried', NULL,
                                        format('CASE WHEN x.rb_takes IS NULL OR %%1$L = ANY (x.rb_takes) THEN coalesce((x.rb_was).%%1$I, (x.%I).%%1$I) ELSE (x.%I).%%1$I END', theirs, mine)), tbl, kept)
$$;

CREATE FUNCTION rowbranch.remember_rows_taken(tbl regclass, kept text, mine text, theirs text, taker text, giver text, caller oid) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    takes_rows_along boolean := EXISTS (SELECT 1 FROM rowbranch.keys_that_take_rows_along() c WHERE c.confrelid = tbl);
    references_of smallint[] := ARRAY(SELECT a.attnum FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped
                                                                           AND EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype = 'f' AND c.conrelid = tbl AND a.attnum = ANY (rowbranch.columns_of_the_reference(c))));
BEGIN
    IF NOT takes_rows_along AND references_of = '{}' THEN
        RETURN;
    END IF;
    INSERT INTO rowbranch.decisions (taker, giver, tbl, pk, is_written_back, was_changed_by_the_giver, columns_taken)
    SELECT remember_rows_taken.taker, remember_rows_taken.giver, remember_rows_taken.tbl::oid, written.recorded_key, true, written.was_changed_by_the_giver, nullif(written.columns_taken, '{}')
      FROM rowbranch.rows_as(caller, format('SELECT %s, CASE WHEN x.%I IS NULL THEN NOT %s END, x.rb_takes, x.%I IS NULL FROM %I x', rowbranch.recorded_key_sql(remember_rows_taken.tbl, 'x'), mine,
                                            rowbranch.is_set_back_sql(remember_rows_taken.tbl, '(x.' || theirs || ').%I', '(x.rb_was).%I'), theirs, kept), 'pg_catalog, pg_temp', true)
           AS given(recorded_key jsonb, was_changed_by_the_giver boolean, takes text[], is_deleted boolean)
     CROSS JOIN LATERAL (SELECT given.recorded_key, CASE WHEN takes_rows_along THEN given.was_changed_by_the_giver END,
                                ARRAY(SELECT a.attnum FROM pg_attribute a
                                       WHERE a.attrelid = remember_rows_taken.tbl AND a.attnum = ANY (references_of) AND NOT given.is_deleted AND (given.takes IS NULL OR a.attname = ANY (given.takes))))
           AS written(recorded_key, was_changed_by_the_giver, columns_taken)
     WHERE written.was_changed_by_the_giver IS NOT NULL OR cardinality(written.columns_taken) > 0 OR given.is_deleted AND takes_rows_along
        ON CONFLICT ON CONSTRAINT decisions_pkey DO UPDATE SET was_changed_by_the_giver = coalesce(EXCLUDED.was_changed_by_the_giver, decisions.was_changed_by_the_giver),
                                                               columns_taken = nullif(decisions.columns_taken || EXCLUDED.columns_taken, '{}');
END
$$;

CREATE FUNCTION rowbranch.children_that_go_along(compared rowbranch.branch_list, taker text, giver text, tables regclass[], rows_of text[], caller oid, caller_path text, mine text, theirs text) RETURNS TABLE (relid regclass, kept text)
LANGUAGE plpgsql AS $$
DECLARE
    gone_from regclass[] := '{}';
    rows_gone text[] := '{}';
    held pg_constraint;
    children text;
    found text;
    nth integer := 1;
BEGIN
    PERFORM set_config('rowbranch.branch', 'main', true);
    FOR decided IN 1 .. cardinality(tables) LOOP
        CONTINUE WHEN NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.contype = 'f' AND tables[decided] IN (c.conrelid, c.confrelid));
        found := rowbranch.keep_rows(caller, format('SELECT x.* FROM %I x WHERE x.%I IS NOT DISTINCT FROM NULL', rows_of[decided], theirs), 'pg_catalog, pg_temp', past_rights => true);
        IF rowbranch.has_kept_rows(caller, found) THEN
            gone_from := gone_from || tables[decided];
            rows_gone := rows_gone || found;
        END IF;
    END LOOP;
    WHILE nth <= cardinality(rows_gone) LOOP
        FOR held IN SELECT c.* FROM pg_constraint c JOIN rowbranch.enabled e ON e.relid = c.conrelid WHERE c.contype = 'f' AND c.conenforced AND c.confrelid = gone_from[nth] ORDER BY c.oid LOOP
            PERFORM rowbranch.hold(held.conrelid, true);
            PERFORM rowbranch.refuse_a_key_compared_by_names(held.conrelid, caller);
            children := rowbranch.keep_rows(caller, rowbranch.children_of_rows_gone_sql(held, compared, taker, giver, mine, theirs, rows_gone[nth],
                                                        ARRAY(SELECT g.found FROM unnest(gone_from, rows_gone) AS g(tbl, found) WHERE g.tbl = held.conrelid),
                                                        rows_of[array_position(tables, held.conrelid::regclass)], rows_of[array_position(tables, held.confrelid::regclass)]),
                                            rowbranch.path_where_keys_are_compared(ARRAY[held.conrelid, held.confrelid], caller, caller_path), past_rights => true);
            CONTINUE WHEN NOT rowbranch.has_kept_rows(caller, children);
            PERFORM rowbranch.refuse_children_of_rows_gone(held, children, mine, taker, giver, caller, caller_path);
            relid := held.conrelid;
            kept := rowbranch.keep_rows(caller, format('SELECT %s, x.rb_was, x.rb_now, x.rb_parent, NULL::text[] AS rb_clash, x.rb_takes, 0::bigint AS rb_nth FROM %I x WHERE x.rb_answer <> ''left''',
                                                       rowbranch.key_list(relid, 'x.%I', ', '), children), 'pg_catalog, pg_temp', past_rights => true);
            RETURN NEXT;
            found := rowbranch.keep_rows(caller, format('SELECT x.* FROM %I x WHERE x.rb_takes IS NULL', kept), 'pg_catalog, pg_temp', past_rights => true);
            IF rowbranch.has_kept_rows(caller, found) THEN
                gone_from := gone_from || relid;
                rows_gone := rows_gone || found;
            END IF;
        END LOOP;
        nth := nth + 1;
    END LOOP;
    PERFORM set_config('rowbranch.branch', taker, true);
END
$$;

CREATE FUNCTION rowbranch.children_of_rows_gone_sql(held pg_constraint, compared rowbranch.branch_list, taker text, giver text, mine text, theirs text, rows_gone text, gone_before text[],
                                                    children_decided text, parents_decided text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT y.*, CASE WHEN y.%2$I IS NOT DISTINCT FROM NULL THEN CASE WHEN y.rb_was IS DISTINCT FROM NULL AND %3$s AND NOT %4$s THEN ''gone'' ELSE ''left'' END'
                  ' WHEN cardinality(y.rb_takes) > 0 AND NOT %4$s AND NOT (%5$s) THEN CASE WHEN %8$s THEN ''given'' ELSE ''without a parent'' END ELSE ''left'' END AS rb_answer'
                  ' FROM (SELECT x.*, CASE WHEN x.%2$I IS DISTINCT FROM NULL THEN array_remove(ARRAY[%6$s], NULL) END AS rb_takes FROM (%7$s OFFSET 0) x OFFSET 0) y',
                  mine, theirs, rowbranch.is_set_back_sql(held.conrelid, '(y.' || mine || ').%I', '(y.rb_was).%I'),
                  rowbranch.is_decided_sql(taker, giver, held.conrelid, 'y', theirs, clashing => NULL),
                  rowbranch.each_column_sql(held.conrelid, 'NOT rowbranch.same_values(ROW(%1$s), ROW(%2$s)) AND NOT rowbranch.same_values(ROW(%1$s), ROW(%3$s)) AND NOT %4$s = ANY (y.rb_decided)', ' OR ',
                                            '(y.' || mine || ').%I', '(y.rb_was).%I', '(y.' || theirs || ').%I', of_the_reference.names),
                  rowbranch.each_column_sql(held.conrelid, 'CASE WHEN (x.rb_was IS DISTINCT FROM NULL AND rowbranch.same_values(ROW(%1$s), ROW(%2$s)) OR %4$s = ANY (x.rb_decided)) AND NOT rowbranch.same_values(ROW(%1$s), ROW(%3$s)) THEN %4$s::text END', ', ',
                                            '(x.' || mine || ').%I', '(x.rb_was).%I', '(x.' || theirs || ').%I', of_the_reference.names),
                  children.with_their_sides,
                  format('EXISTS (SELECT 1 FROM (SELECT (y.%I).*) fk WHERE %s OR EXISTS (SELECT 1 FROM (%s) pk WHERE %s)%s)', theirs,
                         (SELECT string_agg(format('fk.%I IS NOT DISTINCT FROM NULL', a.attname), ' OR ') FROM pg_attribute a WHERE a.attrelid = held.conrelid AND a.attnum = ANY (held.conkey)),
                         rowbranch.rows_of_sql(held.confrelid, taker), rowbranch.same_key_values_sql(held, 'fk', 'pk'),
                         CASE WHEN parents_decided IS NOT NULL
                              THEN format(' OR EXISTS (SELECT 1 FROM (SELECT (n.%1$I).* FROM %2$I n WHERE n.%1$I IS DISTINCT FROM NULL) pk WHERE %3$s)', theirs, parents_decided, rowbranch.same_key_values_sql(held, 'fk', 'pk')) END))
      FROM (SELECT ARRAY(SELECT a.attname::text FROM pg_attribute a WHERE a.attrelid = held.conrelid AND a.attnum = ANY (rowbranch.columns_of_the_reference(held)) AND a.attgenerated = '')) AS of_the_reference(names)
     CROSS JOIN LATERAL (SELECT format(
               'SELECT %1$s, CASE WHEN was.rb_there THEN ROW(%2$s)::%5$s END AS rb_was, ROW(%3$s)::%5$s AS %6$I, CASE WHEN other.rb_there THEN ROW(%4$s)::%5$s END AS %7$I, %8$s AS rb_decided FROM (%9$s) fk'
               ' LEFT JOIN LATERAL (SELECT r.*, true AS rb_there FROM (%10$s) r WHERE %12$s OFFSET 0) was ON true LEFT JOIN LATERAL (SELECT r.*, true AS rb_there FROM (%11$s) r WHERE %12$s OFFSET 0) other ON true'
               ' WHERE EXISTS (SELECT 1 FROM (SELECT (n.%6$I).* FROM %13$I n) pk WHERE %14$s)%15$s%16$s',
               rowbranch.key_list(held.conrelid, 'fk.%I', ', '), rowbranch.column_list(held.conrelid, 'was.%I', 'carried'), rowbranch.column_list(held.conrelid, 'fk.%I', 'carried'), rowbranch.column_list(held.conrelid, 'other.%I', 'carried'),
               held.conrelid::regclass, mine, theirs,
               CASE WHEN children_decided IS NULL THEN '''{}''::text[]'
                    ELSE format('coalesce((SELECT o.rb_takes FROM %I o WHERE %s LIMIT 1), ''{}'')', children_decided, rowbranch.key_list(held.conrelid, 'rowbranch.same_key(o.%1$I, fk.%1$I)', ' AND ')) END,
               rowbranch.rows_of_sql(held.conrelid, taker), rowbranch.common_point_sql(held.conrelid, compared), rowbranch.rows_of_sql(held.conrelid, giver), rowbranch.key_list(held.conrelid, 'rowbranch.same_key(r.%1$I, fk.%1$I)', ' AND '),
               rows_gone, rowbranch.same_key_values_sql(held, 'fk', 'pk'),
               (SELECT string_agg(format(' AND NOT EXISTS (SELECT 1 FROM %I g WHERE %s)', before, rowbranch.key_list(held.conrelid, 'rowbranch.same_key(g.%1$I, fk.%1$I)', ' AND ')), '') FROM unnest(gone_before) AS before),
               CASE WHEN parents_decided IS NOT NULL
                    THEN format(' AND NOT (EXISTS (SELECT 1 FROM (SELECT (n.%1$I).* FROM %2$I n WHERE n.%1$I IS DISTINCT FROM NULL AND (n.rb_takes IS NULL OR n.rb_takes && %3$L)) pk WHERE %4$s) AND %5$s)', theirs, parents_decided,
                                ARRAY(SELECT a.attname::text FROM pg_attribute a WHERE a.attrelid = held.confrelid AND a.attnum = ANY (held.confkey)), rowbranch.same_key_values_sql(held, 'fk', 'pk'),
                                'other.rb_there AND NOT ' || rowbranch.differs_in_columns_sql(held.conrelid, held.conkey, 'other.%I', 'fk.%I')) END)) AS children(with_their_sides)
$$;

CREATE FUNCTION rowbranch.refuse_children_of_rows_gone(held pg_constraint, children text, mine text, taker text, giver text, caller oid, caller_path text) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    child name := (SELECT c.relname FROM pg_class c WHERE c.oid = held.conrelid);
    parent name := (SELECT c.relname FROM pg_class c WHERE c.oid = held.confrelid);
    child_schema name := (SELECT n.nspname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE c.oid = held.conrelid);
    refused record;
BEGIN
    IF current_setting('session_replication_role') = 'replica' OR held.condeferrable AND held.confdeltype = 'a' THEN
        RETURN;
    END IF;
    SELECT found.why, coalesce(': ' || found.keys || CASE WHEN found.are_all_told THEN '' ELSE ', and more' END, '') AS told,
           CASE WHEN found.are_all_shown THEN '' ELSE format(' There are rows of "%s" among them that the role may not read.', child) END AS not_shown INTO refused
      FROM rowbranch.rows_as(caller, format(
               'SELECT x.rb_answer, string_agg(CASE WHEN x.rb_is_told THEN jsonb_build_object(%s)::text END, '', '' ORDER BY x.rb_place), bool_and(x.rb_is_told) FILTER (WHERE x.rb_is_shown), bool_and(x.rb_is_shown)'
               ' FROM (SELECT s.*, s.rb_is_shown AND row_number() OVER (PARTITION BY s.rb_answer, s.rb_is_shown ORDER BY s.rb_place) <= 10 AS rb_is_told'
               ' FROM (SELECT y.*, %s AS rb_is_shown, row_number() OVER (ORDER BY %s) AS rb_place'
               ' FROM %I y WHERE y.rb_answer IN (''left'', ''without a parent'')) s) x GROUP BY x.rb_answer ORDER BY x.rb_answer LIMIT 1',
               rowbranch.key_list(held.conrelid, '%1$L, x.%1$I', ', '),
               CASE WHEN (SELECT bool_and(has_column_privilege(caller, held.conrelid, k.attnum, 'SELECT')) FROM unnest(rowbranch.columns_of_the_key(held.conrelid)) AS k(attnum))
                    THEN rowbranch.are_seen_sql(held.conrelid, caller, ARRAY['y.' || mine]) ELSE 'false' END,
               rowbranch.key_list(held.conrelid, 'y.%I', ', '), children),
               caller_path, true) AS found(why text, keys text, are_all_told boolean, are_all_shown boolean);
    IF refused.why = 'left' THEN
        RAISE EXCEPTION 'update or delete on table "%" violates foreign key constraint "%" on table "%"', parent, held.conname, child
            USING ERRCODE = '23503', SCHEMA = child_schema, TABLE = child, CONSTRAINT = held.conname,
                  DETAIL = format('"%s" deleted a row of "%s" that rows of "%s" on "%s" reference%s.%s', giver, parent, child, taker, refused.told, refused.not_shown),
                  HINT = format('In a session on "%s", delete them or let them reference another row, and decide this row again. One that is in conflict itself can be decided first, and ''undecided'' takes a ''mine'' or ''refused'' about one back. With ''mine'' the row of "%s" stays.',
                                taker, parent);
    ELSIF refused.why = 'without a parent' THEN
        RAISE EXCEPTION 'insert or update on table "%" violates foreign key constraint "%"', child, held.conname
            USING ERRCODE = '23503', SCHEMA = child_schema, TABLE = child, CONSTRAINT = held.conname,
                  DETAIL = format('Rows of "%s" reference rows of "%s" on "%s" that "%s" does not have%s.%s', child, parent, giver, taker, refused.told, refused.not_shown),
                  HINT = format('In a session on "%s", insert those rows of "%s" as "%s" has them, or let the rows of "%s" reference another row, and decide this row again. With ''mine'' the row of "%2$s" that was deleted stays.', taker, parent, giver, child);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.rows_taken(tbl regclass, compared rowbranch.branch_list, taker text, giver text, pks jsonb[], caller oid, caller_path text, rows_shown jsonb[])
RETURNS TABLE (key_given jsonb, recorded_key jsonb, is_kept_from_the_role boolean)
LANGUAGE sql STABLE AS $$
    SELECT found.*
      FROM (SELECT CASE taker WHEN compared.name THEN 'rb_now' ELSE 'rb_parent' END, CASE taker WHEN compared.name THEN 'rb_parent' ELSE 'rb_now' END) AS side(kept, given), rowbranch.rows_as(caller, format(
        'SELECT DISTINCT ON (jsonb_build_object(%1$s)) jsonb_build_object(%1$s), %s, NOT CASE WHEN y.%I IS NOT DISTINCT FROM NULL THEN %s ELSE %s END FROM (SELECT %s, x.rb_was, x.rb_now, x.rb_parent, CASE WHEN x.rb_now IS NOT DISTINCT FROM NULL OR x.rb_parent IS NOT DISTINCT FROM NULL'
        ' THEN x.rb_now IS NOT DISTINCT FROM NULL AND x.rb_parent IS NOT DISTINCT FROM NULL ELSE %s END AS rb_taken FROM (%s) x'
        ' UNION ALL SELECT %s, x.rb_was, x.rb_now, x.rb_parent, %s FROM (%s) x) y WHERE CASE WHEN %s THEN y.rb_taken%s%s ELSE false END',
        rowbranch.key_list(tbl, '%1$L, y.%1$I', ', '), rowbranch.recorded_key_sql(tbl, 'y'), side.kept, rowbranch.passes_sql(tbl, caller, 'deleted', '(y.rb_was).%I'), rowbranch.passes_sql(tbl, caller, 'updated', '(y.' || side.kept || ').%I'),
        rowbranch.key_list(tbl, 'x.%I', ', '),
        rowbranch.each_column_sql(tbl, 'rowbranch.same_values(ROW(%1$s), ROW(%3$s)) AND NOT rowbranch.same_values(ROW(%1$s), ROW(%2$s)) AND NOT %5$s', ' OR ', '(x.rb_parent).%I', '(x.rb_was).%I', '(x.rb_now).%I', rowbranch.columns_by_rule(tbl, false)),
        rowbranch.changes_sql(tbl, compared, true), rowbranch.key_list(tbl, 'x.%I', ', '), rowbranch.has_values_of_sql(tbl, 'x.rb_now', 'x.rb_parent'),
        rowbranch.changes_of_a_side_sql(tbl, compared, compared.source, NULL, NULL, rowbranch.keys_decided_sql(tbl, taker, giver, true)),
        rowbranch.are_seen_sql(tbl, caller, ARRAY['y.rb_was', 'y.rb_now', 'y.rb_parent']), rowbranch.is_one_of_the_rows_sql(tbl, 'y', pks),
        CASE WHEN rows_shown IS NOT NULL
             THEN rowbranch.is_taken_as_shown_sql(tbl, 'y.' || side.kept, 'y.' || side.given, rows_shown)
        END), caller_path, true, past_policies => true) AS found(key_given jsonb, recorded_key jsonb, is_kept_from_the_role boolean)
$$;

CREATE FUNCTION rowbranch.is_taken_as_shown_sql(tbl regclass, mine text, theirs text, rows_shown jsonb[]) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format(' AND %1$s AND CASE WHEN %2$s IS NOT DISTINCT FROM NULL THEN true ELSE coalesce(rowbranch.is_row_shown(%2$s, %3$L::jsonb, %4$L::text[] || array_remove(ARRAY[%5$s], NULL)), false) END',
                  rowbranch.is_side_shown_sql(tbl, theirs, rows_shown[2]), mine, coalesce(rows_shown[1], rows_shown[2]), rowbranch.columns_by_rule(tbl, true),
                  rowbranch.each_column_sql(tbl, 'CASE WHEN rowbranch.same_values(ROW(%1$s), ROW(%3$s)) THEN %4$s END', ', ', '(' || mine || ').%I', '(y.rb_was).%I', '(' || theirs || ').%I'))
$$;

CREATE FUNCTION rowbranch.refuse_the_row_for_another_parent(tbl regclass, compared rowbranch.branch_list, kept text, theirs text, taker text, giver text, caller oid) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    held pg_constraint;
    row_of_the_giver text;
    parent_beside_a_new_holder text;
BEGIN
    IF current_setting('session_replication_role') = 'replica' THEN
        RETURN;
    END IF;
    FOR held IN SELECT c.* FROM rowbranch.keys_a_parent_can_hand_over(ARRAY[tbl], ARRAY(SELECT e.relid FROM rowbranch.enabled e)) c LOOP
        row_of_the_giver := format('SELECT (x.%1$I).* FROM %2$I x WHERE x.%1$I IS DISTINCT FROM NULL AND (x.rb_takes IS NULL OR x.rb_takes && %3$L)', theirs, kept,
                                   ARRAY(SELECT a.attname::text FROM pg_attribute a WHERE a.attrelid = tbl AND a.attnum = ANY (rowbranch.columns_of_the_reference(held))));
        PERFORM rowbranch.hold(held.confrelid, false);
        parent_beside_a_new_holder := format(
            'SELECT p.* FROM (%s) fk CROSS JOIN LATERAL (SELECT * FROM (%s) pk WHERE %s) p'
            ' WHERE NOT EXISTS (SELECT 1 FROM (SELECT * FROM (%s) pk WHERE %s) h WHERE CASE WHEN EXISTS (SELECT 1 FROM (%s) o WHERE %s AND NOT %s OFFSET 0) THEN true ELSE %s END)',
            row_of_the_giver, rowbranch.rows_of_sql(held.confrelid, giver), rowbranch.same_key_values_sql(held, 'fk', 'pk'),
            rowbranch.rows_of_sql(held.confrelid, taker), rowbranch.same_key_values_sql(held, 'fk', 'pk'), rowbranch.common_point_sql(held.confrelid, compared),
            rowbranch.key_list(held.confrelid, 'rowbranch.same_key(o.%1$I, h.%1$I)', ' AND '), rowbranch.differs_in_columns_sql(held.confrelid, held.confkey, 'o.%I', 'h.%I'),
            CASE WHEN held.condeferrable
                 THEN format('EXISTS (SELECT 1 FROM (%s) x WHERE NOT x.rb_parent_is_base AND NOT x.rb_parent_is_branch AND cardinality(x.rb_clash) IS DISTINCT FROM 0 AND %s OFFSET 0)',
                             rowbranch.changes_sql(held.confrelid, compared, true), rowbranch.key_list(held.confrelid, 'rowbranch.same_key(x.%1$I, h.%1$I)', ' AND '))
                 ELSE 'false' END);
        PERFORM rowbranch.refuse_children_of_another_parent(
            held, rowbranch.keep_parents(held, rowbranch.children_and_parents_sql(held, row_of_the_giver, parent_beside_a_new_holder)),
            rowbranch.rows_of_sql(tbl, taker), rowbranch.rows_of_sql(held.confrelid, taker), giver, caller,
            way_on => format('If the row of "%s" that has the key on "%s" is in conflict, decide it first. Otherwise decide this row with ''mine'', or let it reference another row in a session on "%s".',
                             (SELECT c.relname FROM pg_class c WHERE c.oid = held.confrelid), taker, giver));
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.refuse_a_reference_with_a_period(tbl regclass, inserts boolean, updated text[]) RETURNS void
LANGUAGE plpgsql STABLE AS $$
DECLARE
    held name := (SELECT c.conname FROM pg_constraint c JOIN rowbranch.enabled e ON e.relid = c.confrelid
                   WHERE c.contype = 'f' AND c.conenforced AND c.conperiod AND c.conrelid = tbl AND (inserts OR rowbranch.is_made_of_one_of(tbl, c.conkey, updated)) ORDER BY c.oid LIMIT 1);
BEGIN
    IF held IS NOT NULL THEN
        RAISE EXCEPTION 'rowbranch.resolve() does not take a row of table "%" from the other side yet: its foreign key "%" has a PERIOD, and the row could belong to another row here than there',
            (SELECT c.relname FROM pg_class c WHERE c.oid = tbl), held
            USING ERRCODE = '0A000', HINT = 'Decide it with ''mine'', and write the row by hand afterwards.';
    END IF;
END
$$;

CREATE FUNCTION rowbranch.parents_before_resolving(tbl regclass, kept text, mine text, taker text, giver text, deletes boolean, updated text[], OUT keys oid[], OUT children_of text[], OUT taken_of text[]) RETURNS record
LANGUAGE plpgsql AS $$
DECLARE
    held pg_constraint;
BEGIN
    IF current_setting('session_replication_role') = 'replica' THEN
        RETURN;
    END IF;
    PERFORM set_config('rowbranch.branch', 'main', true);
    FOR held IN SELECT c.* FROM rowbranch.keys_a_parent_can_hand_over(ARRAY(SELECT e.relid FROM rowbranch.enabled e), ARRAY[tbl]) c
                 WHERE deletes OR rowbranch.is_made_of_one_of(tbl, c.confkey, updated) LOOP
        PERFORM rowbranch.hold(held.conrelid, false);
        keys := keys || held.oid;
        children_of := children_of || rowbranch.keep_parents(held, rowbranch.children_and_parents_sql(
            held, rowbranch.rows_of_sql(held.conrelid, taker), format('SELECT (x.%I).* FROM %I x', mine, kept), rowbranch.rows_of_sql(held.conrelid, giver)));
        taken_of := taken_of || CASE WHEN rowbranch.has_references_taken(held.conrelid, taker, giver) THEN
            rowbranch.keep_parents(held, rowbranch.children_and_parents_sql(
                held, format('SELECT g.* FROM (%s) g WHERE EXISTS (SELECT 1 FROM (%s) r WHERE %s AND NOT %s OFFSET 0)',
                             rowbranch.rows_whose_reference_was_taken_sql(held, taker, giver, rowbranch.rows_of_sql(held.conrelid, giver)), rowbranch.rows_of_sql(held.conrelid, taker),
                             rowbranch.key_list(held.conrelid, 'rowbranch.same_key(r.%1$I, g.%1$I)', ' AND '), rowbranch.differs_in_columns_sql(held.conrelid, held.conkey, 'r.%I', 'g.%I')),
                rowbranch.parent_of_a_child_sql(held, rowbranch.rows_of_sql(held.confrelid, giver)))) END;
    END LOOP;
    PERFORM set_config('rowbranch.branch', taker, true);
END
$$;

CREATE FUNCTION rowbranch.refuse_children_that_lost_their_reference(held pg_constraint, children_and_parents text, children text, taker text, giver text, caller oid) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    child name := (SELECT c.relname FROM pg_class c WHERE c.oid = held.conrelid);
    parent name := (SELECT c.relname FROM pg_class c WHERE c.oid = held.confrelid);
BEGIN
    IF children_and_parents IS NULL THEN
        RETURN;
    END IF;
    PERFORM 1 FROM rowbranch.rows_as((SELECT c.relowner FROM pg_class c WHERE c.oid = held.conrelid), format(
        'SELECT true FROM (%s) x CROSS JOIN LATERAL (SELECT * FROM (%s) r WHERE %s AND %s OFFSET 0) fk LIMIT 1', children_and_parents, children,
        rowbranch.key_list(held.conrelid, 'rowbranch.same_key(r.%1$I, (x.rb_child).%1$I)', ' AND '), rowbranch.differs_in_columns_sql(held.conrelid, held.conkey, 'r.%I', '(x.rb_child).%I')),
        'pg_catalog, pg_temp', true, past_rights => true) AS lost(is_any boolean);
    IF FOUND THEN
        RAISE EXCEPTION 'update or delete on table "%" violates foreign key constraint "%" on table "%"', parent, held.conname, child
            USING ERRCODE = '23503', SCHEMA = (SELECT c.relnamespace::regnamespace::text FROM pg_class c WHERE c.oid = held.conrelid), TABLE = child, CONSTRAINT = held.conname,
                  DETAIL = format('The action of the key would change the reference of a row of "%s" that was taken from "%s", where another row of "%s" has that key.', child, giver, parent),
                  HINT = format('In a session on "%s", delete that row of "%s" or let it reference another row, decide this row again, and then the row of "%2$s" where it is in conflict again.', taker, child);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.refuse_rows_that_followed_the_row(tbl regclass, compared rowbranch.branch_list, kept text, changed_by text, keep text, given_back text[], caller oid) RETURNS void
LANGUAGE plpgsql STABLE AS $$
DECLARE
    here text := CASE changed_by WHEN compared.name THEN 'rb_now' ELSE 'rb_parent' END;
    there text := CASE changed_by WHEN compared.name THEN 'rb_parent' ELSE 'rb_now' END;
    held pg_constraint;
BEGIN
    FOR held IN SELECT c.* FROM pg_constraint c JOIN rowbranch.enabled e ON e.relid = c.conrelid
                 WHERE c.contype = 'f' AND c.conenforced AND c.confrelid = tbl AND c.confupdtype IN ('c', 'n', 'd') AND rowbranch.is_made_of_one_of(tbl, c.confkey, given_back) ORDER BY c.oid LOOP
        PERFORM 1 FROM rowbranch.rows_as(caller, format(
            'SELECT EXISTS (SELECT 1 FROM (%1$s) x CROSS JOIN LATERAL (SELECT (x.rb_was).*) fk WHERE x.%2$s IS DISTINCT FROM NULL AND x.%3$s IS DISTINCT FROM NULL AND %4$s AND NOT %5$s'
            ' AND EXISTS (SELECT 1 FROM (SELECT (n.rb_was).* FROM %6$I n WHERE n.rb_takes IS NOT NULL AND %7$s AND NOT %8$s) pk WHERE %9$s))',
            rowbranch.changes_of_a_side_sql(held.conrelid, compared, changed_by, NULL, NULL), here, there,
            rowbranch.differs_in_columns_sql(held.conrelid, held.conkey, '(x.' || here || ').%I', '(x.rb_was).%I'),
            rowbranch.differs_in_columns_sql(held.conrelid, held.conkey, '(x.' || there || ').%I', '(x.rb_was).%I'), kept,
            rowbranch.differs_in_columns_sql(tbl, held.confkey, '(n.' || here || ').%I', '(n.rb_was).%I'),
            rowbranch.differs_in_columns_sql(tbl, held.confkey, '(n.' || there || ').%I', '(n.rb_was).%I'), rowbranch.same_key_values_sql(held, 'fk', 'pk')),
            'pg_catalog, pg_temp', true, past_rights => true) AS followed(is_any boolean) WHERE followed.is_any;
        IF FOUND THEN
            RAISE EXCEPTION 'resolve() cannot give the row of table "%" its key back without the rows of table "%" that changed with it on "%"',
                (SELECT c.relname FROM pg_class c WHERE c.oid = tbl), (SELECT c.relname FROM pg_class c WHERE c.oid = held.conrelid), changed_by
                USING ERRCODE = '0A000', HINT = format('Decide it with %L, and set the key in the rows of both tables afterwards.', CASE keep WHEN 'mine' THEN 'theirs' ELSE 'mine' END);
        END IF;
    END LOOP;
END
$$;

CREATE FUNCTION rowbranch.is_made_of_one_of(tbl regclass, key smallint[], columns text[]) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT EXISTS (SELECT 1 FROM pg_attribute a
                    WHERE a.attrelid = tbl AND a.attname = ANY (columns)
                      AND (a.attnum = ANY (key)
                           OR EXISTS (SELECT 1 FROM pg_attrdef d JOIN pg_depend read ON read.classid = 'pg_attrdef'::regclass AND read.objid = d.oid
                                       WHERE d.adrelid = tbl AND d.adnum = ANY (key) AND read.refclassid = 'pg_class'::regclass AND read.refobjid = tbl AND read.refobjsubid = a.attnum)))
$$;

CREATE FUNCTION rowbranch.branch_under_a_parent(branch text) RETURNS rowbranch.branch_list
LANGUAGE plpgsql STABLE AS $$
DECLARE
    listed rowbranch.branch_list;
BEGIN
    IF branch = 'main' THEN
        RAISE EXCEPTION 'main has no parent' USING ERRCODE = 'RB400',
            HINT = 'Only a branch has changes to list or merge. rowbranch.merge_from(''main'') takes those of "main", and a function with SET rowbranch.branch = ''main'' reads its rows beside those of a branch or a tag.';
    END IF;
    SELECT * INTO listed FROM rowbranch.branch_list b WHERE b.name = branch;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'branch "%" does not exist', branch USING ERRCODE = 'RB404';
    END IF;
    IF listed.is_tag THEN
        RAISE EXCEPTION '"%" is a tag, and a tag holds no changes', branch USING ERRCODE = 'RB400';
    END IF;
    PERFORM rowbranch.refuse_left_behind(branch);
    RETURN listed;
END
$$;

CREATE FUNCTION rowbranch.needed_writes(kept_changes text, counted text, caller oid, caller_path text, OUT deletes boolean, OUT inserts boolean, OUT updated text[]) RETURNS record
LANGUAGE plpgsql AS $$
BEGIN
    SELECT found.c1, found.c2, found.c3 INTO deletes, inserts, updated
      FROM rowbranch.rows_as(caller, format(
               'SELECT coalesce(bool_or(x.rb_gone), false), coalesce(bool_or(x.rb_new), false)'
               ', coalesce(rowbranch.changed_columns(x.rb_now, x.rb_was), ''{}'') FROM %I x WHERE %s',
               kept_changes, counted), caller_path, false) AS found(c1 boolean, c2 boolean, c3 text[]);
END
$$;

CREATE FUNCTION rowbranch.note_changed_columns(internal, record, record) RETURNS internal
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_note_changed_columns';

CREATE FUNCTION rowbranch.changed_columns_noted(internal) RETURNS text[]
LANGUAGE c AS 'MODULE_PATHNAME', 'rowbranch_changed_columns_noted';

CREATE AGGREGATE rowbranch.changed_columns(record, record) (
    SFUNC = rowbranch.note_changed_columns,
    STYPE = internal,
    FINALFUNC = rowbranch.changed_columns_noted
);

CREATE FUNCTION rowbranch.columns_by_rule(tbl regclass, are_ruled boolean) RETURNS text[]
LANGUAGE sql STABLE AS $$
    SELECT coalesce(array_agg(a.attname::text), '{}')
      FROM pg_attribute a
     WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped
       AND are_ruled = EXISTS (SELECT 1 FROM rowbranch.merge_rule_list r WHERE r.tbl = a.attrelid AND r.attnum = a.attnum AND r.rule = 'mine')
$$;

CREATE FUNCTION rowbranch.has_a_sum(type oid) RETURNS boolean
LANGUAGE sql STABLE AS $$
    SELECT pg_basetype(type) = ANY ('{int2,int4,int8,numeric,float4,float8,money,interval}'::regtype[])
$$;

CREATE FUNCTION rowbranch.what_keeps_from_adding_up(tbl oid, attnum smallint) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN NOT rowbranch.has_a_sum(a.atttypid) THEN format('Its type %s has no sum.', format_type(a.atttypid, a.atttypmod))
                ELSE coalesce((SELECT format('The %s %s compares its values.', CASE WHEN i.indisexclusion THEN 'exclusion constraint' ELSE 'unique index' END, i.indexrelid::regclass)
                                 FROM pg_index i WHERE i.indrelid = a.attrelid AND (i.indisunique OR i.indisexclusion) AND a.attnum = ANY ((i.indkey::smallint[])[0:i.indnkeyatts - 1])
                                ORDER BY i.indexrelid LIMIT 1),
                              (SELECT format('It references table %s by the foreign key %I.', c.confrelid::regclass, c.conname)
                                 FROM pg_constraint c WHERE c.conrelid = a.attrelid AND c.contype = 'f' AND a.attnum = ANY (c.conkey) ORDER BY c.oid LIMIT 1)) END
      FROM pg_attribute a WHERE a.attrelid = what_keeps_from_adding_up.tbl AND a.attnum = what_keeps_from_adding_up.attnum
$$;

CREATE FUNCTION rowbranch.refuse_a_sum_that_cannot_be_made(tbl regclass) RETURNS void
LANGUAGE plpgsql STABLE AS $$
DECLARE
    barred record;
BEGIN
    SELECT a.attname, a.atttypid, kept.reason INTO barred
      FROM rowbranch.merge_rule_list r
      JOIN pg_attribute a ON a.attrelid = r.tbl AND a.attnum = r.attnum AND NOT a.attisdropped
     CROSS JOIN LATERAL rowbranch.what_keeps_from_adding_up(r.tbl, r.attnum) AS kept(reason)
     WHERE r.tbl = refuse_a_sum_that_cannot_be_made.tbl AND r.rule = 'sum' AND kept.reason IS NOT NULL
     ORDER BY a.attnum LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'column "%" of table % has the merge rule ''sum'' and can no longer be added up', barred.attname, tbl
            USING ERRCODE = 'RB400', DETAIL = barred.reason, HINT = format('%s, or take the rule away with rowbranch.set_merge_rule(%L, %L, NULL).',
                                                                                CASE WHEN rowbranch.has_a_sum(barred.atttypid) THEN 'Drop that index or constraint' ELSE 'Give the column a type that has a sum' END, tbl, barred.attname);
    END IF;
END
$$;

CREATE FUNCTION rowbranch.columns_added_up(tbl regclass) RETURNS text[]
LANGUAGE sql STABLE AS $$
    SELECT ARRAY(SELECT a.attname::text FROM rowbranch.merge_rule_list r JOIN pg_attribute a ON a.attrelid = r.tbl AND a.attnum = r.attnum
                  WHERE r.tbl = columns_added_up.tbl AND r.rule = 'sum')
$$;

CREATE FUNCTION rowbranch.adds_up_sql(taker text, base text, giver text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT format('((rowbranch.same_values(ROW(%1$s), ROW(%2$s)) OR rowbranch.same_values(ROW(%3$s), ROW(%2$s)) OR %1$s::text || %2$s::text || %3$s::text ~ ''NaN|[Ii]nfinity'') IS FALSE)', taker, base, giver)
$$;

CREATE FUNCTION rowbranch.combined_sql(taker text, base text, giver text, adds_up boolean DEFAULT false) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT format('CASE WHEN rowbranch.same_values(ROW(%1$s), ROW(%2$s)) THEN %3$s%4$s ELSE %1$s END', taker, base, giver,
                  CASE WHEN adds_up THEN format(' WHEN %4$s THEN (%1$s OPERATOR(pg_catalog.+) (%3$s OPERATOR(pg_catalog.-) %2$s))::%%2$s', taker, base, giver, rowbranch.adds_up_sql(taker, base, giver)) END)
$$;

CREATE FUNCTION rowbranch.each_column_sql(tbl regclass, template text, separator text, taker text, base text, giver text, among text[] DEFAULT NULL) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT string_agg(format(template, format(taker, a.attname), format(base, a.attname), format(giver, a.attname), quote_literal(a.attname),
                             CASE WHEN a.attname = ANY (added_up.names) THEN rowbranch.adds_up_sql(format(taker, a.attname), format(base, a.attname), format(giver, a.attname)) ELSE 'false' END), separator ORDER BY a.attnum)
      FROM pg_attribute a CROSS JOIN rowbranch.columns_added_up(tbl) AS added_up(names)
     WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated = '' AND (among IS NULL OR a.attname = ANY (among))
$$;

CREATE FUNCTION rowbranch.but_for_sums_sql(tbl regclass, taker text, base text, giver text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT coalesce(' AND NOT (' || rowbranch.each_column_sql(tbl, '%5$s', ' OR ', taker, base, giver, rowbranch.columns_added_up(tbl)) || ')', '')
$$;

CREATE FUNCTION rowbranch.clash_sql(tbl regclass, taker text, base text, giver text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT 'array_remove(ARRAY[' || rowbranch.each_column_sql(tbl, 'CASE WHEN NOT (rowbranch.same_values(ROW(%1$s), ROW(%2$s)) OR rowbranch.same_values(ROW(%3$s), ROW(%2$s)) OR rowbranch.same_values(ROW(%1$s), ROW(%3$s)) OR %5$s) THEN %4$s::text END', ', ', taker, base, giver, rowbranch.columns_by_rule(tbl, false)) || '], NULL)'
$$;

CREATE FUNCTION rowbranch.keeps_by_rule_sql(tbl regclass, taker text, base text, giver text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT coalesce('(' || rowbranch.each_column_sql(tbl, 'NOT (rowbranch.same_values(ROW(%1$s), ROW(%2$s)) OR rowbranch.same_values(ROW(%3$s), ROW(%2$s)) OR rowbranch.same_values(ROW(%1$s), ROW(%3$s)))', ' OR ', taker, base, giver, rowbranch.columns_by_rule(tbl, true)) || ')', 'false')
$$;

CREATE FUNCTION rowbranch.is_apart_by_rule_alone_sql(tbl regclass) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN rowbranch.columns_by_rule(tbl, true) = '{}' THEN 'false'
                ELSE format('CASE WHEN y.rb_parent_is_base OR y.rb_parent_is_branch THEN false'
                            ' WHEN y.rb_gone THEN rowbranch.same_values(ROW(%2$s), ROW(%3$s))'
                            ' WHEN y.rb_parent IS NOT DISTINCT FROM NULL THEN rowbranch.same_values(ROW(%1$s), ROW(%3$s))'
                            ' WHEN y.rb_new THEN rowbranch.same_values(ROW(%1$s), ROW(%2$s)) ELSE false END',
                            rowbranch.column_list(tbl, '(y.rb_now).%I', 'compared', rowbranch.columns_by_rule(tbl, false)),
                            rowbranch.column_list(tbl, '(y.rb_parent).%I', 'compared', rowbranch.columns_by_rule(tbl, false)),
                            rowbranch.column_list(tbl, '(y.rb_was).%I', 'compared', rowbranch.columns_by_rule(tbl, false))) END
$$;

CREATE FUNCTION rowbranch.takes_sql(tbl regclass, taker text, base text, giver text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT '(' || rowbranch.each_column_sql(tbl, '(rowbranch.same_values(ROW(%1$s), ROW(%2$s)) AND NOT rowbranch.same_values(ROW(%3$s), ROW(%2$s))) OR %5$s', ' OR ', taker, base, giver) || ')'
$$;

CREATE FUNCTION rowbranch.both_changed_sql(tbl regclass, rows_beside_the_parent text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format(
        'SELECT y.*, CASE WHEN %1$s THEN %2$s WHEN %6$s THEN ''{}'' END AS rb_clash, CASE WHEN %1$s THEN %3$s WHEN %6$s THEN y.rb_gone END AS rb_only_branch'
        ', CASE WHEN %1$s THEN %4$s END AS rb_only_parent, CASE WHEN %1$s THEN %7$s ELSE y.rb_new AND %6$s END AS rb_keeps_by_rule FROM (%5$s OFFSET 0) y',
        'NOT y.rb_new AND NOT y.rb_gone AND y.rb_parent IS DISTINCT FROM NULL AND NOT y.rb_parent_is_base AND NOT y.rb_parent_is_branch',
        rowbranch.clash_sql(tbl, '(y.rb_parent).%I', '(y.rb_was).%I', '(y.rb_now).%I'),
        rowbranch.takes_sql(tbl, '(y.rb_parent).%I', '(y.rb_was).%I', '(y.rb_now).%I'),
        rowbranch.takes_sql(tbl, '(y.rb_now).%I', '(y.rb_was).%I', '(y.rb_parent).%I'),
        rows_beside_the_parent, rowbranch.is_apart_by_rule_alone_sql(tbl), rowbranch.keeps_by_rule_sql(tbl, '(y.rb_parent).%I', '(y.rb_was).%I', '(y.rb_now).%I'))
$$;

CREATE FUNCTION rowbranch.merge_sql(tbl regclass, mark oid, deletes boolean, inserts boolean, updated text[]) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    assignments text := rowbranch.column_list(tbl, '%1$I = (c.rb_now).%1$I', 'updated', updated);
    combined_assignments text := rowbranch.column_list(tbl, '%1$I = ' || rowbranch.combined_sql('m.%1$I', '(c.rb_was).%1$I', '(c.rb_now).%1$I'), 'updated', updated,
                                                       '%1$I = ' || rowbranch.combined_sql('m.%1$I', '(c.rb_was).%1$I', '(c.rb_now).%1$I', adds_up => true));
    combine_arm text := format('SELECT 1 WHERE (SELECT count(*) FROM u_%s) < 0', mark);
    delete_arm text := 'SELECT 1 WHERE false';
    update_arm text := format('SELECT 1 WHERE (SELECT count(*) FROM d_%s) < 0', mark);
    insert_arm text := 'SELECT 1 WHERE false';
    is_the_row_answered_about text := format('ROW(%s)::record OPERATOR(pg_catalog.*=) ROW(%s)::record', rowbranch.column_list(tbl, 'm.%I', 'compared'),
                                             rowbranch.column_list(tbl, '(c.rb_parent).%I', 'compared'));
    skips_taken_keys text := format(' ON CONFLICT (%s) DO NOTHING', rowbranch.key_list(tbl, '%I', ', '));
    if_nothing_clashes constant text := ' AND (SELECT clashing FROM asked) = 0';
BEGIN
    IF (SELECT i.indisexclusion FROM pg_index i WHERE i.indrelid = tbl AND i.indisprimary) THEN
        skips_taken_keys := '';
    END IF;
    IF deletes THEN
        delete_arm := format(
            'DELETE FROM %2$s m USING c_%1$s c WHERE %3$s AND c.rb_gone AND (c.rb_parent_is_base OR c.rb_only_branch) AND %4$s%5$s RETURNING 1',
            mark, tbl, rowbranch.key_list(tbl, 'rowbranch.same_key(m.%1$I, c.%1$I)', ' AND '), is_the_row_answered_about, if_nothing_clashes);
    END IF;
    IF assignments IS NOT NULL THEN
        update_arm := format(
            'UPDATE %2$s m SET %3$s FROM c_%1$s c WHERE %4$s AND NOT c.rb_gone AND c.rb_parent_is_base AND %5$s'
            ' AND (SELECT count(*) FROM d_%1$s) >= 0%6$s RETURNING 1',
            mark, tbl, assignments, rowbranch.key_list(tbl, 'rowbranch.same_key(m.%1$I, c.%1$I)', ' AND '), is_the_row_answered_about, if_nothing_clashes);
        combine_arm := format(
            'UPDATE %2$s m SET %3$s FROM c_%1$s c WHERE %4$s AND NOT c.rb_gone AND NOT c.rb_parent_is_base AND c.rb_answer = ''written'' AND %5$s'
            ' AND (SELECT count(*) FROM u_%1$s) >= 0%6$s RETURNING 1',
            mark, tbl, combined_assignments, rowbranch.key_list(tbl, 'rowbranch.same_key(m.%1$I, c.%1$I)', ' AND '), is_the_row_answered_about, if_nothing_clashes);
    END IF;
    IF inserts THEN
        insert_arm := format(
            'INSERT INTO %2$s (%3$s) OVERRIDING SYSTEM VALUE SELECT %4$s FROM c_%1$s c WHERE c.rb_new AND c.rb_parent_is_base'
            ' AND (SELECT count(*) FROM v_%1$s) >= 0%5$s%6$s RETURNING 1',
            mark, tbl, rowbranch.column_list(tbl, '%I', 'written'), rowbranch.column_list(tbl, '(c.rb_now).%I', 'written'),
            if_nothing_clashes, skips_taken_keys);
    END IF;
    RETURN format('d_%1$s AS (%2$s), u_%1$s AS (%3$s), v_%1$s AS (%5$s), i_%1$s AS (%4$s)',
                  mark, delete_arm, update_arm, insert_arm, combine_arm);
END
$$;

CREATE FUNCTION rowbranch.common_point_sql(tbl regclass, of_branch rowbranch.branch_list) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN of_branch.common_pin IS NULL
                THEN rowbranch.read_sql(tbl, of_branch.pin, NULL, true, of_branch.layers_under, of_branch.pins_under)
                ELSE rowbranch.read_sql(tbl, of_branch.common_pin, NULL, true, of_branch.layer || of_branch.layers_under, of_branch.pin || of_branch.pins_under) END
$$;

CREATE FUNCTION rowbranch.changes_sql(tbl regclass, changed rowbranch.branch_list, with_parent boolean, rows_of_the_source text DEFAULT NULL,
                                      left_out text DEFAULT NULL, only_rows jsonb[] DEFAULT NULL, only_where text DEFAULT NULL) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    listed text;
    storage rowbranch.enabled;
    base_is_absent text := '(rb_base.rb_there IS NULL)';
    parent_columns text := '';
    parent_join text := '';
BEGIN
    SELECT * INTO storage FROM rowbranch.enabled WHERE relid = tbl;
    IF with_parent THEN
        parent_columns := rowbranch.parent_columns_sql(tbl, 'rb_base.%I', 'l.%I', base_is_absent, 'l.rb_dead');
        parent_join := rowbranch.parent_join_sql(tbl, 'l', changed.source = 'main' AND rows_of_the_source IS NULL,
                                                 CASE WHEN rows_of_the_source IS NOT NULL THEN format('(%s)', rows_of_the_source)
                                                      WHEN changed.source <> 'main' THEN format('(%s)', rowbranch.branch_sql(tbl, changed.source)) END);
    END IF;
    listed := format(
        'SELECT %1$s, l.rb_dead AS rb_gone, %2$s AS rb_new'
        ', CASE WHEN NOT l.rb_dead THEN ROW(%3$s)::%4$s END AS rb_now'
        ', CASE WHEN NOT %2$s THEN ROW(%5$s)::%4$s END AS rb_was%6$s'
        ' FROM %7$s l LEFT JOIN LATERAL (SELECT rb_at_pin.*, true AS rb_there FROM (%8$s) rb_at_pin WHERE %9$s OFFSET 0) rb_base ON true%10$s'
        ' WHERE l.rb_layer = %11$s%14$s AND CASE WHEN l.rb_dead THEN NOT %2$s WHEN %2$s THEN true'
        ' ELSE NOT rowbranch.same_values(ROW(%12$s), ROW(%13$s)) END',
        rowbranch.key_list(tbl, 'l.%I', ', '), base_is_absent, rowbranch.column_list(tbl, 'l.%I', 'carried'), tbl,
        rowbranch.column_list(tbl, 'rb_base.%I', 'carried'), parent_columns,
        CASE WHEN only_where IS NULL THEN storage.layer::text ELSE format('(SELECT rb_changed.* FROM %s rb_changed WHERE rb_changed.rb_layer = %s AND %s OFFSET 0)', storage.layer, changed.layer, only_where) END,
        rowbranch.common_point_sql(tbl, changed), rowbranch.key_list(tbl, 'rowbranch.same_key(rb_at_pin.%1$I, l.%1$I)', ' AND '), parent_join, changed.layer,
        rowbranch.column_list(tbl, 'l.%I', 'compared'), rowbranch.column_list(tbl, 'rb_base.%I', 'compared'), rowbranch.is_one_of_the_rows_sql(tbl, 'l', only_rows));
    IF left_out IS NOT NULL THEN
        listed := rowbranch.changes_but_those_left_out_sql(tbl, listed, left_out, 'a.rb_now', CASE WHEN with_parent THEN 'a.rb_parent' END);
    END IF;
    IF with_parent THEN
        RETURN rowbranch.both_changed_sql(tbl, listed);
    END IF;
    RETURN listed;
END
$$;

CREATE FUNCTION rowbranch.is_one_of_the_rows_sql(tbl regclass, row_alias text, only_rows jsonb[]) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN only_rows IS NULL THEN '' ELSE format(' AND jsonb_build_object(%s) = ANY (%L::jsonb[])', rowbranch.key_list(tbl, '%1$L, ' || row_alias || '.%1$I', ', '), only_rows) END
$$;

CREATE FUNCTION rowbranch.changes_but_those_left_out_sql(tbl regclass, changes text, left_out text, row_of_the_giver text, row_of_the_taker text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('SELECT y.* FROM (%s OFFSET 0) y WHERE NOT EXISTS (SELECT 1 FROM %I a WHERE %s) UNION ALL SELECT %s, false, false, a.rb_giver, a.rb_was%s FROM %s WHERE %s IS DISTINCT FROM NULL AND NOT %s',
                  changes, left_out, rowbranch.key_list(tbl, 'rowbranch.same_key(a.%1$I, y.%1$I)', ' AND '), rowbranch.key_list(tbl, 'a.%I', ', '),
                  CASE WHEN row_of_the_taker IS NOT NULL THEN format(', %1$s, %1$s IS DISTINCT FROM NULL AND %2$s, false', row_of_the_taker, rowbranch.has_values_of_sql(tbl, row_of_the_taker, 'a.rb_was')) END,
                  rowbranch.rows_without_their_clashes_sql(tbl, left_out, row_of_the_giver), row_of_the_giver, rowbranch.has_values_of_sql(tbl, 'a.rb_giver', 'a.rb_was'))
$$;

CREATE FUNCTION rowbranch.rows_without_their_clashes_sql(tbl regclass, kept text, row_of_the_giver text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('(SELECT a.*, ROW(%s)::%s AS rb_giver FROM %I a OFFSET 0) a',
                  rowbranch.column_list(tbl, format('CASE WHEN %1$s IS NOT DISTINCT FROM NULL OR %%1$L = ANY (a.rb_clash) THEN (a.rb_was).%%1$I ELSE (%1$s).%%1$I END', row_of_the_giver), 'carried'), tbl, kept)
$$;

CREATE FUNCTION rowbranch.has_values_of_sql(tbl regclass, one text, other text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('rowbranch.same_values(ROW(%s), ROW(%s))', rowbranch.column_list(tbl, '(' || one || ').%I', 'compared'), rowbranch.column_list(tbl, '(' || other || ').%I', 'compared'))
$$;

CREATE FUNCTION rowbranch.kept_changes_sql(tbl regclass, kept_changes text, parent_is_main boolean) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT rowbranch.both_changed_sql(tbl, format('SELECT x.*%s FROM %I x%s',
                  rowbranch.parent_columns_sql(tbl, '(x.rb_was).%I', '(x.rb_now).%I', 'x.rb_new', 'x.rb_gone'),
                  kept_changes, rowbranch.parent_join_sql(tbl, 'x', parent_is_main, tbl::text)))
$$;

CREATE FUNCTION rowbranch.parent_join_sql(tbl regclass, changed_alias text, parent_is_main boolean, rows_of_the_parent text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN parent_is_main
                THEN format(' LEFT JOIN (SELECT * FROM %s rb_main) rb_parent ON %s', tbl, rowbranch.key_list(tbl, 'rowbranch.same_key(rb_parent.%1$I, ' || changed_alias || '.%1$I)', ' AND '))
                ELSE format(' LEFT JOIN LATERAL (SELECT * FROM %s rb_of_parent WHERE %s OFFSET 0) rb_parent ON true',
                            rows_of_the_parent, rowbranch.key_list(tbl, 'rowbranch.same_key(rb_of_parent.%1$I, ' || changed_alias || '.%1$I)', ' AND ')) END
$$;

CREATE FUNCTION rowbranch.parent_columns_sql(tbl regclass, base_column text, branch_column text, is_new text, is_gone text) RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    parent_is_absent text := '(' || rowbranch.key_list(tbl, 'rb_parent.%1$I IS NOT DISTINCT FROM NULL', ' AND ') || ')';
BEGIN
    RETURN format(
        ', CASE WHEN NOT %1$s THEN ROW(%2$s)::%3$s END AS rb_parent'
        ', CASE WHEN %4$s THEN %1$s WHEN %1$s THEN false ELSE rowbranch.same_values(ROW(%5$s), ROW(%6$s)) END AS rb_parent_is_base'
        ', CASE WHEN %7$s THEN %1$s WHEN %1$s THEN false ELSE rowbranch.same_values(ROW(%5$s), ROW(%8$s))%9$s END AS rb_parent_is_branch',
        parent_is_absent, rowbranch.column_list(tbl, 'rb_parent.%I', 'carried'), tbl, is_new,
        rowbranch.column_list(tbl, 'rb_parent.%I', 'compared'), rowbranch.column_list(tbl, base_column, 'compared'),
        is_gone, rowbranch.column_list(tbl, branch_column, 'compared'), rowbranch.but_for_sums_sql(tbl, 'rb_parent.%I', base_column, branch_column));
END
$$;

CREATE FUNCTION rowbranch.column_list(tbl regclass, pattern text, kept text, among text[] DEFAULT NULL, pattern_added_up text DEFAULT NULL) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT string_agg(CASE WHEN kept = 'carried' AND a.attgenerated = 'v' THEN 'NULL'
                           WHEN pattern_added_up IS NOT NULL AND a.attname = ANY (rowbranch.columns_added_up(tbl)) THEN format(pattern_added_up, a.attname, format_type(a.atttypid, a.atttypmod))
                           ELSE format(pattern, a.attname) END, ', ' ORDER BY a.attnum)
      FROM pg_attribute a
     WHERE a.attrelid = tbl AND a.attnum > 0 AND NOT a.attisdropped AND (among IS NULL OR a.attname = ANY (among))
       AND CASE kept WHEN 'compared' THEN a.attgenerated = ''
                     WHEN 'written' THEN a.attgenerated = ''
                     WHEN 'updated' THEN a.attgenerated = '' AND a.attidentity <> 'a'
                     WHEN 'always' THEN a.attidentity = 'a'
                     ELSE true END
$$;

CREATE FUNCTION rowbranch.changes_identity_sql(tbl regclass) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE WHEN rowbranch.column_list(tbl, '%I', 'always') IS NULL THEN 'false'
                ELSE format('NOT c.rb_new AND NOT c.rb_gone AND NOT c.rb_parent_is_branch AND ROW(%s) IS DISTINCT FROM ROW(%s)',
                            rowbranch.column_list(tbl, '(c.rb_now).%I', 'always'), rowbranch.column_list(tbl, '(c.rb_was).%I', 'always')) END
$$;

CREATE FUNCTION rowbranch.same_key_support(internal) RETURNS internal
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_same_key_support';

CREATE FUNCTION rowbranch.kept_key(tbl regclass, kept anyelement, given anyelement) RETURNS anyelement
LANGUAGE c STABLE PARALLEL SAFE AS 'MODULE_PATHNAME', 'rowbranch_kept_key';

CREATE FUNCTION rowbranch.same_key(anyelement, anyelement) RETURNS boolean
LANGUAGE c IMMUTABLE STRICT PARALLEL SAFE SUPPORT rowbranch.same_key_support AS 'MODULE_PATHNAME', 'rowbranch_same_key';

CREATE FUNCTION rowbranch.is_inherited_support(internal) RETURNS internal
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_is_inherited_support';

CREATE FUNCTION rowbranch.is_inherited(internal, expected_calls double precision, records regclass, records_layer integer, layer regclass, layer_id integer, pin bigint, pin_xid xid8, pin_snapshot pg_snapshot, at_pin boolean, VARIADIC key "any") RETURNS boolean
LANGUAGE c STABLE PARALLEL SAFE SUPPORT rowbranch.is_inherited_support AS 'MODULE_PATHNAME', 'rowbranch_is_inherited';
GRANT EXECUTE ON FUNCTION rowbranch.is_inherited TO PUBLIC;

CREATE FUNCTION rowbranch.ask_if_inherited(expected_calls double precision, records regclass, records_layer integer, layer regclass, layer_id integer, pin bigint, pin_xid xid8, pin_snapshot pg_snapshot, at_pin boolean, VARIADIC key "any") RETURNS boolean
LANGUAGE c STABLE PARALLEL SAFE AS 'MODULE_PATHNAME', 'rowbranch_only_in_a_read';

CREATE FUNCTION rowbranch.hidden_keys_read(OUT probes bigint, OUT windows bigint, OUT keys_in_order bigint, OUT keys_whole bigint, OUT sets bigint, OUT bytes bigint, OUT sets_in_part bigint) RETURNS record
LANGUAGE c VOLATILE PARALLEL RESTRICTED AS 'MODULE_PATHNAME', 'rowbranch_hidden_keys_read';

CREATE FUNCTION rowbranch.is_inherited_sql(records regclass, records_layer integer, layer regclass, layer_id integer, seen_pin bigint, at_pin boolean, key text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT format('rowbranch.ask_if_inherited(NULL, %s, %s, %s, %s, %s, %s, %s, %L::boolean, %s)',
                  coalesce(quote_literal(records::oid) || '::regclass', 'NULL'), coalesce(records_layer::text, 'NULL'),
                  coalesce(quote_literal(layer::oid) || '::regclass', 'NULL'), coalesce(layer_id::text, 'NULL'),
                  coalesce(p.seq::text || '::bigint', 'NULL'), coalesce(quote_literal(p.xid) || '::xid8', 'NULL'), coalesce(quote_literal(p.snapshot) || '::pg_snapshot', 'NULL'),
                  at_pin, key)
      FROM (SELECT 1) AS one LEFT JOIN rowbranch.pins p ON p.seq = seen_pin
$$;

CREATE FUNCTION rowbranch.same_value_support(internal) RETURNS internal
LANGUAGE c STRICT AS 'MODULE_PATHNAME', 'rowbranch_same_value_support';

CREATE FUNCTION rowbranch.same_value(anyelement, anyelement) RETURNS boolean
LANGUAGE c IMMUTABLE STRICT PARALLEL SAFE COST 1000 SUPPORT rowbranch.same_value_support AS 'MODULE_PATHNAME', 'rowbranch_same_key';

CREATE FUNCTION rowbranch.key_list(tbl regclass, pattern text, separator text) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT string_agg(format(pattern, a.attname), separator ORDER BY k.position)
      FROM pg_index i
     CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, position)
      JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
     WHERE i.indrelid = tbl AND i.indisprimary AND k.position <= i.indnkeyatts
$$;

REVOKE EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.drop_branch(text), rowbranch.merge(text), rowbranch.merge_from(text), rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.conflicts_from(text), rowbranch.decided_from(text), rowbranch.resolve(text, regclass, jsonb, text), rowbranch.resolve(text, regclass, jsonb, text, jsonb, jsonb), rowbranch.resolve(text, text), rowbranch.resolve_rows(text, regclass, jsonb[], text), rowbranch.branches(), rowbranch.merge_rules(), rowbranch.set_merge_rule_body(regclass, name, text, oid, text), rowbranch.find_the_column_of_a_rule(), rowbranch.follow_columns_under_a_rule() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.bind_role(regrole, text), rowbranch.unbind_role(regrole), rowbranch.unbind_role_by_name(name), rowbranch.bound_roles(), rowbranch.forget_bindings(), rowbranch.as_bound_role(oid), rowbranch.role_of(rowbranch.bound_role), rowbranch.goes_by_name(rowbranch.bound_role), rowbranch.create_branch_body(text, text, oid, text), rowbranch.create_tag_body(text, oid, text), rowbranch.drop_tag_body(text, oid, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.create_tag(text), rowbranch.drop_tag(text), rowbranch.tags(), rowbranch.history(regclass, jsonb) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.rows_as(oid, text, text, boolean, boolean, boolean, boolean, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.give_from(text, boolean), rowbranch.refuse_a_key_compared_by_names(regclass, oid), rowbranch.refuse_keys_compared_by_names_beside(regclass, oid, text, boolean, boolean, text[]), rowbranch.refuse_the_key(regclass), rowbranch.is_read_past(regclass, oid), rowbranch.path_where_keys_are_compared(regclass[], oid, text), rowbranch.columns_of_the_key(regclass), rowbranch.may_set_one_of(regclass, smallint[], smallint[], boolean), rowbranch.is_compared_by_names(oid), rowbranch.is_given_to_names_by(oid, oid), rowbranch.keys_broken(), rowbranch.refuse_keys_broken_by_the_writes(text, text, oid, text), rowbranch.parent_of_a_child_sql(pg_constraint, text), rowbranch.has_references_taken(regclass, text, text), rowbranch.columns_of_the_reference(pg_constraint), rowbranch.leave_the_decisions_behind(text, text), rowbranch.let_go_of_the_rows_refused(text, text, oid, text), rowbranch.rows_whose_reference_was_taken_sql(pg_constraint, text, text, text), rowbranch.way_on_from_a_child_taken(regclass, text), rowbranch.refuse_a_reference_with_a_period(regclass, boolean, text[]), rowbranch.parents_before_resolving(regclass, text, text, text, text, boolean, text[]), rowbranch.refuse_children_that_lost_their_reference(pg_constraint, text, text, text, text, oid), rowbranch.take_from_branch(text, text, oid, text), rowbranch.take_from_source(text, oid, text), rowbranch.merge_between(text, text, oid, text), rowbranch.conflicts_between(text, text, oid, text, boolean), rowbranch.resolve_body(text, regclass, jsonb, text, oid, text), rowbranch.decide_rows(rowbranch.branch_list, text, text, regclass[], text[], text, oid, text, text, text, jsonb, jsonb[], boolean), rowbranch.take_rows_of_the_other(rowbranch.branch_list, text, text, regclass[], text[], oid, text, text, text, jsonb, jsonb[]), rowbranch.is_row_of_now(regclass, text, jsonb, jsonb, oid, text), rowbranch.remember_rows_taken(regclass, text, text, text, text, text, oid), rowbranch.children_that_go_along(rowbranch.branch_list, text, text, regclass[], text[], oid, text, text, text), rowbranch.refuse_children_of_rows_gone(pg_constraint, text, text, text, text, oid, text), rowbranch.merge_from_body(text, oid, text), rowbranch.conflicts_from_body(text, oid, text), rowbranch.decided_from_body(text, oid, text), rowbranch.resolve_body(text, regclass, jsonb, text, jsonb, jsonb, oid, text), rowbranch.decide_between(text, text, regclass, jsonb[], text, oid, text, jsonb[], text), rowbranch.resolve_rows_body(text, regclass, jsonb[], text, oid, text), rowbranch.resolve_body(text, text, oid, text), rowbranch.decide_every_row_between(text, text, text, oid, text), rowbranch.refuse_every_change(rowbranch.branch_list, text, text, oid, text, text, text), rowbranch.branch_held_to_decide(text, text), rowbranch.require_the_rights_to_write(regclass, oid, boolean, boolean, text[], text, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.refuse_rows_newer_than_the_snapshot(text, integer), rowbranch.hold(regclass, boolean), rowbranch.snapshot_is_outdated(), rowbranch.hold_changed_tables(text, boolean, boolean), rowbranch.hold_tables_below(regclass[]), rowbranch.tables_above(regclass), rowbranch.has_rows_of(regclass, integer), rowbranch.has_rows_died_after(regclass, integer, bigint, xid8, pg_snapshot), rowbranch.is_changed_under(rowbranch.enabled, rowbranch.branch_list, bigint, integer[], bigint[]) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.keep_rows(oid, text, text, boolean, boolean, boolean) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.is_to_be_asked_about(regclass), rowbranch.refuse_values_inherited_too(rowbranch.enabled, bigint, integer, integer[], bigint[], oid, text, text, boolean), rowbranch.way_on_where_values_meet(text, text), rowbranch.where_conflicts_are_listed(text, text, boolean) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.rows_in_conflict(rowbranch.branch_list, text, text, oid, text, text, regclass, jsonb[], boolean), rowbranch.rows_taken_along(rowbranch.branch_list, text, text, oid, regclass[], text[], bigint, regclass[], regclass, jsonb[], boolean), rowbranch.decided_rows_taken_along(rowbranch.branch_list, text, text, oid, text, bigint), rowbranch.refuse_rows_changed_since_they_were_refused(regclass, text, text, text, text, oid, text), rowbranch.refuse_to_change_rows_refused(pg_constraint, text, text, text, oid, text), rowbranch.has_kept_rows(oid, text), rowbranch.refuse_rows_that_followed_the_row(regclass, rowbranch.branch_list, text, text, text, text[], oid), rowbranch.count_changes_left_out(regclass, text, oid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.answered_changes_sql(regclass, text, text, text, oid, boolean), rowbranch.computes_from_rows(regclass), rowbranch.copy_rows(regclass, tid[], integer, oid, text), rowbranch.changes_of_the_source_sql(regclass, text, rowbranch.branch_list, bigint, integer[], bigint[], text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.refuse_left_behind(text), rowbranch.keys_over_periods_not_held(regclass[]), rowbranch.image_of(record) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.parents_before_merging(rowbranch.branch_list, regclass[], text[]), rowbranch.keep_parents(pg_constraint, text), rowbranch.refuse_children_of_another_parent(pg_constraint, text, text, text, text, oid, boolean, text), rowbranch.refuse_the_row_for_another_parent(regclass, rowbranch.branch_list, text, text, text, text, oid), rowbranch.wait_for_rows_of_the_values_gone(pg_constraint, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.hidden_keys_read() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.leave_layer_behind(text, integer, integer), rowbranch.refuse_rows_under_a_lock(integer), rowbranch.delete_rows_of(regclass, integer, boolean), rowbranch.alter_as_the_owner(regclass, text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.pins_read(regclass), rowbranch.refuse_to_let_go_of_values(regclass, integer), rowbranch.copy_that_holds(regclass), rowbranch.what_copies_are_lost_to(oid[]), rowbranch.make_way_for_a_rewrite(regclass, integer[]), rowbranch.refuse_beside_a_branch(regclass, text, text), rowbranch.refuse_columns_that_cannot_be_kept(regclass, text), rowbranch.is_given_values_by_the_statement(name) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.bind_to_table(regclass, regclass), rowbranch.unbind_from_table(regclass), rowbranch.drop_beside(regclass, regclass, regclass), rowbranch.keep_what_is_beside_a_table(), rowbranch.add_system_triggers(regclass, text, text, regclass[]), rowbranch.record_history(), rowbranch.record_truncate(), rowbranch.pin_reserve(), rowbranch.take_pin(), rowbranch.take_pin_of_a_tag(), rowbranch.oids_of_enabled_tables(), rowbranch.next_layer(), rowbranch.delete_versions_not_read(), rowbranch.forget_plans(regclass) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.add_layer_trigger(regclass, text, oid), rowbranch.drop_layer_trigger(regclass, oid), rowbranch.change_layer_trigger(regclass, oid, name, boolean, bytea), rowbranch.relay_before(), rowbranch.relay_to_transition_tables(), rowbranch.relay_row(), rowbranch.relay_moved_key(), rowbranch.follow_triggers(rowbranch.enabled, boolean), rowbranch.refuse_rows_that_break_a_key(oid, text), rowbranch.find_broken_key(pg_constraint, text, text, text, boolean, boolean, text, boolean, text, oid, text), rowbranch.refuse_broken_keys(rowbranch.broken_key[]), rowbranch.rows_told(pg_constraint, text, oid, text, text), rowbranch.way_on_before_a_call(pg_constraint), rowbranch.refuse_to_take_a_partition_off(oid, oid), rowbranch.valid_keys_of(oid), rowbranch.refuse_rows_of_a_partition(oid, oid[], boolean), rowbranch.has_pending_trigger_events(regclass), rowbranch.refuse_keys_left_to_the_commit(text, oid), rowbranch.refuse_values_left_to_the_commit(text), rowbranch.keys_left_to_the_commit(), rowbranch.has_run_an_action(), rowbranch.refuse_keys_broken_by_merging(rowbranch.branch_list, regclass[], text[], oid), rowbranch.refuse_keys_broken_by_taking(rowbranch.branch_list, bigint, integer, integer[], bigint[], regclass[], regclass[], text[], oid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.copy_check(oid, regclass), rowbranch.check_is_copied(oid, oid), rowbranch.checks_out_of_step(rowbranch.enabled[], boolean), rowbranch.drop_checks_out_of_step(rowbranch.enabled), rowbranch.follow_checks(rowbranch.enabled), rowbranch.refuse_rows_that_break_a_check(rowbranch.enabled, oid), rowbranch.branches_near_main(rowbranch.enabled, boolean) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION rowbranch.columns_out_of_step(regclass, regclass, integer), rowbranch.is_an_index_made_now(regclass), rowbranch.has_another_owner(regclass, regclass), rowbranch.enabled_tables(), rowbranch.look_at_columns(regclass, integer), rowbranch.is_cast_on_assignment(oid, oid), rowbranch.keys_out_of_step(rowbranch.enabled[]), rowbranch.expressions_are_copied(pg_node_tree, pg_node_tree, pg_node_tree, pg_node_tree), rowbranch.expressions_out_of_step(rowbranch.enabled[]), rowbranch.tables_to_look_at(rowbranch.enabled[]), rowbranch.is_out_of_step(rowbranch.enabled), rowbranch.is_asked_of_the_branches(rowbranch.enabled, boolean), rowbranch.keys_not_asked_yet(rowbranch.enabled), rowbranch.copy_missing_value(regclass, integer, regclass, integer), rowbranch.copy_generation_expression(regclass, integer, regclass, integer), rowbranch.generation_expression_is_copied(regclass, integer, regclass, integer), rowbranch.has_column_made_from_tableoid(regclass), rowbranch.follow_columns(rowbranch.enabled), rowbranch.follow_columns_of(regclass), rowbranch.follow_not_null(rowbranch.enabled, name[]), rowbranch.copy_index(regclass, regclass, name, boolean, name, boolean), rowbranch.method_that_excludes(oid[], oidvector, oid), rowbranch.is_kept_by_known_code(regclass), rowbranch.drop_copy(regclass, regclass), rowbranch.wait_for_a_validation(oid), rowbranch.wait_for_validations(regclass, text), rowbranch.hold_to_follow(regclass), rowbranch.hold_if_free(regclass, regclass), rowbranch.table_is_held(regclass), rowbranch.copies_out_of_step(regclass, regclass, regclass, regclass), rowbranch.is_held_though_not_valid(pg_index, regclass), rowbranch.is_met_by_its_key_sql(regclass), rowbranch.not_null_out_of_step(regclass, regclass), rowbranch.refuse_null_at_a_pin(regclass, name), rowbranch.refuse_values_held_twice(regclass, regclass), rowbranch.compute_for_every_version(regclass, regclass), rowbranch.layers_left_out_of_a_copy(regclass, regclass), rowbranch.note_rows_without_history(), rowbranch.bring_in_step(boolean, boolean), rowbranch.refuse_what_changed_meanwhile(), rowbranch.leave_applied_row_out(), rowbranch.leave_applied_rows_out(), rowbranch.session_branch(), rowbranch.keep_in_step_ahead_of_a_branch(), rowbranch.keep_in_step(), rowbranch.note_a_partition_taken_off(), rowbranch.keep_rewrites_from_branches(), rowbranch.make_view_of_a_branch(integer), rowbranch.drop_view_of_a_branch(integer), rowbranch.rename_the_key_of_rows_written_back(rowbranch.enabled), rowbranch.keep_the_rows_written_back(regclass, oid), rowbranch.renew_the_rows_written_back(regclass, text, text, oid) FROM PUBLIC;

CREATE EVENT TRIGGER rowbranch_note_a_partition_taken_off ON ddl_command_start WHEN TAG IN ('ALTER TABLE')
    EXECUTE FUNCTION rowbranch.note_a_partition_taken_off();
ALTER EVENT TRIGGER rowbranch_note_a_partition_taken_off ENABLE ALWAYS;

CREATE EVENT TRIGGER rowbranch_keep_in_step ON ddl_command_end
    EXECUTE FUNCTION rowbranch.keep_in_step();
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;

CREATE EVENT TRIGGER rowbranch_keep_what_is_beside_a_table ON sql_drop
    EXECUTE FUNCTION rowbranch.keep_what_is_beside_a_table();
ALTER EVENT TRIGGER rowbranch_keep_what_is_beside_a_table ENABLE ALWAYS;

CREATE EVENT TRIGGER rowbranch_keep_rewrites_from_branches ON table_rewrite
    EXECUTE FUNCTION rowbranch.keep_rewrites_from_branches();
ALTER EVENT TRIGGER rowbranch_keep_rewrites_from_branches ENABLE ALWAYS;

SELECT setval('rowbranch.write_seq', newest_pin_seq) FROM rowbranch.pin_state() WHERE newest_pin_seq > 0;
