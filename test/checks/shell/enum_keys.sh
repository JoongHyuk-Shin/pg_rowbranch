#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_enum_keys" -c "CREATE DATABASE rb_enum_keys" || exit 1
export PGDATABASE=rb_enum_keys
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1; }
on() { local branch=$1; shift; q -c "SET rowbranch.branch = '$branch'" "$@"; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
tables() {
  echo "CREATE TABLE $1 (id mark PRIMARY KEY, u mark UNIQUE, note text);
        CREATE TABLE $1_kid (k int PRIMARY KEY, m mark REFERENCES $1 (id));
        CREATE TABLE $1_cas (k int PRIMARY KEY, m mark REFERENCES $1 (id) ON DELETE CASCADE);
        CREATE TABLE $1_pair (id pair PRIMARY KEY, note text);
        CREATE TABLE $1_ex (id mark PRIMARY KEY, r int4range, m mark, s int4range, EXCLUDE USING gist (r WITH &&));
        CREATE UNIQUE INDEX $1_ex_m ON $1_ex ((coalesce(m, '70')));
        CREATE TABLE $1_dom (id dtone PRIMARY KEY, note text, alt dtone);
        CREATE UNIQUE INDEX $1_dom_alt ON $1_dom ((coalesce(alt, id)));
        INSERT INTO $1 VALUES ('10', '10', 'a'), ('20', '20', 'b');
        INSERT INTO $1_pair VALUES ((1, 0), 'a'), ((2, 0), 'b');
        INSERT INTO $1_ex VALUES ('10', '[1,5)', '10'), ('20', '[5,9)', NULL);
        INSERT INTO $1_dom VALUES ('a1', 'a'), ('a2', 'c'), ('b1', 'b'), ('b2', 'd');"
}

q -v ON_ERROR_STOP=1 -c "CREATE TYPE mark AS ENUM ('10', '20', '30', '40', '50', '60', '70')" \
  -c "CREATE FUNCTION mark_num(m mark) RETURNS int LANGUAGE sql IMMUTABLE AS 'SELECT (m::text)::int'" \
  -c "CREATE CAST (mark AS int) WITH FUNCTION mark_num(mark) AS IMPLICIT" \
  -c "CREATE TYPE pair AS (a int, b int)" \
  -c "CREATE FUNCTION pair_num(p pair) RETURNS int LANGUAGE sql IMMUTABLE AS 'SELECT p.a * 10 + p.b'" \
  -c "CREATE CAST (pair AS int) WITH FUNCTION pair_num(pair) AS IMPLICIT" -c "CREATE TYPE tone AS ENUM ('a1', 'a2', 'b1', 'b2')" \
  -c "CREATE FUNCTION tone_num(t tone) RETURNS int LANGUAGE sql IMMUTABLE AS 'SELECT ascii(t::text)'" \
  -c "CREATE CAST (tone AS int) WITH FUNCTION tone_num(tone) AS IMPLICIT" -c "CREATE DOMAIN dtone AS tone" \
  -c "$(tables shop)" -c "$(tables twin)" -c "CREATE EXTENSION pg_rowbranch" \
  -c "SELECT rowbranch.enable('shop')" -c "SELECT rowbranch.enable('shop_kid')" -c "SELECT rowbranch.enable('shop_cas')" \
  -c "SELECT rowbranch.enable('shop_pair')" -c "SELECT rowbranch.enable('shop_ex')" -c "SELECT rowbranch.enable('shop_dom')" \
  -c "SELECT rowbranch.create_branch('f')" >/dev/null || exit 1
check "six tables enabled" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "6"
check "the parser itself finds = ambiguous for both key types" \
  "$(q -c "SELECT 1 FROM twin a JOIN twin b ON a.id = b.id"; q -c "SELECT 1 FROM twin_pair a JOIN twin_pair b ON a.id = b.id")" "ERROR:  42725
ERROR:  42725"
check "PostgreSQL refuses an exclusion constraint with = on the enum" \
  "$(q -c "CREATE TABLE twin_eq (m mark, EXCLUDE USING btree (m WITH =))")" "ERROR:  42725"

while IFS='|' read -r branch statement; do
  expected=$(q -c "${statement//\{t\}/twin}")
  actual=$(on "${branch:-main}" -c "${statement//\{t\}/shop}")
  check "${branch:-main}: ${statement//\{t\}/shop}" "$actual" "$expected"
done <<'EOF'
|INSERT INTO {t} VALUES ('30', '30', 'c') RETURNING id, u
f|INSERT INTO {t} VALUES ('40', '40', 'd') RETURNING id, u
|INSERT INTO {t} VALUES ('10', '60', 'dup')
f|INSERT INTO {t} VALUES ('50', '20', 'dup')
|UPDATE {t} SET u = '50' WHERE note = 'c' RETURNING id, u
|UPDATE {t} SET u = '10' WHERE note = 'c'
|UPDATE {t} SET note = 'B' WHERE id = '20'
|INSERT INTO {t} VALUES ('30', '60', 'x') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, u, note
f|INSERT INTO {t} VALUES ('60', '40', 'y') ON CONFLICT (u) DO UPDATE SET note = 'upf' RETURNING id, u, note
|INSERT INTO {t} VALUES ('70', '50', 'z') ON CONFLICT DO NOTHING RETURNING id
f|SELECT id + 1, u + 1 FROM {t} WHERE note = 'b'
|UPDATE {t} t SET note = 'j' FROM (VALUES ('up')) v(n) WHERE t.note = v.n RETURNING t.id, t.note
|UPDATE {t} SET note = 'o' WHERE note = 'j' RETURNING old.note, new.note, old.id
|MERGE INTO {t} t USING (VALUES ('o', 'mm')) v(n, m) ON t.note = v.n WHEN MATCHED THEN UPDATE SET note = v.m RETURNING t.id
|INSERT INTO {t}_pair VALUES ((3, 0), 'c') RETURNING id
f|INSERT INTO {t}_pair VALUES ((4, 0), 'd') RETURNING id
|INSERT INTO {t}_pair VALUES ((1, 0), 'dup')
|INSERT INTO {t}_pair VALUES ((2, 0), 'x') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, note
|UPDATE {t}_pair SET id = (5, 0) WHERE note = 'a' RETURNING id
|DELETE FROM {t}_pair USING (VALUES ('c')) v(n) WHERE {t}_pair.note = v.n RETURNING {t}_pair.id
|INSERT INTO {t}_ex VALUES ('30', '[10,12)', '30') RETURNING id
f|INSERT INTO {t}_ex VALUES ('40', '[12,14)', '40', '[1,3)') RETURNING id
f|INSERT INTO {t}_ex VALUES ('45', '[50,51)', '45', '[2,4)') RETURNING id
|INSERT INTO {t}_ex VALUES ('50', '[4,6)', '50')
f|INSERT INTO {t}_ex VALUES ('50', '[13,15)', '50')
|INSERT INTO {t}_ex VALUES ('50', '[20,21)', '10')
f|INSERT INTO {t}_ex VALUES ('50', '[20,21)', NULL)
f|INSERT INTO {t}_ex VALUES ('60', '[30,31)', '40') ON CONFLICT ((coalesce(m, '70'))) DO UPDATE SET r = '[31,32)' RETURNING id, r
|INSERT INTO {t}_ex VALUES ('60', '[30,31)', '10') ON CONFLICT ((coalesce(m, '70'))) DO UPDATE SET r = excluded.r RETURNING id, r
f|INSERT INTO {t}_ex VALUES ('70', '[31,33)', '60') ON CONFLICT DO NOTHING RETURNING id
f|INSERT INTO {t}_ex VALUES ('70', '[40,41)', '60') ON CONFLICT DO NOTHING RETURNING id
|ALTER TABLE {t}_ex ADD CONSTRAINT {t}_ex_s EXCLUDE USING gist (s WITH &&)
f|INSERT INTO {t}_dom VALUES ('a1', 'dup')
f|INSERT INTO {t}_dom VALUES ('a1', 'y') ON CONFLICT (id) DO UPDATE SET note = 'upf' RETURNING id, note
f|UPDATE {t}_dom t SET note = 'j' FROM (VALUES ('upf')) v(n) WHERE t.note = v.n RETURNING t.id, t.note
f|UPDATE {t}_dom SET note = 'o' WHERE note = 'c' RETURNING old.note, new.note, old.id
f|MERGE INTO {t}_dom t USING (VALUES ('o', 'mm')) v(n, m) ON t.note = v.n WHEN MATCHED THEN UPDATE SET note = v.m RETURNING t.id
f|INSERT INTO {t}_dom VALUES ('a2', 'w') ON CONFLICT ((coalesce(alt, id))) DO UPDATE SET note = 'ex' RETURNING id, note
|INSERT INTO {t}_dom VALUES ('b1', 'w') ON CONFLICT ((coalesce(alt, id))) DO UPDATE SET note = 'exm' RETURNING id, note
|INSERT INTO {t}_dom VALUES ('b2', 'x') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, note
|UPDATE {t}_dom t SET note = 'jm' FROM (VALUES ('up')) v(n) WHERE t.note = v.n RETURNING t.id, t.note
|UPDATE {t}_dom SET note = 'om' WHERE note = 'jm' RETURNING old.note, new.note, old.id
|SELECT note FROM {t}_dom WHERE id = 'b1' ORDER BY note
EOF
check "the planner gets the key comparisons as the type's own = operator" \
  "$(on f -c "EXPLAIN (COSTS OFF) SELECT * FROM shop" -c "EXPLAIN (COSTS OFF) SELECT * FROM shop_pair" | grep -c "rowbranch\.")" "0"
check "merge f into main" "$(q -c "SELECT rowbranch.merge('f')" | grep -c ERROR)" "0"
for t in "" _pair _ex _dom; do
  check "rows of shop$t after the merge" "$(q -c "SELECT string_agg(to_jsonb(r)::text, ' ' ORDER BY to_jsonb(r)::text) FROM shop$t r")" \
    "$(q -c "SELECT string_agg(to_jsonb(r)::text, ' ' ORDER BY to_jsonb(r)::text) FROM twin$t r")"
done

check "a plain table's own foreign key check raises 42725 for this type" "$(q -c "INSERT INTO twin_kid VALUES (1, '10')")" "ERROR:  42725"
q -c "SELECT rowbranch.create_branch('g')" -c "SET rowbranch.branch = 'g'" -c "INSERT INTO shop VALUES ('70', '70', 'g')" >/dev/null
check "a referencing row on main" "$(q -c "INSERT INTO shop_kid VALUES (1, '10') RETURNING k")" "1"
check "a key that only g has, on main" "$(q -c "INSERT INTO shop_kid VALUES (2, '70') RETURNING k")" "ERROR:  23503"
check "the same key on g" "$(on g -c "INSERT INTO shop_kid VALUES (3, '70') RETURNING k")" "3"
check "deleting a referenced row" "$(q -c "DELETE FROM shop WHERE note = 'a'")" "ERROR:  23503"
check "changing a referenced key" "$(q -c "UPDATE shop SET id = '60' WHERE note = 'a'")" "ERROR:  23503"
check "a row of a cascading key" "$(q -c "INSERT INTO shop_cas VALUES (1, '20'), (2, '40') RETURNING k")" "1
2"
check "deleting a row that only a cascading key references" "$(q -c "DELETE FROM shop WHERE note = 'b' RETURNING id")" "20"
check "the cascade removed its row" "$(q -c "SELECT string_agg(k || ':' || m, ' ' ORDER BY k) FROM shop_cas")" "2:40"
check "merge g into main" "$(q -c "SELECT rowbranch.merge('g')" | grep -c ERROR)" "0"
check "referencing rows after merging g" "$(q -c "SELECT string_agg(k || ':' || m, ' ' ORDER BY k) FROM shop_kid")" "1:10 3:70"
exit $status
