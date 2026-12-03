#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_statement_triggers" -c "DROP ROLE IF EXISTS rb_st_other" \
  -c "CREATE DATABASE rb_statement_triggers" -c "CREATE ROLE rb_st_other LOGIN"
export PGDATABASE=rb_statement_triggers
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

tables="CREATE TABLE {docs} (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);
INSERT INTO {docs} (id, body) SELECT k, 'b' || k FROM generate_series(1, 4) k;
CREATE TABLE {tags} (id int PRIMARY KEY);
INSERT INTO {tags} VALUES (1), (2);
CREATE TABLE {feeder} (id int);
CREATE TRIGGER feed AFTER INSERT ON {feeder} FOR EACH ROW EXECUTE FUNCTION feed('{docs}');
CREATE TRIGGER t_after AFTER TRUNCATE ON {docs} FOR EACH STATEMENT EXECUTE FUNCTION note();
CREATE TRIGGER t_off BEFORE TRUNCATE ON {docs} FOR EACH STATEMENT EXECUTE FUNCTION note();
ALTER TABLE {docs} DISABLE TRIGGER t_off;"
late="CREATE TRIGGER t_before BEFORE TRUNCATE ON {docs} FOR EACH STATEMENT EXECUTE FUNCTION note();
CREATE TRIGGER t_boom BEFORE TRUNCATE ON {docs} FOR EACH STATEMENT WHEN (current_setting('rb.boom', true) = 'on') EXECUTE FUNCTION boom();
CREATE TRIGGER t_marked AFTER TRUNCATE ON {docs} FOR EACH STATEMENT WHEN (current_setting('rb.mark', true) = 'on') EXECUTE FUNCTION note();
CREATE TRIGGER t_refill AFTER TRUNCATE ON {docs} FOR EACH STATEMENT WHEN (current_setting('rb.refill', true) = 'on') EXECUTE FUNCTION refill();
CREATE TRIGGER s_top AFTER INSERT ON {docs} FOR EACH STATEMENT WHEN (pg_trigger_depth() < 1) EXECUTE FUNCTION note();
CREATE TRIGGER r_top AFTER INSERT ON {docs} FOR EACH ROW WHEN (pg_trigger_depth() < 1) EXECUTE FUNCTION note();
CREATE TRIGGER r_top_update AFTER UPDATE ON {docs} FOR EACH ROW WHEN (pg_trigger_depth() = 0) EXECUTE FUNCTION note();
CREATE TRIGGER s_rev BEFORE UPDATE OF rev ON {docs} FOR EACH STATEMENT EXECUTE FUNCTION note();
CREATE TRIGGER s_body AFTER UPDATE OF body ON {docs} FOR EACH STATEMENT EXECUTE FUNCTION note();
CREATE TRIGGER t_tags_before BEFORE TRUNCATE ON {tags} FOR EACH STATEMENT EXECUTE FUNCTION note();
CREATE TRIGGER t_tags_after AFTER TRUNCATE ON {tags} FOR EACH STATEMENT EXECUTE FUNCTION note();"
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE seen (n serial, what text)" \
  -c "CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS \$\$ DECLARE found int; BEGIN
      EXECUTE format('SELECT count(*) FROM %I', TG_TABLE_NAME) INTO found;
      INSERT INTO seen (what) VALUES (TG_NAME || ' ' || TG_WHEN || ' ' || TG_LEVEL || ' ' || TG_OP || ' ' || found || ' ' || pg_trigger_depth());
      RETURN NULL; END \$\$" \
  -c "CREATE FUNCTION boom() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN RAISE EXCEPTION 'no truncate today'; END \$\$" \
  -c "CREATE FUNCTION refill() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
      EXECUTE format('INSERT INTO %I (id, body) VALUES (100, %L)', TG_TABLE_NAME, 'refill'); RETURN NULL; END \$\$" \
  -c "CREATE FUNCTION feed() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
      EXECUTE format('INSERT INTO %I (id, body) VALUES (\$1, %L)', TG_ARGV[0], 'fed') USING NEW.id; RETURN NULL; END \$\$" \
  -c "$(echo "$tables" | sed 's/{\([a-z]*\)}/\1/g')" -c "$(echo "$tables" | sed 's/{\([a-z]*\)}/\1_p/g')" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['docs', 'tags']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" \
  -c "$(echo "$late" | sed 's/{\([a-z]*\)}/\1/g')" -c "$(echo "$late" | sed 's/{\([a-z]*\)}/\1_p/g')"
check "both tables are enabled" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "2"
seen() { q -c "WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY n) FROM gone"; }
rows() { q -c "SET rowbranch.branch = '${2:-f}'" -c "SELECT string_agg(id || ':' || body || ':' || rev, ',' ORDER BY id) FROM $1"; }
twin() {
  local label=$1 statement=$2 expected=${3:-}
  local branched plain
  branched="$(on f -c "$(echo "$statement" | sed 's/{\([a-z]*\)}/\1/g')"; seen)"
  plain="$(q -c "$(echo "$statement" | sed 's/{\([a-z]*\)}/\1_p/g')"; seen)"
  check "$label: on f as on a plain table" "$branched" "$plain"
  [ -z "$expected" ] || check "$label: what the plain table gives" "$plain" "$expected"
  check "$label: rows on f as on the plain table" "$(rows docs)" "$(rows docs_p)"
}

twin "INSERT at the top" "INSERT INTO {docs} (id, body) VALUES (10, 'a')" \
  "r_top AFTER ROW INSERT 5 1 | s_top AFTER STATEMENT INSERT 5 1"
twin "INSERT made by another table's trigger: WHEN (pg_trigger_depth() < 1) is false" "INSERT INTO {feeder} VALUES (11)" ""
twin "UPDATE OF rev on the rewritten path" "UPDATE {docs} SET rev = rev + 1 WHERE id = 1" \
  "s_rev BEFORE STATEMENT UPDATE 6 1 | r_top_update AFTER ROW UPDATE 6 1"
twin "UPDATE of the key, and UPDATE OF body of no row" "UPDATE {docs} SET id = id + 100 WHERE id = 2; UPDATE {docs} SET body = 'none' WHERE id = 999" \
  "r_top_update AFTER ROW UPDATE 6 1 | s_body AFTER STATEMENT UPDATE 6 1"
twin "MERGE whose UPDATE sets rev" "MERGE INTO {docs} t USING (VALUES (3), (50)) s(id) ON t.id = s.id
  WHEN MATCHED THEN UPDATE SET rev = 9 WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, 'm')" \
  "s_rev BEFORE STATEMENT UPDATE 6 1 | r_top_update AFTER ROW UPDATE 7 1 | r_top AFTER ROW INSERT 7 1 | s_top AFTER STATEMENT INSERT 7 1"
twin "MERGE whose UPDATE sets body matches no row" "MERGE INTO {docs} t USING (VALUES (77)) s(id) ON t.id = s.id
  WHEN MATCHED THEN UPDATE SET body = 'x'" "s_body AFTER STATEMENT UPDATE 7 1"
twin "INSERT ... ON CONFLICT DO UPDATE SET rev" "INSERT INTO {docs} (id, body) VALUES (4, 'up') ON CONFLICT (id) DO UPDATE SET rev = 2"

twin "TRUNCATE: BEFORE sees the rows, AFTER sees none, a disabled trigger and false WHENs do not fire" "TRUNCATE {docs}" \
  "t_before BEFORE STATEMENT TRUNCATE 7 1 | t_after AFTER STATEMENT TRUNCATE 0 1"
q -c "INSERT INTO docs_p (id, body) SELECT k, 'b' || k FROM generate_series(1, 4) k" >/dev/null
on f -c "INSERT INTO docs (id, body) SELECT k, 'b' || k FROM generate_series(1, 4) k" >/dev/null
seen >/dev/null
twin "TRUNCATE refused by a BEFORE trigger keeps the rows and logs nothing" "SET rb.boom = 'on'; TRUNCATE {docs}" \
  "ERROR:  no truncate today
CONTEXT:  PL/pgSQL function boom() line 1 at RAISE"
twin "TRUNCATE with a WHEN that reads a setting" "SET rb.mark = 'on'; TRUNCATE {docs}" \
  "t_before BEFORE STATEMENT TRUNCATE 4 1 | t_after AFTER STATEMENT TRUNCATE 0 1 | t_marked AFTER STATEMENT TRUNCATE 0 1"
twin "an AFTER TRUNCATE trigger that writes the table" "SET rb.refill = 'on'; TRUNCATE {docs}; SELECT count(*) FROM {docs}" \
  "1
t_before BEFORE STATEMENT TRUNCATE 0 1 | t_after AFTER STATEMENT TRUNCATE 0 1"
twin "TRUNCATE ONLY" "TRUNCATE ONLY {docs}" "t_before BEFORE STATEMENT TRUNCATE 1 1 | t_after AFTER STATEMENT TRUNCATE 0 1"
twin "TRUNCATE of two enabled tables" "INSERT INTO {docs} (id, body) VALUES (1, 'one'); TRUNCATE {docs}, {tags}" \
  "r_top AFTER ROW INSERT 1 1 | s_top AFTER STATEMENT INSERT 1 1 | t_before BEFORE STATEMENT TRUNCATE 1 1 | t_tags_before BEFORE STATEMENT TRUNCATE 2 1 | t_after AFTER STATEMENT TRUNCATE 0 1 | t_tags_after AFTER STATEMENT TRUNCATE 0 1"
twin "TRUNCATE in a transaction rolled back to a savepoint" "INSERT INTO {docs} (id, body) VALUES (1, 'one');
  BEGIN; SAVEPOINT s; TRUNCATE {docs}; ROLLBACK TO SAVEPOINT s; COMMIT; SELECT count(*) FROM {docs}" "1
r_top AFTER ROW INSERT 1 1 | s_top AFTER STATEMENT INSERT 1 1"

setup -c "ALTER TABLE docs ENABLE REPLICA TRIGGER t_after" -c "ALTER TABLE docs_p ENABLE REPLICA TRIGGER t_after" \
  -c "ALTER TRIGGER t_before ON docs RENAME TO t_first" -c "ALTER TRIGGER t_before ON docs_p RENAME TO t_first"
twin "TRUNCATE in a replica session fires only the REPLICA trigger" "SET session_replication_role = replica; TRUNCATE {docs}" \
  "t_after AFTER STATEMENT TRUNCATE 0 1"
twin "a renamed trigger fires under its new name, a REPLICA one not in an ordinary session" "INSERT INTO {docs} (id, body) VALUES (1, 'one'); TRUNCATE {docs}" \
  "r_top AFTER ROW INSERT 1 1 | s_top AFTER STATEMENT INSERT 1 1 | t_first BEFORE STATEMENT TRUNCATE 1 1"
setup -c "ALTER TABLE docs DISABLE TRIGGER USER" -c "ALTER TABLE docs_p DISABLE TRIGGER USER"
twin "DISABLE TRIGGER USER" "INSERT INTO {docs} (id, body) VALUES (1, 'one'); TRUNCATE {docs}; UPDATE {docs} SET rev = 1" ""
setup -c "ALTER TABLE docs ENABLE TRIGGER USER" -c "ALTER TABLE docs_p ENABLE TRIGGER USER"

check "TRUNCATE on main fires with main's rows and leaves f's rows" \
  "$(on f -c "INSERT INTO docs (id, body) VALUES (5, 'f5')" >/dev/null; seen >/dev/null
     on main -c "TRUNCATE docs"; seen; rows docs main; rows docs f)" \
  "t_first BEFORE STATEMENT TRUNCATE 4 1 | t_off BEFORE STATEMENT TRUNCATE 4 1 | t_after AFTER STATEMENT TRUNCATE 0 1

5:f5:0"
check "the trigger function sees the table's name" \
  "$(q -c "CREATE FUNCTION named() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO seen (what) VALUES (TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME || ' ' || (TG_RELID = 'docs'::regclass)); RETURN NULL; END \$\$" \
       -c "CREATE TRIGGER t_named AFTER TRUNCATE ON docs FOR EACH STATEMENT EXECUTE FUNCTION named()" \
       -c "ALTER TABLE docs DISABLE TRIGGER t_first" -c "ALTER TABLE docs DISABLE TRIGGER t_after" -c "ALTER TABLE docs DISABLE TRIGGER t_off" \
     && on f -c "TRUNCATE docs" && seen)" "public.docs true"
setup -c "ALTER TABLE docs DISABLE TRIGGER USER" -c "ALTER TABLE docs_p DISABLE TRIGGER USER" \
  -c "CREATE FUNCTION who() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO public.seen (what) VALUES (TG_NAME || ' ' || current_user || ' ' || current_setting('search_path')); RETURN NULL; END \$\$" \
  -c "CREATE TRIGGER t_who BEFORE TRUNCATE ON docs FOR EACH STATEMENT EXECUTE FUNCTION who()" \
  -c "CREATE TRIGGER t_who BEFORE TRUNCATE ON docs_p FOR EACH STATEMENT EXECUTE FUNCTION who()" \
  -c "GRANT TRUNCATE ON docs, docs_p TO rb_st_other" -c "GRANT INSERT ON seen TO rb_st_other" -c "GRANT USAGE ON SEQUENCE seen_n_seq TO rb_st_other"
check "a TRUNCATE trigger runs as the role that truncates, under its search_path, as on a plain table" \
  "$(PGUSER=rb_st_other on f -c "SET search_path = public, pg_temp" -c "TRUNCATE docs"; seen; PGUSER=rb_st_other q -c "SET search_path = public, pg_temp" -c "TRUNCATE docs_p"; seen)" \
  "t_who rb_st_other public, pg_temp
t_who rb_st_other public, pg_temp"
exit $status
