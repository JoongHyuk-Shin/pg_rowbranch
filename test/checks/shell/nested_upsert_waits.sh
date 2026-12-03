#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_nested_upsert_waits" -c "CREATE DATABASE rb_nested_upsert_waits"
export PGDATABASE=rb_nested_upsert_waits
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ -n "$3" ] && [ "$2" = "$3" ] && [[ "$3" != *ERROR* ]]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

tables="CREATE TABLE rs{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER r AFTER UPDATE ON rs{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('rows');
CREATE TABLE st{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER b BEFORE INSERT OR UPDATE ON st{p} FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');
CREATE TRIGGER a AFTER INSERT OR UPDATE ON st{p} FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');
CREATE TABLE tt{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER ru AFTER UPDATE ON tt{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('tables');
CREATE TRIGGER ri AFTER INSERT ON tt{p} REFERENCING NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('tables');
CREATE TRIGGER su AFTER UPDATE ON tt{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');
CREATE TRIGGER si AFTER INSERT ON tt{p} REFERENCING NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');
CREATE TABLE tu{p} (id int PRIMARY KEY, code text UNIQUE, note text);
CREATE TRIGGER ru AFTER UPDATE ON tu{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('tables');
CREATE TRIGGER si AFTER INSERT ON tu{p} REFERENCING NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');"
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE log (n serial, who text, line text)" \
  -c "CREATE FUNCTION seen() RETURNS trigger LANGUAGE plpgsql AS \$\$ DECLARE w text := '-'; v text := '-'; BEGIN
      IF TG_ARGV[0] = 'tables' AND TG_OP = 'UPDATE' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO w FROM was; END IF;
      IF TG_ARGV[0] = 'tables' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO v FROM now; END IF;
      INSERT INTO log (who, line) VALUES (current_setting('rb.who', true), TG_NAME || ' ' || TG_WHEN || ' ' || TG_OP || ' ' || TG_LEVEL
        || CASE WHEN TG_LEVEL = 'ROW' THEN ' ' || coalesce(NEW.id, OLD.id) ELSE '' END || ' was ' || w || ' now ' || v);
      RETURN NULL; END \$\$" \
  -c "${tables//\{p\}/}" -c "${tables//\{p\}/_p}"
for t in rs st tt rs_p st_p tt_p; do setup -c "INSERT INTO $t SELECT k, 'n' || k FROM generate_series(1, 60) k"; done
for t in tu tu_p; do setup -c "INSERT INTO $t SELECT k, 'c' || k, 'n' || k FROM generate_series(1, 60) k"; done
setup -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['rs', 'st', 'tt', 'tu']::regclass[]) t" -c "SELECT rowbranch.create_branch('f')" \
  -c "SET rowbranch.branch = 'f'" -c "UPDATE rs SET note = note WHERE id IN (3, 23, 43)" \
  -c "UPDATE st SET note = note WHERE id IN (3, 23, 43)" -c "UPDATE tt SET note = note WHERE id IN (3, 23, 43)" \
  -c "UPDATE tu SET note = note WHERE id IN (3, 23, 43)" -c "DELETE FROM log"
check "four tables enabled before the branch" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "4"

update="WITH up AS (INSERT INTO {t} AS u VALUES ({k}, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up"
nothing="WITH up AS (INSERT INTO {t} AS u VALUES ({k}, 'up') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up"
by_code="WITH up AS (INSERT INTO {t} AS u VALUES ({k}, 'c{k}', 'up') ON CONFLICT (code) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up"

uptime_ms() { local up; read -r up _ < /proc/uptime; echo $((10#${up/./} * 10)); }
fill() { local text=${1//\{t\}/$2}; echo "${text//\{k\}/$3}"; }
race() {
  local branch=$1 table=$2 key=$3 first=$4 second=$5 started finished said code returned
  q -c "SET rowbranch.branch = '$branch'" -c "SET rb.who = 'first'" -c "BEGIN" -c "$(fill "$first" "$table" "$key")" \
    -c "SELECT pg_sleep(1.5)" -c "COMMIT" >/dev/null &
  sleep 0.4
  started=$(uptime_ms)
  said=$(q -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$branch'" -c "SET rb.who = 'second'" -c "$(fill "$second" "$table" "$key")")
  finished=$(uptime_ms)
  wait
  code=$(echo "$said" | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1)
  returned=$(echo "$said" | grep -v 'ERROR' | paste -sd,)
  if [ $((finished - started)) -ge 700 ]; then echo -n "waited"; else echo -n "at once"; fi
  echo -n " returned [$returned] ${code:-ok} row "
  q -c "SET rowbranch.branch = '$branch'" -c "SELECT coalesce(string_agg(id || ':' || note, ','), 'none') FROM $table WHERE id = $key" | tr -d '\n'
  echo -n " second's triggers "
  q -c "WITH gone AS (DELETE FROM log RETURNING n, who, line) SELECT coalesce(string_agg(line, ' | ' ORDER BY n) FILTER (WHERE who = 'second'), '')
        FROM gone"
}
pair() {
  local label=$1 table=$2 base=$3 first=$4 second=$5 compared=${6:-all} branch key kind plain enabled
  for spot in "main $((base + 1)) an existing key on main" "main $((base + 101)) a new key on main" \
              "f $((base + 2)) a key f inherits" "f $((base + 3)) a key f wrote before" "f $((base + 102)) a new key on f"; do
    read -r branch key kind <<< "$spot"
    plain=$(race "$branch" "${table}_p" "$key" "$first" "$second")
    enabled=$(race "$branch" "$table" "$key" "$first" "$second")
    if [ "$compared" = results ]; then plain="${plain#* returned}" enabled="${enabled#* returned}"; fi
    check "$label on $table, $kind: as on a plain table" "$enabled" "$plain"
  done
}

pair "two nested DO UPDATE" rs 0 "$update" "$update"
pair "two nested DO UPDATE" st 0 "$update" "$update"
pair "two nested DO UPDATE" tt 0 "$update" "$update"
pair "two nested DO UPDATE on a unique column" tu 0 "$by_code" "$by_code"
pair "two nested DO NOTHING" st 20 "$nothing" "$nothing"
pair "two nested DO NOTHING" tt 20 "$nothing" "$nothing"
pair "nested DO UPDATE, then nested DO NOTHING (results, rows and triggers; a DO NOTHING on a row another session updates does not wait, at the top level too)" \
  tt 40 "$update" "$nothing" results

check "the waiting DO UPDATE on an existing key of main reads the committed row in its transition tables" \
  "$(race main tt 51 "$update" "$update")" \
  "waited returned [1] ok row 51:upupn51 second's triggers ru AFTER UPDATE ROW 51 was 51:upn51 now 51:upupn51 | su AFTER UPDATE STATEMENT was 51:upn51 now 51:upupn51 | si AFTER INSERT STATEMENT was - now "
check "the waiting DO UPDATE on a new key of f updates the first session's row, also in its transition tables" \
  "$(race f tt 152 "$update" "$update")" \
  "waited returned [1] ok row 152:upup second's triggers ru AFTER UPDATE ROW 152 was 152:up now 152:upup | su AFTER UPDATE STATEMENT was 152:up now 152:upup | si AFTER INSERT STATEMENT was - now "
check "the waiting DO UPDATE fires the statement triggers once each" \
  "$(race f st 52 "$update" "$update")" \
  "waited returned [1] ok row 52:upupn52 second's triggers b BEFORE INSERT STATEMENT was - now - | b BEFORE UPDATE STATEMENT was - now - | a AFTER UPDATE STATEMENT was - now - | a AFTER INSERT STATEMENT was - now -"
check "the waiting DO NOTHING on a new key of main skips the first session's row" \
  "$(race main tt 153 "$nothing" "$nothing")" \
  "waited returned [0] ok row 153:up second's triggers si AFTER INSERT STATEMENT was - now "

exit $status
