#!/bin/bash
set -uo pipefail
export PGHOST=${PGHOST:-127.0.0.1} PGUSER=${PGUSER:-postgres}
psql -X -q -d postgres -c "DROP DATABASE IF EXISTS rb_inserted_in_with" -c "CREATE DATABASE rb_inserted_in_with"
export PGDATABASE=rb_inserted_in_with
q() { psql -X -q -At "$@" 2>&1; }
status=0
check() { if [ "$2" = "$3" ] && [ -n "$3" ] && [[ "$3" != *psql:* ]] && [[ "$3" != *"ERROR:  "[a-z]* ]]; then echo "ok   $1"; else echo "FAIL $1: expected [$3], got [$2]"; status=1; fi; }

tables="CREATE TABLE {p} (id int PRIMARY KEY, note text);
INSERT INTO {p} SELECT k, 'p' FROM generate_series(1, 60) k;
CREATE TABLE {cc} (id int PRIMARY KEY, pid int REFERENCES {p} ON DELETE CASCADE ON UPDATE CASCADE);
CREATE TABLE {cn} (id int PRIMARY KEY, pid int REFERENCES {p} ON DELETE SET NULL ON UPDATE SET NULL);
CREATE TABLE {cd} (id int PRIMARY KEY, pid int DEFAULT 1 REFERENCES {p} ON DELETE SET DEFAULT ON UPDATE SET DEFAULT);
CREATE TABLE {cx} (id int PRIMARY KEY, pid int DEFAULT 99 REFERENCES {p} ON DELETE SET DEFAULT);
CREATE TABLE {ca} (id int PRIMARY KEY, pid int REFERENCES {p});
CREATE TABLE {cr} (id int PRIMARY KEY, pid int REFERENCES {p} ON DELETE RESTRICT ON UPDATE RESTRICT);
INSERT INTO {cc} VALUES (500, 2), (1500, 32);
INSERT INTO {cn} VALUES (500, 2), (1500, 32);
INSERT INTO {cd} VALUES (500, 2), (1500, 32);
INSERT INTO {ca} VALUES (500, 2), (1500, 32);
CREATE TABLE {q} (a int, b int, note text, PRIMARY KEY (a, b));
INSERT INTO {q} SELECT k, k, 'q' FROM generate_series(1, 60) k;
CREATE TABLE {qc} (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES {q} ON DELETE CASCADE ON UPDATE CASCADE);
CREATE TABLE {qn} (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES {q} ON DELETE SET NULL ON UPDATE SET NULL);
CREATE TABLE {sc} (id int PRIMARY KEY, pid int REFERENCES {sc} ON DELETE CASCADE ON UPDATE CASCADE);
CREATE TABLE {sn} (id int PRIMARY KEY, pid int REFERENCES {sn} ON DELETE SET NULL);
CREATE TABLE {sd} (id int PRIMARY KEY, pid int DEFAULT 1 REFERENCES {sd} ON DELETE SET DEFAULT);
CREATE TABLE {sa} (id int PRIMARY KEY, pid int REFERENCES {sa});
CREATE TABLE {sx} (id int PRIMARY KEY, pid int DEFAULT 99 REFERENCES {sx} ON DELETE SET DEFAULT);
INSERT INTO {sx} (id, pid) SELECT k, NULL::int FROM generate_series(1, 9) k UNION ALL SELECT k, NULL FROM generate_series(31, 39) k;
INSERT INTO {sc} (id) SELECT k FROM generate_series(1, 9) k UNION ALL SELECT k FROM generate_series(31, 39) k;
INSERT INTO {sn} (id) SELECT k FROM generate_series(1, 9) k UNION ALL SELECT k FROM generate_series(31, 39) k;
INSERT INTO {sd} (id, pid) SELECT k, NULL::int FROM generate_series(1, 9) k UNION ALL SELECT k, NULL FROM generate_series(31, 39) k;
INSERT INTO {sa} (id) SELECT k FROM generate_series(1, 9) k UNION ALL SELECT k FROM generate_series(31, 39) k;"
children="cc cn cd cx ca cr"
selves="sc sn sd sa sx"
names() { echo "$1" | sed "s/{\([a-z]*\)}/\1$2/g"; }
setup() { q -v ON_ERROR_STOP=1 "$@" >/dev/null || { echo "FAIL setup: $*"; exit 1; }; }
setup -c "CREATE EXTENSION pg_rowbranch" -c "$(names "$tables" "")" -c "$(names "$tables" _p)" \
  -c "SELECT rowbranch.enable(t) FROM unnest(ARRAY['p', 'cc', 'cn', 'cd', 'cx', 'ca', 'cr', 'q', 'qc', 'qn', 'sc', 'sn', 'sd', 'sa', 'sx']::regclass[]) t" \
  -c "SELECT rowbranch.create_branch('f')"
check "fifteen tables enabled before the branch" "$(q -c "SELECT count(*) FROM rowbranch.enabled")" "15"

run() { q -v VERBOSITY=sqlstate -c "SET rowbranch.branch = '$1'" -c "$2" | tr '\n' ' '; }
twin() {
  local label=$1 branch=$2 statement=$3 expected=$4
  local plain
  plain=$(run main "$(names "$statement" _p)")
  check "$label: on $branch as on a plain table" "$(run "$branch" "$(names "$statement" "")")" "$plain"
  check "$label: what the plain table gives" "$plain" "$expected"
}
codes() { echo "$1" | grep -o 'ERROR: *\(23503\|23001\)' | grep -c .; }
refused() {
  local label=$1 branch=$2 statement=$3
  local plain enabled
  plain=$(run main "$(names "$statement" _p)")
  enabled=$(run "$branch" "$(names "$statement" "")")
  check "$label: refused on $branch with 23503 or 23001 as on a plain table ($enabled/$plain)" "$(codes "$enabled") $(codes "$plain")" "1 1"
}

inserted() { echo "WITH i AS (INSERT INTO {$1} VALUES ($2, $3) RETURNING id) DELETE FROM {p} WHERE id = $3 RETURNING id"; }
moved() { echo "WITH i AS (INSERT INTO {$1} VALUES ($2, $3) RETURNING id) UPDATE {p} SET id = id + 1000 WHERE id = $3 RETURNING id"; }
pointed() { echo "WITH u AS (UPDATE {$1} SET pid = $3 WHERE id = $2 RETURNING id) DELETE FROM {p} WHERE id = $3 RETURNING id"; }
for side in "main 0 0" "f 30 1000"; do
  read -r branch k n <<< "$side"
  twin "ON DELETE CASCADE, a row inserted in WITH" "$branch" "$(inserted cc $((103 + n)) $((3 + k)))" "$((3 + k)) "
  twin "ON DELETE SET NULL, a row inserted in WITH" "$branch" "$(inserted cn $((104 + n)) $((4 + k)))" "$((4 + k)) "
  twin "ON DELETE SET DEFAULT, a row inserted in WITH" "$branch" "$(inserted cd $((105 + n)) $((5 + k)))" "$((5 + k)) "
  twin "ON DELETE SET DEFAULT to a missing row, a row inserted in WITH" "$branch" "$(inserted cx $((106 + n)) $((6 + k)))" "ERROR:  23503 "
  twin "NO ACTION, a row inserted in WITH" "$branch" "$(inserted ca $((107 + n)) $((7 + k)))" "ERROR:  23503 "
  refused "ON DELETE RESTRICT, a row inserted in WITH" "$branch" "$(inserted cr $((108 + n)) $((8 + k)))"
  twin "ON UPDATE CASCADE, a row inserted in WITH" "$branch" "$(moved cc $((109 + n)) $((9 + k)))" "$((1009 + k)) "
  twin "ON UPDATE SET NULL, a row inserted in WITH" "$branch" "$(moved cn $((110 + n)) $((10 + k)))" "$((1010 + k)) "
  twin "ON UPDATE SET DEFAULT, a row inserted in WITH" "$branch" "$(moved cd $((111 + n)) $((11 + k)))" "$((1011 + k)) "
  refused "ON UPDATE RESTRICT, a row inserted in WITH" "$branch" "$(moved cr $((112 + n)) $((12 + k)))"
  twin "ON UPDATE NO ACTION, a row inserted in WITH" "$branch" "$(moved ca $((113 + n)) $((13 + k)))" "ERROR:  23503 "
  twin "ON DELETE CASCADE, a row pointed at the deleted row in WITH" "$branch" "$(pointed cc $((500 + n)) $((14 + k)))" "$((14 + k)) "
  twin "ON DELETE SET NULL, a row pointed at the deleted row in WITH" "$branch" "$(pointed cn $((500 + n)) $((15 + k)))" "$((15 + k)) "
  twin "ON DELETE SET DEFAULT, a row pointed at the deleted row in WITH" "$branch" "$(pointed cd $((500 + n)) $((16 + k)))" "$((16 + k)) "
  twin "NO ACTION, a row pointed at the deleted row in WITH" "$branch" "$(pointed ca $((500 + n)) $((17 + k)))" "ERROR:  23503 "
  twin "ON DELETE SET NULL, a row inserted by MERGE in WITH" "$branch" \
    "WITH m AS (MERGE INTO {cn} t USING (VALUES ($((118 + n)), $((18 + k)))) s(id, pid) ON t.id = s.id
     WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.pid) RETURNING t.id) DELETE FROM {p} WHERE id = $((18 + k)) RETURNING id" "$((18 + k)) "
  twin "ON DELETE CASCADE, a row inserted in WITH and the referenced row deleted by MERGE" "$branch" \
    "WITH i AS (INSERT INTO {cc} VALUES ($((119 + n)), $((19 + k))) RETURNING id) MERGE INTO {p} t USING (VALUES ($((19 + k)))) s(id)
     ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.id" "$((19 + k)) "
  twin "a key of two columns ON DELETE CASCADE, a row inserted in WITH" "$branch" \
    "WITH i AS (INSERT INTO {qc} VALUES ($((121 + n)), $((21 + k)), $((21 + k))) RETURNING id) DELETE FROM {q} WHERE a = $((21 + k)) RETURNING a" "$((21 + k)) "
  twin "a key of two columns ON DELETE SET NULL, a row inserted in WITH" "$branch" \
    "WITH i AS (INSERT INTO {qn} VALUES ($((122 + n)), $((22 + k)), $((22 + k))) RETURNING id) DELETE FROM {q} WHERE a = $((22 + k)) RETURNING a" "$((22 + k)) "
  twin "a key of two columns ON UPDATE CASCADE, a row inserted in WITH" "$branch" \
    "WITH i AS (INSERT INTO {qc} VALUES ($((123 + n)), $((23 + k)), $((23 + k))) RETURNING id) UPDATE {q} SET b = b + 1000 WHERE a = $((23 + k)) RETURNING b" "$((1023 + k)) "
  twin "a row inserted in WITH that references a missing row" "$branch" \
    "WITH i AS (INSERT INTO {cn} VALUES ($((124 + n)), 99) RETURNING id) DELETE FROM {p} WHERE id = $((24 + k)) RETURNING id" "ERROR:  23503 "
  twin "ON DELETE SET NULL, two rows inserted in WITH, one of them to a missing row" "$branch" \
    "WITH i AS (INSERT INTO {cn} VALUES ($((125 + n)), $((25 + k))), ($((126 + n)), 99) RETURNING id) DELETE FROM {p} WHERE id = $((25 + k)) RETURNING id" \
    "ERROR:  23503 "
  twin "ON DELETE CASCADE, the referenced row deleted in WITH and the row inserted after it" "$branch" \
    "WITH d AS (DELETE FROM {p} WHERE id = $((26 + k)) RETURNING id) INSERT INTO {cc} VALUES ($((126 + n)), $((26 + k))) RETURNING id" \
    "ERROR:  23503 "
  m=$((10 + n + k))
  twin "a table that references itself ON DELETE CASCADE, a row inserted in WITH" "$branch" \
    "WITH i AS (INSERT INTO {sc} VALUES ($m, $((2 + k))) RETURNING id) DELETE FROM {sc} WHERE id = $((2 + k)) RETURNING id" "$((2 + k)) "
  twin "a table that references itself ON DELETE SET NULL, a row inserted in WITH" "$branch" \
    "WITH i AS (INSERT INTO {sn} VALUES ($((m + 1)), $((3 + k))) RETURNING id) DELETE FROM {sn} WHERE id = $((3 + k)) RETURNING id" "$((3 + k)) "
  twin "a table that references itself ON DELETE SET DEFAULT, a row inserted in WITH" "$branch" \
    "WITH i AS (INSERT INTO {sd} VALUES ($((m + 2)), $((4 + k))) RETURNING id) DELETE FROM {sd} WHERE id = $((4 + k)) RETURNING id" "$((4 + k)) "
  twin "a table that references itself NO ACTION, a row inserted in WITH" "$branch" \
    "WITH i AS (INSERT INTO {sa} VALUES ($((m + 3)), $((5 + k))) RETURNING id) DELETE FROM {sa} WHERE id = $((5 + k)) RETURNING id" "ERROR:  23503 "
  twin "a table that references itself ON DELETE SET DEFAULT to a missing row, a row inserted in WITH" "$branch" \
    "WITH i AS (INSERT INTO {sx} VALUES ($m, $((2 + k))) RETURNING id) DELETE FROM {sx} WHERE id = $((2 + k)) RETURNING id" "ERROR:  23503 "
  twin "a table that references itself ON DELETE CASCADE, the row deleted in WITH and the row inserted by the statement" "$branch" \
    "WITH d AS (DELETE FROM {sc} WHERE id = $((6 + k)) RETURNING id) INSERT INTO {sc} VALUES ($((m + 4)), $((6 + k))) RETURNING id" "ERROR:  23503 "
  twin "a table that references itself ON DELETE CASCADE, the statement inserts what WITH deleted" "$branch" \
    "WITH d AS (DELETE FROM {sc} WHERE id = $((7 + k)) RETURNING id) INSERT INTO {sc} SELECT $((m + 5)), id FROM d RETURNING id" "$((m + 5)) "
  twin "a table that references itself ON DELETE CASCADE, the statement deletes what WITH inserted" "$branch" \
    "WITH i AS (INSERT INTO {sc} VALUES ($((m + 6)), $((8 + k))) RETURNING pid) DELETE FROM {sc} WHERE id IN (SELECT pid FROM i) RETURNING id" "ERROR:  23503 "
  twin "a table that references itself ON DELETE CASCADE, a row pointed at the deleted row in WITH" "$branch" \
    "WITH u AS (UPDATE {sc} SET pid = $((9 + k)) WHERE id = $((3 + k)) RETURNING id) DELETE FROM {sc} WHERE id = $((9 + k)) RETURNING id" "$((9 + k)) "
  twin "a table that references itself ON DELETE SET DEFAULT, a row pointed at the deleted row in WITH" "$branch" \
    "WITH u AS (UPDATE {sd} SET pid = $((9 + k)) WHERE id = $((5 + k)) RETURNING id) DELETE FROM {sd} WHERE id = $((9 + k)) RETURNING id" "$((9 + k)) "
  twin "a table that references itself ON DELETE SET NULL, two rows inserted in WITH, one of them to a missing row" "$branch" \
    "WITH i AS (INSERT INTO {sn} VALUES ($((m + 7)), $((6 + k))), ($((m + 8)), 99) RETURNING id) DELETE FROM {sn} WHERE id = $((6 + k)) RETURNING id" \
    "ERROR:  23503 "
  twin "a table that references itself ON DELETE SET NULL, the row deleted in WITH and the row inserted by the statement" "$branch" \
    "WITH d AS (DELETE FROM {sn} WHERE id = $((7 + k))) INSERT INTO {sn} VALUES ($((m + 9)), $((7 + k))) RETURNING id" "ERROR:  23503 "
done

rows() { q -c "SET rowbranch.branch = '$1'" -c "SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM $2 r WHERE $3"; }
for side in "main < <=" "f >= >="; do
  read -r branch op pop <<< "$side"
  for table in $children qc qn; do
    check "rows of $table on $branch" "$(rows "$branch" "$table" "id $op 1000")" "$(rows main "${table}_p" "id $op 1000")"
  done
  check "rows of p on $branch" "$(rows "$branch" p "id % 1000 $pop 30")" "$(rows main p_p "id % 1000 $pop 30")"
  check "rows of q on $branch" "$(rows "$branch" q "a $pop 30")" "$(rows main q_p "a $pop 30")"
  for table in $selves; do
    check "rows of $table on $branch" "$(rows "$branch" "$table" "id % 1000 $op 30")" "$(rows main "${table}_p" "id % 1000 $op 30")"
  done
done

check "merge of f" "$(q -v ON_ERROR_STOP=1 -c "SELECT rowbranch.merge('f')" >/dev/null && echo done)" "done"
for table in p q qc qn $children $selves; do
  check "rows of $table after the merge" "$(rows main "$table" true)" "$(rows main "${table}_p" true)"
done
exit $status
