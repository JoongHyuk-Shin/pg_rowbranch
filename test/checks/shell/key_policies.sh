#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_key_policies" \
  -c "DROP ROLE IF EXISTS rb_kp_bob" -c "DROP ROLE IF EXISTS rb_kp_ann" -c "DROP ROLE IF EXISTS rb_kp_owner" \
  -c "CREATE DATABASE rb_key_policies" -c "CREATE ROLE rb_kp_bob" -c "CREATE ROLE rb_kp_ann" -c "CREATE ROLE rb_kp_owner"
export PGDATABASE=rb_key_policies
q() { psql -X -q -At -v VERBOSITY=sqlstate "$@" 2>&1 </dev/null; }
status=0
check() {
  if [ "$2" = "$3" ]; then
    echo "ok   $1"
    [ -z "${VERBOSE:-}" ] || echo "  both: $(echo "$3" | grep -v '^-- ' | tr '\n' ' ')"
  else
    echo "FAIL $1: expected [$3], got [$2]"
    status=1
  fi
}
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }

setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE TABLE seen (line text)" -c "CREATE TABLE allowed (owner text)" \
  -c "INSERT INTO allowed VALUES ('rb_kp_bob')" -c "GRANT SELECT ON allowed TO PUBLIC" \
  -c "CREATE FUNCTION see(line text) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER VOLATILE COST 0.0001 AS \$\$ BEGIN INSERT INTO seen VALUES (line); RETURN true; END \$\$"
SHAPES=()

make() {
  local shape=$1 owner=$2 sql=$3 table
  SHAPES+=("$shape")
  for table in $shape ${shape}_main ${shape}_f; do
    setup -c "CREATE TABLE $table (id int PRIMARY KEY, owner text, note text, n int)" \
      -c "INSERT INTO $table SELECT k, CASE WHEN k % 2 = 1 THEN 'rb_kp_bob' ELSE 'other' END, 'n' || k, k FROM generate_series(1, 62) k" \
      -c "GRANT SELECT, INSERT, UPDATE, DELETE ON $table TO rb_kp_bob, rb_kp_ann" \
      -c "$(sql_of "$table" "$owner" "$sql")"
  done
  setup -c "SELECT rowbranch.enable('$shape')"
  if [ "$shape" = parent ]; then setup -c "SELECT rowbranch.enable('parent_kids')"; fi
}
sql_of() {
  local sql=${3//\{t\}/$1}
  if [ "$2" = - ]; then echo "$sql"; else echo "ALTER TABLE $1 OWNER TO $2; $sql"; fi
}
RLS="ALTER TABLE {t} ENABLE ROW LEVEL SECURITY"
OWN="$RLS; CREATE POLICY p ON {t} USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000)"

answers() {
  local table=$1 role=$2 sql number=0 commands=(-c "SET ROLE $2")
  shift 2
  for sql in "$@"; do
    number=$((number + 1))
    commands+=(-c "\\echo -- $number" -c "${sql//\{t\}/$table}")
  done
  q "${commands[@]}"
}
compare() {
  local shape=$1 role=$2 branch number enabled plain got want rows
  shift 2
  for branch in main f; do
    q -c "TRUNCATE seen" >/dev/null
    enabled=$(PGOPTIONS="-c rowbranch.branch=$branch" answers "$shape" "$role" "$@")
    got=$(q -c "SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen")
    q -c "TRUNCATE seen" >/dev/null
    plain=$(answers "${shape}_$branch" "$role" "$@")
    want=$(q -c "SELECT string_agg(DISTINCT line, ' ' ORDER BY line) FROM seen")
    check "$shape as $role on $branch, what see() was given" "$got" "$want"
    number=0
    for sql in "$@"; do
      number=$((number + 1))
      got=$(sed -n "/^-- $number\$/,/^-- $((number + 1))\$/p" <<<"$enabled" | sort)
      want=$(sed -n "/^-- $number\$/,/^-- $((number + 1))\$/p" <<<"$plain" | sort)
      check "$shape as $role on $branch: $sql" "$got" "$want"
    done
    rows="SELECT string_agg(r::text, ' ' ORDER BY r::text) FROM"
    check "$shape, rows on $branch after $role's statements" \
      "$(PGOPTIONS="-c rowbranch.branch=$branch" q -c "$rows $shape r")" "$(q -c "$rows ${shape}_$branch r")"
    if [ "$shape" = parent ]; then
      check "parent, rows that reference it on $branch" \
        "$(PGOPTIONS="-c rowbranch.branch=$branch" q -c "$rows parent_kids r")" "$(q -c "$rows parent_${branch}_kids r")"
    fi
  done
}
own_rows() {
  local shape=$1 branch
  for branch in main f; do
    PGOPTIONS="-c rowbranch.branch=$branch" setup -c "UPDATE $shape SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56"
    setup -c "UPDATE ${shape}_$branch SET n = -n WHERE id BETWEEN 21 AND 30 OR id BETWEEN 51 AND 56"
  done
}

FUNCTIONS="CREATE FUNCTION {t}_mv(k int) RETURNS SETOF int LANGUAGE plpgsql AS 'BEGIN RETURN QUERY UPDATE {t} SET id = id + 4000 WHERE id = k RETURNING id; END'; CREATE FUNCTION {t}_mvd(k int) RETURNS SETOF int LANGUAGE plpgsql SECURITY DEFINER AS 'BEGIN RETURN QUERY UPDATE {t} SET id = id + 4100 WHERE id = k RETURNING id; END'; GRANT EXECUTE ON FUNCTION {t}_mv(int), {t}_mvd(int) TO rb_kp_bob; CREATE VIEW {t}_v AS SELECT * FROM {t}; CREATE VIEW {t}_vi WITH (security_invoker) AS SELECT * FROM {t}; GRANT SELECT, UPDATE, INSERT ON {t}_v, {t}_vi TO rb_kp_bob"
make own - "$OWN; $FUNCTIONS"
make own_subquery - "$FUNCTIONS; $RLS; CREATE POLICY p ON {t} USING (owner IN (SELECT a.owner FROM allowed a)) WITH CHECK (EXISTS (SELECT 1 FROM allowed a WHERE a.owner = {t}.owner) AND id < 1000)"
make per_command - "$RLS; CREATE POLICY s ON {t} FOR SELECT USING (n <> 5); CREATE POLICY i ON {t} FOR INSERT WITH CHECK (false); CREATE POLICY u ON {t} FOR UPDATE USING (owner = current_user) WITH CHECK (id < 1000 AND note <> 'bad'); CREATE POLICY d ON {t} FOR DELETE USING (false)"
make update_stricter - "$RLS; CREATE POLICY s ON {t} FOR SELECT USING (true); CREATE POLICY i ON {t} FOR INSERT WITH CHECK (true); CREATE POLICY u ON {t} FOR UPDATE USING (owner = current_user) WITH CHECK (id < 500)"
make restrictive - "$OWN; CREATE POLICY r ON {t} AS RESTRICTIVE USING (n <> 5) WITH CHECK (note <> 'bad'); CREATE POLICY ru ON {t} AS RESTRICTIVE FOR UPDATE USING (n <> 7) WITH CHECK (n < 900)"
make forced rb_kp_owner "$OWN; CREATE POLICY o ON {t} TO rb_kp_owner USING (n < 20) WITH CHECK (n < 900); ALTER TABLE {t} FORCE ROW LEVEL SECURITY"
make uniques - "$OWN; ALTER TABLE {t} ADD UNIQUE (n)"
make statement_trigger - "CREATE FUNCTION {t}_st() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NULL; END'; CREATE TRIGGER a AFTER UPDATE ON {t} FOR EACH STATEMENT EXECUTE FUNCTION {t}_st(); $OWN"
make row_trigger - "CREATE FUNCTION {t}_rt() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN IF OLD.note = ''n9'' THEN NEW.owner := ''other''; ELSIF OLD.note = ''n10'' THEN NEW.note := ''x''; END IF; RETURN NEW; END'; CREATE TRIGGER b BEFORE UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_rt(); $OWN"
make generated - "$OWN; ALTER TABLE {t} ADD COLUMN twice int GENERATED ALWAYS AS (n * 2) STORED; ALTER TABLE {t} ADD COLUMN flagged boolean; ALTER POLICY p ON {t} USING (owner = current_user AND twice < 100) WITH CHECK (id < 1000 AND twice < 100)"
make column_grants - "$RLS; CREATE POLICY s ON {t} FOR SELECT USING (owner = current_user); CREATE POLICY u ON {t} FOR UPDATE USING (owner = current_user) WITH CHECK (owner = current_user); REVOKE ALL ON {t} FROM rb_kp_bob, rb_kp_ann; GRANT SELECT (id, owner), UPDATE (id) ON {t} TO rb_kp_bob; GRANT UPDATE (id) ON {t} TO rb_kp_ann; UPDATE {t} SET owner = 'rb_kp_ann' WHERE id = 31"
make no_policy - "$RLS"
make parent - "$OWN; CREATE TABLE {t}_kids (kid int PRIMARY KEY, pid int REFERENCES {t} ON UPDATE CASCADE); INSERT INTO {t}_kids SELECT k, k FROM generate_series(1, 40) k"
make composite - "ALTER TABLE {t} DROP CONSTRAINT {t}_pkey; ALTER TABLE {t} ADD PRIMARY KEY (id, owner); $RLS; CREATE POLICY p ON {t} USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000)"
setup -c "SELECT rowbranch.create_branch('f')"
for shape in "${SHAPES[@]}"; do own_rows "$shape"; done

KEYS=(
  "WITH q(k) AS (VALUES (41), (42)) UPDATE {t} t SET id = t.id + 460 FROM q WHERE t.id = q.k RETURNING t.id"
  "WITH q AS (SELECT id FROM {t}) UPDATE {t} SET id = id + 470 WHERE id IN (SELECT id FROM q WHERE id IN (43, 44)) RETURNING id"
  "UPDATE {t} SET id = id + 700, n = 5 WHERE id IN (45, 46) RETURNING id"
  "UPDATE {t} SET id = 801, n = 5 WHERE id = 47"
  "UPDATE {t} SET id = 500 / (id - 48) WHERE id = 48 RETURNING id"
  "UPDATE {t} SET id = id + 500 WHERE 100 / (50 - id) > 0 AND id IN (49, 50) RETURNING id"
  "UPDATE {t} SET id = NULL, owner = 'other' WHERE id = 51"
  "UPDATE {t} SET id = NULL WHERE id = 52"
  "UPDATE {t} SET id = NULL WHERE id = 53"
  "UPDATE {t} SET id = 14, owner = 'other' WHERE id = 55"
  "UPDATE {t} SET id = 14 WHERE id = 56"
  "UPDATE {t} SET id = id + 100, owner = 'rb_kp_bob' WHERE id = 6 RETURNING *"
  "UPDATE {t} SET id = 108 WHERE id = 8 RETURNING id"
  "UPDATE {t} SET id = 110 WHERE note = 'n10' RETURNING id"
  "UPDATE {t} SET id = id + 200 WHERE id IN (9, 12) RETURNING id, owner"
  "UPDATE {t} SET id = 103 WHERE id = 3 RETURNING id, owner, note"
  "UPDATE {t} SET id = 2000 WHERE id = 7"
  "UPDATE {t} SET id = 14 WHERE id = 13"
  "UPDATE {t} SET id = 116, owner = 'other' WHERE id = 15"
  "UPDATE {t} SET id = id + 300 WHERE see(note) AND id IN (16, 17, 21, 22) RETURNING id"
  "UPDATE {t} s SET id = s.id + 400 FROM (VALUES (18), (19), (24)) v(k) WHERE s.id = v.k RETURNING s.id"
  "UPDATE {t} s SET id = s.id + 430 FROM (VALUES (61), (62)) v(k) WHERE s.id = v.k RETURNING s.id, v.k"
  "UPDATE {t} s SET id = s.id + 450 FROM {t} b WHERE s.id = 23 AND b.id IN (24, 25) RETURNING s.id"
  "UPDATE {t} SET id = (SELECT max(id) + 600 FROM {t}) WHERE id = 1 RETURNING id"
  "UPDATE {t} SET id = 651 WHERE id = (SELECT min(id) FROM {t} WHERE note <> 'n1') RETURNING id"
  "UPDATE {t} SET id = 652 WHERE id IN (SELECT id FROM {t} WHERE note = 'n26') RETURNING id"
  "UPDATE {t} SET id = id + 1 WHERE id IN (SELECT id FROM {t} WHERE id = 27 FOR UPDATE) RETURNING id"
  "UPDATE {t} SET note = 'bad', id = 700 WHERE id = 29 RETURNING id"
  "UPDATE {t} SET (id, note) = (719, 'm') WHERE id IN (30, 31) RETURNING id, note"
  "UPDATE {t} SET id = DEFAULT WHERE id IN (32, 33)"
  "UPDATE {t} SET id = 735 WHERE id IN (34, 35) RETURNING old.id, new.id"
  "UPDATE {t} SET id = id + 900 WHERE id IN (36, 37) RETURNING WITH (OLD AS o) o.id, o.note"
  "WITH m AS (UPDATE {t} SET id = id + 1000 WHERE id IN (5, 4) RETURNING id, owner) SELECT * FROM m"
  "WITH m AS (UPDATE {t} SET id = id + 750 WHERE id IN (38, 39) RETURNING id) SELECT * FROM m"
  "MERGE INTO {t} t USING (VALUES (2), (40)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 800"
  "MERGE INTO {t} t USING (VALUES (40), (27)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET id = t.id + 820"
  "INSERT INTO {t} (id, owner, note, n) VALUES (40, 'rb_kp_bob', 'up', 400) ON CONFLICT (id) DO UPDATE SET id = 840, note = 'up' RETURNING id"
)
TAGS=(
  "DO \$\$ BEGIN UPDATE {t} SET id = id + 1500, owner = current_user WHERE id = 10; IF FOUND THEN RAISE EXCEPTION 'found' USING ERRCODE = 'RB9XX'; END IF; END \$\$"
  "CREATE TEMP VIEW own_rows AS SELECT * FROM {t} WHERE n >= 0"
  "UPDATE own_rows SET id = id + 2100, owner = current_user WHERE id IN (6, 11) RETURNING id"
  "UPDATE own_rows SET id = id + 800, owner = current_user WHERE id IN (6, 11) RETURNING id"
  "CREATE TEMP VIEW own_rows_i WITH (security_invoker) AS SELECT * FROM {t}"
  "UPDATE own_rows_i SET id = id + 600 WHERE id IN (8, 25) RETURNING id"
  "PREPARE moved AS UPDATE {t} SET id = id + 400, owner = current_user WHERE id = \$1 RETURNING id, owner"
  "EXECUTE moved(6)"
  "EXECUTE moved(57)"
  "SET row_security = off"
  "UPDATE {t} SET id = 778 WHERE id = 10 RETURNING id"
  "UPDATE {t} SET id = 778 WHERE id = 59 RETURNING id"
)

VIEWS=(
  "UPDATE {t}_v SET id = id + 5000 WHERE id IN (6, 7) RETURNING id"
  "UPDATE {t}_v SET id = 5100, owner = 'rb_kp_bob' WHERE id = 10 RETURNING id, owner"
  "UPDATE {t}_vi SET id = id + 630 WHERE id IN (8, 15) RETURNING id"
  "UPDATE {t}_vi SET id = 5300, owner = 'rb_kp_bob' WHERE id = 12 RETURNING id"
  "SELECT {t}_mv(14)"
  "SELECT {t}_mv(13)"
  "SELECT {t}_mvd(16)"
  "SELECT {t}_mvd(58)"
)
PREPARED=(
  "PREPARE moved AS UPDATE {t} SET id = id + 860, owner = 'rb_kp_bob' WHERE id = \$1 RETURNING id, owner"
  "EXECUTE moved(18)"
  "SET ROLE rb_kp_bob"
  "EXECUTE moved(20)"
  "EXECUTE moved(59)"
  "SET ROLE postgres"
  "EXECUTE moved(22)"
  "SET ROLE rb_kp_bob"
  "EXECUTE moved(24)"
  "EXECUTE moved(55)"
)
SUPER=(
  "UPDATE {t} SET id = id + 3000 WHERE id IN (2, 4) RETURNING id, owner"
  "UPDATE {t} SET id = 3500, owner = 'other' WHERE id = 34 RETURNING id, owner"
)
OWNER=(
  "UPDATE {t} SET id = id + 2500 WHERE id IN (12, 38) RETURNING id, owner"
  "UPDATE {t} SET id = id + 2500 WHERE id IN (26, 36) RETURNING id, owner"
  "UPDATE {t} SET id = id + 2600, n = 950 WHERE id = 14 RETURNING id, owner"
  "UPDATE {t} SET id = 500 / (id - 48) WHERE id = 48 RETURNING id"
)

for shape in "${SHAPES[@]}"; do
  compare "$shape" rb_kp_bob "${KEYS[@]}"
done
compare column_grants rb_kp_ann "UPDATE {t} SET id = 9031" "UPDATE {t} SET id = 9032 WHERE false" "UPDATE {t} SET id = id + 1" "UPDATE {t} SET id = 9033 WHERE id = 31"
for shape in own own_subquery per_command statement_trigger restrictive forced uniques composite; do
  compare "$shape" rb_kp_bob "${TAGS[@]}"
done
for shape in own own_subquery; do
  compare "$shape" rb_kp_bob "${VIEWS[@]}"
  compare "$shape" postgres "${PREPARED[@]}"
  compare "$shape" postgres "${SUPER[@]}"
done
compare forced postgres "${SUPER[@]}"
compare forced rb_kp_owner "${OWNER[@]}"
exit $status
