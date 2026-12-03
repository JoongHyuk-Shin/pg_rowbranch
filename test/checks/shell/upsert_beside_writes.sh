#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_upsert_beside_writes" -c "CREATE DATABASE rb_upsert_beside_writes"
export PGDATABASE=rb_upsert_beside_writes
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1; }
status=0
check() { if [ -n "$3" ] && [ "$2" = "$3" ] && [[ "$3" != *psql:* ]]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }

tables="CREATE TABLE rs{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER r AFTER UPDATE ON rs{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('rows');
CREATE TABLE st{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER b BEFORE INSERT OR UPDATE OR DELETE ON st{p} FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');
CREATE TRIGGER a AFTER INSERT OR UPDATE OR DELETE ON st{p} FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');
CREATE TABLE tt{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER b BEFORE INSERT OR UPDATE OR DELETE ON tt{p} FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');
CREATE TRIGGER ru AFTER UPDATE ON tt{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('tables');
CREATE TRIGGER ri AFTER INSERT ON tt{p} REFERENCING NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION seen('tables');
CREATE TRIGGER rd AFTER DELETE ON tt{p} REFERENCING OLD TABLE AS was FOR EACH ROW EXECUTE FUNCTION seen('tables');
CREATE TRIGGER su AFTER UPDATE ON tt{p} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');
CREATE TRIGGER si AFTER INSERT ON tt{p} REFERENCING NEW TABLE AS now FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');
CREATE TRIGGER sd AFTER DELETE ON tt{p} REFERENCING OLD TABLE AS was FOR EACH STATEMENT EXECUTE FUNCTION seen('tables');
CREATE TABLE ar{p} (id int PRIMARY KEY, note text);
CREATE TRIGGER r AFTER INSERT OR UPDATE OR DELETE ON ar{p} FOR EACH ROW EXECUTE FUNCTION seen('rows');
CREATE TRIGGER s AFTER INSERT OR UPDATE OR DELETE ON ar{p} FOR EACH STATEMENT EXECUTE FUNCTION seen('rows');"
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE log (n serial, line text)" \
  -c "CREATE FUNCTION seen() RETURNS trigger LANGUAGE plpgsql AS \$\$ DECLARE w text := '-'; n text := '-'; BEGIN
      IF TG_ARGV[0] = 'tables' AND TG_OP <> 'INSERT' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO w FROM was; END IF;
      IF TG_ARGV[0] = 'tables' AND TG_OP <> 'DELETE' THEN SELECT coalesce(string_agg(id || ':' || note, ',' ORDER BY id), '') INTO n FROM now; END IF;
      INSERT INTO log (line) VALUES (TG_NAME || ' ' || TG_WHEN || ' ' || TG_OP || ' ' || CASE WHEN TG_LEVEL = 'ROW' THEN coalesce(NEW.id, OLD.id)::text ELSE 's' END
        || CASE WHEN TG_ARGV[0] = 'tables' THEN ' was ' || w || ' now ' || n ELSE '' END); RETURN NULL; END \$\$" \
  -c "${tables//\{p\}/}" -c "${tables//\{p\}/_p}" -c "${tables//\{p\}/_q}"
for table in rs st tt ar; do
  for copy in "$table" "${table}_p" "${table}_q"; do setup -c "INSERT INTO $copy SELECT k, 'n' || k FROM generate_series(1, 99) k"; done
done
setup -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['rs', 'st', 'tt', 'ar']::regclass[]) t" -c "SELECT rowbranch.create_branch('f')"
for table in rs st tt ar; do
  setup -c "SET rowbranch.branch = 'f'" -c "UPDATE $table SET note = note WHERE id BETWEEN 21 AND 29"
  for copy in "$table" "${table}_p" "${table}_q"; do setup -c "CREATE VIEW ${copy}_v AS SELECT * FROM $copy"; done
done
check "four tables enabled before the branch" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "4"
q -c "TRUNCATE log" >/dev/null

twin_of() { if [ "$1" = main ]; then echo "$2_p"; else echo "$2_q"; fi; }
taken() { q -c "WITH gone AS (DELETE FROM log RETURNING n, line) SELECT string_agg(line, ' | ' ORDER BY n) FROM gone"; }
run() { local branch=$1 statement=$2 order=${3:-exact} out log
  out=$(q -c "SET rowbranch.branch = '$branch'" -c "$statement")
  log=$(q -c "WITH gone AS (DELETE FROM log RETURNING n, line) SELECT line FROM gone ORDER BY n")
  if [ "$order" = sorted ]; then out=$(sort <<<"$out"); log=$(sort <<<"$log"); fi
  echo "$(tr '\n' ' ' <<<"$out")$(sed ':a;N;$!ba;s/\n/ | /g' <<<"$log")"; }
rows() { local branch=$1 table=$2 scope=$3
  q -c "SET rowbranch.branch = '$branch'" -c "SELECT string_agg(id || ':' || note, ',' ORDER BY id) FROM $table
    WHERE '$scope' = 'main' OR id BETWEEN 21 AND 29 OR id BETWEEN 41 AND 99 OR id >= 200"; }
twin() {
  local label=$1 branch=$2 table=$3 statement=$4
  local plain order=exact
  plain=$(twin_of "$branch" "$table")
  [ "$branch" = f ] && order=sorted
  check "$label, $table on $branch: result and triggers as on a plain table ($order)" "$(run "$branch" "${statement//\{t\}/$table}" "$order")" \
    "$(run main "${statement//\{t\}/$plain}" "$order")"
  check "$label, $table on $branch: rows as on a plain table" "$(rows "$branch" "$table" "$branch")" "$(rows main "$plain" "$branch")"
}
upsert() { echo "INSERT INTO {t} AS u VALUES $1 ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note"; }
shapes() {
  local branch=$1 table=$2 k=$3 kind=$4
  twin "upsert beside an UPDATE that matches no row ($kind)" "$branch" "$table" \
    "WITH empty AS (UPDATE {t} SET note = note WHERE id = -1 RETURNING id), up AS ($(upsert "($k, 'up')") RETURNING id, note) SELECT up.id, up.note FROM up"
  twin "upsert under a DELETE that matches no row ($kind)" "$branch" "$table" \
    "WITH gone AS (DELETE FROM {t} WHERE id = -1 RETURNING id) $(upsert "($((k + 1)), 'up')") RETURNING u.id, u.note"
  twin "upsert beside a second upsert ($kind)" "$branch" "$table" \
    "WITH side AS (INSERT INTO {t} AS s VALUES ($((k + 2)), 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS ($(upsert "($((k + 3)), 'up')") RETURNING id, note) SELECT up.id, up.note FROM up"
}
mixed() {
  local branch=$1 table=$2 o=$3 n=$4
  twin "an UPDATE of two rows and an upsert that updates and inserts" "$branch" "$table" \
    "WITH a AS (UPDATE {t} SET note = 'a' WHERE id IN ($o, $((o + 1))) RETURNING id), b AS ($(upsert "($((o + 2)), 'b'), ($n, 'b')") RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b)"
  twin "an upsert and then an UPDATE of two rows" "$branch" "$table" \
    "WITH b AS ($(upsert "($((o + 3)), 'b'), ($((n + 1)), 'b')") RETURNING id), a AS (UPDATE {t} SET note = 'a' WHERE id IN ($((o + 4)), $((o + 5))) RETURNING id) SELECT (SELECT count(*) FROM b), (SELECT count(*) FROM a)"
  twin "a DELETE of two rows under an upsert that updates and inserts" "$branch" "$table" \
    "WITH d AS (DELETE FROM {t} WHERE id IN ($((o + 6)), $((o + 7))) RETURNING id) $(upsert "($((o + 8)), 'b'), ($((n + 2)), 'b')") RETURNING u.id"
  twin "an INSERT and an upsert that updates and inserts" "$branch" "$table" \
    "WITH i AS (INSERT INTO {t} VALUES ($((n + 3)), 'i') RETURNING id), b AS ($(upsert "($((o + 9)), 'b'), ($((n + 4)), 'b')") RETURNING id) SELECT (SELECT count(*) FROM i), (SELECT count(*) FROM b)"
  twin "two upserts that update and insert" "$branch" "$table" \
    "WITH a AS ($(upsert "($((o + 10)), 'a'), ($((n + 5)), 'a')") RETURNING id), b AS ($(upsert "($((o + 11)), 'b'), ($((n + 6)), 'b')") RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b)"
  twin "an upsert under a top-level UPDATE" "$branch" "$table" \
    "WITH b AS ($(upsert "($((o + 12)), 'b'), ($((n + 7)), 'b')") RETURNING id) UPDATE {t} SET note = 'a' WHERE id IN ($((o + 13)), $((o + 14))) RETURNING id"
  twin "an upsert under a top-level DELETE" "$branch" "$table" \
    "WITH b AS ($(upsert "($((o + 15)), 'b'), ($((n + 8)), 'b')") RETURNING id) DELETE FROM {t} WHERE id IN ($((o + 16)), $((o + 17))) RETURNING id"
  twin "an upsert under a top-level upsert of other keys" "$branch" "$table" \
    "WITH b AS ($(upsert "($((o + 18)), 'b'), ($((n + 9)), 'b')") RETURNING id) $(upsert "($((o + 19)), 'c'), ($((n + 10)), 'c')") RETURNING u.id"
  twin "an UPDATE through a plain view over the table and an upsert" "$branch" "$table" \
    "WITH a AS (UPDATE {t}_v SET note = 'v' WHERE id IN ($((o + 20)), $((o + 21))) RETURNING id), b AS ($(upsert "($((o + 22)), 'b'), ($((n + 11)), 'b')") RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b)"
  twin "a MERGE that updates and inserts and an upsert" "$branch" "$table" \
    "WITH m AS (MERGE INTO {t} t USING (VALUES ($((o + 23)), 'm'), ($((n + 12)), 'm')) s(id, note) ON t.id = s.id WHEN MATCHED THEN UPDATE SET note = s.note WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.note) RETURNING t.id), b AS ($(upsert "($((o + 24)), 'b'), ($((n + 13)), 'b')") RETURNING id) SELECT (SELECT count(*) FROM m), (SELECT count(*) FROM b)"
}

for table in rs st tt ar; do
  shapes main "$table" 1 "existing keys on main"
  shapes main "$table" 101 "new keys on main"
  shapes f "$table" 41 "keys f inherits"
  shapes f "$table" 21 "keys f wrote before"
  shapes f "$table" 201 "new keys on f"
  q -c "TRUNCATE log" >/dev/null
done
for table in rs st tt ar; do
  mixed main "$table" 5 120
  mixed f "$table" 50 220
done

raced() { local branch=$1 first=$2 second=$3 out
  q -c "SET rowbranch.branch = '$branch'" -c "BEGIN" -c "$first" -c "SELECT pg_sleep(1.5)" -c "COMMIT" >/dev/null &
  sleep 0.5
  out=$(q -c "SET rowbranch.branch = '$branch'" -c "$second" | tr '\n' ' ')
  wait
  echo "$out"; }
for table in st tt ar; do
  for keyed in "main 30 an existing key on main" "main 150 a new key on main" "f 75 a key f inherits" "f 25 a key f wrote before" "f 250 a new key on f"; do
    read -r branch k kind <<<"$keyed"
    plain=$(twin_of "$branch" "$table")
    for second in "WITH empty AS (UPDATE {t} SET note = note WHERE id = -1 RETURNING id), up AS ($(upsert "({k}, 'up')") RETURNING id, note) SELECT up.id, up.note FROM up" \
                  "WITH gone AS (DELETE FROM {t} WHERE id = -1 RETURNING id) $(upsert "({k}, 'up')") RETURNING u.id, u.note" \
                  "WITH side AS (INSERT INTO {t} AS s VALUES ({k} + 1, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), up AS ($(upsert "({k}, 'up')") RETURNING id, note) SELECT up.id, up.note FROM up"; do
      first="$(upsert "({k}, 'A')")"
      first=${first//\{k\}/$k} second=${second//\{k\}/$k}
      check "${second//\{t\}/$table} behind another session's upsert of its key on $branch ($kind): as on a plain table" \
        "$(raced "$branch" "${first//\{t\}/$table}" "${second//\{t\}/$table}"; taken)" "$(raced main "${first//\{t\}/$plain}" "${second//\{t\}/$plain}"; taken)"
      check "rows of $table on $branch after it" "$(rows "$branch" "$table" "$branch")" "$(rows main "$plain" "$branch")"
      k=$((k + 2))
    done
  done
done
exit $status
