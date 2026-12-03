#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
export PGDATABASE=rb_disable_gives_back
status=0
checked=0
check() {
  checked=$((checked + 1))
  if [ "$2" = "$3" ] && [ -n "$3" ] && [[ $3 != *'PSQL FAILED'* ]]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi
}
run() {
  local schema=$1 sql=$2
  { echo "\\set VERBOSITY sqlstate"
    echo "SET search_path = $schema, public;"
    printf '%s\n' "${sql//\{s\}/$schema}"; } | psql -X -q -At -v ON_ERROR_STOP=1 -f - 2>&1
}
outcome() {
  local text code exit
  text=$(run "$@")
  exit=$?
  code=$(grep -o 'ERROR:  [0-9A-Z]\{5\}' <<<"$text" | head -1)
  if [ -n "$code" ]; then echo "$code"; elif [ $exit -ne 0 ]; then echo "PSQL FAILED: $text"; else echo "${text//$1/S}"; fi
}
succeeds() {
  local text
  if text=$(run "$1" "\\set VERBOSITY default
$2"); then echo ok; else echo "${text:-PSQL FAILED}"; fi
}
fingerprint() {
  run "$1" "WITH t AS (SELECT c.oid, c.relname FROM pg_class c WHERE c.relnamespace = '{s}'::regnamespace AND c.relkind = 'r')
SELECT t.relname || ' table', concat_ws(' ', pg_get_userbyid(c.relowner), coalesce(c.relacl::text, 'no acl'), c.reloptions::text,
       c.relrowsecurity, c.relforcerowsecurity, c.relreplident, c.relpersistence, c.reltype::regtype, obj_description(c.oid, 'pg_class'))
  FROM t JOIN pg_class c ON c.oid = t.oid
UNION ALL
SELECT t.relname || ' columns', string_agg(a.attname, ', ' ORDER BY a.attnum)
  FROM t JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped GROUP BY t.relname
UNION ALL
SELECT t.relname || ' column ' || a.attname,
       concat_ws(' ', format_type(a.atttypid, a.atttypmod), a.attnotnull, 'identity=' || a.attidentity::text, 'generated=' || a.attgenerated::text,
                 'default=' || pg_get_expr(d.adbin, d.adrelid), coalesce(a.attacl::text, 'no acl'), a.attstattarget, a.attstorage,
                 a.attcompression, (SELECT array_agg(o) FROM unnest(a.attoptions) o WHERE o NOT LIKE 'pg\\_attver=%')::text, a.attcollation::regcollation, col_description(a.attrelid, a.attnum))
  FROM t JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped
  LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
UNION ALL
SELECT t.relname || ' constraint ' || k.conname,
       concat_ws(' ', k.contype, pg_get_constraintdef(k.oid), k.condeferrable, k.condeferred, k.convalidated, k.conislocal,
                 k.conindid::regclass, obj_description(k.oid, 'pg_constraint'))
  FROM t JOIN pg_constraint k ON k.conrelid = t.oid
UNION ALL
SELECT t.relname || ' index ' || ic.relname,
       concat_ws(' ', pg_get_indexdef(i.indexrelid), ic.reloptions::text, i.indisreplident, i.indisclustered, i.indisvalid,
                 obj_description(ic.oid, 'pg_class'), (SELECT string_agg(x.attname || '=' || x.attstattarget, ',') FROM pg_attribute x
                                                        WHERE x.attrelid = ic.oid AND x.attstattarget IS NOT NULL))
  FROM t JOIN pg_index i ON i.indrelid = t.oid JOIN pg_class ic ON ic.oid = i.indexrelid
UNION ALL
SELECT t.relname || ' trigger ' || g.tgname, concat_ws(' ', g.tgenabled, pg_get_triggerdef(g.oid))
  FROM t JOIN pg_trigger g ON g.tgrelid = t.oid AND NOT g.tgisinternal
UNION ALL
SELECT t.relname || ' policy ' || p.polname,
       concat_ws(' ', p.polcmd, p.polpermissive, p.polroles::regrole[]::text, pg_get_expr(p.polqual, p.polrelid),
                 pg_get_expr(p.polwithcheck, p.polrelid))
  FROM t JOIN pg_policy p ON p.polrelid = t.oid
UNION ALL
SELECT t.relname || ' sequence ' || s.relname,
       concat_ws(' ', a.attname, d.deptype, pg_get_userbyid(s.relowner), coalesce(s.relacl::text, 'no acl'), q.seqstart, q.seqincrement,
                 q.seqmax, q.seqmin, q.seqcache, q.seqcycle, pg_sequence_last_value(s.oid))
  FROM t JOIN pg_depend d ON d.refclassid = 'pg_class'::regclass AND d.refobjid = t.oid AND d.classid = 'pg_class'::regclass
  JOIN pg_class s ON s.oid = d.objid AND s.relkind = 'S' JOIN pg_sequence q ON q.seqrelid = s.oid
  JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum = d.refobjsubid
UNION ALL
SELECT v.relname || ' view', concat_ws(' ', regexp_replace(pg_get_viewdef(v.oid), '\s+', ' ', 'g'), pg_get_userbyid(v.relowner))
  FROM pg_class v WHERE v.relnamespace = '{s}'::regnamespace AND v.relkind = 'v'
UNION ALL
SELECT 'relations', string_agg(c.relname || ':' || c.relkind::text, ', ' ORDER BY c.relname)
  FROM pg_class c WHERE c.relnamespace = '{s}'::regnamespace
ORDER BY 1;"
}

psql -X -q -d postgres -c "SET client_min_messages = warning" -c "DROP DATABASE IF EXISTS rb_disable_gives_back" >/dev/null
psql -X -q -d postgres -c "SET client_min_messages = warning" \
  -c "DROP ROLE IF EXISTS rb_dgb_reader, rb_dgb_writer, rb_dgb_owner" >/dev/null || exit 1
psql -X -q -d postgres -c "CREATE DATABASE rb_disable_gives_back" \
  -c "CREATE ROLE rb_dgb_reader; CREATE ROLE rb_dgb_writer; CREATE ROLE rb_dgb_owner" >/dev/null || exit 1
setup=$(run public "CREATE EXTENSION pg_rowbranch; CREATE SCHEMA rb_plain; CREATE SCHEMA rb_branched;
GRANT USAGE ON SCHEMA rb_plain, rb_branched TO rb_dgb_reader, rb_dgb_writer, rb_dgb_owner;
GRANT CREATE ON SCHEMA rb_plain, rb_branched TO rb_dgb_owner;
CREATE FUNCTION public.mark() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN NEW.note := coalesce(NEW.note, '') || '+'; RETURN NEW; END \$\$;")
[ -z "$setup" ] || { echo "FAIL setup: $setup"; exit 1; }

enabled="t0 t1 t2 t3 t4 t5 t6 t7"
before="CREATE TABLE t0 (id int CONSTRAINT t0_k PRIMARY KEY, note text);
INSERT INTO t0 VALUES (1, 'a');
CREATE TABLE t1 (id int PRIMARY KEY, note text DEFAULT 'x', other text DEFAULT 'o', third text);
INSERT INTO t1 VALUES (1);
CREATE TABLE t2 (id int PRIMARY KEY, note text);
INSERT INTO t2 VALUES (1, 'a');
GRANT SELECT (id) ON t2 TO rb_dgb_reader;
CREATE TABLE t3 (id int PRIMARY KEY, u int, note text);
INSERT INTO t3 VALUES (1, 1, 'a');
CREATE UNIQUE INDEX t3_u ON t3 (u) WHERE note <> 'x) WHERE ((NOT rb_dead) AND (y';
CREATE TABLE t4 (id int GENERATED ALWAYS AS IDENTITY (START WITH 10) CONSTRAINT t4_key PRIMARY KEY,
  code int GENERATED BY DEFAULT AS IDENTITY, s serial,
  n int CONSTRAINT t4_n_pos CHECK (n > 0) CONSTRAINT t4_n_nn NOT NULL,
  u int CONSTRAINT t4_u_uq UNIQUE DEFERRABLE INITIALLY DEFERRED, v int, w int, e int, note text COLLATE \"C\",
  g text GENERATED ALWAYS AS (note || '!') STORED, h int GENERATED ALWAYS AS (n * 2) VIRTUAL,
  CONSTRAINT t4_vw UNIQUE NULLS NOT DISTINCT (v, w) INCLUDE (n), CONSTRAINT t4_ex EXCLUDE USING btree (e WITH =))
  WITH (fillfactor = 70, autovacuum_enabled = false);
CREATE UNIQUE INDEX t4_expr ON t4 (lower(note) DESC NULLS LAST, w NULLS FIRST) WHERE n > 1;
CREATE INDEX t4_i ON t4 (n DESC, lower(note)) WITH (fillfactor = 80);
ALTER INDEX t4_i ALTER COLUMN 2 SET STATISTICS 30;
ALTER TABLE t4 ALTER COLUMN note SET STATISTICS 50, ALTER COLUMN note SET STORAGE EXTERNAL, ALTER COLUMN v SET (n_distinct = 5);
INSERT INTO t4 (n, u, v, w, e, note) VALUES (1, 1, 1, 1, 1, 'a'), (2, 2, 2, 2, 2, 'b');
COMMENT ON TABLE t4 IS 'table'; COMMENT ON COLUMN t4.note IS 'column'; COMMENT ON CONSTRAINT t4_key ON t4 IS 'key';
COMMENT ON CONSTRAINT t4_u_uq ON t4 IS 'unique'; COMMENT ON CONSTRAINT t4_ex ON t4 IS 'exclusion'; COMMENT ON CONSTRAINT t4_n_pos ON t4 IS 'check';
COMMENT ON INDEX t4_i IS 'index';
CREATE TRIGGER t4_on BEFORE INSERT ON t4 FOR EACH ROW EXECUTE FUNCTION public.mark();
CREATE TRIGGER t4_off BEFORE UPDATE ON t4 FOR EACH ROW EXECUTE FUNCTION public.mark();
CREATE TRIGGER t4_always BEFORE UPDATE OF w ON t4 FOR EACH ROW EXECUTE FUNCTION public.mark();
CREATE TRIGGER t4_replica BEFORE UPDATE OF v ON t4 FOR EACH ROW EXECUTE FUNCTION public.mark();
ALTER TABLE t4 DISABLE TRIGGER t4_off, ENABLE ALWAYS TRIGGER t4_always, ENABLE REPLICA TRIGGER t4_replica;
ALTER TABLE t4 ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
CREATE POLICY t4_p ON t4 USING (n > 0);
CREATE POLICY t4_r ON t4 AS RESTRICTIVE FOR SELECT TO rb_dgb_reader USING (n < 50);
GRANT SELECT, UPDATE (note) ON t4 TO rb_dgb_reader WITH GRANT OPTION; GRANT INSERT ON t4 TO PUBLIC;
ALTER TABLE t4 REPLICA IDENTITY FULL;
ALTER TABLE t4 OWNER TO rb_dgb_owner;
CREATE VIEW v4 AS SELECT id, note, g FROM t4;
CREATE TABLE t5 (id int PRIMARY KEY, note text) WITH (fillfactor = 60);
INSERT INTO t5 VALUES (1, 'a');
CREATE TABLE p6 (id int PRIMARY KEY);
INSERT INTO p6 VALUES (1), (2);
CREATE TABLE t6 (id int PRIMARY KEY, pid int CONSTRAINT t6_fk REFERENCES p6 ON DELETE RESTRICT, qid int);
INSERT INTO t6 VALUES (1, 1, 1);
COMMENT ON CONSTRAINT t6_fk ON t6 IS 'reference';
CREATE TABLE t7 (id int CONSTRAINT t7_k PRIMARY KEY, u int CONSTRAINT t7_u UNIQUE, note text);
CREATE INDEX t7_i ON t7 (note);
INSERT INTO t7 VALUES (1, 1, 'a');"
later="ALTER TABLE t1 ALTER COLUMN note SET DEFAULT 'y', ALTER COLUMN other DROP DEFAULT, ALTER COLUMN third SET DEFAULT 'z';
ALTER TABLE t1 ADD COLUMN fourth text DEFAULT 'f';
ALTER TABLE t4 ADD CONSTRAINT t4_late CHECK (n < 1000);
ALTER TABLE t4 ADD CONSTRAINT t4_late_u UNIQUE (n, e);
CREATE UNIQUE INDEX t4_late_i ON t4 (w) WHERE note <> 'a) WHERE ((NOT rb_dead) AND (b';
CREATE UNIQUE INDEX t4_late_inc ON t4 (code DESC) INCLUDE (v);
ALTER TABLE t4 ALTER COLUMN g SET EXPRESSION AS (note || '?');
COMMENT ON COLUMN t4.n IS 'late'; COMMENT ON CONSTRAINT t4_late ON t4 IS 'late check'; COMMENT ON INDEX t4_expr IS 'late index';
ALTER TABLE t4 DISABLE TRIGGER t4_on;
CREATE POLICY t4_late_p ON t4 FOR UPDATE USING (n < 100);
GRANT DELETE ON t4 TO rb_dgb_writer; REVOKE INSERT ON t4 FROM PUBLIC; GRANT SELECT (note) ON t2 TO rb_dgb_writer;
INSERT INTO t4 (n, u, v, w, e, note) VALUES (3, 3, 3, 3, 3, 'c');
ALTER TABLE t7 RENAME CONSTRAINT t7_k TO t7_k2;
ALTER TABLE t7 RENAME CONSTRAINT t7_u TO t7_u2;
ALTER INDEX t7_i RENAME TO t7_i2;
ALTER TABLE t7 ALTER COLUMN note SET DEFAULT 'late';"

check "setup of the plain twin" "$(succeeds rb_plain "$before")" ok
check "setup of the table to enable" "$(succeeds rb_branched "$before")" ok
check "plain twin and table to enable start equal" "$(fingerprint rb_branched | sed 's/rb_branched/S/g')" "$(fingerprint rb_plain | sed 's/rb_plain/S/g')"
for t in $enabled; do
  check "enable $t" "$(succeeds rb_branched "SELECT rowbranch.enable('$t');")" ok
done
check "tables enabled" "$(outcome rb_branched "SELECT count(*) FROM rowbranch.enabled;")" "8"
check "statements after enable() on the plain twin" "$(succeeds rb_plain "$later")" ok
check "statements after enable() on the enabled tables" "$(succeeds rb_branched "$later")" ok
for t in $enabled; do
  check "disable $t" "$(succeeds rb_branched "SELECT rowbranch.disable('$t');")" ok
done
check "tables enabled after disable()" "$(outcome rb_branched "SELECT count(*) FROM rowbranch.enabled;")" "0"

declare -A plain branched
while IFS='|' read -r key value; do plain[$key]=${value//rb_plain/S}; done < <(fingerprint rb_plain)
while IFS='|' read -r key value; do branched[$key]=${value//rb_branched/S}; done < <(fingerprint rb_branched)
[ ${#plain[@]} -gt 40 ] || { echo "FAIL fingerprint of the plain twin has ${#plain[@]} lines: $(fingerprint rb_plain)"; exit 1; }
for key in $(printf '%s\n' "${!plain[@]}" "${!branched[@]}" | sort -u | tr ' ' '#'); do
  key=${key//#/ }
  check "after disable(): $key" "${branched[$key]-missing}" "${plain[$key]-missing}"
done

while IFS= read -r statement; do
  [ -z "$statement" ] && continue
  check "after disable(): $statement" "$(outcome rb_branched "$statement")" "$(outcome rb_plain "$statement")"
done <<'STATEMENTS'
INSERT INTO t0 VALUES (1, 'b');
INSERT INTO t1 (id) VALUES (2) RETURNING id, note, other, third, fourth;
SET ROLE rb_dgb_reader; SELECT id FROM t2;
SET ROLE rb_dgb_reader; SELECT note FROM t2;
SET ROLE rb_dgb_writer; SELECT note FROM t2;
INSERT INTO t3 VALUES (2, 1, 'b');
INSERT INTO t3 VALUES (3, 1, 'x) WHERE ((NOT rb_dead) AND (y') RETURNING id;
INSERT INTO t4 (n, u, v, w, e, note) VALUES (4, 4, 4, 4, 4, 'd') RETURNING id, code, s, note, g, h;
INSERT INTO t4 (id, n) VALUES (99, 5);
INSERT INTO t4 (n, u, v, w, e, note) VALUES (5, 5, 1, 1, 5, 'e');
INSERT INTO t4 (n, u, v, w, e, note) VALUES (5, 5, 5, 5, 1, 'e');
INSERT INTO t4 (n, u, v, w, e, note) VALUES (2000, 6, 6, 6, 6, 'f');
INSERT INTO t4 (n, u, v, w, e, note) VALUES (6, 6, 6, 1, 6, 'a) WHERE ((NOT rb_dead) AND (b') RETURNING id;
BEGIN; INSERT INTO t4 (n, u, v, w, e, note) VALUES (7, 1, 7, 7, 7, 'g'); UPDATE t4 SET u = 70 WHERE n = 7; COMMIT; SELECT u FROM t4 WHERE n = 7;
UPDATE t4 SET note = note WHERE n = 1 RETURNING note, g;
SET session_replication_role = replica; UPDATE t4 SET v = v, w = w WHERE n = 2 RETURNING note;
SET ROLE rb_dgb_reader; SELECT id, n, note, g, h FROM t4 ORDER BY id;
SET ROLE rb_dgb_owner; SELECT id, n FROM t4 ORDER BY id;
SET ROLE rb_dgb_writer; DELETE FROM t4 WHERE n = 2;
SELECT id, note, g FROM v4 ORDER BY id;
INSERT INTO t5 VALUES (1, 'b');
DELETE FROM p6 WHERE id = 1;
INSERT INTO t6 VALUES (2, 9, 1);
INSERT INTO t6 VALUES (3, 1, 9) RETURNING id;
INSERT INTO t7 VALUES (1, 2, 'b');
INSERT INTO t7 VALUES (2, 1, 'b');
INSERT INTO t7 (id, u) VALUES (3, 3) RETURNING note;
SELECT to_jsonb(r) FROM t1 r ORDER BY id;
SELECT to_jsonb(r) FROM t4 r ORDER BY id;
STATEMENTS

echo "$checked checks"
exit $status
