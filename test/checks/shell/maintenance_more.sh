#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")/../../.."
make -s install >/dev/null
D=.burn/maintenance_more
pg_ctl -D $D -m immediate stop >/dev/null 2>&1
rm -rf $D
initdb -D $D -A trust -U postgres --no-sync >/dev/null
printf "port = %s\nunix_socket_directories = ''\nlisten_addresses = '127.0.0.1'\n" "$PGPORT" >> $D/postgresql.conf
cat rowbranch.conf >> $D/postgresql.conf
pg_ctl -D $D -l $D.log -w start >/dev/null || { tail -3 $D.log; exit 1; }
P="psql -X -q -A -t -h 127.0.0.1 -p $PGPORT -U postgres -d postgres"
run() { $P -c "SET rowbranch.branch = '$1'" -c "SET ROLE $2" -c "$3" 2>&1 | sed -E 's/items_p\b/items/g; s/items_p_/items_/g; /^(CONTEXT|LINE)|^ *\^$/d'; }
code() { $P -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$1'" -c "SET ROLE $2" -c "$3" 2>&1; }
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
storage() { $P -c "SELECT $1 FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relkind = 'r' AND c.relname ~ '^(data|base)_' ORDER BY c.relname"; }

setup="CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, grp int, n int, code text CONSTRAINT {t}_code_key UNIQUE);
COMMENT ON TABLE {t} IS 'made before';
COMMENT ON COLUMN {t}.n IS 'a number';
CREATE INDEX {t}_n ON {t} (n);
INSERT INTO {t} SELECT k, 'v' || k, k % 100, k % 100, 'c' || k FROM generate_series(1, 2000) k;
ALTER TABLE {t} OWNER TO alice;"
$P -c "CREATE EXTENSION pg_rowbranch" -c "CREATE ROLE alice" -c "CREATE ROLE bob" -c "CREATE ROLE dave IN ROLE alice" \
  -c "GRANT CREATE ON SCHEMA public TO alice, bob" -c "${setup//\{t\}/items}" -c "${setup//\{t\}/items_p}" \
  -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.create_branch('f')" -c "GRANT SELECT ON items, items_p TO bob" >/dev/null

compare bob f "SELECT obj_description('{t}'::regclass, 'pg_class'), col_description('{t}'::regclass, 4), col_description('{t}'::regclass, 2) IS NULL;"
check "the storage table keeps no comment of its own" \
  "$($P -c "SELECT count(*) FROM pg_description d JOIN pg_class c ON c.oid = d.objoid WHERE c.relname ~ '^data_'")" "0"

for role in alice dave; do
  compare $role f "REINDEX TABLE {t};"
  compare $role main "REINDEX (VERBOSE false) INDEX {t}_n;"
  compare $role f "REINDEX INDEX public.{t}_code_key;"
  compare $role f "CLUSTER {t} USING {t}_pkey;"
  compare $role main "CLUSTER {t};"
done
compare bob f "REINDEX TABLE {t};"
compare bob f "REINDEX INDEX {t}_n;"
compare bob main "CLUSTER {t};"
compare alice f "REINDEX INDEX {t}_nope;"
compare alice f "CLUSTER {t} USING {t}_nope;"
compare postgres f "REINDEX TABLE CONCURRENTLY {t};"
compare postgres f "REINDEX INDEX CONCURRENTLY {t}_n;"
check "REINDEX CONCURRENTLY by an owner without USAGE on schema rowbranch is refused" \
  "$(code f alice "REINDEX TABLE CONCURRENTLY items;")" "ERROR:  0A000"
check "the storage tables keep their rows on f after CLUSTER" "$(run f alice "SELECT count(*), sum(id) FROM items")" "2000|2001000"
check "CLUSTER marks the primary key of the storage table" "$(storage "(SELECT ic.relname FROM pg_index i JOIN pg_class ic ON ic.oid = i.indexrelid WHERE i.indrelid = c.oid AND i.indisclustered)")" "
items_pkey"

compare alice f "CREATE STATISTICS {t}_s (dependencies) ON grp, n FROM {t};"
compare alice f "CREATE STATISTICS ON grp, n FROM {t};"
compare alice f "CREATE STATISTICS IF NOT EXISTS {t}_s ON grp FROM {t};"
compare alice f "CREATE STATISTICS {t}_s ON grp, n FROM {t};"
compare alice f "CREATE STATISTICS {t}_x ON rb_branch, n FROM {t};"
compare alice f "CREATE STATISTICS {t}_x ON (rb_seq + n), grp FROM {t};"
compare alice f "CREATE STATISTICS {t}_e ON (n + grp), val FROM {t};"
compare bob f "CREATE STATISTICS {t}_b ON grp, n FROM {t};"
compare dave f "CREATE STATISTICS {t}_d ON grp, n FROM {t};"
names="('{t}_s', '{t}_grp_n_stat', '{t}_e', '{t}_d', '{t}_b', '{t}_x')"
compare postgres f "SELECT s.stxname, s.stxnamespace::regnamespace, s.stxowner::regrole FROM pg_statistic_ext s WHERE s.stxname IN $names ORDER BY 1;"
compare alice f "ANALYZE {t}; SELECT count(*) FROM pg_stats_ext WHERE statistics_name IN $names AND dependencies IS NOT NULL;"
compare alice f "DROP STATISTICS {t}_s, {t}_grp_n_stat; DROP STATISTICS {t}_s;"

compare alice f "ALTER TABLE {t} SET (fillfactor = 70, autovacuum_enabled = false, toast.autovacuum_enabled = false);"
check "both storage tables carry the parameters" "$(storage "array_to_string(c.reloptions, ',')")" \
  "fillfactor=70,autovacuum_enabled=false
fillfactor=70,autovacuum_enabled=false"
compare alice f "ALTER TABLE {t} RESET (fillfactor, autovacuum_enabled);"
check "after RESET (fillfactor) the data table has the fillfactor enable() gives it" "$(storage "array_to_string(c.reloptions, ',')")" "
fillfactor=50"
compare alice f "ALTER TABLE {t} SET (security_barrier = true);"
compare alice f "ALTER TABLE {t} SET (fillfactor = 5);"
compare bob f "ALTER TABLE {t} RESET (fillfactor);"
compare alice f "ALTER TABLE {t} ALTER COLUMN val SET STATISTICS 50, ALTER COLUMN n SET STATISTICS 70;"
check "SET STATISTICS reaches the data table and leaves the base table at 0" \
  "$(storage "(SELECT a.attstattarget FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'val')")" "0
50"
compare alice f "ALTER TABLE {t} ALTER COLUMN rb_seq SET STATISTICS 50;"
compare alice f "ALTER TABLE {t} ALTER COLUMN nope SET STATISTICS 50;"
compare alice f "ALTER TABLE {t} ADD COLUMN extra int, ALTER COLUMN extra SET STATISTICS 30, SET (fillfactor = 70), RESET (fillfactor); SELECT count(extra) FROM {t};"
check "SET STATISTICS of the column added in the same statement" \
  "$(storage "(SELECT a.attstattarget FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'extra')")" "
30"
compare alice f "ALTER TABLE IF EXISTS {t}_nope SET (fillfactor = 70);"

compare bob f "ALTER INDEX {t}_n RENAME TO {t}_m;"
compare alice f "ALTER INDEX {t}_n RENAME TO {t}_code_key;"
check "ALTER INDEX to a name that schema rowbranch holds" "$(run f alice "ALTER INDEX items_n RENAME TO branch_list; REINDEX INDEX branch_list; CLUSTER items USING branch_list;")" ""
check "the storage name of branch_list" "$($P -c "SELECT storage_name FROM rowbranch.index_names WHERE user_name = 'branch_list'")" "branch_list1"
check "ALTER INDEX back to its old name" "$(run f alice "ALTER INDEX branch_list RENAME TO items_n; REINDEX INDEX items_n;")" ""
check "rowbranch.index_names after the rename and back" "$($P -c "SELECT storage_name, user_name FROM rowbranch.index_names ORDER BY 1")" "items_code_key|items_code_key"
compare alice f "BEGIN; ALTER INDEX {t}_n RENAME TO {t}_m; ROLLBACK; DROP INDEX {t}_m;"
compare alice f "ALTER INDEX {t}_n RENAME TO {t}_m; REINDEX INDEX {t}_m; CLUSTER {t} USING {t}_m;"
compare alice f "DROP INDEX {t}_n;"
compare alice f "ALTER INDEX IF EXISTS {t}_n RENAME TO {t}_o;"
compare alice f "ALTER INDEX {t}_code_key RENAME TO {t}_code_u;"
compare alice f "INSERT INTO {t} VALUES (3001, 'x', 1, 1, 'c5') ON CONFLICT ON CONSTRAINT {t}_code_u DO NOTHING RETURNING id;"
compare alice f "INSERT INTO {t} VALUES (3001, 'x', 1, 1, 'c5') ON CONFLICT ON CONSTRAINT {t}_code_key DO NOTHING RETURNING id;"
compare alice f "INSERT INTO {t} VALUES (3002, 'x', 1, 1, 'c6');"
compare alice f "ALTER TABLE {t} DROP CONSTRAINT {t}_code_u; INSERT INTO {t} VALUES (3003, 'x', 1, 1, 'c7') RETURNING code;"
compare alice f "ALTER INDEX {t}_pkey RENAME TO {t}_pk; INSERT INTO {t} VALUES (1, 'x') ON CONFLICT ON CONSTRAINT {t}_pk DO UPDATE SET val = 'up' RETURNING val;"
compare alice f "DROP INDEX {t}_pk;"
compare alice f "INSERT INTO {t} VALUES (4000, 'f') RETURNING id; SELECT count(*), sum(id), count(*) FILTER (WHERE val = 'up') FROM {t};"

$P -c "CREATE SCHEMA b AUTHORIZATION alice" -c "CREATE TABLE b.items (id int PRIMARY KEY, n int)" -c "CREATE INDEX items_q ON b.items (n)" \
  -c "INSERT INTO b.items SELECT k, k FROM generate_series(1, 50) k" -c "ALTER TABLE b.items OWNER TO alice" >/dev/null
check "enable() of a second table" "$($P -c "SELECT rowbranch.merge('f')" -c "SELECT rowbranch.drop_branch('f')" -c "SELECT rowbranch.enable('b.items')" -c "SELECT rowbranch.create_branch('f')" 2>&1)" "3"
check "ALTER INDEX of b.items_q to a storage name that public.items holds" \
  "$(run f alice "ALTER INDEX b.items_q RENAME TO items_m; REINDEX INDEX b.items_m; CLUSTER b.items USING items_m; SELECT count(*) FROM b.items")" "50"
check "the user's name of b.items_m" "$($P -c "SELECT storage_name, user_name FROM rowbranch.index_names WHERE user_name = 'items_m'")" "items_m1|items_m"
check "both indexes by their names" "$(run f alice "REINDEX INDEX public.items_m; DROP INDEX b.items_m; DROP INDEX public.items_m; SELECT count(*) FROM items")" "2002"

in_use="CREATE TABLE {t}_up (id int PRIMARY KEY, word text);
INSERT INTO {t}_up VALUES (1, 'a'), (2, 'b');
CREATE TABLE {t}_late (id int PRIMARY KEY, up int, CONSTRAINT {t}_late_fk FOREIGN KEY (up) REFERENCES {t}_up DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE {t}_again (id int PRIMARY KEY);
CREATE FUNCTION {t}_again() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN TRUNCATE {t}_again; RETURN NULL; END';
CREATE TRIGGER {t}_again BEFORE TRUNCATE ON {t}_again FOR EACH STATEMENT EXECUTE FUNCTION {t}_again();
ALTER TABLE {t}_up OWNER TO alice; ALTER TABLE {t}_late OWNER TO alice; ALTER TABLE {t}_again OWNER TO alice;
GRANT SELECT ON {t}_up TO bob;
INSERT INTO {t}_late VALUES (1, 1);"
check "enable() of the tables in use" \
  "$($P -c "SELECT rowbranch.merge('f')" -c "SELECT rowbranch.drop_branch('f')" -c "${in_use//\{t\}/items}" -c "${in_use//\{t\}/items_p}" \
    -c "SELECT rowbranch.enable('items_up'), rowbranch.enable('items_late'), rowbranch.enable('items_again')" -c "SELECT rowbranch.create_branch('f')" 2>&1 | grep ERROR)" ""
pending="BEGIN; INSERT INTO {t}_late VALUES (2, 99);"
compare alice main "$pending CLUSTER {t}_late USING {t}_late_pkey;"
compare alice f "$pending CLUSTER {t}_late USING {t}_late_pkey;"
compare alice f "BEGIN; DELETE FROM {t}_up WHERE id = 1; CLUSTER {t}_up USING {t}_up_pkey;"
compare alice f "$pending CLUSTER {t}_late USING nope;"
compare alice f "$pending CLUSTER (nope) {t}_late USING {t}_late_pkey;"
compare alice f "$pending CLUSTER {t}_late;"
compare alice f "$pending CLUSTER {t}_up USING {t}_up_pkey; SELECT 'clustered';"
compare alice f "CLUSTER {t}_late USING {t}_late_pkey; SELECT 'clustered';"
compare alice f "$pending CLUSTER {t}_late;"
cursor="BEGIN; DECLARE c CURSOR FOR SELECT id FROM {t}_up; FETCH 1 FROM c;"
compare alice main "$cursor TRUNCATE {t}_up;"
compare alice f "$cursor TRUNCATE {t}_late, {t}_up;"
compare alice f "$cursor CLUSTER {t}_up USING {t}_up_pkey;"
compare bob f "$cursor TRUNCATE {t}_up;"
compare alice f "$cursor TRUNCATE {t}_late; SELECT count(*) FROM {t}_late;"
compare alice f "BEGIN; DECLARE c CURSOR FOR SELECT id FROM {t}_late; INSERT INTO {t}_late VALUES (2, 99); TRUNCATE {t}_late;"
compare alice f "BEGIN; DECLARE c CURSOR FOR SELECT id FROM {t}_late; CLOSE c; TRUNCATE {t}_late; SELECT count(*) FROM {t}_late;"
compare alice f "TRUNCATE {t}_again;"

linked="CREATE TABLE {t}_top (id int PRIMARY KEY, tip int);
CREATE TABLE {t}_mid (id int PRIMARY KEY, top int NOT NULL REFERENCES {t}_top ON DELETE SET NULL);
CREATE TABLE {t}_low (id int PRIMARY KEY, mid int REFERENCES {t}_mid ON DELETE CASCADE, up int REFERENCES {t}_low DEFERRABLE INITIALLY DEFERRED);
INSERT INTO {t}_top VALUES (1, 1), (2, 2); INSERT INTO {t}_mid VALUES (1, 1), (2, 2); INSERT INTO {t}_low VALUES (1, 1, NULL), (2, 2, 1);
ALTER TABLE {t}_top ADD CONSTRAINT {t}_top_tip FOREIGN KEY (tip) REFERENCES {t}_low DEFERRABLE INITIALLY DEFERRED;
CREATE TABLE {t}_bare (id int PRIMARY KEY, ser serial, CONSTRAINT {t}_bare_fk FOREIGN KEY (ser) REFERENCES {t}_top);
CREATE TABLE {t}_kept (id int PRIMARY KEY);
CREATE TABLE {t}_side (id int PRIMARY KEY, kept int REFERENCES {t}_kept);
INSERT INTO {t}_kept VALUES (1); INSERT INTO {t}_side VALUES (1, 1);
CREATE TABLE {t}_fired (what text);
CREATE FUNCTION {t}_fired() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN INSERT INTO {t}_fired VALUES (replace(TG_TABLE_NAME, ''items_p_'', ''items_'') || '' '' || TG_WHEN || '' '' || TG_OP); RETURN NULL; END';
CREATE TRIGGER before_it BEFORE TRUNCATE ON {t}_top FOR EACH STATEMENT EXECUTE FUNCTION {t}_fired();
CREATE TRIGGER after_it AFTER TRUNCATE ON {t}_mid FOR EACH STATEMENT EXECUTE FUNCTION {t}_fired();
CREATE TRIGGER of_rows AFTER DELETE OR UPDATE ON {t}_mid FOR EACH STATEMENT EXECUTE FUNCTION {t}_fired();
CREATE TRIGGER of_rows AFTER DELETE OR UPDATE ON {t}_low FOR EACH STATEMENT EXECUTE FUNCTION {t}_fired();
GRANT TRUNCATE ON {t}_top, {t}_low TO bob;"
check "enable() of the linked tables" \
  "$($P -c "SELECT rowbranch.drop_branch('f')" -c "${linked//\{t\}/items}" -c "${linked//\{t\}/items_p}" \
    -c "SELECT rowbranch.enable('items_' || n) FROM unnest('{top,mid,low,bare,kept}'::text[]) n" -c "SELECT rowbranch.create_branch('f')" 2>&1 | grep ERROR)" ""
after="SELECT (SELECT count(*) FROM {t}_top), (SELECT count(*) FROM {t}_mid), (SELECT count(*) FROM {t}_low), (SELECT count(*) FROM {t}_kept), (SELECT count(*) FROM {t}_side), (SELECT count(*) FROM {t}_up), (SELECT count(*) FROM {t}_late); SELECT what FROM {t}_fired; SET CONSTRAINTS ALL IMMEDIATE; ROLLBACK;"
for branch in main f; do
  for list in "{t}_up" "{t}_up, {t}_late" "{t}_late, {t}_up" "{t}_up CASCADE" "{t}_late CASCADE" \
    "{t}_top" "{t}_top, {t}_mid" "{t}_mid" "{t}_low" "{t}_top, {t}_mid, {t}_low, {t}_bare" "{t}_bare, {t}_low, {t}_mid, {t}_top" "{t}_mid, {t}_bare, {t}_top, {t}_low" \
    "{t}_top CASCADE" "{t}_low CASCADE" "{t}_mid, {t}_mid CASCADE" "{t}_bare CASCADE" "{t}_kept" "{t}_kept, {t}_side" "{t}_side, {t}_kept" "{t}_kept CASCADE" \
    "{t}_kept, {t}_up, {t}_top CASCADE"; do
    compare postgres $branch "BEGIN; TRUNCATE $list; $after"
  done
  compare postgres $branch "BEGIN; TRUNCATE {t}_up, {t}_late; INSERT INTO {t}_late VALUES (9, 1); SET CONSTRAINTS ALL IMMEDIATE;"
  compare postgres $branch "BEGIN; TRUNCATE {t}_top CASCADE; ROLLBACK; BEGIN; DELETE FROM {t}_mid WHERE id = 2; SELECT what FROM {t}_fired ORDER BY 1;"
  compare bob $branch "TRUNCATE {t}_top CASCADE;"
  compare bob $branch "TRUNCATE {t}_top;"
  compare postgres $branch "$cursor TRUNCATE {t}_up, {t}_late CASCADE;"
  compare postgres $branch "BEGIN; DECLARE c CURSOR FOR SELECT id FROM {t}_late; FETCH c; TRUNCATE {t}_up CASCADE;"
done
check "TRUNCATE ... RESTART IDENTITY CASCADE that reaches a table with a sequence" "$(code f postgres "TRUNCATE items_top RESTART IDENTITY CASCADE" | grep ERROR)" "ERROR:  0A000"

$P -c "CREATE TABLE items_pub (id int PRIMARY KEY)" -c "CREATE TABLE items_sub (id int PRIMARY KEY, pub int REFERENCES items_pub, n int, up int REFERENCES items_sub)" \
  -c "CREATE TABLE items_leaf (id int PRIMARY KEY, sub int REFERENCES items_sub)" \
  -c "INSERT INTO items_pub VALUES (1)" -c "INSERT INTO items_sub VALUES (1, 1, 0)" -c "INSERT INTO items_leaf VALUES (1, 1)" \
  -c "SELECT rowbranch.drop_branch('f')" -c "SELECT rowbranch.enable('items_' || n) FROM unnest('{pub,sub,leaf}'::text[]) n" >/dev/null
holder() { $P -c "BEGIN" -c "UPDATE items_sub SET n = n + 1" -c "SELECT pg_sleep(3)" -c "INSERT INTO items_sub VALUES (2, 1, 0)" -c "COMMIT" >/dev/null; }
holder &
sleep 1
check "a referencing row that commits while TRUNCATE waits is not left without its row" \
  "$(code main postgres "TRUNCATE items_pub, items_sub, items_leaf"; wait; run main postgres "SELECT (SELECT count(*) FROM items_pub), (SELECT count(*) FROM items_sub), (SELECT count(*) FROM items_leaf)")" "ERROR:  23503
1|2|1"
$P -c "CREATE TABLE items_ring (id int PRIMARY KEY, back int)" -c "CREATE TABLE items_back (id int PRIMARY KEY, ring int REFERENCES items_ring, n int)" \
  -c "INSERT INTO items_ring VALUES (1, 1)" -c "INSERT INTO items_back VALUES (1, 1, 0)" -c "ALTER TABLE items_ring ADD FOREIGN KEY (back) REFERENCES items_back" \
  -c "SELECT rowbranch.enable('items_ring'), rowbranch.enable('items_back')" >/dev/null
ring_holder() { $P -c "BEGIN" -c "UPDATE items_back SET n = n + 1" -c "SELECT pg_sleep(3)" -c "INSERT INTO items_back VALUES (2, 1, 0)" -c "COMMIT" >/dev/null; }
ring_holder &
sleep 1
check "a row that commits in a ring of tables while TRUNCATE waits goes too" \
  "$(code main postgres "TRUNCATE items_ring, items_back"; wait; run main postgres "SELECT (SELECT count(*) FROM items_ring), (SELECT count(*) FROM items_back)")" "0|0"
leaf_holder() { $P -c "BEGIN" -c "UPDATE items_leaf SET id = id" -c "SELECT pg_sleep(3)" >/dev/null; }
leaf_holder &
sleep 1
check "a TRUNCATE that times out leaves the key checked for the rest of the session" \
  "$($P -v VERBOSITY=sqlstate -c "SET lock_timeout = 200" -c "TRUNCATE items_pub, items_sub, items_leaf" -c "DELETE FROM items_pub" 2>&1; wait)" "ERROR:  55P03
ERROR:  23503"
check "TRUNCATE CASCADE once nothing holds the rows" \
  "$(code main postgres "TRUNCATE items_pub CASCADE" | grep ERROR; run main postgres "SELECT (SELECT count(*) FROM items_pub), (SELECT count(*) FROM items_sub), (SELECT count(*) FROM items_leaf)")" "0|0|0"
echo "failures: $failures"
pg_ctl -D $D -m fast stop >/dev/null
[ "$failures" -eq 0 ]
