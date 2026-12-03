#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_restrict_codes" -c "CREATE DATABASE rb_restrict_codes"
export PGDATABASE=rb_restrict_codes
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ] && [ -n "$3" ] && [[ "$3" != *psql:* ]]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

tables="CREATE TABLE p (id int PRIMARY KEY, code text UNIQUE, a int, b int, UNIQUE (a, b));
INSERT INTO p SELECT k, 'c' || k, k, k FROM generate_series(1, 12) k;
CREATE TABLE k_pk (id int PRIMARY KEY, pid int REFERENCES p ON DELETE RESTRICT ON UPDATE RESTRICT);
CREATE TABLE k_un (id int PRIMARY KEY, code text REFERENCES p (code) ON DELETE RESTRICT ON UPDATE RESTRICT);
CREATE TABLE k_two (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES p (a, b) ON DELETE RESTRICT ON UPDATE RESTRICT);
CREATE TABLE k_na (id int PRIMARY KEY, pid int REFERENCES p);
CREATE TABLE k_def (id int PRIMARY KEY, pid int REFERENCES p ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE n_pk (id int PRIMARY KEY, pid int REFERENCES p ON DELETE RESTRICT ON UPDATE RESTRICT);
CREATE TABLE n_un (id int PRIMARY KEY, code text REFERENCES p (code) ON DELETE RESTRICT ON UPDATE RESTRICT);
CREATE TABLE n_two (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES p (a, b) ON DELETE RESTRICT ON UPDATE RESTRICT);
CREATE TABLE n_na (id int PRIMARY KEY, pid int REFERENCES p);
INSERT INTO k_pk VALUES (1, 1); INSERT INTO k_un VALUES (1, 'c2'); INSERT INTO k_two VALUES (1, 3, 3); INSERT INTO k_na VALUES (1, 4);
INSERT INTO n_pk VALUES (1, 5); INSERT INTO n_un VALUES (1, 'c6'); INSERT INTO n_two VALUES (1, 7, 7); INSERT INTO n_na VALUES (1, 8);
INSERT INTO k_def VALUES (1, 9);
CREATE TABLE n_cas (id int PRIMARY KEY, pid int REFERENCES p ON DELETE CASCADE ON UPDATE CASCADE);
INSERT INTO n_cas VALUES (1, 10);
CREATE TABLE s (id int PRIMARY KEY, code text UNIQUE, a int, b int, UNIQUE (a, b));
INSERT INTO s SELECT k, 'c' || k, k, k FROM generate_series(1, 6) k;
CREATE TABLE u_pk (id int PRIMARY KEY, sid int REFERENCES s ON DELETE RESTRICT ON UPDATE RESTRICT);
CREATE TABLE u_un (id int PRIMARY KEY, code text REFERENCES s (code) ON DELETE RESTRICT ON UPDATE RESTRICT);
CREATE TABLE u_two (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES s (a, b) ON DELETE RESTRICT ON UPDATE RESTRICT);
CREATE TABLE u_na (id int PRIMARY KEY, sid int REFERENCES s);
INSERT INTO u_pk VALUES (1, 1); INSERT INTO u_un VALUES (1, 'c2'); INSERT INTO u_two VALUES (1, 3, 3); INSERT INTO u_na VALUES (1, 4);
CREATE TABLE r (id int PRIMARY KEY, note text);
INSERT INTO r SELECT k, 'r' FROM generate_series(1, 8) k;
CREATE TABLE r_cas (id int PRIMARY KEY, rid int REFERENCES r ON DELETE CASCADE ON UPDATE CASCADE);
CREATE TABLE r_nul (id int PRIMARY KEY, rid int REFERENCES r ON DELETE SET NULL ON UPDATE SET NULL);
CREATE TABLE r_dfl (id int PRIMARY KEY, rid int DEFAULT 8 REFERENCES r ON DELETE SET DEFAULT ON UPDATE SET DEFAULT);
CREATE TABLE r_res (id int PRIMARY KEY, rid int REFERENCES r ON DELETE RESTRICT ON UPDATE RESTRICT);
CREATE TABLE r_na (id int PRIMARY KEY, rid int REFERENCES r);
INSERT INTO r_cas VALUES (1, 1); INSERT INTO r_nul VALUES (1, 2); INSERT INTO r_dfl VALUES (1, 3);
INSERT INTO r_res VALUES (1, 4); INSERT INTO r_na VALUES (1, 5);"
enabled="p k_pk k_un k_two k_na k_def u_pk u_un u_two u_na r r_cas r_nul r_dfl r_res r_na"
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "CREATE SCHEMA twin" -c "CREATE SCHEMA probe" \
  -c "SET search_path = public" -c "$tables" -c "SET search_path = twin" -c "$tables" -c "SET search_path = public" \
  -c "SELECT rowbranch.enable(t) FROM unnest(string_to_array('$enabled', ' ')::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')" \
  -c "CREATE FUNCTION probe.refusal(v_sql text) RETURNS text LANGUAGE plpgsql AS \$f\$
DECLARE
  v_state text; v_message text; v_detail text; v_hint text; v_schema text; v_table text; v_column text; v_type text; v_constraint text;
BEGIN
  EXECUTE v_sql;
  RETURN 'no error';
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_message = MESSAGE_TEXT, v_detail = PG_EXCEPTION_DETAIL, v_hint = PG_EXCEPTION_HINT,
    v_schema = SCHEMA_NAME, v_table = TABLE_NAME, v_column = COLUMN_NAME, v_type = PG_DATATYPE_NAME, v_constraint = CONSTRAINT_NAME;
  RETURN concat_ws(' | ', v_state, v_message, 'detail: ' || v_detail, 'hint: ' || v_hint, 'schema: ' || v_schema, 'table: ' || v_table,
                   'column: ' || v_column, 'type: ' || v_type, 'constraint: ' || v_constraint);
END \$f\$"
check "sixteen tables enabled before the branch" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "16"

refusal() { q -c "SET rowbranch.branch = '$1'" -c "SET search_path = $2" -c "SELECT probe.refusal(\$s\$$3\$s\$)" | sed 's/schema: twin/schema: public/'; }
twin() {
  local label=$1 statement=$2 expected=$3
  local plain
  plain=$(refusal main twin "$statement")
  check "$label: what a plain table gives" "${plain%% |*}" "$expected"
  for branch in main f; do
    check "$label: on $branch, the SQLSTATE, message, detail, hint and schema, table, column, type and constraint fields of a plain table" \
      "$(refusal "$branch" public "$statement")" "$plain"
  done
}

twin "DELETE of a primary key that an enabled table references with RESTRICT" "DELETE FROM p WHERE id = 1" 23001
twin "UPDATE of a primary key that an enabled table references with RESTRICT" "UPDATE p SET id = 101 WHERE id = 1" 23001
twin "DELETE of a unique column that an enabled table references with RESTRICT" "DELETE FROM p WHERE id = 2" 23001
twin "UPDATE of a unique column that an enabled table references with RESTRICT" "UPDATE p SET code = 'x2' WHERE id = 2" 23001
twin "DELETE of a two-column key that an enabled table references with RESTRICT" "DELETE FROM p WHERE id = 3" 23001
twin "UPDATE of a two-column key that an enabled table references with RESTRICT" "UPDATE p SET b = 33 WHERE id = 3" 23001
twin "DELETE of a key that an enabled table references with NO ACTION" "DELETE FROM p WHERE id = 4" 23503
twin "UPDATE of a key that an enabled table references with NO ACTION" "UPDATE p SET id = 104 WHERE id = 4" 23503
twin "DELETE of a key that an enabled table references with a deferrable ON DELETE RESTRICT" "DELETE FROM p WHERE id = 9" 23001
twin "UPDATE of a primary key that a plain table references with RESTRICT" "UPDATE p SET id = 105 WHERE id = 5" 23001
twin "DELETE of a primary key that a plain table references with RESTRICT" "DELETE FROM p WHERE id = 5" 23001
twin "DELETE of a unique column that a plain table references with RESTRICT" "DELETE FROM p WHERE id = 6" 23001
twin "UPDATE of a unique column that a plain table references with RESTRICT" "UPDATE p SET code = 'x6' WHERE id = 6" 23001
twin "DELETE of a two-column key that a plain table references with RESTRICT" "DELETE FROM p WHERE id = 7" 23001
twin "UPDATE of a two-column key that a plain table references with RESTRICT" "UPDATE p SET a = 77 WHERE id = 7" 23001
twin "DELETE of a key that a plain table references with NO ACTION" "DELETE FROM p WHERE id = 8" 23503
twin "UPDATE of a key that a plain table references with NO ACTION" "UPDATE p SET id = 108 WHERE id = 8" 23503
twin "DELETE of a primary key of a plain table that an enabled table references with RESTRICT" "DELETE FROM s WHERE id = 1" 23001
twin "UPDATE of a primary key of a plain table that an enabled table references with RESTRICT" "UPDATE s SET id = 101 WHERE id = 1" 23001
twin "DELETE of a unique column of a plain table that an enabled table references with RESTRICT" "DELETE FROM s WHERE id = 2" 23001
twin "UPDATE of a unique column of a plain table that an enabled table references with RESTRICT" "UPDATE s SET code = 'x2' WHERE id = 2" 23001
twin "DELETE of a two-column key of a plain table that an enabled table references with RESTRICT" "DELETE FROM s WHERE id = 3" 23001
twin "UPDATE of a two-column key of a plain table that an enabled table references with RESTRICT" "UPDATE s SET b = 33 WHERE id = 3" 23001
twin "DELETE of a key of a plain table that an enabled table references with NO ACTION" "DELETE FROM s WHERE id = 4" 23503
twin "UPDATE of a key of a plain table that an enabled table references with NO ACTION" "UPDATE s SET id = 104 WHERE id = 4" 23503
twin "DELETE of a RESTRICT key on a table that CASCADE, SET NULL and SET DEFAULT keys also reference" "DELETE FROM r WHERE id = 4" 23001
twin "UPDATE of a RESTRICT key on a table that CASCADE, SET NULL and SET DEFAULT keys also reference" "UPDATE r SET id = 104 WHERE id = 4" 23001
twin "DELETE of a NO ACTION key on a table that CASCADE, SET NULL and SET DEFAULT keys also reference" "DELETE FROM r WHERE id = 5" 23503
twin "a statement that deletes a CASCADE, a SET NULL, a SET DEFAULT and a RESTRICT key at once" "DELETE FROM r WHERE id IN (1, 2, 3, 4)" 23001

for branch in main f; do
  check "a plain table with ON DELETE CASCADE ON UPDATE CASCADE still keeps a referenced row of an enabled table from going, with 23503, on $branch" \
    "$(refusal "$branch" public "DELETE FROM p WHERE id = 10" | cut -d' ' -f1) $(refusal "$branch" public "UPDATE p SET id = 110 WHERE id = 10" | cut -d' ' -f1)" "23503 23503"
done

rows() { q -c "SET rowbranch.branch = '$1'" -c "SET search_path = $2" \
  -c "SELECT (SELECT string_agg(id::text, ',' ORDER BY id) FROM r), (SELECT string_agg(id || ':' || rid, ',' ORDER BY id) FROM r_cas),
             (SELECT string_agg(id || ':' || coalesce(rid::text, '-'), ',' ORDER BY id) FROM r_nul), (SELECT string_agg(id || ':' || rid, ',' ORDER BY id) FROM r_dfl)"; }
actions() { q -c "SET rowbranch.branch = '$1'" -c "SET search_path = $2" -c "DELETE FROM r WHERE id IN (1, 2, 3)" -c "UPDATE r SET id = 6 WHERE id = 6" >/dev/null; rows "$1" "$2"; }
plain_rows=$(actions main twin)
check "CASCADE, SET NULL and SET DEFAULT keys on a plain table act on a DELETE beside a RESTRICT key" "$plain_rows" "4,5,6,7,8||1:-|1:8"
check "CASCADE, SET NULL and SET DEFAULT keys act on branch f as on a plain table" "$(actions f public)" "$plain_rows"
check "CASCADE, SET NULL and SET DEFAULT keys act on main as on a plain table" "$(actions main public)" "$plain_rows"

check "the refused statements left the rows of p on main as on a plain table" \
  "$(q -c "SELECT string_agg(id || code || a || b, ',' ORDER BY id) FROM p")" "$(q -c "SELECT string_agg(id || code || a || b, ',' ORDER BY id) FROM twin.p")"
check "the refused statements left the rows of p on f as on a plain table" \
  "$(q -c "SET rowbranch.branch = 'f'" -c "SELECT string_agg(id || code || a || b, ',' ORDER BY id) FROM p")" \
  "$(q -c "SELECT string_agg(id || code || a || b, ',' ORDER BY id) FROM twin.p")"

check "at the top level a RESTRICT refusal gives 23001 with the plain table's message and detail" \
  "$(q -v VERBOSITY=verbose -c "SET rowbranch.branch = 'f'" -c "DELETE FROM p WHERE id = 1" | grep -E '^(ERROR|DETAIL|SCHEMA NAME|TABLE NAME|CONSTRAINT NAME):' | tr '\n' ' ')" \
  "$(q -v VERBOSITY=verbose -c "DELETE FROM twin.p WHERE id = 1" | grep -E '^(ERROR|DETAIL|SCHEMA NAME|TABLE NAME|CONSTRAINT NAME):' | sed 's/:  twin$/:  public/' | tr '\n' ' ')"

exit $status
