#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/constraint_comments
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
rm -rf $D
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || { tail -3 $D.log; exit 1; }
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
run() { $P -c "SET rowbranch.branch = '$1'" -c "SET ROLE $2" -c "$3" 2>&1 | sed -E 's/items_p\b/items/g; s/items_p_/items_/g; /^(CONTEXT|LINE)|^ *\^$/d'; }
failures=0
check() {
  if [ "$2" == "$3" ]; then echo "ok   $1"; else failures=$((failures + 1)); echo "FAIL $1: expected [$3], got [$2]"; fi
}
compare() {
  local role=$1 branch=$2 sql=$3 plain enabled
  plain=$(run main "$role" "${sql//\{t\}/items_p}")
  enabled=$(run "$branch" "$role" "${sql//\{t\}/items}")
  check "as $role on $branch: $sql" "$enabled" "$plain"
}

setup="CREATE TABLE {t} (id int PRIMARY KEY, code text NOT NULL, tag text, n int, during int4range,
  CONSTRAINT {t}_code_key UNIQUE (code), CONSTRAINT {t}_tag_key UNIQUE (tag) DEFERRABLE, CONSTRAINT {t}_n_pos CHECK (n > 0),
  CONSTRAINT {t}_during_excl EXCLUDE USING gist (during WITH &&));
CREATE TABLE {t}_kid (id int PRIMARY KEY, item int CONSTRAINT {t}_kid_fk REFERENCES {t});
INSERT INTO {t} SELECT k, 'c' || k, 't' || k, k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 9) k;
COMMENT ON CONSTRAINT {t}_pkey ON {t} IS 'key of {t}';
COMMENT ON CONSTRAINT {t}_code_key ON {t} IS 'code of {t}';
COMMENT ON CONSTRAINT {t}_tag_key ON {t} IS 'tag of {t}';
COMMENT ON CONSTRAINT {t}_n_pos ON {t} IS 'check of {t}';
COMMENT ON CONSTRAINT {t}_during_excl ON {t} IS 'exclusion of {t}';
COMMENT ON CONSTRAINT {t}_kid_fk ON {t}_kid IS 'fk of {t}';
COMMENT ON INDEX {t}_during_excl IS 'exclusion index of {t}';
ALTER INDEX {t}_during_excl SET (fillfactor = 60);
ALTER TABLE {t} OWNER TO alice;
ALTER TABLE {t}_kid OWNER TO alice;"
$P -c "CREATE EXTENSION pg_rowbranch" -c "CREATE ROLE alice" -c "CREATE ROLE bob" \
  -c "${setup//\{t\}/items}" -c "${setup//\{t\}/items_p}" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.enable('items_kid')" -c "SELECT rowbranch.create_branch('f')" >/dev/null

comments="SELECT description FROM pg_description WHERE description LIKE '% of {t}' AND description NOT LIKE '%fk of %' ORDER BY 1;"
settings="SELECT c.reloptions FROM pg_class c JOIN pg_description d ON d.objoid = c.oid AND d.classoid = 'pg_class'::regclass
  WHERE d.description = 'exclusion index of {t}';"
fk_comment="SELECT comment FROM rowbranch.foreign_keys WHERE name = 'items_kid_fk';"
compare alice f "$comments"
compare alice f "$settings"
check "the comment of a foreign key between enabled tables is kept by enable()" "$($P -c "$fk_comment")" "fk of items"
compare alice f "ALTER TABLE {t} RENAME CONSTRAINT {t}_code_key TO {t}_code_u;"
compare alice f "ALTER TABLE {t} RENAME CONSTRAINT {t}_tag_key TO {t}_tag_u;"
compare alice f "$comments"
compare alice main "ALTER TABLE {t} ADD COLUMN extra int;"
compare postgres f "CREATE UNIQUE INDEX {t}_n_u ON {t} (n);"
compare alice f "$comments"
compare alice f "COMMENT ON CONSTRAINT {t}_code_u ON {t} IS NULL;"
compare alice f "COMMENT ON CONSTRAINT {t}_pkey ON {t} IS 'late key of {t}';"
compare alice f "COMMENT ON CONSTRAINT {t}_tag_u ON {t} IS 'late tag of {t}';"
compare alice f "COMMENT ON CONSTRAINT {t}_during_excl ON {t} IS 'late exclusion of {t}';"
compare alice f "COMMENT ON CONSTRAINT {t}_n_pos ON {t} IS '';"
compare alice f "COMMENT ON CONSTRAINT {t}_kid_fk ON {t}_kid IS 'late fk of {t}';"
compare alice f "COMMENT ON CONSTRAINT {t}_id_not_null ON {t} IS 'not null of {t}';"
compare alice f "$comments"
check "COMMENT ON CONSTRAINT of a foreign key between enabled tables" "$($P -c "$fk_comment")" "late fk of items"
compare alice f "COMMENT ON CONSTRAINT {t}_nope ON {t} IS 'nothing of {t}';"
compare alice f "COMMENT ON CONSTRAINT {t}_rb_branch_not_null ON {t} IS 'nothing of {t}';"
compare bob f "COMMENT ON CONSTRAINT {t}_pkey ON {t} IS 'not mine of {t}';"
compare bob f "COMMENT ON CONSTRAINT {t}_nope ON {t} IS 'not mine of {t}';"
compare alice f "BEGIN READ ONLY; COMMENT ON CONSTRAINT {t}_pkey ON {t} IS 'read only of {t}';"
compare alice f "SELECT conname, obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = '{t}'::regclass AND contype IN ('p', 'u', 't') ORDER BY 1;"
compare alice f "$comments"

$P -c "SELECT rowbranch.drop_branch('f')" -c "ALTER TABLE items_kid DROP CONSTRAINT items_kid_fk" -c "ALTER TABLE items_p_kid DROP CONSTRAINT items_p_kid_fk" \
  -c "SELECT rowbranch.disable('items')" >/dev/null
by_name="SELECT conname, contype, obj_description(oid, 'pg_constraint') FROM pg_constraint WHERE conrelid = '{t}'::regclass ORDER BY 1;"
compare alice main "$by_name"
compare alice main "$comments"

pg_ctl -D $D -m fast stop >/dev/null
echo "$failures failures"
[ $failures -eq 0 ]
