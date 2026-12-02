#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_policies" \
  -c "DROP ROLE IF EXISTS rb_pol_bob" -c "DROP ROLE IF EXISTS rb_pol_carol" \
  -c "CREATE DATABASE rb_policies" -c "CREATE ROLE rb_pol_bob LOGIN" -c "CREATE ROLE rb_pol_carol LOGIN"
export PGDATABASE=rb_policies
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1 </dev/null; }
status=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }

table() {
  echo "CREATE TABLE $1 (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
GRANT SELECT, INSERT, UPDATE, DELETE ON $1 TO rb_pol_bob, rb_pol_carol;
ALTER TABLE $1 ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON $1 USING (owner = current_user) WITH CHECK (owner = current_user);
CREATE POLICY carol_reads ON $1 FOR SELECT TO rb_pol_carol USING (true);
INSERT INTO $1 VALUES (1, 'rb_pol_bob', 'b1'), (2, 'rb_pol_bob', 'b2'), (3, 'rb_pol_carol', 'c3'), (5, 'dave', 'd5');"
}
notes() {
  echo "CREATE TABLE $1 (id int PRIMARY KEY, owner text NOT NULL, body text NOT NULL);
GRANT SELECT, INSERT, UPDATE ON $1 TO rb_pol_bob;
ALTER TABLE $1 ENABLE ROW LEVEL SECURITY;
CREATE POLICY reads ON $1 FOR SELECT USING (owner = current_user);
CREATE POLICY adds ON $1 FOR INSERT WITH CHECK (true);
CREATE POLICY changes ON $1 FOR UPDATE USING (true) WITH CHECK (true);
INSERT INTO $1 VALUES (1, 'rb_pol_bob', 'n1');"
}
marks() {
  echo "CREATE TABLE $1 (id int PRIMARY KEY, body text NOT NULL);
GRANT SELECT, INSERT, UPDATE ON $1 TO rb_pol_bob;
ALTER TABLE $1 ENABLE ROW LEVEL SECURITY;
CREATE POLICY reads ON $1 FOR SELECT USING (true);
CREATE POLICY adds ON $1 FOR INSERT WITH CHECK (body <> 'u');
CREATE POLICY changes ON $1 FOR UPDATE USING (true) WITH CHECK (body <> 'i');
INSERT INTO $1 VALUES (1, 'm1');"
}
tags() {
  echo "CREATE TABLE $1 (id int PRIMARY KEY, tag text UNIQUE, owner text NOT NULL DEFAULT current_user);
GRANT SELECT, INSERT, UPDATE ON $1 TO rb_pol_bob;
ALTER TABLE $1 ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON $1 USING (owner = current_user) WITH CHECK (owner = current_user);
INSERT INTO $1 VALUES (1, 'a', 'rb_pol_bob'), (5, 'e', 'dave');"
}
ticks() {
  echo "CREATE TABLE $1 (id int PRIMARY KEY, a int NOT NULL, note text);
CREATE SEQUENCE $1_seq;
GRANT SELECT, INSERT, UPDATE ON $1 TO rb_pol_bob;
GRANT USAGE ON SEQUENCE $1_seq TO rb_pol_bob;
ALTER TABLE $1 ENABLE ROW LEVEL SECURITY;
CREATE POLICY reads ON $1 FOR SELECT USING (true);
CREATE POLICY adds ON $1 FOR INSERT WITH CHECK (a < 1000);
CREATE POLICY changes ON $1 FOR UPDATE USING (a < 100) WITH CHECK (a < 120);
INSERT INTO $1 SELECT k, 10, 'n' FROM generate_series(1, 5) k UNION ALL SELECT 20, 500, 'hidden';"
}
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE seen (body text)" -c "GRANT ALL ON seen TO PUBLIC" \
  -c "GRANT CREATE ON SCHEMA public TO rb_pol_bob" -c "$(table items)" -c "$(table plain_main)" \
  -c "$(notes notes)" -c "$(notes notes_plain_main)" -c "$(notes notes_plain_f)" \
  -c "$(marks marks)" -c "$(marks marks_plain_main)" -c "$(marks marks_plain_f)" \
  -c "$(tags tags)" -c "$(tags tags_plain_main)" -c "$(tags tags_plain_f)" \
  -c "$(ticks ticks)" -c "$(ticks ticks_plain_main)" -c "$(ticks ticks_plain_f)"
setup -c "SELECT rowbranch.enable('items')" -c "SELECT rowbranch.enable('notes')" -c "SELECT rowbranch.enable('marks')" \
  -c "SELECT rowbranch.enable('tags')" -c "SELECT rowbranch.enable('ticks')" -c "SELECT rowbranch.create_branch('f')" \
  -c "CREATE TABLE plain_f (LIKE plain_main INCLUDING ALL)" -c "INSERT INTO plain_f SELECT * FROM plain_main" \
  -c "GRANT SELECT, INSERT, UPDATE, DELETE ON plain_f TO rb_pol_bob, rb_pol_carol" -c "ALTER TABLE plain_f ENABLE ROW LEVEL SECURITY" \
  -c "CREATE POLICY own_rows ON plain_f USING (owner = current_user) WITH CHECK (owner = current_user)" \
  -c "CREATE POLICY carol_reads ON plain_f FOR SELECT TO rb_pol_carol USING (true)"

# Runs one statement as a role on the enabled table and on the plain table holding the branch's rows; prints both outcomes.
both() {
  local role=$1 branch=$2 sql=$3
  local enabled plain
  local enabled_sql=${sql//\{t\}/items} plain_sql=${sql//\{t\}/plain_$branch}
  enabled_sql=${enabled_sql//\{n\}/notes} plain_sql=${plain_sql//\{n\}/notes_plain_$branch}
  enabled_sql=${enabled_sql//\{m\}/marks} plain_sql=${plain_sql//\{m\}/marks_plain_$branch}
  enabled_sql=${enabled_sql//\{g\}/tags} plain_sql=${plain_sql//\{g\}/tags_plain_$branch}
  enabled_sql=${enabled_sql//\{k\}/ticks} plain_sql=${plain_sql//\{k\}/ticks_plain_$branch}
  enabled=$(q -c "SET rowbranch.branch = '$branch'" -c "SET SESSION AUTHORIZATION $role" -c "$enabled_sql" | grep -v '^SET$')
  plain=$(q -c "SET SESSION AUTHORIZATION $role" -c "$plain_sql" | grep -v '^SET$')
  printf '%s\n--\n%s' "$enabled" "$plain"
}
same() {
  local name=$1 role=$2 branch=$3 sql=$4 expected=$5
  local out
  out=$(both "$role" "$branch" "$sql")
  check "$name on $branch (enabled)" "${out%%$'\n--\n'*}" "$expected"
  check "$name on $branch (plain)" "${out##*$'\n--\n'}" "$expected"
}
counted() {
  local name=$1 branch=$2 sql=$3 expected=$4 taken=$5
  local table
  for table in ticks ticks_plain_$branch; do q -c "SELECT setval('${table}_seq', 1, false)" >/dev/null; done
  same "$name" rb_pol_bob $branch "$sql" "$expected"
  for table in ticks ticks_plain_$branch; do
    check "$name on $branch: sequence values taken ($table)" "$(q -c "SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ${table}_seq")" "$taken"
  done
}

for b in main f; do
  q -c "SET rowbranch.branch = '$b'" -c "SET SESSION AUTHORIZATION rb_pol_bob" -c "UPDATE items SET body = body || '-$b' WHERE id = 2" >/dev/null
  q -c "SET SESSION AUTHORIZATION rb_pol_bob" -c "UPDATE plain_$b SET body = body || '-$b' WHERE id = 2" >/dev/null
  same "upsert of the role's own row in the branch's layer" rb_pol_bob $b \
    "INSERT INTO {t} (id, body) VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body" "up"
  same "upsert of the role's own inherited row" rb_pol_bob $b \
    "INSERT INTO {t} (id, body) VALUES (1, 'up1') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body" "up1"
  same "upsert of a row the UPDATE policy hides" rb_pol_bob $b \
    "INSERT INTO {t} (id, body) VALUES (5, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken'" "ERROR:  42501"
  same "upsert whose proposed row fails WITH CHECK" rb_pol_bob $b \
    "INSERT INTO {t} VALUES (1, 'rb_pol_carol', 'x') ON CONFLICT (id) DO UPDATE SET body = 'y'" "ERROR:  42501"
  same "upsert whose updated row fails WITH CHECK" rb_pol_bob $b \
    "INSERT INTO {t} (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET owner = 'rb_pol_carol'" "ERROR:  42501"
  same "ON CONFLICT DO NOTHING whose proposed row fails WITH CHECK" rb_pol_bob $b \
    "INSERT INTO {t} VALUES (1, 'rb_pol_carol', 'x') ON CONFLICT (id) DO NOTHING" "ERROR:  42501"
  same "upsert in a WITH query on a row the UPDATE policy hides" rb_pol_bob $b \
    "WITH u AS (INSERT INTO {t} (id, body) VALUES (5, 'cte') ON CONFLICT (id) DO UPDATE SET body = 'cte' RETURNING id) SELECT count(*) FROM u" \
    "ERROR:  42501"
  same "a function of the role's own in WHERE sees only the rows the policies allow" rb_pol_bob $b \
    "CREATE FUNCTION pg_temp.peek(text) RETURNS boolean LANGUAGE plpgsql COST 0.0000001 AS \$\$ BEGIN INSERT INTO public.seen VALUES (\$1); RETURN true; END \$\$;
     SELECT count(*) FROM {t} WHERE pg_temp.peek(body); WITH gone AS (DELETE FROM public.seen RETURNING body) SELECT string_agg(body, ',' ORDER BY body) FROM gone" \
    "2
up,up1"
  same "a security_invoker view of the role's own shows only the rows the policies allow" rb_pol_bob $b \
    "CREATE TEMP VIEW mine WITH (security_invoker = true) AS SELECT * FROM {t}; SELECT string_agg(id::text, ',' ORDER BY id) FROM mine" "1,2"
  for t in items plain_$b; do
    setup -c "SET SESSION AUTHORIZATION rb_pol_bob" -c "CREATE VIEW bobs_${t}_$b WITH (security_invoker = true) AS SELECT * FROM $t" \
      -c "GRANT SELECT ON bobs_${t}_$b TO rb_pol_carol"
    setup -c "CREATE VIEW owners_${t}_$b AS SELECT * FROM $t" -c "GRANT SELECT, INSERT, UPDATE, DELETE ON owners_${t}_$b TO rb_pol_bob"
  done
  same "a security_invoker view made by another role applies the reader's policies" rb_pol_carol $b \
    "SELECT string_agg(id::text, ',' ORDER BY id) FROM bobs_{t}_$b" "1,2,3,5"
  same "a view made by a superuser reads the table as its owner" rb_pol_bob $b \
    "SELECT string_agg(id::text, ',' ORDER BY id) FROM owners_{t}_$b" "1,2,3,5"
  same "INSERT through a view made by a superuser checks the new row as the view's owner" rb_pol_bob $b \
    "INSERT INTO owners_{t}_$b VALUES (6, 'rb_pol_carol', 'o6') RETURNING id" "6"
  same "UPDATE through a view made by a superuser checks the new row as the view's owner" rb_pol_bob $b \
    "UPDATE owners_{t}_$b SET body = 'o3' WHERE id = 3 RETURNING id" "3"
  same "DELETE through a view made by a superuser" rb_pol_bob $b "DELETE FROM owners_{t}_$b WHERE id = 6 RETURNING id" "6"
  same "INSERT of a row that fails WITH CHECK" rb_pol_bob $b "INSERT INTO {t} VALUES (7, 'rb_pol_carol', 'x')" "ERROR:  42501"
  same "UPDATE that makes a row fail WITH CHECK" rb_pol_bob $b "UPDATE {t} SET owner = 'rb_pol_carol' WHERE id = 1" "ERROR:  42501"
  same "COPY FROM by a role under a policy" rb_pol_bob $b "COPY {t} (id, body) FROM STDIN" "ERROR:  0A000"
  same "INSERT RETURNING of a row the SELECT policy hides" rb_pol_bob $b \
    "INSERT INTO {n} VALUES (2, 'rb_pol_carol', 'x') RETURNING id" "ERROR:  42501"
  same "INSERT without RETURNING of a row the SELECT policy hides" rb_pol_bob $b \
    "INSERT INTO {n} VALUES (3, 'rb_pol_carol', 'x'); SELECT count(*) FROM {n}" "1"
  same "UPDATE RETURNING that gives a row the SELECT policy hides" rb_pol_bob $b \
    "UPDATE {n} SET owner = 'rb_pol_carol' WHERE id = 1 RETURNING id" "ERROR:  42501"
  same "UPDATE RETURNING WITH (OLD AS o) that gives a row the SELECT policy hides" rb_pol_bob $b \
    "UPDATE {n} SET owner = 'rb_pol_carol' WHERE id = 1 RETURNING WITH (OLD AS o) o.id" "ERROR:  42501"
  same "UPDATE RETURNING WITH (OLD AS o) of the role's own row" rb_pol_bob $b \
    "UPDATE {n} SET body = 'n2' WHERE id = 1 RETURNING WITH (OLD AS o) o.body, body" "n1|n2"
  same "DELETE through a temporary view of the role's own removes only the rows the policies allow" rb_pol_bob $b \
    "CREATE TEMP VIEW mine AS SELECT * FROM {t}; DELETE FROM mine WHERE id IN (1, 3, 5) RETURNING id" "1"
  same "UPDATE through a temporary view of the role's own changes only the rows the policies allow" rb_pol_bob $b \
    "CREATE TEMP VIEW mine AS SELECT * FROM {t}; UPDATE mine SET body = 'v' WHERE id IN (2, 3, 5) RETURNING id" "2"
done
looks="CREATE FUNCTION pg_temp.looks(v int) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS \$\$ BEGIN PERFORM nextval('{k}_seq'); RETURN v < 5; END \$\$"
costly="CREATE FUNCTION pg_temp.costly(v int) RETURNS boolean LANGUAGE plpgsql COST 1000000 AS \$\$ BEGIN RETURN v < 5; END \$\$"
for b in main f; do
  counted "upsert with nextval() in SET of an existing row" $b \
    "INSERT INTO {k} VALUES (1, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('{k}_seq') RETURNING a" "1" 1
  counted "upsert with nextval() in SET of a new key whose row the UPDATE policy would refuse" $b \
    "INSERT INTO {k} VALUES (30, 500, 'new') ON CONFLICT (id) DO UPDATE SET a = nextval('{k}_seq') RETURNING a" "500" 0
  counted "upsert with nextval() in SET of one column and WITH CHECK failing on another" $b \
    "INSERT INTO {k} VALUES (3, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200, note = nextval('{k}_seq')::text" "ERROR:  42501" 1
  counted "upsert with nextval() in SET whose WHERE would read a row the UPDATE policy hides" $b \
    "$looks; INSERT INTO {k} VALUES (20, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('{k}_seq') WHERE pg_temp.looks({k}.a)" "ERROR:  42501" 0
  counted "upsert whose costly WHERE is false and whose new row would fail WITH CHECK" $b \
    "$costly; INSERT INTO {k} VALUES (5, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200 WHERE pg_temp.costly({k}.a);
     SELECT a FROM {k} WHERE id = 5" "10" 0
done
merge_both="WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body)"
declare -A raced
for b in main f; do
  same "MERGE UPDATE of a row the role can read and the UPDATE policy hides, to a row it may write" rb_pol_carol $b \
    "MERGE INTO {t} t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body" \
    "ERROR:  42501"
  same "MERGE UPDATE of a row of main the role can read and the UPDATE policy hides, to a row it may write" rb_pol_carol $b \
    "MERGE INTO {t} t USING (VALUES (5, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body" \
    "ERROR:  42501"
  same "MERGE DELETE of a row the role can read and the DELETE policy hides" rb_pol_carol $b \
    "MERGE INTO {t} t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE" "ERROR:  42501"
  same "MERGE DELETE whose ON condition reads no column of the table" rb_pol_bob $b \
    "MERGE INTO {t} t USING (VALUES (1)) s(x) ON s.x = 1 WHEN MATCHED THEN DELETE" "ERROR:  42501"
  same "MERGE with UPDATE and INSERT of a row the role can read and the UPDATE policy hides" rb_pol_carol $b \
    "MERGE INTO {t} t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body)" "ERROR:  42501"
  same "MERGE with DELETE and INSERT of a row the role can read and the DELETE policy hides" rb_pol_carol $b \
    "MERGE INTO {t} t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN DELETE
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body)" "ERROR:  42501"
  same "MERGE with UPDATE and INSERT of the role's own row and a new key" rb_pol_bob $b \
    "WITH m AS (MERGE INTO {t} t USING (VALUES (2, 'm2'), (40, 'm40')) s(id, body) ON t.id = s.id $merge_both
     RETURNING merge_action() AS act, t.id, t.owner, t.body) SELECT string_agg(concat_ws(':', act, id, owner, body), ' ' ORDER BY id) FROM m" \
    "UPDATE:2:rb_pol_bob:m2 INSERT:40:rb_pol_bob:m40"
  same "MERGE with UPDATE and INSERT of a key the SELECT policy hides" rb_pol_bob $b \
    "MERGE INTO {t} t USING (VALUES (5, 'm5')) s(id, body) ON t.id = s.id $merge_both" "ERROR:  23505"
  same "MERGE INSERT of a row that fails WITH CHECK" rb_pol_carol $b \
    "MERGE INTO {t} t USING (VALUES (41, 'rb_pol_bob', 'forged')) s(id, owner, body) ON t.id = s.id
     WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.owner, s.body)" "ERROR:  42501"
  same "MERGE with UPDATE and INSERT whose UPDATE makes a row fail WITH CHECK" rb_pol_bob $b \
    "MERGE INTO {t} t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = 'rb_pol_carol'
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, 'x')" "ERROR:  42501"
  same "MERGE UPDATE over the role's own row and rows the SELECT policy hides" rb_pol_bob $b \
    "MERGE INTO {t} t USING (VALUES (2), (3), (5)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = t.body || '+' RETURNING t.id" "2"
  same "MERGE checks an updated row with the UPDATE policy and an inserted row with the INSERT policy" rb_pol_bob $b \
    "MERGE INTO {m} t USING (VALUES (1, 'u'), (9, 'i')) s(id, body) ON t.id = s.id $merge_both;
     SELECT string_agg(id || body, ',' ORDER BY id) FROM {m}" "1u,9i"
  same "MERGE UPDATE to a row the UPDATE policy refuses" rb_pol_bob $b \
    "MERGE INTO {m} t USING (VALUES (1, 'i')) s(id, body) ON t.id = s.id $merge_both" "ERROR:  42501"
  same "upsert with SET (a, b) = (SELECT ...) of the role's own row" rb_pol_bob $b \
    "INSERT INTO {t} (id, body) VALUES (2, 'q') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'sub') RETURNING body" "sub"
  same "upsert with SET (a, b) = (SELECT ...) of a row the policies hide" rb_pol_bob $b \
    "INSERT INTO {t} (id, body) VALUES (5, 'q') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'sub')" "ERROR:  42501"
  same "upsert with SET (a, b) = (SELECT ...) whose proposed row fails WITH CHECK" rb_pol_bob $b \
    "INSERT INTO {t} VALUES (2, 'rb_pol_carol', 'x') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'y')" "ERROR:  42501"
  same "upsert with SET (a, b) = (SELECT ...) whose updated row fails WITH CHECK" rb_pol_bob $b \
    "INSERT INTO {t} (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT 'rb_pol_carol', 'y')" "ERROR:  42501"
  same "DO NOTHING on another unique column, proposed row failing WITH CHECK" rb_pol_bob $b \
    "INSERT INTO {g} VALUES (7, 'g', 'rb_pol_carol') ON CONFLICT (tag) DO NOTHING" "ERROR:  42501"
  same "DO NOTHING on another unique column held by a row the policies hide" rb_pol_bob $b \
    "INSERT INTO {g} (id, tag) VALUES (9, 'e') ON CONFLICT (tag) DO NOTHING RETURNING id; SELECT count(*) FROM {g}" "1"
  same "DO NOTHING on another unique column with a new value" rb_pol_bob $b \
    "INSERT INTO {g} (id, tag) VALUES (8, 'h') ON CONFLICT (tag) DO NOTHING RETURNING id, owner" "8|rb_pol_bob"
  for t in items plain_$b; do
    q -c "SET rowbranch.branch = '$b'" -c "BEGIN" -c "UPDATE $t SET owner = 'rb_pol_bob' WHERE id = 3" -c "SELECT pg_sleep(1.5)" \
      -c "COMMIT" >/dev/null &
    first=$!
    sleep 0.4
    raced[$t]=$(q -c "SET rowbranch.branch = '$b'" -c "SET SESSION AUTHORIZATION rb_pol_carol" \
      -c "MERGE INTO $t t USING (VALUES (3)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = 'raced'" |
      grep -v '^SET$')
    wait $first
  done
  check "MERGE UPDATE that waits for another session to give its row to another owner on $b (enabled)" "${raced[items]}" "ERROR:  42501"
  check "MERGE UPDATE that waits for another session to give its row to another owner on $b (plain)" "${raced[plain_$b]}" "ERROR:  42501"
done
for b in main f; do
  check "rows on $b match the plain table" \
    "$(q -c "SET rowbranch.branch = '$b'" -c "SELECT string_agg(id || ':' || owner || ':' || body, ' ' ORDER BY id) FROM items" | grep -v '^SET$')" \
    "$(q -c "SELECT string_agg(id || ':' || owner || ':' || body, ' ' ORDER BY id) FROM plain_$b")"
done
exit $status
