#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_replica_role" -c "CREATE DATABASE rb_replica_role" || exit 1
export PGDATABASE=rb_replica_role
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1; }
status=0
check() {
  if [ -z "$3" ] || [[ "$3" == *"could not connect"* ]]; then echo "FAIL $1: nothing to compare with [$3]"; status=1
  elif [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi
}
sub() { echo "$1" | sed "s/{\([a-z]*\)}/\1$2/g"; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }

tables="CREATE TABLE {shop} (id int PRIMARY KEY, code int CHECK (code > 0), tag text UNIQUE, note text NOT NULL,
  span int4range, EXCLUDE USING gist (span WITH &&));
INSERT INTO {shop} SELECT k, k, 't' || k, 'n', int4range(k * 10, k * 10 + 5) FROM generate_series(1, 8) k;
CREATE TABLE {kids} (id int PRIMARY KEY, pid int REFERENCES {shop} ON DELETE CASCADE);
INSERT INTO {kids} SELECT k, k FROM generate_series(1, 8) k;
CREATE TABLE {pk} (id int PRIMARY KEY, pid int REFERENCES {shop});
INSERT INTO {pk} VALUES (1, 6), (2, 8);
CREATE TRIGGER a_origin AFTER INSERT OR UPDATE OR DELETE ON {shop} FOR EACH ROW EXECUTE FUNCTION note();
CREATE TRIGGER b_replica BEFORE INSERT OR UPDATE ON {shop} FOR EACH ROW EXECUTE FUNCTION mark();
CREATE TRIGGER c_always AFTER INSERT ON {shop} FOR EACH STATEMENT EXECUTE FUNCTION note();
CREATE TRIGGER d_kids AFTER INSERT OR DELETE ON {kids} FOR EACH ROW EXECUTE FUNCTION note();
ALTER TABLE {shop} ENABLE REPLICA TRIGGER b_replica;
ALTER TABLE {shop} ENABLE ALWAYS TRIGGER c_always;"
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE seen (n serial, what text)" \
  -c "CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
      INSERT INTO seen (what) VALUES (concat_ws(' ', TG_NAME, TG_OP, CASE WHEN TG_LEVEL = 'ROW' THEN coalesce(NEW.id, OLD.id) END));
      RETURN NULL; END \$\$" \
  -c "CREATE FUNCTION mark() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN NEW.note := NEW.note || '+r'; RETURN NEW; END \$\$" \
  -c "$(sub "$tables" "")" -c "$(sub "$tables" "_p")" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'kids']::regclass[]) t" -c "SELECT rowbranch.create_branch('f')"
check "shop and kids are enabled, pk is not" "$(q -c "SELECT string_agg(user_rel::text, ',' ORDER BY user_rel::text) FROM rowbranch.enabled")" "kids,shop"

seen="WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone"
rows() {
  q -c "SET rowbranch.branch = '$2'" -c "SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM $1 WHERE ${3:-true}"
}
kids() { q -c "SET rowbranch.branch = '$2'" -c "SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM $1 WHERE ${3:-true}"; }
twin() {
  local label=$1 branch=$2 statement=$3 ids=$4 input=${5:-}
  local read="id = ANY ('{$ids}')" enabled plain
  enabled="$(printf '%b' "$input" | q -c "SET rowbranch.branch = '$branch'" -c "SET session_replication_role = replica" -c "$(sub "$statement" "")")"
  enabled="$enabled / $(q -c "$seen") / $(rows shop "$branch" "$read") / $(kids kids "$branch" "$read")"
  plain="$(printf '%b' "$input" | q -c "SET session_replication_role = replica" -c "$(sub "$statement" "_p")")"
  plain="$plain / $(q -c "$seen") / $(rows shop_p main "$read") / $(kids kids_p main "$read")"
  check "$label (on $branch)" "$enabled" "$plain"
}

twin "INSERT stores the row; the replica BEFORE trigger and the ALWAYS trigger fire, the ordinary one does not" f \
  "INSERT INTO {shop} VALUES (10, 1, 't10', 'n', '[100,101)') RETURNING id, note" 10
twin "INSERT stores the row" main "INSERT INTO {shop} VALUES (11, 1, 't11', 'n', '[110,111)') RETURNING id, note" 11
twin "INSERT of a tag a base row holds raises 23505" f "INSERT INTO {shop} VALUES (12, 1, 't1', 'n', '[120,121)')" 1,12
twin "INSERT of a tag a row holds raises 23505" main "INSERT INTO {shop} VALUES (12, 1, 't2', 'n', '[120,121)')" 2,12
twin "INSERT that breaks the CHECK raises 23514" f "INSERT INTO {shop} VALUES (12, 0, 't12', 'n', '[120,121)')" 12
twin "INSERT of NULL into a NOT NULL column raises 23502" f "INSERT INTO {shop} VALUES (12, 1, 't12', NULL, '[120,121)')" 12
twin "INSERT that overlaps a base row's span raises 23P01" f "INSERT INTO {shop} VALUES (12, 1, 't12', 'n', '[12,13)')" 1,12
twin "UPDATE to a tag a base row holds raises 23505" f "UPDATE {shop} SET tag = 't3' WHERE id = 1" 1,3
twin "UPDATE of the key moves the row" f "UPDATE {shop} SET id = 70 WHERE id = 2 RETURNING id, note" 2,70
twin "UPDATE of the key moves the row" main "UPDATE {shop} SET id = 71 WHERE id = 3 RETURNING id, note" 3,71
twin "COPY FROM stores the rows" f "COPY {shop} (id, code, tag, note, span) FROM STDIN" 20,21 '20\t2\tt20\tn\t[200,201)\n21\t2\tt21\tn\t[210,211)\n'
twin "COPY FROM of a tag a base row holds raises 23505" f "COPY {shop} (id, code, tag, note, span) FROM STDIN" 4,22 '22\t2\tt4\tn\t[220,221)\n'
twin "INSERT ... ON CONFLICT DO UPDATE on a base row" f \
  "INSERT INTO {shop} VALUES (1, 5, 't1', 'n', '[10,15)') ON CONFLICT (id) DO UPDATE SET code = EXCLUDED.code RETURNING id, code, note" 1
twin "INSERT ... ON CONFLICT DO NOTHING of a tag a base row holds" f \
  "INSERT INTO {shop} VALUES (23, 5, 't5', 'n', '[230,231)') ON CONFLICT DO NOTHING RETURNING id" 5,23
twin "MERGE updates one row and inserts another" main \
  "MERGE INTO {shop} s USING (VALUES (4, 44), (13, 13)) v(id, code) ON s.id = v.id WHEN MATCHED THEN UPDATE SET code = v.code
   WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.code, 't' || v.id, 'n', int4range(v.id * 10, v.id * 10 + 5))" 4,13
twin "a child row without its parent is accepted" f "INSERT INTO {kids} VALUES (50, 99) RETURNING id" 50,99
twin "an UPDATE that leaves a base child row without its parent is accepted" f "UPDATE {kids} SET pid = 98 WHERE id = 1 RETURNING id, pid" 1,98
twin "an UPDATE that leaves a child row the branch wrote without its parent is accepted" f "UPDATE {kids} SET pid = 96 WHERE id = 50 RETURNING id, pid" 50,96
twin "DELETE of a referenced base row does not cascade" f "DELETE FROM {shop} WHERE id = 7 RETURNING id" 7
twin "DELETE of a base row a plain table references is accepted" f "DELETE FROM {shop} WHERE id = 8 RETURNING id" 8
twin "DELETE of a referenced row does not cascade" main "DELETE FROM {shop} WHERE id = 5 RETURNING id" 5
twin "DELETE of a row a plain table references is accepted" main "DELETE FROM {shop} WHERE id = 6 RETURNING id" 6
twin "TRUNCATE of a referenced table raises 0A000" f "TRUNCATE {shop}" 1
twin "TRUNCATE of a child table" f "TRUNCATE {kids}" 1,2,50

check "f still sees the row main moved to another key (the row f forked from)" "$(q -c "SET rowbranch.branch = 'f'" -c "SELECT concat_ws(':', id, code, tag, note) FROM shop WHERE id IN (3, 71)")" "3:3:t3:n"
check "f still sees the rows main deleted" "$(q -c "SET rowbranch.branch = 'f'" -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM shop WHERE id IN (5, 6)")" "5,6"
check "rowbranch.merge('f') under replica checks the key a plain table holds to a row f deleted" \
  "$(q -c "SET session_replication_role = replica" -c "SELECT rowbranch.merge('f')")" "ERROR:  23503"
check "the plain child's row goes, as from its twin" "$(q -c "DELETE FROM pk WHERE id = 2 RETURNING id")" "$(q -c "DELETE FROM pk_p WHERE id = 2 RETURNING id")"
merged="$(q -c "SET session_replication_role = replica" -c "SELECT rowbranch.merge('f')")"
check "rowbranch.merge('f') under replica goes through then" "$(echo "$merged" | grep -cx '[0-9][0-9]*')" "1"
check "rows of shop on main after the merge" "$(rows shop main)" "$(rows shop_p main)"
check "rows of kids on main after the merge" "$(kids kids main)" "$(kids kids_p main)"
check "rows of the plain child" "$(kids pk main)" "$(kids pk_p main)"

restore_into() {
  psql -X -q -d postgres -c "DROP DATABASE IF EXISTS $1" -c "CREATE DATABASE $1" >/dev/null
  setup -d "$1" -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE seen (n serial, what text)" \
    -c "CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN
        INSERT INTO seen (what) VALUES (concat_ws(' ', TG_NAME, TG_OP, CASE WHEN TG_LEVEL = 'ROW' THEN coalesce(NEW.id, OLD.id) END));
        RETURN NULL; END \$\$" \
    -c "CREATE FUNCTION mark() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN NEW.note := NEW.note || '+r'; RETURN NEW; END \$\$" \
    -c "$(sub "$tables" "" | grep -v '^INSERT')" "${@:2}"
  pg_dump -Fc --data-only -t shop -t kids -t pk -d rb_replica_role_source | pg_restore --data-only --disable-triggers -d "$1" 2>&1
  q -d "$1" -c "$seen" -c "SELECT string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id) FROM shop" \
    -c "SELECT string_agg(id || ':' || pid, ',' ORDER BY id) FROM kids" -c "SELECT string_agg(id || ':' || pid, ',' ORDER BY id) FROM pk" \
    -c "INSERT INTO shop VALUES (40, 4, 't40', 'n', '[400,401)')" -c "INSERT INTO kids VALUES (61, 97)" -c "$seen"
}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_replica_role_source" -c "CREATE DATABASE rb_replica_role_source" >/dev/null
setup -d rb_replica_role_source -c "CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN RETURN NULL; END \$\$" \
  -c "CREATE FUNCTION mark() RETURNS trigger LANGUAGE plpgsql AS \$\$ BEGIN RETURN NEW; END \$\$" -c "$(sub "$tables" "")" \
  -c "SET session_replication_role = replica" -c "INSERT INTO kids VALUES (60, 98)"
check "pg_restore --data-only --disable-triggers into enabled tables" \
  "$(restore_into rb_replica_role_restored -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'kids']::regclass[]) t" \
       -c "SELECT rowbranch.create_branch('f')")" \
  "$(restore_into rb_replica_role_plain)"
check "the restored database has enabled tables" "$(q -d rb_replica_role_restored -c "SELECT count(*) FROM rowbranch.enabled")" "2"
exit $status
