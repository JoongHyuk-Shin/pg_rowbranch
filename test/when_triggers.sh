#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_when_triggers" -c "CREATE DATABASE rb_when_triggers"
export PGDATABASE=rb_when_triggers
q() { psql -X -q -At "$@" 2>&1; }
code() { q -v VERBOSITY=sqlstate "$@" | grep -o 'ERROR: *[0-9A-Z]\{5\}' | grep -o '[0-9A-Z]\{5\}$' | tail -1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

triggers="CREATE TRIGGER w_whole AFTER UPDATE ON :t FOR EACH ROW WHEN (OLD.* IS DISTINCT FROM NEW.*) EXECUTE FUNCTION logit();
CREATE TRIGGER of_code AFTER UPDATE OF code ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER of_g AFTER UPDATE OF g ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER w_sql BEFORE UPDATE ON :t FOR EACH ROW WHEN (is_big(NEW.id)) EXECUTE FUNCTION stamp('+');
CREATE TRIGGER bump_body BEFORE UPDATE OF body, code ON :t FOR EACH ROW EXECUTE FUNCTION bump();
CREATE TRIGGER w_ins AFTER INSERT ON :t FOR EACH ROW WHEN (NEW.g > 3) EXECUTE FUNCTION logit();
CREATE TRIGGER w_del BEFORE DELETE ON :t FOR EACH ROW WHEN (OLD.note IS NOT NULL) EXECUTE FUNCTION logit();"
gens="CREATE TRIGGER of_g AFTER UPDATE OF g ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER w_note AFTER UPDATE ON :t FOR EACH ROW WHEN (NEW.note IS NOT NULL AND NEW IS NOT NULL) EXECUTE FUNCTION logit();
CREATE TRIGGER of_mark AFTER UPDATE OF rb_mark ON :t FOR EACH ROW EXECUTE FUNCTION logit();"
q -v ON_ERROR_STOP=1 >/dev/null <<SQL || { echo "FAIL setup"; exit 1; }
CREATE EXTENSION pg_rowbranch;
CREATE TABLE log (tbl text, what text, id int, body text);
CREATE FUNCTION is_big(k int) RETURNS boolean LANGUAGE sql AS 'SELECT k >= 3';
CREATE FUNCTION logit() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO log VALUES (TG_TABLE_NAME, TG_NAME || ' ' || TG_OP, coalesce(NEW.id, OLD.id), coalesce(NEW.body, OLD.body)); RETURN NULL; END \$\$;
CREATE FUNCTION stamp() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN NEW.note := coalesce(NEW.note, '') || TG_ARGV[0]; RETURN NEW; END \$\$;
CREATE FUNCTION bump() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN NEW.rev := OLD.rev + 1; RETURN NEW; END \$\$;
CREATE TABLE items (junk int, id int PRIMARY KEY, code text UNIQUE, body text NOT NULL, rev int NOT NULL DEFAULT 0, note text,
  g int GENERATED ALWAYS AS (length(body)) STORED);
ALTER TABLE items DROP COLUMN junk;
CREATE TABLE items_f (LIKE items INCLUDING ALL);
CREATE TABLE items_main (LIKE items INCLUDING ALL);
CREATE TABLE gens (id int PRIMARY KEY, body text NOT NULL, note text, g int GENERATED ALWAYS AS (length(body)) STORED, rb_mark text);
CREATE TABLE gens_f (LIKE gens INCLUDING ALL);
INSERT INTO items (id, code, body) SELECT k, 'c' || k, 'b' || k FROM generate_series(1, 9) k;
INSERT INTO items_f SELECT id, code, body FROM items;
INSERT INTO items_main SELECT id, code, body FROM items;
INSERT INTO gens (id, body) SELECT k, 'b' || k FROM generate_series(1, 4) k;
INSERT INTO gens_f SELECT id, body FROM gens;
\set t items
$triggers
\set t items_f
$triggers
\set t items_main
$triggers
\set t gens
$gens
\set t gens_f
$gens
SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'gens']::regclass[]) t;
SQL
check "both tables are enabled" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "2"
q -c "SELECT rowbranch.create_branch('f')" >/dev/null

same() {
  local branch=$1 twin=$2 table=$3 sql=$4 plain enabled
  plain=$(q -v VERBOSITY=sqlstate -c "${sql//\{t\}/$twin}")
  enabled=$(q -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$branch'" -c "${sql//\{t\}/$table}")
  check "on $branch: $sql" "$enabled" "$plain"
}
for branch in f main; do
  same "$branch" "items_$branch" items "UPDATE {t} SET code = code || 'x' WHERE id = 1 RETURNING rev, note"
  same "$branch" "items_$branch" items "UPDATE {t} SET code = code WHERE id = 2 RETURNING rev, note"
  same "$branch" "items_$branch" items "UPDATE {t} SET body = body || '!' WHERE id = 3 RETURNING rev, note, g"
  same "$branch" "items_$branch" items "UPDATE {t} SET note = 'n' WHERE id = 4 RETURNING rev, note"
  same "$branch" "items_$branch" items "UPDATE {t} SET note = note WHERE id = 4 RETURNING rev, note"
done
same f items_f items "MERGE INTO {t} USING (VALUES (5)) v(k) ON id = k WHEN MATCHED THEN UPDATE SET body = 'm' RETURNING rev, note"
same f items_f items "MERGE INTO {t} USING (VALUES (6), (7)) v(k) ON id = k WHEN MATCHED AND k = 6 THEN UPDATE SET note = 'm6' WHEN MATCHED THEN UPDATE SET code = 'm7' RETURNING id, rev, note"
same f items_f items "UPDATE {t} SET id = id + 100 WHERE id = 8 RETURNING id, rev, note"
same f items_f items "UPDATE {t} t SET body = t.body || '?' FROM (VALUES (9)) v(k) WHERE t.id = v.k RETURNING t.rev, t.note"
same f items_f items "INSERT INTO {t} (id, code, body) VALUES (20, 'c20', 'bb'), (21, 'c21', 'bbbb') RETURNING id"
same f items_f items "DELETE FROM {t} WHERE id IN (2, 4, 20) RETURNING id"
same f gens_f gens "UPDATE {t} SET note = 'x' WHERE id = 1 RETURNING g"
same f gens_f gens "UPDATE {t} SET body = body WHERE id = 2 RETURNING g"
same f gens_f gens "UPDATE {t} SET body = 'longer', note = 'y' WHERE id = 3 RETURNING g"
same f gens_f gens "UPDATE {t} SET note = NULL WHERE id = 3 RETURNING g"
same f gens_f gens "UPDATE {t} SET rb_mark = 'm' WHERE id = 4 RETURNING g"
for branch in f main; do
  same "$branch" "items_$branch" items "SELECT id, code, body, rev, note, g FROM {t} ORDER BY id"
done
check "the triggers logged the same rows as on the plain tables" \
  "$(q -c "SELECT what || ' ' || id || ' ' || body || ' ' || count(*) FROM log WHERE tbl IN ('items', 'gens') GROUP BY what, id, body ORDER BY 1")" \
  "$(q -c "SELECT what || ' ' || id || ' ' || body || ' ' || count(*) FROM log WHERE tbl IN ('items_f', 'items_main', 'gens_f') GROUP BY what, id, body ORDER BY 1")"
check "UPDATE OF a generated column fired for the two SETs of its input column only" \
  "$(q -c "SELECT count(*) FROM log WHERE tbl = 'gens' AND what = 'of_g UPDATE'")" "2"
check "a WHEN naming a storage column is refused, as a column a plain table lacks" \
  "$(code -c "CREATE TRIGGER x BEFORE UPDATE ON items FOR EACH ROW WHEN (NEW.rb_seq > 0) EXECUTE FUNCTION stamp('x')")" "42703"
check "an UPDATE OF naming a storage column is refused" \
  "$(code -c "CREATE TRIGGER x AFTER UPDATE OF rb_dead ON items FOR EACH ROW EXECUTE FUNCTION logit()")" "42703"
check "nothing was made" "$(q -c "SELECT count(*) FROM pg_trigger WHERE tgname = 'x'")" "0"

cascaded="CREATE TRIGGER of_team AFTER UPDATE OF team_id ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER of_body AFTER UPDATE OF body ON :t FOR EACH ROW EXECUTE FUNCTION logit();
CREATE TRIGGER w_null AFTER UPDATE ON :t FOR EACH ROW WHEN (NEW.team_id IS NULL) EXECUTE FUNCTION logit();"
q -v ON_ERROR_STOP=1 >/dev/null <<SQL || { echo "FAIL cascade setup"; status=1; }
SELECT rowbranch.drop_branch('f');
CREATE TABLE teams (id int PRIMARY KEY);
CREATE TABLE members (id int PRIMARY KEY, team_id int REFERENCES teams ON UPDATE CASCADE ON DELETE SET NULL, body text);
CREATE TABLE teams_k (id int PRIMARY KEY);
CREATE TABLE members_k (id int PRIMARY KEY, team_id int REFERENCES teams_k ON UPDATE CASCADE ON DELETE SET NULL, body text);
INSERT INTO teams VALUES (1), (2), (3);
INSERT INTO teams_k SELECT id FROM teams;
INSERT INTO members VALUES (10, 1, 'm10'), (20, 2, 'm20'), (21, 2, 'm21'), (30, 3, 'm30');
INSERT INTO members_k SELECT * FROM members;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['teams', 'members']::regclass[]) t;
SELECT rowbranch.create_branch('k');
\set t members
$cascaded
\set t members_k
$cascaded
SQL
same k teams_k teams "UPDATE {t} SET id = 20 WHERE id = 2 RETURNING id"
same k teams_k teams "DELETE FROM {t} WHERE id = 3 RETURNING id"
same k members_k members "SELECT id, team_id, body FROM {t} ORDER BY id"
check "rows a foreign key's action changed fired the same triggers as on plain tables" \
  "$(q -c "SELECT what || ' ' || id FROM log WHERE tbl = 'members' ORDER BY 1")" \
  "$(q -c "SELECT what || ' ' || id FROM log WHERE tbl = 'members_k' ORDER BY 1")"
check "on plain tables the actions fired UPDATE OF team_id for each row and WHEN for the row set to null" \
  "$(q -c "SELECT string_agg(what || ' ' || id, ', ' ORDER BY what, id) FROM log WHERE tbl = 'members_k'")" \
  "of_team UPDATE 20, of_team UPDATE 21, of_team UPDATE 30, w_null UPDATE 30"

psql -X -q -d postgres -c "DROP DATABASE rb_when_triggers"
exit $status
