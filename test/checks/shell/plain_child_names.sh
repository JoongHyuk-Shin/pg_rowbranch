#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_plain_child_names" -c "DROP DATABASE IF EXISTS rb_plain_child_names_copy" \
  -c "DROP ROLE IF EXISTS rb_pcn_other" -c "CREATE DATABASE rb_plain_child_names" -c "CREATE DATABASE rb_plain_child_names_copy" \
  -c "CREATE ROLE rb_pcn_other"
export PGDATABASE=rb_plain_child_names
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
ran() { q -v VERBOSITY="$1" -c "$2" | sed 's/twin/shop/g'; }
compared() {
  local plain enabled
  plain=$(ran "$1" "${3//@/twin}")
  enabled=$(ran "$1" "${3//@/shop}")
  case "$plain$enabled" in
    *"psql:"* | *"could not connect"*) echo "FAIL $2: no answer from the server: [$plain] [$enabled]"; status=1; return ;;
  esac
  check "$2" "$enabled" "$plain"
}
both() { compared sqlstate "${1//@/shop}" "$1"; }
message() { compared terse "the message of ${1//@/shop}" "$1"; }

A50=$(printf 'a%.0s' {1..50})
B62=$(printf 'b%.0s' {1..62})
for t in shop twin; do
  setup -c "CREATE TABLE $t (id int PRIMARY KEY, note text)" -c "INSERT INTO $t VALUES (1, 'a'), (2, 'b')" \
    -c "CREATE TABLE ${t}_kids (id int PRIMARY KEY, pid int CONSTRAINT ${t}_kids_fk REFERENCES $t, qid int)" \
    -c "INSERT INTO ${t}_kids VALUES (1, 1, 1)" \
    -c "CREATE TABLE ${t}_one (id int PRIMARY KEY)" -c "CREATE TABLE ${t}_two (id int PRIMARY KEY)" \
    -c "INSERT INTO ${t}_one VALUES (1)" -c "INSERT INTO ${t}_two VALUES (1)" \
    -c "CREATE TABLE ${t}_both (id int PRIMARY KEY, one int CONSTRAINT ${t}_both_one REFERENCES ${t}_one, two int CONSTRAINT ${t}_both_two REFERENCES ${t}_two)"
done
setup -c "CREATE EXTENSION pg_rowbranch" -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'shop_one', 'shop_two']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')"
check "shop, shop_one and shop_two are the enabled tables and shop_kids keeps its key in the extension" \
  "$(q -c "SELECT (SELECT string_agg(user_rel::text, ' ' ORDER BY user_rel::text) FROM rowbranch.enabled), (SELECT count(*) FROM pg_constraint WHERE conrelid = 'shop_kids'::regclass AND contype = 'f')")" \
  "shop shop_one shop_two|0"

both "ALTER TABLE @_kids RENAME CONSTRAINT @_kids_fk TO @_kids_fk2"
both "INSERT INTO @_kids VALUES (2, 9, 1)"
message "INSERT INTO @_kids VALUES (2, 9, 1)"
both "DELETE FROM @ WHERE id = 1"
both "ALTER TABLE @_kids ADD CONSTRAINT ${A50}1 FOREIGN KEY (qid) REFERENCES @"
both "ALTER TABLE @_kids ADD CONSTRAINT ${A50}2 FOREIGN KEY (qid) REFERENCES @"
both "INSERT INTO @_kids VALUES (3, 1, 9)"
both "ALTER TABLE @_kids DROP CONSTRAINT ${A50}2"
both "INSERT INTO @_kids VALUES (4, 2, 9)"
both "ALTER TABLE @_kids DROP CONSTRAINT ${A50}1"
both "INSERT INTO @_kids VALUES (5, 2, 9)"
both "ALTER TABLE @_kids DROP CONSTRAINT @_kids_fk2"
both "INSERT INTO @_kids VALUES (6, 9, 9)"
both "SELECT id, pid, qid FROM @_kids ORDER BY id"
both "SELECT id, note FROM @ ORDER BY id"

both "DELETE FROM @_kids WHERE id = 6"
both "UPDATE @_kids SET qid = 2 WHERE qid = 9"
both "ALTER TABLE @_kids ADD CONSTRAINT @_kids_back FOREIGN KEY (pid) REFERENCES @ (id)"
both "ALTER TABLE @_kids ADD CONSTRAINT @_kids_other FOREIGN KEY (qid) REFERENCES @"
both "ALTER TABLE @_kids RENAME CONSTRAINT @_kids_back TO @_kids_pkey"
both "ALTER TABLE @_kids RENAME CONSTRAINT @_kids_back TO @_kids_other"
both "ALTER TABLE @_kids RENAME CONSTRAINT @_kids_back TO @_kids_back"
both "ALTER TABLE @_kids RENAME CONSTRAINT @_kids_gone TO @_kids_new"
both "SET ROLE rb_pcn_other; ALTER TABLE @_kids RENAME CONSTRAINT @_kids_back TO @_kids_new"

both "ALTER TABLE @_kids RENAME TO @_kin"
both "INSERT INTO @_kin VALUES (7, 9, 1)"
message "INSERT INTO @_kin VALUES (7, 9, 1)"
both "ALTER TABLE @_kin RENAME COLUMN pid TO parent_id"
both "INSERT INTO @_kin (id, parent_id, qid) VALUES (8, 9, 1)"
both "INSERT INTO @_kin (id, parent_id, qid) VALUES (8, 2, 2)"
both "ALTER TABLE @ RENAME COLUMN id TO code"
both "INSERT INTO @_kin VALUES (9, 9, 2)"
both "DELETE FROM @ WHERE code = 2"
both "UPDATE @ SET code = 5 WHERE code = 2"
both "ALTER TABLE @_kin RENAME CONSTRAINT @_kids_back TO @_kin_back"
message "INSERT INTO @_kin VALUES (10, 9, 2)"
both "ALTER TABLE @_kin DROP CONSTRAINT @_kids_back"

both "ALTER TABLE @_kin RENAME CONSTRAINT @_kin_back TO ${B62}1"
both "ALTER TABLE @_kin ADD CONSTRAINT ${B62}2 FOREIGN KEY (parent_id) REFERENCES @"
message "INSERT INTO @_kin VALUES (11, 9, 2)"
both "ALTER TABLE @_kin DROP CONSTRAINT ${B62}1"
message "INSERT INTO @_kin VALUES (11, 9, 2)"
both "ALTER TABLE @_kin DROP CONSTRAINT ${B62}2"
both "INSERT INTO @_kin VALUES (11, 9, 2)"

both "ALTER TABLE @_kin DISABLE TRIGGER ALL"
both "ALTER TABLE @_kin RENAME CONSTRAINT @_kids_other TO @_kin_other"
both "INSERT INTO @_kin VALUES (12, 2, 9)"
both "ALTER TABLE @_kin ENABLE TRIGGER ALL"
both "INSERT INTO @_kin VALUES (13, 2, 9)"
message "INSERT INTO @_kin VALUES (13, 2, 9)"

both "ALTER TABLE @_kin ADD COLUMN rid int"
both "ALTER TABLE @_kin ADD CONSTRAINT @_kin_z FOREIGN KEY (rid) REFERENCES @"
both "ALTER TABLE @_kin ADD CONSTRAINT @_kin_y FOREIGN KEY (rid) REFERENCES @"
message "INSERT INTO @_kin VALUES (15, 2, 2, 9)"
both "ALTER TABLE @_kin RENAME CONSTRAINT @_kin_z TO @_kin_zz"
message "INSERT INTO @_kin VALUES (15, 2, 2, 9)"
both "ALTER TABLE @_kin DROP CONSTRAINT @_kin_y"
both "ALTER TABLE @_kin DROP CONSTRAINT @_kin_zz"
both "INSERT INTO @_kin VALUES (15, 2, 2, 9)"

both "DELETE FROM @_kin WHERE id = 12"
restored=$(pg_dump -d rb_plain_child_names | q -v ON_ERROR_STOP=1 -d rb_plain_child_names_copy -f -) || { echo "FAIL restore of the dump: $restored"; status=1; }
export PGDATABASE=rb_plain_child_names_copy
message "INSERT INTO @_kin VALUES (14, 2, 9)"
both "ALTER TABLE @_kin DROP CONSTRAINT @_kids_other"
both "ALTER TABLE @_kin DROP CONSTRAINT @_kin_other"
both "INSERT INTO @_kin VALUES (14, 2, 9)"
both "SELECT id, parent_id, qid, rid FROM @_kin ORDER BY id"
both "SELECT code, note FROM @ ORDER BY code"

both "INSERT INTO @_both VALUES (1, 9, 1)"
both "DROP TABLE @_one CASCADE"
both "INSERT INTO @_both VALUES (1, 9, 9)"
both "INSERT INTO @_both VALUES (1, 9, 1)"
both "DROP TABLE @_two CASCADE"
both "INSERT INTO @_both VALUES (2, 9, 9)"
both "SELECT id, one, two FROM @_both ORDER BY id"
check "no key and no check trigger left in the restored copy" \
  "$(q -c "SELECT (SELECT count(*) FROM rowbranch.foreign_keys), (SELECT count(*) FROM pg_trigger WHERE tgfoid = 'rowbranch.check_plain_child()'::regprocedure)")" "0|0"
exit $status
