#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_rd" >/dev/null
psql -X -q -d postgres -c "DROP ROLE IF EXISTS rd_stranger" >/dev/null
psql -X -q -d postgres -c "CREATE DATABASE rb_rd" >/dev/null
psql -X -q -d postgres -c "CREATE ROLE rd_stranger" >/dev/null
export PGDATABASE=rb_rd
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
  shift 2
  for t in "twin_$scenario" "shop_$scenario"; do setup -c "${template//@/$t}" -c "GRANT USAGE ON SCHEMA public TO rd_stranger"; done
  for t in "$@"; do setup -c "SELECT rowbranch.enable('${t//@/shop_$scenario}')"; done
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

setup -c "CREATE EXTENSION pg_rowbranch"
prepare a "CREATE TABLE @_towns (id int PRIMARY KEY, name text); INSERT INTO @_towns SELECT k, 'town' || k FROM generate_series(1, 5) k;
CREATE UNIQUE INDEX @_towns_name ON @_towns (name);
CREATE TABLE @_zones (id int UNIQUE, label text); INSERT INTO @_zones VALUES (1, 'z1'), (2, 'z2'); ALTER TABLE @_zones ADD PRIMARY KEY (id);
CREATE TABLE @_areas (id int UNIQUE, label text); INSERT INTO @_areas VALUES (1, 'a1'), (2, 'a2'); ALTER TABLE @_areas ADD PRIMARY KEY (id);
CREATE TABLE @ (id int PRIMARY KEY, town_id int, town_name text, zone_id int, area_id int);
INSERT INTO @ SELECT k, k % 5 + 1, 'town' || (k % 5 + 1), k % 2 + 1, k % 2 + 1 FROM generate_series(1, 6) k;" @
prepare b "CREATE TABLE @ (id int PRIMARY KEY, code int NOT NULL UNIQUE, val text);
INSERT INTO @ SELECT k, k * 10, 'v' || k FROM generate_series(1, 6) k;
CREATE UNIQUE INDEX @_val ON @ (val);
CREATE TABLE @_notes (id int PRIMARY KEY, ref int REFERENCES @ (code), tag text REFERENCES @ (val), body text);
INSERT INTO @_notes VALUES (1, 10, 'v1', 'n1'), (2, 20, 'v2', 'n2');
CREATE TABLE @_items (id int PRIMARY KEY, code int); INSERT INTO @_items VALUES (1, 20);" @ @_items
prepare c "CREATE TABLE @_towns (id int PRIMARY KEY, name text); INSERT INTO @_towns VALUES (1, 'a'), (2, 'b');
CREATE TABLE @ (id int PRIMARY KEY, town_id int); INSERT INTO @ VALUES (1, 1);" @
for t in twin_c shop_c; do setup -c "ALTER TABLE ${t} ADD CONSTRAINT ${t}_town_fk FOREIGN KEY (town_id) REFERENCES ${t}_towns"; done
check "c: enable() of a plain table that a key of an enabled table references" "$(outcome main "SELECT rowbranch.enable('shop_c_towns')")" " "
setup -c "SELECT rowbranch.create_branch('f')"

compare a \
  "main|ALTER TABLE @ ADD CONSTRAINT @_town_fk FOREIGN KEY (town_id) REFERENCES @_towns" \
  "main|ALTER TABLE @ ADD CONSTRAINT @_name_fk FOREIGN KEY (town_name) REFERENCES @_towns (name)" \
  "main|ALTER TABLE @ ADD CONSTRAINT @_zone_fk FOREIGN KEY (zone_id) REFERENCES @_zones (id)" \
  "main|ALTER TABLE @ ADD CONSTRAINT @_area_fk FOREIGN KEY (area_id) REFERENCES @_areas" \
  "main|BEGIN; ALTER TABLE @_zones DROP CONSTRAINT @_zones_pkey; ROLLBACK" \
  "main|BEGIN; ALTER TABLE @_areas DROP CONSTRAINT @_areas_id_key; ROLLBACK" \
  "main|ALTER TABLE @_areas DROP CONSTRAINT @_areas_pkey" \
  "main|SET ROLE rd_stranger; ALTER TABLE @_towns DROP CONSTRAINT @_towns_pkey" \
  "main|SET ROLE rd_stranger; DROP INDEX @_towns_name" \
  "main|DROP INDEX @_towns_name" \
  "main|DROP INDEX CONCURRENTLY @_towns_name" \
  "main|ALTER TABLE @_towns DROP CONSTRAINT IF EXISTS @_towns_pkey" \
  "main|ALTER TABLE @_towns DROP CONSTRAINT @_towns_pkey, ADD PRIMARY KEY (id)" \
  "main|ALTER TABLE @_zones DROP CONSTRAINT @_zones_id_key" \
  "main|CREATE UNIQUE INDEX @_towns_id ON @_towns (id)" \
  "main|DROP INDEX @_towns_id" \
  "main|CREATE UNIQUE INDEX @_towns_id ON @_towns (id)" \
  "main|ALTER TABLE @_towns DROP CONSTRAINT @_towns_pkey" \
  "main|BEGIN; ALTER TABLE @_towns DROP CONSTRAINT @_towns_pkey CASCADE; ROLLBACK" \
  "main|INSERT INTO @ VALUES (7, 99, 'town1', 1)" \
  "f|INSERT INTO @ VALUES (8, 99, 'town1', 1)" \
  "main|ALTER TABLE @_towns DROP CONSTRAINT @_towns_pkey CASCADE" \
  "f|INSERT INTO @ VALUES (8, 99, 'town1', 1) RETURNING id" \
  "main|INSERT INTO @ VALUES (9, 1, 'nowhere', 1)" \
  "main|DROP INDEX @_towns_name CASCADE" \
  "main|INSERT INTO @ VALUES (9, 1, 'nowhere', 1) RETURNING id" \
  "main|ALTER TABLE @_zones DROP CONSTRAINT @_zones_id_key CASCADE" \
  "f|INSERT INTO @ VALUES (10, 1, 'town1', 9) RETURNING id" \
  "main|INSERT INTO @ VALUES (11, 1, 'town1', 1, 9)" \
  "main|ALTER TABLE @_areas DROP CONSTRAINT @_areas_pkey CASCADE" \
  "f|INSERT INTO @ VALUES (11, 1, 'town1', 1, 9) RETURNING id" \
  "main|DROP INDEX @_towns_id"

compare b \
  "main|ALTER TABLE @_items ADD CONSTRAINT @_items_fk FOREIGN KEY (code) REFERENCES @ (code)" \
  "main|ALTER TABLE @ DROP CONSTRAINT @_code_key" \
  "main|ALTER TABLE @ DROP CONSTRAINT IF EXISTS @_code_key" \
  "main|DROP INDEX @_val" \
  "main|ALTER TABLE @_notes DROP CONSTRAINT @_notes_ref_fkey, DROP CONSTRAINT @_notes_ref_fkey" \
  "main|ALTER TABLE @_notes DROP CONSTRAINT IF EXISTS @_notes_tag_fkey, DROP CONSTRAINT IF EXISTS @_notes_tag_fkey" \
  "main|INSERT INTO @_notes VALUES (3, 999, 'nope', 'n3')" \
  "main|INSERT INTO @_notes VALUES (3, 30, 'nope', 'n3') RETURNING id" \
  "main|CREATE UNIQUE INDEX @_code2 ON @ (code)" \
  "main|DROP INDEX @_code2" \
  "main|DROP INDEX @_val" \
  "main|BEGIN; ALTER TABLE @ DROP CONSTRAINT @_code_key CASCADE; ROLLBACK" \
  "f|DELETE FROM @ WHERE id = 1" \
  "f|DELETE FROM @ WHERE id = 2" \
  "main|ALTER TABLE @ DROP CONSTRAINT @_code_key CASCADE" \
  "f|DELETE FROM @ WHERE id IN (1, 2) RETURNING id" \
  "main|INSERT INTO @_items VALUES (2, 12345) RETURNING id" \
  "f|INSERT INTO @ VALUES (7, 30, 'v7') RETURNING id"

compare c \
  "main|INSERT INTO @ VALUES (2, 9)" \
  "f|INSERT INTO @ VALUES (2, 2) RETURNING id"

check "rowbranch.merge of f" "$(outcome main "SELECT 'merged' FROM rowbranch.merge('f')")" "merged "
for t in a a_towns a_zones a_areas b b_notes b_items c c_towns; do
  check "rows of shop_$t after the merge" "$(rows "shop_$t")" "$(rows "twin_$t")"
done
check "the keys left are the plain twins' keys" \
  "$(q -c "SELECT string_agg(k.name, ' ' ORDER BY k.name) FROM rowbranch.foreign_keys k")" \
  "$(q -c "SELECT string_agg(replace(c.conname, 'twin_', 'shop_'), ' ' ORDER BY replace(c.conname, 'twin_', 'shop_')) FROM pg_constraint c
            WHERE c.contype = 'f' AND c.conrelid::regclass::text LIKE 'twin\_%'")"
check "no trigger of a dropped key is left on a plain table" \
  "$(q -c "SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = 'shop_b_notes'::regclass AND t.tgname LIKE 'rowbranch\_%'")" "0"
exit $status
