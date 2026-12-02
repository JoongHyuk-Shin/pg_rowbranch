import importlib.util
import sys
import time
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


w8c = load("rb_w8c")
sun2 = w8c.sun2
last = w8c.last
rb = w8c.rb
apps = w8c.apps
nxt = last.rest.nxt

KEYED_BY_GENERATED = ("CREATE TABLE {t} (id int PRIMARY KEY, a int NOT NULL, note text, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE);\n"
                      "INSERT INTO {t} (id, a, note) SELECT k, k, 'n' || k FROM generate_series(1, 8) k;\n"
                      "CREATE TABLE {t}_kids (id int PRIMARY KEY, b int NOT NULL, note text, "
                      "r int GENERATED ALWAYS AS (b + 0) STORED REFERENCES {t} (s));\n"
                      "INSERT INTO {t}_kids (id, b, note) VALUES (10, 2, 'a'), (20, 4, 'b'), (30, 6, 'c');\n")
GENERATED_KEY_REFS = [
    (None, "UPDATE {t} SET a = 50 WHERE id = 1;"),
    (None, "UPDATE {t} SET a = 70 WHERE id = 7 RETURNING s;"),
    (None, "UPDATE {t}_kids SET b = 5 WHERE id = 20;"),
    (None, "UPDATE {t}_kids SET b = 16 WHERE id = 20 RETURNING r;"),
    (None, "DELETE FROM {t} WHERE id = 8;"),
    (None, "DELETE FROM {t} WHERE id = 4 RETURNING id;"),
    ("f", "UPDATE {t} SET a = 60 WHERE id = 3;"),
    ("f", "UPDATE {t}_kids SET b = 7 WHERE id = 30;"),
    ("f", "UPDATE {t}_kids SET b = 10 WHERE id = 30 RETURNING r;"),
    ("f", "UPDATE {t} SET a = 30 WHERE id = 6 RETURNING s;"),
    ("f", "DELETE FROM {t} WHERE id = 5;"),
    ("f", "INSERT INTO {t}_kids (id, b, note) VALUES (40, 9, 'f');"),
    ("f", "INSERT INTO {t}_kids (id, b, note) VALUES (40, 60, 'f') RETURNING r;"),
]

RECODED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int NOT NULL UNIQUE, slot int, note text, "
           "CONSTRAINT {t}_slot_key UNIQUE (slot) DEFERRABLE);\n"
           "INSERT INTO {t} SELECT k, k * 10, k, 'n' || k FROM generate_series(1, 8) k;\n"
           "CREATE FUNCTION {t}_recode() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
           "IF NEW.note LIKE 'code %' THEN NEW.code := substr(NEW.note, 6)::int; END IF; "
           "IF NEW.note LIKE 'slot %' THEN NEW.slot := substr(NEW.note, 6)::int; END IF; RETURN NEW; END $$;\n"
           "CREATE TRIGGER {t}_recode BEFORE INSERT OR UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_recode();\n")
TRIGGER_SETS_UNIQUE = [
    ("f", "UPDATE {t} SET note = 'code 20' WHERE id = 3;"),
    ("f", "UPDATE {t} SET note = 'code 300' WHERE id = 3 RETURNING code;"),
    ("f", "UPDATE {t} SET note = 'slot 2' WHERE id = 4;"),
    ("f", "UPDATE {t} SET note = 'slot 40' WHERE id = 4 RETURNING slot;"),
    ("f", "INSERT INTO {t} VALUES (9, 90, 9, 'code 10');"),
    ("f", "INSERT INTO {t} VALUES (9, 90, 9, 'code 900') RETURNING code;"),
    ("f", "BEGIN; SET CONSTRAINTS {t}_slot_key DEFERRED; UPDATE {t} SET note = 'slot 1' WHERE id = 9; COMMIT;"),
    (None, "UPDATE {t} SET note = 'code 10' WHERE id = 5;"),
    (None, "UPDATE {t} SET note = 'slot 1' WHERE id = 6;"),
    (None, "UPDATE {t} SET note = 'code 600' WHERE id = 6 RETURNING code;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_slot_key DEFERRED; UPDATE {t} SET note = 'slot 2' WHERE id = 6; COMMIT;"),
    (None, "UPDATE {t} SET note = 'slot 60' WHERE id = 6 RETURNING slot;"),
]

DOUBLED_KEY = ("CREATE TABLE {t} (id int PRIMARY KEY, a int NOT NULL, note text, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE);\n"
               "INSERT INTO {t} (id, a, note) SELECT k, k, 'n' || k FROM generate_series(1, 6) k;\n")
CONFLICT_ON_GENERATED = [
    (None, "INSERT INTO {t} (id, a, note) VALUES (10, 1, 'x') ON CONFLICT (s) DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t} (id, a, note) VALUES (10, 2, 'x') ON CONFLICT (s) DO UPDATE SET note = 'hit' RETURNING id, note;"),
    (None, "INSERT INTO {t} (id, a, note) VALUES (10, 100, 'new') ON CONFLICT (s) DO NOTHING RETURNING id, s;"),
    (None, "INSERT INTO {t} (id, a, note) VALUES (11, 100, 'x') ON CONFLICT (s) DO UPDATE SET note = excluded.note || '!' RETURNING id, note;"),
    (None, "INSERT INTO {t} (id, a, note) VALUES (1, 77, 'x') ON CONFLICT (s) DO NOTHING;"),
    (None, "INSERT INTO {t} (id, a, note) VALUES (12, 1, 'x') ON CONFLICT ON CONSTRAINT {t}_s_key DO NOTHING RETURNING id;"),
    ("f", "INSERT INTO {t} (id, a, note) VALUES (20, 3, 'f') ON CONFLICT (s) DO NOTHING RETURNING id;"),
    ("f", "INSERT INTO {t} (id, a, note) VALUES (20, 4, 'f') ON CONFLICT (s) DO UPDATE SET note = 'f hit' RETURNING id, note;"),
    ("f", "INSERT INTO {t} (id, a, note) VALUES (20, 200, 'f'), (21, 200, 'g') ON CONFLICT (s) DO NOTHING RETURNING id;"),
    ("f", "INSERT INTO {t} (id, a, note) VALUES (22, 201, 'f') ON CONFLICT (s) DO UPDATE SET a = 5 RETURNING id;"),
    ("f", "INSERT INTO {t} (id, a, note) VALUES (23, 201, 'f') ON CONFLICT (s) DO UPDATE SET a = 5;"),
    ("f", "INSERT INTO {t} (id, a, note) VALUES (23, 201, 'f') ON CONFLICT (s) DO UPDATE SET a = 205 RETURNING id, s;"),
]

GENERATED_KEY = ("CREATE TABLE {t} (id int GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, a int NOT NULL, note text);\n"
                 "INSERT INTO {t} (a, note) SELECT k, 'n' || k FROM generate_series(1, 6) k;\n")
GENERATED_KEY_UPSERT = [
    ("f", "INSERT INTO {t} (a, note) VALUES (3, 'x') ON CONFLICT (id) DO UPDATE SET a = 30 RETURNING id, a, note;"),
    ("f", "INSERT INTO {t} (a, note) VALUES (4, 'x') ON CONFLICT (id) DO UPDATE SET a = 5;"),
    ("f", "INSERT INTO {t} (a, note) VALUES (4, 'x') ON CONFLICT (id) DO UPDATE SET a = 4, note = 'same' RETURNING id, note;"),
    ("f", "INSERT INTO {t} (a, note) VALUES (40, 'new') ON CONFLICT (id) DO UPDATE SET a = 41 RETURNING id;"),
    ("f", "INSERT INTO {t} (a, note) VALUES (40, 'again') ON CONFLICT (id) DO UPDATE SET a = 41, note = excluded.note RETURNING id, note;"),
    ("f", "INSERT INTO {t} (a, note) VALUES (2, 'x') ON CONFLICT (id) DO NOTHING RETURNING id;"),
    ("f", "SELECT id, a, note FROM {t} WHERE id IN (6, 8, 60, 80, 82) ORDER BY id;"),
    (None, "INSERT INTO {t} (a, note) VALUES (1, 'x') ON CONFLICT (id) DO UPDATE SET a = 100 RETURNING id, a, note;"),
    (None, "INSERT INTO {t} (a, note) VALUES (6, 'x') ON CONFLICT (id) DO UPDATE SET a = 5;"),
    (None, "INSERT INTO {t} (a, note) VALUES (6, 'x') ON CONFLICT (id) DO UPDATE SET note = 'm' RETURNING id, note;"),
]

CHECKED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int NOT NULL UNIQUE, qty int CHECK (qty > 0), note text NOT NULL);\n"
           "INSERT INTO {t} SELECT k, k * 10, k, 'n' || k FROM generate_series(1, 6) k;\n")
SKIPPED_ROW_CHECKS = [
    (None, "INSERT INTO {t} VALUES (1, 500, -1, 'x') ON CONFLICT DO NOTHING;"),
    (None, "INSERT INTO {t} VALUES (1, 500, 1, NULL) ON CONFLICT (id) DO NOTHING;"),
    (None, "INSERT INTO {t} VALUES (70, 10, 0, 'x') ON CONFLICT (code) DO NOTHING;"),
    (None, "INSERT INTO {t} VALUES (70, 10, 1, NULL) ON CONFLICT ON CONSTRAINT {t}_code_key DO NOTHING;"),
    (None, "INSERT INTO {t} VALUES (2, 20, 5, 'ok') ON CONFLICT DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (2, 20, -5, 'x') ON CONFLICT (id) DO UPDATE SET note = 'u';"),
    (None, "INSERT INTO {t} VALUES (2, 20, 5, 'x') ON CONFLICT (id) DO UPDATE SET note = 'u' RETURNING id, note;"),
    ("f", "INSERT INTO {t} VALUES (3, 600, -1, 'x') ON CONFLICT DO NOTHING;"),
    ("f", "INSERT INTO {t} VALUES (3, 600, 1, NULL) ON CONFLICT (id) DO NOTHING;"),
    ("f", "INSERT INTO {t} VALUES (80, 30, 1, NULL) ON CONFLICT (code) DO NOTHING;"),
    ("f", "INSERT INTO {t} VALUES (80, 800, 8, 'f'), (4, 900, 0, 'x') ON CONFLICT (id) DO NOTHING;"),
    ("f", "INSERT INTO {t} VALUES (81, 810, 8, 'f'), (4, 900, 1, 'x') ON CONFLICT (id) DO NOTHING RETURNING id;"),
    ("f", "INSERT INTO {t} VALUES (4, 40, -5, 'x') ON CONFLICT (id) DO UPDATE SET note = 'u';"),
]

APART_FOR_BOB = ("CREATE TABLE {t} (id int PRIMARY KEY, during int4range, code int UNIQUE, note text DEFAULT 'd', "
                 "CONSTRAINT {t}_apart EXCLUDE USING gist (during WITH &&));\n"
                 "INSERT INTO {t} VALUES (1, '[1,5)', 10, 'a'), (2, '[10,20)', 20, 'b');\n"
                 "GRANT INSERT ON {t} TO bob;\n"
                 "CREATE TABLE {t}_cols (id int PRIMARY KEY, code int, note text DEFAULT 'd', CONSTRAINT {t}_cols_code_key UNIQUE (code));\n"
                 "INSERT INTO {t}_cols VALUES (1, 10, 'a'), (2, 20, 'b');\n"
                 "GRANT INSERT (id, code), SELECT (code) ON {t}_cols TO bob;\n")
CONFLICT_WITHOUT_SELECT = [
    (None, sun2.BOB + "INSERT INTO {t} VALUES (9, '[90,95)', 90, 'bob');"),
    (None, sun2.BOB + "INSERT INTO {t}_cols (id, code) VALUES (9, 90);"),
    (None, sun2.BOB + "INSERT INTO {t} VALUES (3, '[30,40)', 30, 'bob') ON CONFLICT DO NOTHING;"),
    (None, sun2.BOB + "INSERT INTO {t} VALUES (4, '[12,13)', 40, 'bob') ON CONFLICT DO NOTHING;"),
    (None, sun2.BOB + "INSERT INTO {t} VALUES (1, '[50,60)', 50, 'bob') ON CONFLICT DO NOTHING;"),
    (None, sun2.BOB + "INSERT INTO {t} VALUES (4, '[60,70)', 40, 'bob') ON CONFLICT DO NOTHING RETURNING id;"),
    (None, sun2.BOB + "INSERT INTO {t}_cols (id, code) VALUES (3, 30) ON CONFLICT ON CONSTRAINT {t}_cols_code_key DO NOTHING;"),
    (None, sun2.BOB + "INSERT INTO {t}_cols (id, code) VALUES (4, 10) ON CONFLICT ON CONSTRAINT {t}_cols_code_key DO NOTHING;"),
    (None, sun2.BOB + "INSERT INTO {t}_cols (id, code) VALUES (4, 40) ON CONFLICT (code) DO NOTHING;"),
    (None, sun2.BOB + "INSERT INTO {t}_cols (id, code, note) VALUES (5, 50, 'no') ON CONFLICT ON CONSTRAINT {t}_cols_code_key DO NOTHING;"),
    (None, "SELECT id, code, note FROM {t}_cols WHERE id IN (3, 4, 5) ORDER BY id;"),
    ("f", sun2.BOB + "INSERT INTO {t} VALUES (5, '[70,80)', 70, 'bob') ON CONFLICT DO NOTHING;"),
    ("f", sun2.BOB + "INSERT INTO {t} VALUES (6, '[2,3)', 60, 'bob') ON CONFLICT DO NOTHING;"),
    ("f", sun2.BOB + "INSERT INTO {t}_cols (id, code) VALUES (7, 20) ON CONFLICT ON CONSTRAINT {t}_cols_code_key DO NOTHING;"),
    ("f", sun2.BOB + "INSERT INTO {t}_cols (id, code) VALUES (8, 80) ON CONFLICT ON CONSTRAINT {t}_cols_code_key DO NOTHING;"),
]

CLUSTER_PENDING = [
    (None, w8c.ORPHAN + "CLUSTER {t}_kids USING {t}_kids_pkey; COMMIT;"),
    (None, w8c.TWICE + "CLUSTER {t} USING {t}_pkey; COMMIT;"),
    (None, w8c.OVERLAP + "CLUSTER {t}_slots USING {t}_slots_pkey; COMMIT;"),
    (None, w8c.UNREFERENCED + "CLUSTER {t} USING {t}_pkey; COMMIT;"),
    (None, "BEGIN; INSERT INTO {t}_kids VALUES (33, 3, 'kept'); CLUSTER {t}_slots USING {t}_slots_pkey; COMMIT; SELECT 'clustered';"),
    (None, "BEGIN; CLUSTER {t}_kids USING {t}_kids_pkey; COMMIT; SELECT 'clustered';"),
    (None, "SELECT (SELECT count(*) FROM {t}), (SELECT count(*) FROM {t}_kids), (SELECT count(*) FROM {t}_slots);"),
    ("f", "BEGIN; INSERT INTO {t}_kids VALUES (31, 998, 'late'); CLUSTER {t}_kids USING {t}_kids_pkey; COMMIT;"),
    ("f", "INSERT INTO {t}_kids VALUES (35, 5, 'f') RETURNING id;"),
]

CURSOR = "BEGIN; DECLARE c CURSOR FOR SELECT * FROM {t}; FETCH 1 FROM c; "
OPEN_CURSOR = [
    (None, CURSOR + "ALTER TABLE {t} ADD COLUMN extra int; COMMIT;"),
    (None, CURSOR + "CREATE INDEX {t}_who_idx ON {t} (who); COMMIT;"),
    (None, CURSOR + "TRUNCATE {t}, {t}_kids; COMMIT;"),
    (None, CURSOR + "CLUSTER {t} USING {t}_pkey; COMMIT;"),
    (None, CURSOR + "CLOSE c; ALTER TABLE {t} ADD COLUMN later int; COMMIT; SELECT 'added';"),
    (None, "SELECT count(*) FROM information_schema.columns WHERE table_name = '{t}' AND column_name IN ('extra', 'later');"),
    (None, "SELECT (SELECT count(*) FROM {t}), (SELECT count(*) FROM {t}_kids);"),
    ("f", CURSOR + "ALTER TABLE {t} ADD COLUMN extra int; COMMIT;"),
    ("f", "INSERT INTO {t}_kids VALUES (35, 5, 'f') RETURNING id;"),
    (None, "BEGIN; DECLARE c CURSOR FOR SELECT * FROM {t}_kids; FETCH 1 FROM c; DROP TABLE {t}_kids; COMMIT;"),
    (None, "SELECT count(*) FROM {t}_kids WHERE id < 30;"),
]

TOTALS =("CREATE TABLE {t} (id int PRIMARY KEY, qty int NOT NULL, note text);\n"
          "INSERT INTO {t} SELECT k, k, 'n' || k FROM generate_series(1, 6) k;\n"
          "CREATE FUNCTION {t}_total() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
          "IF (SELECT sum(qty) FROM {t}) > 100 THEN RAISE EXCEPTION 'total too high' USING ERRCODE = 'P0001'; END IF; RETURN NULL; END $$;\n"
          "CREATE CONSTRAINT TRIGGER {t}_total AFTER INSERT OR UPDATE ON {t} DEFERRABLE INITIALLY DEFERRED "
          "FOR EACH ROW EXECUTE FUNCTION {t}_total();\n"
          "CREATE TABLE {t}_late (id int PRIMARY KEY, qty int NOT NULL, note text);\n"
          "INSERT INTO {t}_late SELECT k, k, 'n' || k FROM generate_series(1, 6) k;\n"
          "CREATE FUNCTION {t}_late_total() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
          "IF (SELECT sum(qty) FROM {t}_late) > 100 THEN RAISE EXCEPTION 'total too high' USING ERRCODE = 'P0001'; END IF; RETURN NULL; END $$;\n")
CONSTRAINT_TRIGGERS = [
    (None, "CREATE CONSTRAINT TRIGGER {t}_late_total AFTER INSERT OR UPDATE ON {t}_late DEFERRABLE INITIALLY IMMEDIATE "
           "FOR EACH ROW EXECUTE FUNCTION {t}_late_total();"),
    (None, "BEGIN; INSERT INTO {t} VALUES (7, 200, 'big'); UPDATE {t} SET qty = 1 WHERE id = 7; COMMIT; SELECT qty FROM {t} WHERE id = 7;"),
    (None, "INSERT INTO {t} VALUES (8, 200, 'big');"),
    (None, "BEGIN; INSERT INTO {t} VALUES (8, 200, 'big'); SELECT 'still open'; COMMIT;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_total IMMEDIATE; INSERT INTO {t} VALUES (8, 200, 'big'); COMMIT;"),
    (None, "INSERT INTO {t}_late VALUES (8, 200, 'big');"),
    (None, "BEGIN; SET CONSTRAINTS {t}_late_total DEFERRED; INSERT INTO {t}_late VALUES (7, 200, 'big'); "
           "UPDATE {t}_late SET qty = 1 WHERE id = 7; COMMIT; SELECT qty FROM {t}_late WHERE id = 7;"),
    ("f", "BEGIN; INSERT INTO {t} VALUES (9, 300, 'f'); UPDATE {t} SET qty = 2 WHERE id = 9; COMMIT; SELECT qty FROM {t} WHERE id = 9;"),
    ("f", "INSERT INTO {t} VALUES (10, 500, 'f');"),
    ("f", "INSERT INTO {t}_late VALUES (10, 500, 'f');"),
    ("f", "INSERT INTO {t}_late VALUES (11, 3, 'f') RETURNING id;"),
    (None, "DROP TRIGGER {t}_late_total ON {t}_late; INSERT INTO {t}_late VALUES (12, 400, 'free') RETURNING id;"),
]

NAMED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int NOT NULL, during int4range NOT NULL, note text, "
         "CONSTRAINT {t}_code_key UNIQUE (code), CONSTRAINT {t}_apart EXCLUDE USING gist (during WITH &&));\n"
         "INSERT INTO {t} SELECT k, k, int4range(k * 10, k * 10 + 5), 'n' || k FROM generate_series(1, 6) k;\n")
NAMED_PAIRS = [
    ("INSERT INTO {t} VALUES ({k}01, {k}001, '[{k}000,{k}005)', 'first');",
     "INSERT INTO {t} VALUES ({k}02, {k}001, '[{k}010,{k}015)', 'second') ON CONFLICT ON CONSTRAINT {t}_code_key DO NOTHING RETURNING id;"),
    ("INSERT INTO {t} VALUES ({k}11, {k}011, '[{k}100,{k}110)', 'first');",
     "INSERT INTO {t} VALUES ({k}12, {k}012, '[{k}105,{k}106)', 'second') ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING RETURNING id;"),
    ("INSERT INTO {t} VALUES ({k}21, {k}021, '[{k}200,{k}205)', 'first');",
     "INSERT INTO {t} VALUES ({k}22, {k}021, '[{k}210,{k}215)', 'second') ON CONFLICT ON CONSTRAINT {t}_code_key DO UPDATE SET note = 'hit' RETURNING id, note;"),
    ("INSERT INTO {t} VALUES ({k}31, {k}031, '[{k}300,{k}305)', 'first');",
     "INSERT INTO {t} VALUES ({k}32, {k}031, '[{k}310,{k}315)', 'second') ON CONFLICT (code) DO NOTHING RETURNING id;"),
    ("INSERT INTO {t} VALUES ({k}41, {k}041, '[{k}400,{k}405)', 'first');",
     "INSERT INTO {t} VALUES ({k}42, {k}042, '[{k}402,{k}403)', 'second') ON CONFLICT DO NOTHING RETURNING id;"),
]
NAMED_KEYS = {"main": "7", "f": "8"}

SHIFT_ROWS = 10000
SHIFT_LIMIT = 12.0
SHIFT_DEFERRABLE = " DEFERRABLE"
SHIFT_BRANCH = None
SHIFTS =[("every value moved to a free one", "UPDATE {table} SET pos = pos + 1;"),
          ("every value moved to the next row's old one", "UPDATE {table} SET pos = pos + 2;")]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w12.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_generated_key_refs(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", KEYED_BY_GENERATED, ["", "_kids"], GENERATED_KEY_REFS, 7,
                   "statements on two tables joined by a foreign key whose referencing and referenced columns are stored generated columns")


def check_trigger_sets_unique(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", RECODED, [""], TRIGGER_SETS_UNIQUE, 7,
                   "statements on a table whose BEFORE row trigger assigns the columns of its unique constraints")


def check_conflict_on_generated(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", DOUBLED_KEY, [""], CONFLICT_ON_GENERATED, 6,
                   "INSERT ... ON CONFLICT statements whose target is a stored generated column under a unique constraint")


def check_generated_key_upsert(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", GENERATED_KEY, [""], GENERATED_KEY_UPSERT, 7,
                   "INSERT ... ON CONFLICT statements on a table whose primary key is a stored generated column")


def check_skipped_row_checks(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", CHECKED, [""], SKIPPED_ROW_CHECKS, 6,
                   "INSERT ... ON CONFLICT statements whose given rows break NOT NULL or CHECK")


def check_conflict_without_select(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, sun2.ROLES, APART_FOR_BOB, ["", "_cols"], CONFLICT_WITHOUT_SELECT, 4,
                   "INSERT ... ON CONFLICT DO NOTHING statements by a role that has INSERT on some columns and SELECT on the constraint's columns at most")


def check_cluster_pending(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", w8c.HELD, ["", "_kids", "_slots"], CLUSTER_PENDING, 2,
                   "transactions that run CLUSTER on a table with or without a pending deferred check")


def check_open_cursor(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", w8c.LINKED_PAIR, ["", "_kids"], OPEN_CURSOR, 2,
                   "transactions that change a table while a cursor of the same session reads it")


def check_constraint_triggers(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", TOTALS, ["", "_late"], CONSTRAINT_TRIGGERS, 4,
                   "statements on tables with a constraint trigger, made before enable() on shop and after it on shop_late")


def check_unique_conflict_race(cluster: "rb.Cluster") -> None:
    conflict_race(cluster, [0, 2, 3])


def check_exclusion_conflict_race(cluster: "rb.Cluster") -> None:
    conflict_race(cluster, [1, 4])


def conflict_race(cluster: "rb.Cluster", numbers: list[int]) -> None:
    cluster.ok(NAMED.format(t="shop") + NAMED.format(t="twin"))
    sun2.enable(cluster, ["shop"], ["f"])
    differences: list[str] = []
    for branch, key in NAMED_KEYS.items():
        read = f"SELECT id, code, note FROM {{t}} WHERE id BETWEEN {key}00 AND {key}99 ORDER BY id;"
        for first, second in [NAMED_PAIRS[number] for number in numbers]:
            try:
                nxt.compare_race(cluster, differences, branch, "shop", "twin", first.replace("{k}", key), second.replace("{k}", key), read)
            except rb.JudgeFailure as failure:
                differences.append(f"first `{first.replace('{k}', key).replace('{t}', 'shop')}`, then "
                                   f"`{second.replace('{k}', key).replace('{t}', 'shop')}` on {branch}: {str(failure)[:300]}")
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {len(numbers) * len(NAMED_KEYS)} pairs of sessions where the "
              "second runs INSERT ... ON CONFLICT while the first holds a conflicting row uncommitted and then commits: " + "; ".join(differences))


def timed(cluster: "rb.Cluster", sql: str, branch: str | None) -> float:
    started = time.monotonic()
    cluster.ok(sql, branch)
    return time.monotonic() - started


def check_deferrable_update_cost(cluster: "rb.Cluster") -> None:
    rows = SHIFT_ROWS
    cluster.ok("ALTER SYSTEM SET autovacuum = off;\nSELECT pg_reload_conf();\n")
    for table in ("seats", "plain_seats"):
        cluster.ok(f"CREATE TABLE {table} (id int PRIMARY KEY, pos int NOT NULL, who text, "
                   f"CONSTRAINT {table}_pos_key UNIQUE (pos){SHIFT_DEFERRABLE});\n"
                   f"INSERT INTO {table} SELECT k, k * 2, 'w' FROM generate_series(1, {rows}) k;\n")
    sun2.enable(cluster, ["seats"], ["f"])
    problems: list[str] = []
    figures: list[str] = []
    for state in ("without statistics", "after ANALYZE"):
        if state == "after ANALYZE":
            cluster.ok("ANALYZE seats;\nANALYZE plain_seats;\n")
        for what, update in SHIFTS:
            plain = timed(cluster, update.format(table="plain_seats"), None)
            enabled = timed(cluster, update.format(table="seats"), SHIFT_BRANCH)
            ratio = enabled / plain
            figures.append(f"{state}, {what}: {enabled * 1000:.0f} ms against {plain * 1000:.0f} ms, {ratio:.1f} times")
            if ratio > SHIFT_LIMIT:
                rb.time_problem(problems, f"{state}, `{update.format(table='seats')}` on main ({what}, {rows} rows) took {enabled * 1000:.0f} ms, "
                                f"{ratio:.1f} times the {plain * 1000:.0f} ms of the same UPDATE of a plain table (limit {SHIFT_LIMIT:.0f} times)")
        for guard in ("UPDATE {table} SET pos = (SELECT pos FROM {table} WHERE id = 1) WHERE id = 2;",
                      "UPDATE {table} SET pos = -pos WHERE id = 3 RETURNING id;",
                      "BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE {table} SET pos = (SELECT pos FROM {table} WHERE id = 1) WHERE id = 4; COMMIT;",
                      "SELECT count(*), count(DISTINCT pos), sum(pos) FROM {table};"):
            expected = cluster.run(guard.format(table="plain_seats"))
            actual = cluster.run(guard.format(table="seats"), SHIFT_BRANCH)
            if (expected.error, expected.rows) != (actual.error, actual.rows):
                problems.append(f"{state}, `{guard.format(table='seats')}`: a plain table gives {expected.error or expected.rows!r}, "
                                f"the enabled table {apps.outcome(actual)}")
    print("deferrable_update_cost: " + "; ".join(figures))
    rb.expect(not problems, f"{len(problems)} problems with UPDATE of every row of a table under a DEFERRABLE unique constraint, on main: "
              + "; ".join(problems))


CHECKS = {
    "generated_key_refs": check_generated_key_refs,
    "trigger_sets_unique": check_trigger_sets_unique,
    "conflict_on_generated": check_conflict_on_generated,
    "generated_key_upsert": check_generated_key_upsert,
    "skipped_row_checks": check_skipped_row_checks,
    "conflict_without_select": check_conflict_without_select,
    "cluster_pending": check_cluster_pending,
    "open_cursor": check_open_cursor,
    "constraint_triggers": check_constraint_triggers,
    "unique_conflict_race": check_unique_conflict_race,
    "exclusion_conflict_race": check_exclusion_conflict_race,
    "deferrable_update_cost": check_deferrable_update_cost,
}

if __name__ == "__main__":
    sys.exit(main())
