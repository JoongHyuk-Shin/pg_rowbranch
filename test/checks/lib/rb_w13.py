import importlib.util
import sys
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


w12 = load("rb_w12")
w8c = w12.w8c
sun2 = w12.sun2
last = w12.last
rb = w12.rb
apps = w12.apps
nxt = w12.nxt

TRIGGERED = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
             "INSERT INTO {t} SELECT k, 'n' || k FROM generate_series(1, 9) k;\n"
             "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t}, b int NOT NULL, during int4range, note text, "
             "r int GENERATED ALWAYS AS (b + 0) STORED REFERENCES {t}, CONSTRAINT {t}_kids_apart EXCLUDE USING gist (during WITH &&));\n"
             "INSERT INTO {t}_kids (id, pid, b, during, note) SELECT k, k, k, int4range(k * 10, k * 10 + 5), 'n' || k FROM generate_series(1, 6) k;\n"
             "CREATE FUNCTION {t}_kids_set() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
             "IF NEW.note LIKE 'pid %' THEN NEW.pid := substr(NEW.note, 5)::int; END IF; "
             "IF NEW.note LIKE 'src %' THEN NEW.b := substr(NEW.note, 5)::int; END IF; "
             "IF NEW.note LIKE 'at %' THEN NEW.during := int4range(substr(NEW.note, 4)::int, substr(NEW.note, 4)::int + 5); END IF; "
             "RETURN NEW; END $$;\n"
             "CREATE TRIGGER {t}_kids_set BEFORE INSERT OR UPDATE ON {t}_kids FOR EACH ROW EXECUTE FUNCTION {t}_kids_set();\n")
NEW_KID = "INSERT INTO {t}_kids (id, pid, b, during, note) VALUES "
TRIGGER_SETS_REFERENCE = [
    (None, "UPDATE {t}_kids SET note = 'pid 99' WHERE id = 1;"),
    (None, "UPDATE {t}_kids SET note = 'pid 2' WHERE id = 1 RETURNING pid;"),
    (None, "UPDATE {t}_kids SET note = 'src 98' WHERE id = 1;"),
    (None, "UPDATE {t}_kids SET note = 'src 3' WHERE id = 1 RETURNING r;"),
    (None, "UPDATE {t}_kids SET note = 'at 22' WHERE id = 3;"),
    (None, "UPDATE {t}_kids SET note = 'at 300' WHERE id = 3 RETURNING during;"),
    (None, NEW_KID + "(7, 1, 1, '[700,705)', 'pid 97');"),
    ("f", "UPDATE {t}_kids SET note = 'pid 96' WHERE id = 4;"),
    ("f", "UPDATE {t}_kids SET note = 'pid 8' WHERE id = 4 RETURNING pid;"),
    ("f", "UPDATE {t}_kids SET note = 'src 95' WHERE id = 4;"),
    ("f", "UPDATE {t}_kids SET note = 'src 9' WHERE id = 4 RETURNING r;"),
    ("f", "UPDATE {t}_kids SET note = 'at 52' WHERE id = 4;"),
    ("f", "UPDATE {t}_kids SET note = 'at 400' WHERE id = 4 RETURNING during;"),
    ("f", NEW_KID + "(8, 1, 1, '[800,805)', 'at 61');"),
    ("f", NEW_KID + "(8, 1, 1, '[800,805)', 'src 94');"),
    ("f", NEW_KID + "(8, 1, 1, '[800,805)', 'pid 9') RETURNING pid;"),
    (None, "DELETE FROM {t} WHERE id = 2;"),
]

REKEYED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int, note text);\n"
           "INSERT INTO {t} SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;\n"
           "CREATE FUNCTION {t}_rekey() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
           "IF NEW.note LIKE 'id %' THEN NEW.id := substr(NEW.note, 4)::int; END IF; RETURN NEW; END $$;\n"
           "CREATE TRIGGER {t}_rekey BEFORE INSERT OR UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_rekey();\n")
TRIGGER_SETS_KEY = [
    ("f", "UPDATE {t} SET note = 'id 2' WHERE id = 3;"),
    ("f", "UPDATE {t} SET note = 'id 30' WHERE id = 3 RETURNING id, note;"),
    ("f", "SELECT id, code, note FROM {t} WHERE id IN (2, 3, 30) ORDER BY id;"),
    ("f", "INSERT INTO {t} VALUES (40, 400, 'id 4');"),
    ("f", "INSERT INTO {t} VALUES (40, 400, 'id 41') RETURNING id;"),
    ("f", "UPDATE {t} SET code = 0 WHERE id = 30 RETURNING id, note;"),
    ("f", "DELETE FROM {t} WHERE id = 41 RETURNING id;"),
    (None, "UPDATE {t} SET note = 'id 6' WHERE id = 5;"),
    (None, "UPDATE {t} SET note = 'id 50' WHERE id = 5 RETURNING id, note;"),
    (None, "INSERT INTO {t} VALUES (60, 600, 'id 7');"),
    (None, "SELECT id, code, note FROM {t} WHERE id IN (5, 6, 50) ORDER BY id;"),
]

DEFERRED_PAIR = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
                 "INSERT INTO {t} SELECT k, 'n' || k FROM generate_series(1, 8) k;\n"
                 "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int, note text, "
                 "CONSTRAINT {t}_kids_fk FOREIGN KEY (pid) REFERENCES {t} DEFERRABLE INITIALLY DEFERRED);\n"
                 "INSERT INTO {t}_kids VALUES (10, 1, 'a'), (20, 2, 'b'), (30, 3, 'c');\n")
ORPHANS = "SELECT (SELECT count(*) FROM {t}), (SELECT count(*) FROM {t}_kids k WHERE NOT EXISTS (SELECT 1 FROM {t} p WHERE p.id = k.pid));"
PENDING_REFERENCED = [
    (None, "BEGIN; DELETE FROM {t} WHERE id = 1; ALTER TABLE {t}_kids ALTER COLUMN pid TYPE bigint; COMMIT;"),
    (None, ORPHANS),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 2; ALTER TABLE {t}_kids ADD COLUMN extra int; COMMIT;"),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 3; ALTER TABLE {t}_kids ALTER COLUMN note TYPE varchar(40); COMMIT;"),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 1; ALTER TABLE {t}_kids RENAME COLUMN note TO memo; COMMIT;"),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 2; ALTER TABLE {t}_kids DROP COLUMN note; COMMIT;"),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 3; CREATE INDEX {t}_kids_note_idx ON {t}_kids (note); COMMIT;"),
    (None, ORPHANS),
    (None, "SELECT string_agg(column_name || ' ' || data_type, ', ' ORDER BY ordinal_position) FROM information_schema.columns "
           "WHERE table_name = '{t}_kids';"),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 4; ALTER TABLE {t}_kids ALTER COLUMN pid TYPE bigint; COMMIT; SELECT 'changed';"),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 5; ALTER TABLE {t}_kids ADD COLUMN extra int; COMMIT; SELECT 'added';"),
    (None, "INSERT INTO {t}_kids (id, pid) VALUES (40, 999);"),
    (None, ORPHANS),
    ("f", "BEGIN; DELETE FROM {t} WHERE id = 6; INSERT INTO {t} VALUES (6, 'back'); COMMIT; SELECT 'kept';"),
    ("f", "INSERT INTO {t}_kids (id, pid) VALUES (50, 998);"),
]

DOUBLED = ("CREATE TABLE {t} (id int PRIMARY KEY, a int NOT NULL, note text, s int GENERATED ALWAYS AS (a * 2) STORED);\n"
           "INSERT INTO {t} (id, a, note) SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;\n"
           "ALTER TABLE {t} ENABLE ROW LEVEL SECURITY;\n"
           "CREATE POLICY {t}_see ON {t} FOR SELECT USING (true);\n"
           "CREATE POLICY {t}_add ON {t} FOR INSERT WITH CHECK (s < 1000);\n"
           "CREATE POLICY {t}_change ON {t} FOR UPDATE USING (s < 100) WITH CHECK (s < 120);\n"
           "GRANT SELECT, INSERT, UPDATE ON {t} TO bob;\n")
BOB_UPSERT = sun2.BOB + "INSERT INTO {t} (id, a, note) VALUES "
POLICY_ON_GENERATED = [
    (None, BOB_UPSERT + "(1, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'hit' RETURNING id, note, s;"),
    (None, BOB_UPSERT + "(7, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'hit';"),
    (None, BOB_UPSERT + "(2, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 70;"),
    (None, BOB_UPSERT + "(2, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 55 RETURNING id, s;"),
    (None, BOB_UPSERT + "(20, 600, 'big') ON CONFLICT (id) DO UPDATE SET note = 'no';"),
    (None, BOB_UPSERT + "(20, 30, 'new') ON CONFLICT (id) DO UPDATE SET note = 'no' RETURNING id, s;"),
    (None, sun2.BOB + "UPDATE {t} SET note = 'u' WHERE id = 3 RETURNING id, s;"),
    (None, sun2.BOB + "UPDATE {t} SET note = 'u' WHERE id = 6 RETURNING id, s;"),
    ("f", BOB_UPSERT + "(4, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'f hit' RETURNING id, note, s;"),
    ("f", BOB_UPSERT + "(8, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'f hit';"),
    ("f", BOB_UPSERT + "(5, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'f hit';"),
    ("f", BOB_UPSERT + "(4, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 59 RETURNING id, s;"),
    ("f", BOB_UPSERT + "(21, 31, 'f new') ON CONFLICT (id) DO UPDATE SET note = 'no' RETURNING id, s;"),
    ("f", BOB_UPSERT + "(21, 31, 'f again') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note, s;"),
]

TRUNCATED_PAIR = [
    (None, "TRUNCATE {t};"),
    (None, "BEGIN; TRUNCATE {t}_kids, {t}; ROLLBACK; SELECT (SELECT count(*) FROM {t}), (SELECT count(*) FROM {t}_kids);"),
    (None, "BEGIN; TRUNCATE {t}, {t}_kids; ROLLBACK; SELECT (SELECT count(*) FROM {t}), (SELECT count(*) FROM {t}_kids);"),
    (None, "BEGIN; INSERT INTO {t}_kids VALUES (30, 999, 'late'); TRUNCATE {t}, {t}_kids; COMMIT;"),
    (None, "BEGIN; TRUNCATE {t} CASCADE; ROLLBACK; SELECT (SELECT count(*) FROM {t}), (SELECT count(*) FROM {t}_kids);"),
    (None, "BEGIN; TRUNCATE {t}, {t}_kids; INSERT INTO {t} VALUES (1, 1, 'again'); INSERT INTO {t}_kids VALUES (11, 1, 'k'); COMMIT; "
           "SELECT (SELECT count(*) FROM {t}), (SELECT count(*) FROM {t}_kids);"),
    (None, "BEGIN; TRUNCATE {t}, {t}_kids; INSERT INTO {t}_kids VALUES (12, 2, 'k'); COMMIT;"),
    (None, "TRUNCATE {t}, {t}_kids; SELECT (SELECT count(*) FROM {t}), (SELECT count(*) FROM {t}_kids);"),
]

NAMED_LIKE_VARIABLES = ("CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, v_seq int, v_branch text, v_bad int, v_rows int, "
                        "v_old int, v_new int, v_key int, v_id int);\n"
                        "INSERT INTO {t} SELECT k, k * 10, k, 'b' || k, k, k, k, k, k, k FROM generate_series(1, 8) k;\n"
                        "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t} ON DELETE CASCADE, v_seq int, v_branch text);\n"
                        "INSERT INTO {t}_kids SELECT k * 10, k, k, 'k' FROM generate_series(1, 6) k;\n")
VARIABLE_NAMES = [
    (None, "INSERT INTO {t} (id, code, v_seq, v_branch) VALUES (10, 100, 1, 'x') RETURNING id, v_seq, v_branch;"),
    (None, "UPDATE {t} SET code = 110 WHERE id = 10 RETURNING code;"),
    (None, "UPDATE {t} SET code = 20 WHERE id = 10;"),
    (None, "UPDATE {t} SET v_seq = v_seq + 100, v_branch = 'y', v_bad = v_bad + 1 WHERE id = 1 RETURNING v_seq, v_branch, v_bad;"),
    (None, "DELETE FROM {t} WHERE id = 3 RETURNING id;"),
    (None, "INSERT INTO {t}_kids VALUES (70, 99, 1, 'k');"),
    (None, "INSERT INTO {t}_kids VALUES (70, 1, 7, 'k') RETURNING id, v_seq;"),
    (None, "INSERT INTO {t} (id, code, v_seq) VALUES (12, 10, 5) ON CONFLICT (code) DO UPDATE SET v_seq = excluded.v_seq + 1000 RETURNING id, v_seq;"),
    (None, "SELECT id, v_seq, v_branch, v_bad, v_rows, v_old, v_new, v_key, v_id FROM {t} WHERE id IN (1, 3, 10) ORDER BY id;"),
    (None, "SELECT id, pid, v_seq, v_branch FROM {t}_kids WHERE id IN (30, 70) ORDER BY id;"),
    ("f", "INSERT INTO {t} (id, code, v_seq, v_branch) VALUES (11, 200, 2, 'f') RETURNING id, v_seq, v_branch;"),
    ("f", "UPDATE {t} SET code = 210 WHERE id = 11 RETURNING code;"),
    ("f", "UPDATE {t} SET code = 40 WHERE id = 11;"),
    ("f", "UPDATE {t} SET v_seq = v_seq + 100, v_branch = 'z', v_key = v_key + 1 WHERE id = 5 RETURNING v_seq, v_branch, v_key;"),
    ("f", "DELETE FROM {t} WHERE id = 6 RETURNING id;"),
    ("f", "INSERT INTO {t}_kids VALUES (80, 98, 1, 'k');"),
    ("f", "INSERT INTO {t}_kids VALUES (80, 4, 8, 'k') RETURNING id, v_seq;"),
    ("f", "SELECT id, v_seq, v_branch, v_bad, v_rows, v_old, v_new, v_key, v_id FROM {t} WHERE id IN (5, 6, 11) ORDER BY id;"),
    ("f", "SELECT id, pid, v_seq, v_branch FROM {t}_kids WHERE id IN (60, 80) ORDER BY id;"),
]

TREE = ("CREATE TABLE {t} (id int PRIMARY KEY, up int REFERENCES {t} ON DELETE CASCADE, n int);\n"
        "INSERT INTO {t} VALUES (1, NULL, 0), (3, NULL, 0), (4, 1, 0), (5, NULL, 0), (6, NULL, 0), (7, 5, 0), (8, NULL, 0);\n"
        "CREATE TABLE {t}_marks (id int PRIMARY KEY, node int REFERENCES {t});\n"
        "INSERT INTO {t}_marks VALUES (2, 4), (3, 7);\n")
MARKS = ("SELECT (SELECT count(*) FROM {t}), (SELECT count(*) FROM {t}_marks m WHERE NOT EXISTS (SELECT 1 FROM {t} p WHERE p.id = m.node));")
MERGE_CASCADES = [
    (None, "MERGE INTO {t} t USING (VALUES (1), (3)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 1 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 5;"),
    (None, MARKS),
    (None, "MERGE INTO {t} t USING (VALUES (1), (9)) v(k) ON t.id = v.k WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT VALUES (v.k, NULL, 1);"),
    (None, MARKS),
    (None, "MERGE INTO {t} t USING (VALUES (8), (3)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 8 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 7;"),
    (None, "SELECT id, up, n FROM {t} WHERE id IN (1, 3, 4, 8, 9) ORDER BY id;"),
    ("f", "MERGE INTO {t} t USING (VALUES (5), (6)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 5 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 5;"),
    ("f", "SELECT id, up, n FROM {t} WHERE id IN (5, 6, 7) ORDER BY id;"),
    ("f", "MERGE INTO {t} t USING (VALUES (6)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET n = 6;"),
    ("f", "DELETE FROM {t}_marks WHERE id = 3 RETURNING id;"),
    ("f", "MERGE INTO {t} t USING (VALUES (5), (6)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 5 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 9;"),
    ("f", "SELECT id, up, n FROM {t} WHERE id IN (5, 6, 7) ORDER BY id;"),
]

TEAMS = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
         "INSERT INTO {t} SELECT k, 'n' || k FROM generate_series(1, 9) k;\n"
         "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t}, note text);\n"
         "INSERT INTO {t}_kids VALUES (10, 1, 'a'), (20, 2, 'b'), (50, 5, 'e'), (90, 9, 'i');\n"
         "CREATE TABLE {t}_nulls (id int PRIMARY KEY, pid int REFERENCES {t} ON DELETE SET NULL, note text);\n"
         "INSERT INTO {t}_nulls VALUES (11, 3, 'a'), (21, 4, 'b'), (61, 6, 'f'), (71, 7, 'g'), (81, 8, 'h');\n")
DELETES_IN_WITH = [
    (None, "WITH d AS (DELETE FROM {t}_kids WHERE id = 10 RETURNING id) DELETE FROM {t} WHERE id = 1;"),
    (None, "SELECT (SELECT count(*) FROM {t} WHERE id = 1), (SELECT count(*) FROM {t}_kids WHERE id = 10);"),
    (None, "WITH d AS (DELETE FROM {t}_nulls WHERE id = 11 RETURNING id) DELETE FROM {t} WHERE id = 3 RETURNING id;"),
    (None, "WITH d AS (DELETE FROM {t} WHERE id = 7 RETURNING id) DELETE FROM {t}_nulls WHERE id = 71;"),
    (None, "WITH d AS (DELETE FROM {t}_kids WHERE id = 20 RETURNING id) DELETE FROM {t} WHERE id = 9;"),
    (None, "SELECT id, pid FROM {t}_nulls WHERE id IN (11, 71) ORDER BY id;"),
    ("f", "WITH d AS (DELETE FROM {t}_kids WHERE id = 50 RETURNING id) DELETE FROM {t} WHERE id = 5;"),
    ("f", "SELECT (SELECT count(*) FROM {t} WHERE id = 5), (SELECT count(*) FROM {t}_kids WHERE id = 50);"),
    ("f", "WITH d AS (DELETE FROM {t}_nulls WHERE id = 61 RETURNING id) DELETE FROM {t} WHERE id = 6 RETURNING id;"),
    ("f", "SELECT id, pid FROM {t}_nulls WHERE id IN (61, 81) ORDER BY id;"),
    ("f", "WITH d AS (DELETE FROM {t} WHERE id = 8 RETURNING id) DELETE FROM {t}_nulls WHERE id = 81;"),
]

HIDDEN = ("CREATE TABLE {t} (id int PRIMARY KEY, during int4range, tag text, secret text, "
          "CONSTRAINT {t}_apart EXCLUDE USING gist (during WITH &&));\n"
          "INSERT INTO {t} VALUES (1, '[1,5)', 'a', 'top'), (2, '[10,20)', 'b', 'low');\n"
          "ALTER TABLE {t} ENABLE ROW LEVEL SECURITY;\n"
          "CREATE POLICY {t}_some ON {t} USING (id <> 1) WITH CHECK (true);\n"
          "GRANT INSERT, UPDATE, SELECT (id, during, tag) ON {t} TO bob;\n")
COPIED = ("INSERT INTO {{t}} (id, during, tag) SELECT {base} + {alias}.id, int4range({base} + {alias}.id * 10, {base} + 5 + {alias}.id * 10), "
          "{alias}.{column} FROM {source} {alias} WHERE {alias}.id <= 2 ORDER BY {alias}.id "
          "ON CONFLICT ON CONSTRAINT {{t}}_apart DO NOTHING RETURNING id, tag;")
OWN_WITH = "WITH rowbranch_free AS (SELECT id, {column} AS c FROM {{t}}) "
ALIAS_LEAK = [
    (None, sun2.BOB + COPIED.format(base=900, alias="rowbranch_seen", column="secret", source="{t}")),
    (None, sun2.BOB + COPIED.format(base=800, alias="rowbranch_seen", column="tag", source="{t}")),
    (None, sun2.BOB + OWN_WITH.format(column="secret") + COPIED.format(base=700, alias="rowbranch_free", column="c", source="rowbranch_free")),
    (None, sun2.BOB + OWN_WITH.format(column="tag") + COPIED.format(base=600, alias="rowbranch_free", column="c", source="rowbranch_free")),
    (None, sun2.BOB + COPIED.format(base=500, alias="plainly", column="tag", source="{t}")),
    (None, sun2.BOB + "INSERT INTO {t} (id, during, tag) VALUES (50, '[2,3)', 'x') ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING RETURNING id;"),
    (None, sun2.BOB + "INSERT INTO {t} (id, during, tag) VALUES (51, '[30,35)', 'y') ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING RETURNING id;"),
    ("f", sun2.BOB + COPIED.format(base=400, alias="rowbranch_seen", column="secret", source="{t}")),
    ("f", sun2.BOB + COPIED.format(base=300, alias="rowbranch_seen", column="tag", source="{t}")),
    ("f", sun2.BOB + "INSERT INTO {t} (id, during, tag) VALUES (60, '[3,4)', 'x') ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING RETURNING id;"),
    ("f", sun2.BOB + "INSERT INTO {t} (id, during, tag) VALUES (61, '[40,45)', 'z') ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING RETURNING id;"),
]

SIDES = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
         "INSERT INTO {t} SELECT k * 100 + n * 10 + d, 'p' FROM generate_series(7, 8) k, generate_series(0, 5) n, (VALUES (0), (5)) v(d);\n"
         "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t}, note text);\n"
         "INSERT INTO {t}_kids SELECT k * 100 + n * 10 + 1, k * 100 + n * 10 + 5, 'pre' FROM generate_series(7, 8) k, generate_series(2, 3) n;\n")
SIDE_PAIRS = [
    ("INSERT INTO {t}_kids VALUES ({k}01, {k}00, 'first');", "DELETE FROM {t} WHERE id = {k}00 RETURNING id;"),
    ("DELETE FROM {t} WHERE id = {k}10;", "INSERT INTO {t}_kids VALUES ({k}11, {k}10, 'second') RETURNING id;"),
    ("UPDATE {t}_kids SET pid = {k}20 WHERE id = {k}21;", "DELETE FROM {t} WHERE id = {k}20 RETURNING id;"),
    ("DELETE FROM {t} WHERE id = {k}30;", "UPDATE {t}_kids SET pid = {k}30 WHERE id = {k}31 RETURNING id;"),
    ("INSERT INTO {t}_kids VALUES ({k}41, {k}40, 'first');", "UPDATE {t} SET id = {k}49 WHERE id = {k}40 RETURNING id;"),
    ("UPDATE {t} SET id = {k}59 WHERE id = {k}50;", "INSERT INTO {t}_kids VALUES ({k}51, {k}50, 'second') RETURNING id;"),
]
SIDE_KEYS = {"main": "7", "f": "8"}
SIDE_READ = ("SELECT 'row', id, NULL FROM {t} WHERE id BETWEEN {k}{n}0 AND {k}{n}9 UNION ALL "
             "SELECT 'referencing row', id, pid FROM {t}_kids WHERE id = {k}{n}1 ORDER BY 1, 2;")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w13.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    cluster = rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[name](cluster)
    except rb.JudgeFailure as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_trigger_sets_reference(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", TRIGGERED, ["", "_kids"], TRIGGER_SETS_REFERENCE, 9,
                   "statements on a table whose BEFORE row trigger assigns a foreign key column, the source of a generated foreign key column "
                   "and the column of an exclusion constraint")


def check_trigger_sets_key(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", REKEYED, [""], TRIGGER_SETS_KEY, 7,
                   "statements on a table whose BEFORE row trigger assigns the primary key")


def check_pending_referenced(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", DEFERRED_PAIR, ["", "_kids"], PENDING_REFERENCED, 2,
                   "transactions that change the referencing table of a deferred foreign key while a check of the referenced side is pending")


def check_policy_on_generated(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, sun2.ROLES, DOUBLED, [""], POLICY_ON_GENERATED, 6,
                   "statements by a role whose policies read a stored generated column")


def check_truncated_pair(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", w8c.LINKED_PAIR, ["", "_kids"], TRUNCATED_PAIR, 0,
                   "TRUNCATE statements on two tables joined by an INITIALLY DEFERRED foreign key")


def check_variable_names(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", NAMED_LIKE_VARIABLES, ["", "_kids"], VARIABLE_NAMES, 9,
                   "statements on tables whose columns are named v_seq, v_branch, v_bad, v_rows, v_old, v_new, v_key and v_id")


def check_merge_cascades(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", TREE, ["", "_marks"], MERGE_CASCADES, 6,
                   "MERGE statements that delete rows of a table with an ON DELETE CASCADE key to itself and also update or insert")


def check_deletes_in_with(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", TEAMS, ["", "_kids", "_nulls"], DELETES_IN_WITH, 5,
                   "statements whose WITH deletes on one side of a foreign key while the statement deletes on the other side")


def check_alias_leak(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, sun2.ROLES, HIDDEN, [""], ALIAS_LEAK, 4,
                   "INSERT ... SELECT ... ON CONFLICT ON CONSTRAINT <exclusion constraint> DO NOTHING statements by a role that may not read "
                   "one column and one row of the table")


def check_key_side_race(cluster: "rb.Cluster") -> None:
    cluster.ok(SIDES.format(t="shop") + SIDES.format(t="twin"))
    sun2.enable(cluster, ["shop", "shop_kids"], ["f"])
    differences: list[str] = []
    for branch, key in SIDE_KEYS.items():
        for number, (first, second) in enumerate(SIDE_PAIRS):
            read = SIDE_READ.replace("{k}", key).replace("{n}", str(number))
            try:
                nxt.compare_race(cluster, differences, branch, "shop", "twin", first.replace("{k}", key), second.replace("{k}", key), read)
            except rb.JudgeFailure as failure:
                differences.append(f"first `{first.replace('{k}', key).replace('{t}', 'shop')}`, then "
                                   f"`{second.replace('{k}', key).replace('{t}', 'shop')}` on {branch}: {str(failure)[:300]}")
    rb.expect(not differences, f"{len(differences)} differences from plain tables in {len(SIDE_PAIRS) * len(SIDE_KEYS)} pairs of sessions that "
              "write the two sides of one foreign key, the second while the first is uncommitted (shop and shop_kids are the enabled tables): "
              + "; ".join(differences))


CHECKS = {
    "trigger_sets_reference": check_trigger_sets_reference,
    "trigger_sets_key": check_trigger_sets_key,
    "pending_referenced": check_pending_referenced,
    "policy_on_generated": check_policy_on_generated,
    "truncated_pair": check_truncated_pair,
    "variable_names": check_variable_names,
    "merge_cascades": check_merge_cascades,
    "deletes_in_with": check_deletes_in_with,
    "key_side_race": check_key_side_race,
    "alias_leak": check_alias_leak,
}

if __name__ == "__main__":
    sys.exit(main())
