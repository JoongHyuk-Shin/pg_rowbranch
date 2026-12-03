#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_referencing_in_with" -c "CREATE DATABASE rb_referencing_in_with"
export PGDATABASE=rb_referencing_in_with
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ] && [ -n "$3" ] && [[ "$3" != *ERROR* ]]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

tables="CREATE TABLE {shop} (id int PRIMARY KEY, note text);
INSERT INTO {shop} SELECT k, 'n' || k FROM generate_series(1, 12) k;
CREATE TABLE {other} (id int PRIMARY KEY, note text);
INSERT INTO {other} SELECT k, 'o' || k FROM generate_series(1, 12) k;
CREATE TABLE {stock} (id int PRIMARY KEY, note text);
INSERT INTO {stock} SELECT k, 's' || k FROM generate_series(1, 4) k;
CREATE TRIGGER ru AFTER UPDATE ON {shop} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen();
CREATE TRIGGER ri AFTER INSERT ON {shop} REFERENCING NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen();
CREATE TRIGGER rd AFTER DELETE ON {shop} REFERENCING OLD TABLE AS was FOR EACH ROW EXECUTE FUNCTION seen();
CREATE TRIGGER su AFTER UPDATE ON {stock} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen();
CREATE TRIGGER si AFTER INSERT ON {stock} REFERENCING NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen();"
names() { echo "$1" | sed "s/{\([a-z]*\)}/\1$2/g"; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE log (n serial, line text)" \
  -c "CREATE FUNCTION seen() RETURNS trigger LANGUAGE plpgsql AS \$\$ DECLARE w text := '-'; n text := '-'; BEGIN
      IF TG_OP <> 'INSERT' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO w FROM was; END IF;
      IF TG_OP <> 'DELETE' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO n FROM now; END IF;
      INSERT INTO log (line) VALUES (TG_NAME || ' ' || CASE WHEN TG_LEVEL = 'ROW' THEN coalesce(NEW.id, OLD.id)::text ELSE '' END
        || ' was ' || w || ' now ' || n); RETURN NULL; END \$\$" \
  -c "$(names "$tables" "")" -c "$(names "$tables" _p)" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'other', 'stock']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')"
check "three tables enabled before the branch" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "3"

taken() { q -c "WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone"; }
run() { local branch=$1 statement=$2; q -c "SET rowbranch.branch = '$branch'" -c "$statement" | tr '\n' ' '; taken; }
twin() {
  local label=$1 branch=$2 statement=$3 expected=$4
  local plain
  plain=$(run main "$(names "$statement" _p)")
  check "$label: on $branch as on a plain table" "$(run "$branch" "$(names "$statement" "")")" "$plain"
  check "$label: what the plain table logs" "$plain" "$expected"
}

upsert() { echo "INSERT INTO {shop} AS u VALUES $1 ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id"; }
twin "upsert that updates and inserts inside WITH" main "WITH up AS ($(upsert "(1, 'up'), (20, 'new')")) SELECT count(*) FROM up" \
  "2 ru 1 was 1:n1 now 1:upn1 | ri 20 was - now 20:new"
twin "upsert inside WITH" f "WITH up AS ($(upsert "(2, 'up')")) SELECT count(*) FROM up" \
  "1 ru 2 was 2:n2 now 2:upn2"
twin "upsert inside WITH in front of an UPDATE of another table" f \
  "WITH up AS ($(upsert "(10, 'f')")) UPDATE {other} SET note = 'seen' WHERE id IN (SELECT id FROM up) RETURNING id" \
  "10 ru 10 was 10:n10 now 10:fn10"
twin "upsert inside WITH in front of an INSERT into another table" main \
  "WITH up AS ($(upsert "(3, 'w')")) INSERT INTO {other} SELECT id + 100, 'i' FROM up RETURNING id" \
  "103 ru 3 was 3:n3 now 3:wn3"
twin "ON CONFLICT DO NOTHING inside WITH" main \
  "WITH up AS (INSERT INTO {shop} VALUES (22, 'x'), (4, 'y') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up" \
  "1 ri 22 was - now 22:x"
twin "an UPDATE and an upsert of the table in one statement" main \
  "WITH a AS (UPDATE {shop} SET note = 'a' WHERE id = 7 RETURNING id), b AS ($(upsert "(8, 'b')")) SELECT (SELECT count(*) FROM a) + (SELECT count(*) FROM b)" \
  "2 ru 7 was 7:n7,8:n8 now 7:a,8:bn8 | ru 8 was 7:n7,8:n8 now 7:a,8:bn8"
twin "two upserts of the table in one statement" main \
  "WITH a AS ($(upsert "(9, 'a')")), b AS ($(upsert "(25, 'b')")) SELECT (SELECT count(*) FROM a) + (SELECT count(*) FROM b)" \
  "2 ru 9 was 9:n9 now 9:an9 | ri 25 was - now 25:b"
twin "DELETE inside WITH" f "WITH d AS (DELETE FROM {shop} WHERE id IN (5, 11) RETURNING id) SELECT count(*) FROM d" \
  "2 rd 5 was 5:n5,11:n11 now - | rd 11 was 5:n5,11:n11 now -"
twin "MERGE inside WITH" main "WITH m AS (MERGE INTO {shop} t USING (VALUES (6, 'm'), (24, 'm')) s(id, note) ON t.id = s.id
  WHEN MATCHED THEN UPDATE SET note = s.note WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.note) RETURNING t.id) SELECT count(*) FROM m" \
  "2 ru 6 was 6:n6 now 6:m | ri 24 was - now 24:m"
twin "upsert inside WITH under statement triggers" main \
  "WITH up AS (INSERT INTO {stock} AS u VALUES (1, 'up'), (9, 'new') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) SELECT count(*) FROM up" \
  "2 su  was 1:s1 now 1:ups1 | si  was - now 9:new"

check "merge of f" "$(q -v ON_ERROR_STOP=1 -c "SELECT rowbranch.merge('f')" >/dev/null && echo done)" "done"
for table in shop other stock; do
  check "rows of $table after the merge" "$(q -c "SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM $table")" \
    "$(q -c "SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM ${table}_p")"
done
exit $status
