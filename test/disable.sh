#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_disable" -c "DROP ROLE IF EXISTS rb_dis_bob" \
  -c "CREATE DATABASE rb_disable" -c "CREATE ROLE rb_dis_bob LOGIN"
export PGDATABASE=rb_disable
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
both() { setup -c "$(printf '%s' "$1" | sed "s/{t}/ident_p/g")" -c "$(printf '%s' "$1" | sed "s/{t}/ident/g")"; }
shape() {
  q -c "SELECT 'col', a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, a.attidentity, coalesce(pg_get_expr(d.adbin, d.adrelid), '-'),
               coalesce(col_description(a.attrelid, a.attnum), '-'), coalesce(a.attacl::text, '-')
          FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
         WHERE a.attrelid = '$1'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum" \
    -c "SELECT 'idx', indexname, indexdef FROM pg_indexes WHERE schemaname = 'public' AND tablename = '$1' ORDER BY 2" \
    -c "SELECT 'con', conname, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = '$1'::regclass ORDER BY 2" \
    -c "SELECT 'trg', tgname, tgenabled, pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid = '$1'::regclass AND NOT tgisinternal ORDER BY 2" \
    -c "SELECT 'rel', relkind, array(SELECT format('%s=%s', a.grantee::regrole, a.privilege_type) FROM aclexplode(coalesce(relacl, acldefault('r', relowner))) a ORDER BY 1),
               coalesce(reloptions::text, '-'), coalesce(obj_description(oid, 'pg_class'), '-'),
               pg_get_serial_sequence('$1', 'id') FROM pg_class WHERE oid = '$1'::regclass" \
    -c "SELECT 'view', * FROM $1_late ORDER BY 2 NULLS FIRST" \
    -c "SELECT 'row', to_jsonb(r) FROM $1 r ORDER BY id"
}

setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE FUNCTION keep() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN RETURN NEW; END \$\$"
both "CREATE TABLE {t} (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, code text, n int, note text) WITH (fillfactor = 70);
CREATE UNIQUE INDEX {t}_code ON {t} (code) NULLS NOT DISTINCT;
CREATE TRIGGER off_before BEFORE INSERT ON {t} FOR EACH ROW EXECUTE FUNCTION keep();
ALTER TABLE {t} DISABLE TRIGGER off_before;
CREATE TRIGGER always_on BEFORE INSERT ON {t} FOR EACH ROW EXECUTE FUNCTION keep();
ALTER TABLE {t} ENABLE ALWAYS TRIGGER always_on;
COMMENT ON COLUMN {t}.note IS 'a note';
GRANT SELECT (code) ON {t} TO rb_dis_bob;
INSERT INTO {t} (code, n) VALUES ('a', 1), ('b', 2), (NULL, 3), ('d', 4);"
setup -c "SELECT rowbranch.enable('ident')"
both "ALTER TABLE {t} ADD CONSTRAINT {t}_n_key UNIQUE (n);
CREATE TRIGGER late AFTER INSERT ON {t} FOR EACH ROW EXECUTE FUNCTION keep();
ALTER TABLE {t} DISABLE TRIGGER late;
COMMENT ON COLUMN {t}.code IS 'the code';
CREATE VIEW {t}_late AS SELECT code, n FROM {t} WHERE n > 1;
DELETE FROM {t} WHERE n = 2;
UPDATE {t} SET note = 'main' WHERE n = 4;"
setup -c "SELECT rowbranch.create_branch('g')"
setup -c "SET rowbranch.branch = 'g'" -c "INSERT INTO ident (code, n) VALUES ('g', 7)" -c "DELETE FROM ident WHERE n = 1" \
  -c "UPDATE ident SET note = 'g' WHERE n = 4"
setup -c "SELECT rowbranch.drop_branch('g')" -c "SELECT nextval(pg_get_serial_sequence('ident_p', 'id'))"
check "disable() of a table with an ALWAYS identity, a unique index, triggers off and ALWAYS, and a dropped branch" \
  "$(q -c "SELECT rowbranch.disable('ident')")" ""
check "the table after disable() has the shape and the rows of main of a plain table that took the same statements" \
  "$(shape ident)" "$(shape ident_p | sed 's/ident_p/ident/g')"
for statement in "INSERT INTO {t} (id, code) VALUES (99, 'x')" "INSERT INTO {t} (code, n) VALUES (NULL, 9)" \
                 "INSERT INTO {t} (code, n) VALUES ('e', 4)" "INSERT INTO {t} (code, n) VALUES ('e', 5) RETURNING id, code, n"; do
  check "\`$statement\` after disable() as on the plain table" \
    "$(q -c "SET rowbranch.branch = 'gone'" -c "${statement//\{t\}/ident}")" "$(q -c "${statement//\{t\}/ident_p}")"
done

setup -c "CREATE SCHEMA a" -c "CREATE SCHEMA b"
for schema in a b; do
  setup -c "CREATE TABLE $schema.dup (id int PRIMARY KEY, code text UNIQUE, n int)" -c "CREATE INDEX dup_n ON $schema.dup (n)" \
    -c "INSERT INTO $schema.dup VALUES (1, 'x', 1)" -c "SELECT rowbranch.enable('$schema.dup')"
done
setup -c "REVOKE TRUNCATE ON b.dup FROM postgres"
check "the second table of one name keeps other names for its storage while enabled" \
  "$(q -c "SELECT count(*) FROM pg_class WHERE relnamespace = 'rowbranch'::regnamespace AND relname IN ('dup_pkey1', 'dup_code_key1', 'dup_n1')")" "3"
setup -c "SELECT rowbranch.disable('b.dup')"
check "disable() gives back the names of the indexes and constraints of a table whose storage used other names" \
  "$(q -c "SELECT indexname || ' ' || indexdef FROM pg_indexes WHERE schemaname = 'b' ORDER BY 1" \
       -c "SELECT conname || ' ' || pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'b.dup'::regclass AND contype IN ('p', 'u') ORDER BY 1")" \
  "dup_code_key CREATE UNIQUE INDEX dup_code_key ON b.dup USING btree (code)
dup_n CREATE INDEX dup_n ON b.dup USING btree (n)
dup_pkey CREATE UNIQUE INDEX dup_pkey ON b.dup USING btree (id)
dup_code_key UNIQUE (code)
dup_pkey PRIMARY KEY (id)"
check "disable() takes off the fillfactor that enable() gave a table without one, and keeps a privilege its owner revoked after enable()" \
  "$(q -c "SELECT coalesce(reloptions::text, 'none') FROM pg_class WHERE oid = 'b.dup'::regclass" \
       -c "SELECT count(*) FROM pg_class c, aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a WHERE c.oid = 'b.dup'::regclass AND a.privilege_type = 'TRUNCATE'")" "none
0"
check "the other table of that name is still enabled and takes writes on a branch" \
  "$(q -c "SELECT rowbranch.create_branch('h')" -c "SET rowbranch.branch = 'h'" -c "INSERT INTO a.dup VALUES (2, 'y', 2)" \
       -c "RESET rowbranch.branch" -c "SELECT rowbranch.merge('h')" -c "SELECT rowbranch.drop_branch('h')" -c "SELECT count(*) FROM a.dup")" "
1

2"

setup -c "CREATE TABLE kinds (id int PRIMARY KEY)" -c "INSERT INTO kinds VALUES (1)"
for t in sw_p sw; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, kind int REFERENCES kinds, n int)" \
    -c "CREATE TRIGGER t_one BEFORE INSERT ON $t FOR EACH ROW EXECUTE FUNCTION keep()" \
    -c "CREATE TRIGGER t_two BEFORE INSERT ON $t FOR EACH ROW EXECUTE FUNCTION keep()" -c "INSERT INTO $t VALUES (1, 1, 0)"
done
setup -c "SELECT rowbranch.enable('sw')"
for t in sw_p sw; do
  setup -c "ALTER TABLE $t DISABLE TRIGGER ALL" -c "ALTER TABLE $t ENABLE ALWAYS TRIGGER t_two"
done
setup -c "SELECT rowbranch.disable('sw')"
switches() {
  q -c "SELECT string_agg(tgname || '=' || tgenabled::text, ' ' ORDER BY tgname) FROM pg_trigger WHERE tgrelid = '$1'::regclass AND NOT tgisinternal" \
    -c "SELECT string_agg(tgenabled::text, '' ORDER BY tgenabled) FROM pg_trigger WHERE tgrelid = '$1'::regclass AND tgisinternal" \
    -c "INSERT INTO $1 VALUES (2, 9, 0) RETURNING id"
}
check "disable() after DISABLE TRIGGER ALL and ENABLE ALWAYS TRIGGER leaves the triggers and the key's checks as on a plain table" \
  "$(switches sw)" "$(switches sw_p)"

setup -c "CREATE TABLE parent (id int PRIMARY KEY)" -c "CREATE TABLE kid (id int PRIMARY KEY, parent_id int CONSTRAINT kid_parent_fk REFERENCES parent)" \
  -c "INSERT INTO parent VALUES (1), (2)" -c "SELECT rowbranch.enable('parent')"
check "disable() of a table that a plain table's foreign key references" "$(q -c "SELECT rowbranch.disable('parent')")" "ERROR:  RB400"
setup -c "ALTER TABLE kid DROP CONSTRAINT kid_parent_fk" -c "CREATE MATERIALIZED VIEW parents AS SELECT id FROM parent"
check "disable() of a table with a materialized view over it is refused and leaves it enabled" \
  "$(q -c "SELECT rowbranch.disable('parent')" -c "SELECT count(*) FROM rowbranch.enabled WHERE user_rel = 'parent'::regclass")" "ERROR:  2BP01
1"
setup -c "DROP MATERIALIZED VIEW parents" -c "GRANT USAGE ON SCHEMA rowbranch TO rb_dis_bob"
check "disable() of a table the caller does not own" \
  "$(q -c "SET SESSION AUTHORIZATION rb_dis_bob" -c "SELECT rowbranch.disable('parent')")" "ERROR:  42501"
check "disable_body cannot be called directly" \
  "$(q -c "SET SESSION AUTHORIZATION rb_dis_bob" -c "SELECT rowbranch.disable_body('parent')")" "ERROR:  42501"
check "disable() of a table that is not enabled" "$(q -c "SELECT rowbranch.disable('kid')")" "ERROR:  RB400"

psql -X -q -At -c "BEGIN" -c "SELECT rowbranch.create_branch('race')" -c "SELECT pg_sleep(2)" -c "COMMIT" >/dev/null 2>&1 &
sleep 0.5
check "disable() while another session creates a branch waits for it and is then refused" \
  "$(q -c "SELECT rowbranch.disable('parent')")" "ERROR:  RB400"
wait
setup -c "SELECT rowbranch.drop_branch('race')"
psql -X -q -At -c "BEGIN" -c "DELETE FROM parent WHERE id = 2" -c "SELECT pg_sleep(2)" -c "COMMIT" >/dev/null 2>&1 &
sleep 0.5
check "disable() while another session deletes a row on main waits for it and leaves the row deleted" \
  "$(q -c "SELECT rowbranch.disable('parent')" -c "SELECT id FROM parent")" "
1"
wait
setup -c "SELECT rowbranch.disable('a.dup')"
check "DROP EXTENSION once every table is disabled leaves the tables and their rows" \
  "$(q -c "DROP EXTENSION pg_rowbranch" -c "SELECT (SELECT count(*) FROM ident), (SELECT count(*) FROM a.dup), (SELECT count(*) FROM b.dup), (SELECT count(*) FROM parent)" \
       -c "SELECT count(*) FROM pg_class WHERE relname LIKE 'disabled\_%'")" "4|2|1|1
0"
exit $status
