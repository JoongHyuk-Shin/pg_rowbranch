#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
roles="twin_a_owner shop_a_owner"
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_cd" >/dev/null
for role in $roles; do psql -X -q -d postgres -c "DROP ROLE IF EXISTS $role" >/dev/null; done
psql -X -q -d postgres -c "CREATE DATABASE rb_cd" >/dev/null
export PGDATABASE=rb_cd
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
outcome() {
  local out
  out=$(q -v VERBOSITY=sqlstate -c "SET client_min_messages = warning" -c "SET rowbranch.branch = '$1'" -c "$2")
  if grep -q '^ERROR' <<<"$out"; then grep '^ERROR' <<<"$out" | head -1 | grep -o '[0-9A-Z]\{5\}$'; else tr '\n' ' ' <<<"$out"; fi
}
rows() { q -c "SET rowbranch.branch = 'main'" -c "SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM $1 r"; }
prepare() {
  local scenario=$1 template=$2 t
  for t in "twin_$scenario" "shop_$scenario"; do setup -c "${template//@/$t}"; done
  setup -c "SELECT rowbranch.enable('shop_$scenario')"
}
compare() {
  local scenario=$1 template step plain enabled
  shift
  for step in "$@"; do
    template=${step#*|}
    plain=$(outcome main "${template//@/twin_$scenario}")
    enabled=$(outcome "${step%%|*}" "${template//@/shop_$scenario}")
    check "$scenario: ${template//@/shop_$scenario} gives [$plain]" "$enabled" "$plain"
  done
}

extensions=$(mktemp -d)
mkdir "$extensions/extension"
for t in twin_c shop_c; do
  printf "default_version = '1'\n" >"$extensions/extension/rb_cd_$t.control"
  printf "CREATE TABLE %s_towns (id int PRIMARY KEY); INSERT INTO %s_towns VALUES (1);\nCREATE TABLE %s_logs (id int PRIMARY KEY, shop_id int);\n" \
    "$t" "$t" "$t" >"$extensions/extension/rb_cd_$t--1.sql"
done
setup -c "CREATE EXTENSION pg_rowbranch" -c "ALTER DATABASE rb_cd SET extension_control_path = '$extensions:\$system'"

prepare a "CREATE SCHEMA @_side; CREATE TABLE @_side.towns (id int PRIMARY KEY); INSERT INTO @_side.towns VALUES (1), (2);
CREATE ROLE @_owner; CREATE TABLE @_owned (id int PRIMARY KEY); INSERT INTO @_owned VALUES (1); ALTER TABLE @_owned OWNER TO @_owner;
CREATE TABLE @ (id int PRIMARY KEY, town_id int, owned_id int); INSERT INTO @ VALUES (1, 1, 1);"
prepare b "CREATE TABLE @_base (note text); CREATE TABLE @_towns (id int PRIMARY KEY) INHERITS (@_base); INSERT INTO @_towns (id) VALUES (1), (2);
CREATE DOMAIN @_code AS int; CREATE TABLE @_codes (c @_code PRIMARY KEY, label text); INSERT INTO @_codes VALUES (10, 'x');
CREATE TABLE @ (id int PRIMARY KEY, town_id int, code int); INSERT INTO @ VALUES (1, 1, 10), (2, 2, 10);
CREATE DOMAIN @_ref AS int; CREATE TABLE @_kids (id int PRIMARY KEY, ref @_ref REFERENCES @ (id)); INSERT INTO @_kids VALUES (1, 1);
CREATE TABLE @_logbase (line text); CREATE TABLE @_logs (id int PRIMARY KEY, shop_id int REFERENCES @) INHERITS (@_logbase);
INSERT INTO @_logs (id, shop_id) VALUES (1, 2);"
prepare c "CREATE EXTENSION rb_cd_@; CREATE TABLE @ (id int PRIMARY KEY, town_id int); INSERT INTO @ VALUES (1, 1);"
setup -c "SELECT rowbranch.create_branch('f')"

compare a \
  "main|ALTER TABLE @ ADD CONSTRAINT @_town_fk FOREIGN KEY (town_id) REFERENCES @_side.towns" \
  "main|ALTER TABLE @ ADD CONSTRAINT @_owned_fk FOREIGN KEY (owned_id) REFERENCES @_owned" \
  "main|BEGIN; DROP SCHEMA @_side CASCADE; ROLLBACK" \
  "main|INSERT INTO @ VALUES (2, 9, 1)" \
  "f|DO \$\$ BEGIN DROP SCHEMA @_side CASCADE; RAISE EXCEPTION 'undo'; EXCEPTION WHEN raise_exception THEN NULL; END \$\$" \
  "f|INSERT INTO @ VALUES (3, 9, 1)" \
  "main|DROP OWNED BY @_owner" \
  "main|INSERT INTO @ VALUES (4, 1, 9)" \
  "main|DROP OWNED BY @_owner CASCADE" \
  "main|INSERT INTO @ VALUES (4, 1, 9) RETURNING id" \
  "f|UPDATE @ SET owned_id = 7 WHERE id = 1 RETURNING id" \
  "main|DROP SCHEMA @_side CASCADE" \
  "f|INSERT INTO @ VALUES (5, 9, 9) RETURNING id"

compare b \
  "main|ALTER TABLE @ ADD CONSTRAINT @_town_fk FOREIGN KEY (town_id) REFERENCES @_towns" \
  "main|ALTER TABLE @ ADD CONSTRAINT @_code_fk FOREIGN KEY (code) REFERENCES @_codes" \
  "main|DELETE FROM @ WHERE id = 2" \
  "main|INSERT INTO @ VALUES (3, 9, 10)" \
  "main|DROP TABLE @_base CASCADE" \
  "main|INSERT INTO @ VALUES (3, 9, 10) RETURNING id" \
  "main|DROP TABLE @_logbase CASCADE" \
  "f|DELETE FROM @ WHERE id = 2 RETURNING id" \
  "f|INSERT INTO @ VALUES (4, 1, 99)" \
  "main|DROP TYPE @_code CASCADE" \
  "f|INSERT INTO @ VALUES (4, 1, 99) RETURNING id" \
  "main|DELETE FROM @ WHERE id = 1" \
  "main|DROP TYPE @_ref CASCADE" \
  "main|DELETE FROM @ WHERE id = 1 RETURNING id" \
  "main|UPDATE @ SET id = 30 WHERE id = 3 RETURNING id"

compare c \
  "main|ALTER TABLE @ ADD CONSTRAINT @_town_fk FOREIGN KEY (town_id) REFERENCES @_towns" \
  "main|ALTER TABLE @_logs ADD CONSTRAINT @_logs_fk FOREIGN KEY (shop_id) REFERENCES @" \
  "main|INSERT INTO @_logs VALUES (1, 1)" \
  "main|DROP EXTENSION rb_cd_@" \
  "main|INSERT INTO @ VALUES (2, 9)" \
  "main|DELETE FROM @ WHERE id = 1" \
  "main|DROP EXTENSION rb_cd_@ CASCADE" \
  "main|INSERT INTO @ VALUES (2, 9) RETURNING id" \
  "f|DELETE FROM @ WHERE id = 1 RETURNING id"
for t in twin_c shop_c; do rm "$extensions/extension/rb_cd_$t.control" "$extensions/extension/rb_cd_$t--1.sql"; done

check "rowbranch.merge of f" "$(outcome main "SELECT 'merged' FROM rowbranch.merge('f')")" "merged "
for scenario in a b c; do
  check "$scenario: rows of the enabled table after the merge" "$(rows "shop_$scenario")" "$(rows "twin_$scenario")"
done
check "no key is left whose table or column is gone, and none of the keys stays" \
  "$(q -c "SELECT count(*) FILTER (WHERE NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = k.child)
                                     OR NOT EXISTS (SELECT 1 FROM pg_class c WHERE c.oid = k.parent)
                                     OR EXISTS (SELECT 1 FROM unnest(k.child_cols || k.parent_cols) n
                                                 WHERE NOT EXISTS (SELECT 1 FROM pg_attribute a
                                                                    WHERE a.attrelid IN (k.child, k.parent) AND NOT a.attisdropped
                                                                      AND quote_ident(a.attname) = n))), count(*)
            FROM rowbranch.foreign_keys k")" "0|0"
check "no trigger of a key is left on a plain table" \
  "$(q -c "SELECT string_agg(c.relname, ' ' ORDER BY c.relname), count(t.oid) FROM pg_class c LEFT JOIN pg_trigger t ON t.tgrelid = c.oid AND t.tgname LIKE 'rowbranch\_%'
            WHERE c.relkind = 'r' AND c.relname ~ '^shop_' AND c.relnamespace = 'public'::regnamespace")" "shop_b_codes shop_b_kids|0"
exit $status
