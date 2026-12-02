#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_transition_tables" -c "CREATE DATABASE rb_transition_tables"
export PGDATABASE=rb_transition_tables
q() { psql -X -q -At "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

tables="CREATE TABLE {teams} (id int PRIMARY KEY);
CREATE TABLE {docs} (id int PRIMARY KEY, team_id int REFERENCES {teams} (id), body text NOT NULL);
INSERT INTO {teams} VALUES (1), (2);
INSERT INTO {docs} SELECT k, 1, 'b' || k FROM generate_series(1, 6) k;
CREATE TRIGGER s_ins AFTER INSERT ON {docs} REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables();"
late="CREATE TRIGGER r_a AFTER UPDATE ON {docs} FOR EACH ROW EXECUTE FUNCTION note_row();
CREATE TRIGGER r_b AFTER UPDATE ON {docs} REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH ROW EXECUTE FUNCTION log_tables();
CREATE TRIGGER s_upd AFTER UPDATE ON {docs} REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables();
CREATE TRIGGER s_del AFTER DELETE ON {docs} REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables();"
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE seen (n serial, what text)" \
  -c "CREATE FUNCTION log_tables() RETURNS trigger LANGUAGE plpgsql AS \$\$ DECLARE added text := ''; removed text := ''; who text := ''; BEGIN
      IF TG_OP <> 'DELETE' THEN SELECT coalesce(string_agg(id || ':' || team_id || ':' || body, ',' ORDER BY id), '') INTO added FROM new_rows; END IF;
      IF TG_OP <> 'INSERT' THEN SELECT coalesce(string_agg(id || ':' || team_id || ':' || body, ',' ORDER BY id), '') INTO removed FROM old_rows; END IF;
      IF TG_LEVEL = 'ROW' THEN who := ' ' || NEW.id; END IF;
      INSERT INTO seen (what) VALUES (TG_NAME || ' ' || TG_LEVEL || ' ' || TG_OP || who || ' [' || added || '] [' || removed || ']'); RETURN NULL; END \$\$" \
  -c "CREATE FUNCTION note_row() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN INSERT INTO seen (what) VALUES (TG_NAME || ' ' || TG_OP || ' ' || NEW.id); RETURN NULL; END \$\$" \
  -c "$(echo "$tables" | sed 's/{\([a-z]*\)}/\1/g')" -c "$(echo "$tables" | sed 's/{\([a-z]*\)}/\1_p/g')" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['teams', 'docs']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" \
  -c "$(echo "$late" | sed 's/{\([a-z]*\)}/\1/g')" -c "$(echo "$late" | sed 's/{\([a-z]*\)}/\1_p/g')"
seen() { q -c "WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT string_agg(what, ' | ' ORDER BY what) || ' / ' || string_agg(split_part(what, ' ', 1), ',' ORDER BY n) FROM gone"; }
plan() { on f -c "EXPLAIN (COSTS OFF) $(echo "$1" | sed 's/{docs}/docs/g')" | grep -c "Insert on data_"; }
twin() {
  local label=$1 statement=$2 expected=${3:-}
  local branched plain
  branched=$(on f -c "$(echo "$statement" | sed 's/{docs}/docs/g')" >/dev/null; seen)
  plain=$(q -c "$(echo "$statement" | sed 's/{docs}/docs_p/g')" >/dev/null; seen)
  check "$label: logged on f as on a plain table" "$branched" "$plain"
  [ -z "$expected" ] || check "$label: what the plain table logs" "$plain" "$expected"
}

update_body="UPDATE {docs} SET body = body || '+' WHERE id IN (1, 2, 10)"
update_reference="UPDATE {docs} SET team_id = 2 WHERE id IN (2, 5)"
update_team="UPDATE {docs} SET team_id = 2 WHERE id IN (3, 4) RETURNING WITH (OLD AS was) was.id"
inside_with="WITH w AS (DELETE FROM {docs} WHERE id IN (5, 11) RETURNING id) SELECT count(*) FROM w"
check "the UPDATE of body and of team_id are rewritten onto the storage table, one with RETURNING WITH and the DELETE inside WITH are not" \
  "$(plan "$update_body") $(plan "$update_reference") $(plan "$update_team") $(plan "$inside_with")" "1 1 0 0"

twin "INSERT under a statement trigger made before enable()" "INSERT INTO {docs} VALUES (10, 1, 'n10'), (11, 2, 'n11')" \
  "s_ins STATEMENT INSERT [10:1:n10,11:2:n11] [] / s_ins"
twin "UPDATE rewritten onto the storage table" "$update_body"
twin "UPDATE of a referencing column rewritten onto the storage table" "$update_reference"
twin "the same rows set back" "UPDATE {docs} SET team_id = 1 WHERE id IN (2, 5)"
twin "UPDATE through the extension's row triggers" "$update_team" \
  "r_a UPDATE 3 | r_a UPDATE 4 | r_b ROW UPDATE 3 [3:2:b3,4:2:b4] [3:1:b3,4:1:b4] | r_b ROW UPDATE 4 [3:2:b3,4:2:b4] [3:1:b3,4:1:b4] | s_upd STATEMENT UPDATE [3:2:b3,4:2:b4] [3:1:b3,4:1:b4] / r_a,r_b,r_a,r_b,s_upd"
twin "DELETE inside WITH" "$inside_with" "s_del STATEMENT DELETE [] [5:1:b5,11:2:n11] / s_del"
twin "INSERT ... ON CONFLICT DO UPDATE" "INSERT INTO {docs} VALUES (6, 1, 'up'), (12, 1, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body"
twin "UPDATE of no row" "UPDATE {docs} SET body = 'none' WHERE id = 99" "s_upd STATEMENT UPDATE [] [] / s_upd"
twin "MERGE that deletes, updates and inserts" "MERGE INTO {docs} t USING (VALUES (1, NULL), (2, 'm2'), (20, 'm20')) s(id, body) ON t.id = s.id
  WHEN MATCHED AND s.body IS NULL THEN DELETE WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT VALUES (s.id, 1, s.body)" \
  "r_a UPDATE 2 | r_b ROW UPDATE 2 [2:1:m2] [2:1:b2+] | s_del STATEMENT DELETE [] [1:1:b1+] | s_ins STATEMENT INSERT [20:1:m20] [] | s_upd STATEMENT UPDATE [2:1:m2] [2:1:b2+] / r_a,r_b,s_del,s_upd,s_ins"
check "rows on f and on the plain table" "$(on f -c "SELECT string_agg(id || ':' || team_id || ':' || body, ',' ORDER BY id) FROM docs")" \
  "$(q -c "SELECT string_agg(id || ':' || team_id || ':' || body, ',' ORDER BY id) FROM docs_p")"
exit $status
