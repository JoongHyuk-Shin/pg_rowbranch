#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
roles="rb_rd_blind rb_rd_by_note rb_rd_reader rb_rd_by_column rb_rd_ins rb_rd_ins_reader"
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_refusal_details" || exit 1
for role in $roles; do
  psql -X -q -d postgres -c "DROP ROLE IF EXISTS $role" -c "CREATE ROLE $role" || exit 1
done
psql -X -q -d postgres -c "CREATE DATABASE rb_refusal_details" || exit 1
export PGDATABASE=rb_refusal_details
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ] && [ -n "$3" ] && [[ "$3" != *psql:* ]]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
said() { psql -X -q -v VERBOSITY=default -c "$1" 2>&1 | grep -E '^(ERROR|DETAIL):' | tr '\n' ' ' | sed -e 's/ $//' -e 's/(rb_branch, code)=([0-9]*, /(code)=(/g'; }
lead() { if [ "$1" = f ]; then echo "SET rowbranch.branch = 'f'; SET ROLE $2;"; else echo "SET ROLE $2;"; fi; }
same() {
  local branch
  for branch in main f; do
    check "$1 as $2 on $branch: $3" "$(said "$(lead $branch $2) $3")" "$(said "SET search_path = twin; $(lead $branch $2) $3")"
  done
}
suffixed() {
  local branch plain
  for branch in main f; do
    plain=$(said "SET search_path = twin; $(lead $branch $2) $3")
    check "$1 as $2 on $branch: $3" "$(said "$(lead $branch $2) $3")" "${plain/\"g\"./\"g\" on branch \"main\".}"
  done
}

tables="CREATE TABLE shop (id int PRIMARY KEY, code text UNIQUE, note text CHECK (note IS DISTINCT FROM 'bad'));
INSERT INTO shop SELECT k, 'c' || k, 'n' || k FROM generate_series(1, 12) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE RESTRICT ON UPDATE RESTRICT);
INSERT INTO shop_kids VALUES (1, 3), (2, 7), (3, 11);
CREATE TABLE shop_bin (id int PRIMARY KEY, note text);
INSERT INTO shop_bin SELECT k, 'n' || k FROM generate_series(1, 6) k;
CREATE TABLE shop_refs (id int PRIMARY KEY, bid int REFERENCES shop_bin);
INSERT INTO shop_refs VALUES (1, 2), (2, 4);
CREATE TABLE kid (id int PRIMARY KEY, bid int REFERENCES shop_bin);
CREATE TABLE kd (id int PRIMARY KEY, bid int REFERENCES shop_bin DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE q (id int PRIMARY KEY, note text);
INSERT INTO q SELECT k, 'q' || k FROM generate_series(1, 6) k;
CREATE TABLE qd (id int PRIMARY KEY, qid int REFERENCES q DEFERRABLE INITIALLY DEFERRED);
INSERT INTO qd VALUES (1, 3);
CREATE TABLE r (id int PRIMARY KEY, note text);
INSERT INTO r SELECT k, 'r' || k FROM generate_series(1, 6) k;
CREATE TABLE r_cas (id int PRIMARY KEY, rid int REFERENCES r ON DELETE CASCADE);
CREATE TABLE r_na (id int PRIMARY KEY, rid int REFERENCES r);
INSERT INTO r_cas VALUES (1, 1); INSERT INTO r_na VALUES (1, 5);
CREATE TABLE g (id int PRIMARY KEY, note text);
INSERT INTO g SELECT k, 'g' || k FROM generate_series(1, 6) k;
CREATE TABLE gc (id int PRIMARY KEY, gid int);
CREATE TABLE pp (id int PRIMARY KEY, code text UNIQUE);
INSERT INTO pp SELECT k, 'p' || k FROM generate_series(1, 6) k;
CREATE TABLE ek (id int PRIMARY KEY, ppid int REFERENCES pp, code text REFERENCES pp (code));
INSERT INTO ek VALUES (1, 4, NULL);
CREATE TABLE pp2 (id int PRIMARY KEY, note text);
INSERT INTO pp2 SELECT k, 'p' || k FROM generate_series(1, 6) k;
CREATE TABLE ek2 (id int PRIMARY KEY, ppid int);
INSERT INTO ek2 VALUES (1, 5);
CREATE TABLE ex (id int PRIMARY KEY, code text, EXCLUDE USING btree (code WITH =));
CREATE FUNCTION wipe_as_reader() RETURNS void LANGUAGE sql SECURITY DEFINER AS 'DELETE FROM r';
CREATE FUNCTION wipe_as_blind() RETURNS void LANGUAGE sql SECURITY DEFINER AS 'DELETE FROM r';"
later="ALTER TABLE gc ADD FOREIGN KEY (gid) REFERENCES g;
INSERT INTO gc VALUES (1, 2);
ALTER TABLE ek2 ADD FOREIGN KEY (ppid) REFERENCES pp2 ON DELETE RESTRICT;
ALTER FUNCTION wipe_as_reader() OWNER TO rb_rd_reader;
ALTER FUNCTION wipe_as_blind() OWNER TO rb_rd_blind;
GRANT DELETE ON shop, shop_bin, q, r, g, pp, pp2 TO rb_rd_blind;
GRANT DELETE, UPDATE (id), SELECT (note) ON shop, shop_bin TO rb_rd_by_note;
GRANT SELECT, DELETE, UPDATE ON shop, shop_bin, q, r, g, pp, pp2 TO rb_rd_reader;
GRANT DELETE, UPDATE (id), SELECT (id) ON shop TO rb_rd_by_column;
GRANT INSERT ON kid, kd, gc, ek, ek2 TO rb_rd_ins, rb_rd_ins_reader;
GRANT SELECT (bid) ON kid, kd TO rb_rd_ins_reader;
GRANT SELECT (gid) ON gc TO rb_rd_ins_reader;
GRANT SELECT (ppid) ON ek2 TO rb_rd_ins_reader;"
enabled="shop shop_kids shop_bin shop_refs kid kd q qd r r_cas r_na g ek ek2 ex"
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE SCHEMA twin" -c "GRANT USAGE ON SCHEMA twin TO PUBLIC" \
  -c "SET search_path = public" -c "$tables" -c "SET search_path = twin" -c "$tables" \
  -c "ALTER FUNCTION twin.wipe_as_reader() SET search_path = twin" -c "ALTER FUNCTION twin.wipe_as_blind() SET search_path = twin" \
  -c "SET search_path = public" \
  -c "SELECT rowbranch.enable(t) FROM unnest(string_to_array('$enabled', ' ')::regclass[]) t" \
  -c "$later" -c "SET search_path = twin" -c "$later" -c "SET search_path = public" \
  -c "SELECT rowbranch.create_branch('f')"
check "fifteen tables enabled before the branch" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "15"
storage() { q -c "SELECT c.relname FROM rowbranch.enabled e JOIN pg_class c ON c.oid = e.$2 WHERE e.user_rel = '$1'::regclass"; }
shop_data=$(storage shop data_rel)
shop_base=$(storage shop base_rel)
ek_data=$(storage ek data_rel)
ex_data=$(storage ex data_rel)
[ -n "$shop_data" ] && [ -n "$shop_base" ] && [ -n "$ek_data" ] && [ -n "$ex_data" ] || { echo "FAIL setup: storage names"; exit 1; }

refusal="a RESTRICT or NO ACTION refusal of the referenced table"
same "$refusal" rb_rd_blind "DELETE FROM shop;"
same "$refusal" rb_rd_by_note "DELETE FROM shop WHERE note = 'n3';"
same "$refusal" rb_rd_by_note "UPDATE shop SET id = 93 WHERE note = 'n7';"
same "$refusal" rb_rd_reader "DELETE FROM shop WHERE id = 3;"
same "$refusal" rb_rd_reader "UPDATE shop SET id = 97 WHERE id = 7;"
same "$refusal" rb_rd_by_column "DELETE FROM shop WHERE id = 11;"
same "$refusal" rb_rd_by_column "UPDATE shop SET id = 91 WHERE id = 11;"
same "$refusal" rb_rd_blind "DELETE FROM shop_bin;"
same "$refusal" rb_rd_by_note "DELETE FROM shop_bin WHERE note = 'n2';"
same "$refusal" rb_rd_by_note "UPDATE shop_bin SET id = 95 WHERE note = 'n4';"
same "$refusal" rb_rd_reader "DELETE FROM shop_bin WHERE id = 2;"
same "$refusal" rb_rd_reader "UPDATE shop_bin SET id = 94 WHERE id = 4;"

missing="a missing key in the referencing table"
same "$missing" rb_rd_ins "INSERT INTO kid VALUES (1, 99);"
same "$missing" rb_rd_ins_reader "INSERT INTO kid VALUES (1, 99);"
same "$missing, deferred to COMMIT" rb_rd_ins "BEGIN; INSERT INTO kd VALUES (1, 99); COMMIT;"
same "$missing, deferred to COMMIT" rb_rd_ins_reader "BEGIN; INSERT INTO kd VALUES (1, 99); COMMIT;"
same "$missing, deferred to COMMIT, the role reset before COMMIT" postgres "BEGIN; SET ROLE rb_rd_ins; INSERT INTO kd VALUES (1, 99); RESET ROLE; COMMIT;"

deferred="a deferred refusal of the referenced table at COMMIT"
same "$deferred" rb_rd_blind "BEGIN; DELETE FROM q; COMMIT;"
same "$deferred" rb_rd_reader "BEGIN; DELETE FROM q WHERE id = 3; COMMIT;"
same "$deferred, the role reset before COMMIT" postgres "BEGIN; SET ROLE rb_rd_blind; DELETE FROM q; RESET ROLE; COMMIT;"
same "$deferred, COMMIT by a role that may not read" postgres "BEGIN; DELETE FROM q WHERE id = 3; SET ROLE rb_rd_blind; COMMIT;"

postponed="a NO ACTION refusal beside a CASCADE key"
same "$postponed" rb_rd_blind "DELETE FROM r;"
same "$postponed" rb_rd_reader "DELETE FROM r WHERE id = 5;"
same "$postponed, in a SECURITY DEFINER function of a role that may read" rb_rd_blind "SELECT wipe_as_reader();"
same "$postponed, in a SECURITY DEFINER function of a role that may not read" rb_rd_reader "SELECT wipe_as_blind();"

children="a refusal for a plain referencing table"
same "$children" rb_rd_blind "DELETE FROM g;"
same "$children" rb_rd_reader "DELETE FROM g WHERE id = 2;"
suffixed "a missing key in a plain table that references an enabled one" rb_rd_ins "INSERT INTO gc VALUES (9, 99);"
suffixed "a missing key in a plain table that references an enabled one" rb_rd_ins_reader "INSERT INTO gc VALUES (9, 99);"

plain="a plain referenced table"
same "$plain, key made before enable()" rb_rd_blind "DELETE FROM pp;"
same "$plain, key made before enable()" rb_rd_reader "DELETE FROM pp WHERE id = 4;"
same "$plain, key made before enable()" rb_rd_ins "INSERT INTO ek VALUES (3, 99, NULL);"
same "$plain, key made before enable(), the storage table's name as the missing value" postgres "INSERT INTO ek VALUES (2, 1, '$ek_data');"
same "$plain, key made after enable()" rb_rd_blind "DELETE FROM pp2;"
same "$plain, key made after enable()" rb_rd_reader "DELETE FROM pp2 WHERE id = 5;"
same "$plain, key made after enable()" rb_rd_ins "INSERT INTO ek2 VALUES (9, 99);"
same "$plain, key made after enable()" rb_rd_ins_reader "INSERT INTO ek2 VALUES (9, 99);"

key=100
for name in "$shop_data" "$shop_base"; do
  for branch in main f; do
    setup -c "INSERT INTO twin.shop VALUES ($key, '$name', 'x')" -c "$(lead $branch postgres) INSERT INTO shop VALUES ($key, '$name', 'x')"
    again="INSERT INTO shop VALUES ($((key + 1)), '$name', 'x');"
    check "a duplicate key whose value is the name $name on $branch: $again" "$(said "$(lead $branch postgres) $again")" \
      "$(said "SET search_path = twin; $(lead $branch postgres) $again")"
    setup -c "DELETE FROM twin.shop WHERE id = $key" -c "$(lead $branch postgres) DELETE FROM shop WHERE id = $key"
    key=$((key + 2))
  done
done
for branch in main f; do
  setup -c "INSERT INTO twin.ex VALUES ($key, '$ex_data')" -c "$(lead $branch postgres) INSERT INTO ex VALUES ($key, '$ex_data')"
  again="INSERT INTO ex VALUES ($((key + 1)), '$ex_data');"
  check "an exclusion conflict whose value is the name $ex_data on $branch: $again" "$(said "$(lead $branch postgres) $again")" \
    "$(said "SET search_path = twin; $(lead $branch postgres) $again")"
  setup -c "DELETE FROM twin.ex WHERE id = $key" -c "$(lead $branch postgres) DELETE FROM ex WHERE id = $key"
  key=$((key + 2))
done
for branch in main f; do
  told=$(said "$(lead $branch postgres) INSERT INTO shop VALUES (300, '$shop_data', 'bad');")
  case "$told" in *"DETAIL:  Failing row contains (300, $shop_data, bad, "*) told=kept ;; esac
  check "a CHECK refusal keeps the value $shop_data in its failing row on $branch" "$told" "kept"
done

security="row-level security on"
setup -c "ALTER TABLE shop_bin ENABLE ROW LEVEL SECURITY" -c "CREATE POLICY everything ON shop_bin USING (true)" \
  -c "ALTER TABLE twin.shop_bin ENABLE ROW LEVEL SECURITY" -c "CREATE POLICY everything ON twin.shop_bin USING (true)" \
  -c "ALTER TABLE kid ENABLE ROW LEVEL SECURITY" -c "CREATE POLICY everything ON kid USING (true) WITH CHECK (true)" \
  -c "ALTER TABLE twin.kid ENABLE ROW LEVEL SECURITY" -c "CREATE POLICY everything ON twin.kid USING (true) WITH CHECK (true)"
same "$security the referenced table" rb_rd_reader "DELETE FROM shop_bin WHERE id = 2;"
same "$security the referenced table" postgres "DELETE FROM shop_bin WHERE id = 2;"
same "$security the referencing table" rb_rd_ins_reader "INSERT INTO kid VALUES (2, 99);"
same "$security the referencing table" postgres "INSERT INTO kid VALUES (2, 99);"

for branch in main f; do
  for table in shop shop_bin q r g pp pp2; do
    check "rows of $table on $branch after the refusals" "$(q -c "$(lead $branch postgres) SELECT * FROM $table ORDER BY 1")" "$(q -c "SELECT * FROM twin.$table ORDER BY 1")"
  done
done
exit $status
