#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_two_upserts" -c "CREATE DATABASE rb_two_upserts"
export PGDATABASE=rb_two_upserts
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
status=0
check() { if [ "$2" = "$3" ] && [ -n "$3" ] && [[ "$3" != *psql:* ]]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }

logged="CREATE TABLE {t}_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION {t}_row() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO {t}_log (line) VALUES (TG_OP || ' ' || coalesce(NEW.id, OLD.id) || ' ' || coalesce(NEW.tag, OLD.tag)); RETURN NULL; END \$\$;
CREATE TRIGGER {t}_r AFTER INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_row();"
keyed="CREATE TABLE {t}_p (pid int PRIMARY KEY);
INSERT INTO {t}_p VALUES (1), (2);
CREATE TABLE {t} (id int PRIMARY KEY, code int, tag text UNIQUE, pid int REFERENCES {t}_p);
INSERT INTO {t} VALUES (1, 10, 'm1', 1), (2, 20, 'm2', 1), (3, 30, 'm3', 2), (4, 40, 'm4', 2), (5, 50, 'm5', 2);
CREATE TABLE {t}_c (cid int PRIMARY KEY, ref int REFERENCES {t});
INSERT INTO {t}_c VALUES (1, 4);
CREATE FUNCTION {t}_side(k int) RETURNS int LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO {t} VALUES (k, k, 'side' || k, 1) ON CONFLICT (id) DO NOTHING; RETURN k + 1; END \$\$;
$logged"
counted="CREATE TABLE {t} (id int PRIMARY KEY, code int, tag text UNIQUE);
INSERT INTO {t} VALUES (1, 10, 'm1'), (2, 20, 'm2'), (3, 30, 'm3');
$logged
CREATE FUNCTION {t}_statement() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
  INSERT INTO {t}_log (line) VALUES ('statement ' || TG_OP); RETURN NULL; END \$\$;
CREATE TRIGGER {t}_s AFTER INSERT OR UPDATE OR DELETE ON {t} FOR EACH STATEMENT EXECUTE FUNCTION {t}_statement();"
setup -c "CREATE EXTENSION pg_rowbranch" \
  -c "${keyed//\{t\}/tu_shop}" -c "${keyed//\{t\}/tu_main}" -c "${keyed//\{t\}/tu_f}" \
  -c "${counted//\{t\}/tu_both}" -c "${counted//\{t\}/tu_bmain}" -c "${counted//\{t\}/tu_bf}" \
  -c "SELECT rowbranch.enable('tu_shop_p')" -c "SELECT rowbranch.enable('tu_shop')" -c "SELECT rowbranch.enable('tu_shop_c')" \
  -c "SELECT rowbranch.enable('tu_both')" -c "SELECT rowbranch.create_branch('f')"
check "four tables are enabled before the branch" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "4"

compare() { local enabled=$1 plain=$2 branch=$3 statement=$4
  check "${statement//\{t\}/$enabled} on $branch" "$(on "$branch" -c "${statement//\{t\}/$enabled}")" "$(q -c "${statement//\{t\}/$plain}")"; }
shop() { local plain=tu_main; [ "$1" = f ] && plain=tu_f; compare tu_shop "$plain" "$@"; }
both() { local plain=tu_bmain; [ "$1" = f ] && plain=tu_bf; compare tu_both "$plain" "$@"; }
part() { echo "$1 AS (INSERT INTO {t} VALUES ($2) ON CONFLICT (id) $3 RETURNING id)"; }
two() { echo "DELETE FROM {t}_log; WITH $(part a "$1" "$2"), $(part b "$3" "$4") SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b);$log"; }
three() { echo "DELETE FROM {t}_log; WITH $(part a "$1" "$2"), $(part b "$3" "$4"), $(part c "$5" "$6")
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c);$log"; }
log=" SELECT line FROM {t}_log ORDER BY line;"
nothing="DO NOTHING"
bump="DO UPDATE SET code = {t}.code + 1"
given="DO UPDATE SET tag = excluded.tag"

shop main "$(two "100, 100, 'k1', 1" "$nothing" "101, 101, 'k2', 2" "$nothing")"
shop main "$(two "102, 102, 'k3', 1" "$given" "1, 11, 'k4', 1" "DO UPDATE SET tag = excluded.tag || '!'")"
shop main "$(two "103, 103, 'same', 1" "$nothing" "104, 104, 'same', 1" "$nothing")"
shop main "$(two "105, 105, 'k5', 1" "$nothing" "106, 106, 'm2', 1" "$nothing")"
shop main "$(three "107, 107, 'k6', 1" "$nothing" "1, 0, 'x', 1" "$bump" "108, 108, 'k7', 2" "$given")"
shop main "$(three "109, 109, 'k8', 1" "$nothing" "110, 110, 'k9', 1" "$nothing" "111, 111, 'k8', 2" "$nothing")"
shop main "$(two "112, 112, 'k10', 1" "$nothing" "113, 113, 'k11', 9" "$nothing")"
shop main "DELETE FROM {t}_log; WITH $(part a "114, 114, 'n1', 1" "$nothing"), b AS (SELECT id + 1 AS id FROM a)
  INSERT INTO {t} SELECT id, id, 'n2', 2 FROM b ON CONFLICT (id) DO NOTHING RETURNING id;$log"
shop main "DELETE FROM {t}_log; WITH $(part a "116, 116, 'u1', 1" "$nothing") UPDATE {t} SET code = code + 100 WHERE id = 1 RETURNING id;$log"

shop f "$(two "1100, 100, 'f1', 1" "$nothing" "1101, 101, 'f2', 2" "$nothing")"
shop f "$(two "1102, 102, 'm3', 1" "$nothing" "1103, 103, 'z', 2" "$nothing")"
shop f "$(two "2, 0, 'u1', 1" "$bump" "3, 0, 'u2', 2" "$bump")"
shop f "$(three "1104, 104, 'f3', 1" "$nothing" "2, 0, 'x', 1" "$bump" "1105, 105, 'f4', 2" "$given")"
shop f "$(three "1106, 106, 'f5', 1" "$nothing" "1107, 107, 'f6', 1" "$nothing" "1108, 108, 'm5', 2" "$nothing")"
shop f "DELETE FROM {t}_log; WITH $(part a "1109, 109, 'f7', 1" "$nothing")
  INSERT INTO {t} VALUES (1110, 110, 'f8', 2) ON CONFLICT (id) DO UPDATE SET code = excluded.code RETURNING id;$log"
shop f "DELETE FROM {t}_log; WITH $(part a "1111, 111, 'm4', 1" "$nothing")
  INSERT INTO {t} VALUES (1112, 112, 'f9', 2) ON CONFLICT (id) DO NOTHING RETURNING id;$log"
shop f "DELETE FROM {t}_log; WITH $(part a "1113, 113, 'p1', 1" "$nothing") INSERT INTO {t} VALUES (1114, 114, 'p2', 2) RETURNING id;$log"
shop f "DELETE FROM {t}_log; WITH $(part a "1115, 115, 'p3', 1" "$nothing") INSERT INTO {t} VALUES (1116, 116, 'p3', 2) RETURNING id;$log"
shop f "DELETE FROM {t}_log; WITH a AS (INSERT INTO {t} VALUES (1117, 117, 'm2', 1) RETURNING id)
  INSERT INTO {t} VALUES (1118, 118, 'p4', 1) ON CONFLICT (id) DO NOTHING RETURNING id;$log"
shop f "DELETE FROM {t}_log; WITH $(part a "3, 0, 'x', 2" "$bump") UPDATE {t} SET code = code + 100 WHERE id = 5 RETURNING id;$log"
shop f "DELETE FROM {t}_log; WITH $(part a "1119, 119, 'd1', 1" "$nothing") DELETE FROM {t} WHERE id = 5 RETURNING id;$log"
shop f "DELETE FROM {t}_log; WITH $(part a "1120, 120, 'd2', 1" "$nothing") DELETE FROM {t} WHERE id = 4 RETURNING id;$log"
shop f "$(two "1121, 121, 'k', 9" "$nothing" "1122, 122, 'k2', 1" "$nothing")"
shop f "$(two "4, 0, 'x', 1" "DO UPDATE SET pid = 9" "1123, 123, 'k3', 1" "$nothing")"
shop f "$(two "1124, 124, 'f10', 1" "$nothing" "2, 0, 'x', 1" "DO UPDATE SET tag = 'm1'")"
shop f "$(three "1125, 125, 'f11', 1" "$nothing" "1126, {t}_side(1127), 'f12', 1" "$nothing" "1129, 129, 'f13', 2" "$nothing")"
shop f "DELETE FROM {t}_log; WITH $(part a "1131, 131, 'f14', 1" "$nothing"), $(part b "1132, 132, 'm1', 1" "$nothing") SELECT 1;$log"
shop f "DELETE FROM {t}_log; WITH $(part a "1133, 133, 'f15', 1" "$nothing"), $(part b "1134, 134, 'f16', 1" "$bump") SELECT count(*) FROM a;$log"

raced() { local enabled=$1 plain=$2 branch=$3 first=$4 second=$5
  for table in "$enabled" "$plain"; do
    local where=$branch; [ "$table" = "$plain" ] && where=main
    on "$where" -c "BEGIN" -c "${first//\{t\}/$table}" -c "SELECT pg_sleep(1.5)" -c "COMMIT" >/dev/null &
    sleep 0.5
    on "$where" -c "${second//\{t\}/$table}" > /dev/null
    wait
  done; }
raced tu_shop tu_f f "UPDATE {t} SET code = code + 1 WHERE id = 4" "$(two "1130, 130, 'w1', 1" "$nothing" "4, 0, 'x', 2" "DO UPDATE SET code = {t}.code + 10")"
check "a later part updates the row a second session updated before it" \
  "$(on f -c "SELECT id, code FROM tu_shop WHERE id IN (4, 1130) ORDER BY id")" "$(q -c "SELECT id, code FROM tu_f WHERE id IN (4, 1130) ORDER BY id")"

both main "$(two "100, 100, 'k1'" "$nothing" "101, 101, 'k2'" "$nothing")"
both f "$(two "1100, 100, 'f1'" "$nothing" "2, 0, 'x'" "$bump")"
both f "$(three "1101, 101, 'f2'" "$nothing" "1102, 102, 'm3'" "$nothing" "1103, 103, 'f3'" "$given")"
both f "DELETE FROM {t}_log; WITH $(part a "1104, 104, 'f4'" "$nothing")
  INSERT INTO {t} VALUES (3, 0, 'x') ON CONFLICT (id) DO UPDATE SET code = {t}.code + 1 RETURNING id;$log"

rows="SELECT id, code, tag, pid FROM {t} ORDER BY id"
counts="SELECT id, code, tag FROM {t} ORDER BY id"
check "rows of tu_shop on main" "$(q -c "${rows//\{t\}/tu_shop}")" "$(q -c "${rows//\{t\}/tu_main}")"
check "rows of tu_shop on f" "$(on f -c "${rows//\{t\}/tu_shop}")" "$(q -c "${rows//\{t\}/tu_f}")"
check "rows of tu_both on main" "$(q -c "${counts//\{t\}/tu_both}")" "$(q -c "${counts//\{t\}/tu_bmain}")"
check "rows of tu_both on f" "$(on f -c "${counts//\{t\}/tu_both}")" "$(q -c "${counts//\{t\}/tu_bf}")"
check "merge of f into main" "$(q -c "SELECT rowbranch.merge('f')" | grep -c ERROR)" "0"
check "rows of tu_shop on main after the merge" "$(q -c "${rows//\{t\}/tu_shop}")" \
  "$(q -c "SELECT * FROM (SELECT id, code, tag, pid FROM tu_main WHERE id < 1000 AND id NOT IN (2, 3, 4, 5)
                         UNION ALL SELECT id, code, tag, pid FROM tu_f WHERE id >= 1000 OR id IN (2, 3, 4, 5)) s ORDER BY id")"
check "rows of tu_both on main after the merge" "$(q -c "${counts//\{t\}/tu_both}")" \
  "$(q -c "SELECT * FROM (SELECT id, code, tag FROM tu_bmain WHERE id < 1000 AND id NOT IN (2, 3)
                         UNION ALL SELECT id, code, tag FROM tu_bf WHERE id >= 1000 OR id IN (2, 3)) s ORDER BY id")"
exit $status
