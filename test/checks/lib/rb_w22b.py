import importlib.util
import os
import sys
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


w22 = load("rb_w22")
w21 = w22.w21
rb = w22.rb
sun2 = w22.sun2

PLAIN = os.environ.get("RB_PLAIN") == "1"
GROUPS = [("main", "a row of main"), ("f", "a row f inherits"), ("f", "a row f wrote before")]

FAILING = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int, note text);\n"
           "INSERT INTO {t} SELECT k, k % 4, 'n' FROM generate_series(1, 60) k;\n")
FAILING_COLUMN = "ALTER TABLE {t} ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL;"
FAILING_LOCKS = [
    "SELECT id, qty FROM {t} WHERE id = 4 FOR UPDATE;",
    "SELECT id FROM {t} WHERE id IN (7, 8) ORDER BY id FOR SHARE;",
    "SELECT note FROM {t} WHERE id = 12 FOR NO KEY UPDATE;",
    "SELECT id, qty FROM {t} WHERE id = 16 FOR KEY SHARE;",
    "SELECT id FROM {t} WHERE id = 20 FOR UPDATE SKIP LOCKED;",
    "SELECT id, qty FROM {t} WHERE id = 44 FOR UPDATE NOWAIT;",
    "SELECT id, per FROM {t} WHERE id = 5 FOR UPDATE;",
    "SELECT id, per FROM {t} WHERE id = 24 FOR UPDATE;",
    "SELECT id, qty FROM {t} WHERE id = 52;",
]
FAILING_WRITES = [
    "UPDATE {t} SET note = 'u' WHERE id = 28 RETURNING id, qty;",
    "UPDATE {t} SET note = 'w' WHERE id = 44;",
    "UPDATE {t} SET qty = 0 WHERE id = 9 RETURNING id;",
    "UPDATE {t} SET qty = 5 WHERE id = 60 RETURNING id, per;",
    "DELETE FROM {t} WHERE id = 32 RETURNING id;",
    "INSERT INTO {t} (id, qty, note) VALUES (104, 0, 'i') RETURNING id;",
    "INSERT INTO {t} (id, qty, note) VALUES (56, 0, 'dup') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note;",
    "UPDATE {t} SET note = 'x' WHERE id = 24 RETURNING per;",
    "SELECT id, qty, note FROM {t} WHERE qty = 0 ORDER BY id;",
    "SELECT id, per FROM {t} WHERE qty <> 0 AND id > 50 ORDER BY id;",
]
FAILING_KEYS = ["36", "40", "48"]
FAILING_READ = "SELECT id, qty, note FROM {t} WHERE id = {k};"
FAILING_KINDS = {
    "locks": (FAILING_LOCKS, "SELECT id FROM {t} WHERE id = {k} FOR UPDATE;", "SELECT id, qty, note FROM {t} WHERE id = {k} FOR UPDATE;",
              "locking reads that waited for another session's lock on the row"),
    "writes": (FAILING_WRITES, "UPDATE {t} SET note = note || 'A' WHERE id = {k};",
               "UPDATE {t} SET note = note || 'B' WHERE id = {k} RETURNING id, note;", "updates that waited for another session's update"),
}

TRIGGERED = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL);\n"
             "INSERT INTO {t} SELECT k, k + 2, 'n' FROM generate_series(1, 60) k;\n"
             "CREATE TABLE {t}_log (n serial, ev text, old_twice int, new_twice int);\n"
             "CREATE FUNCTION {t}_seen() RETURNS trigger LANGUAGE plpgsql AS $$\n"
             "BEGIN\n"
             "  IF TG_OP = 'INSERT' THEN\n"
             "    INSERT INTO {t}_log (ev, new_twice) VALUES (TG_WHEN || ' ' || TG_OP, NEW.twice);\n"
             "  ELSIF TG_OP = 'UPDATE' THEN\n"
             "    INSERT INTO {t}_log (ev, old_twice, new_twice) VALUES (TG_WHEN || ' ' || TG_OP, OLD.twice, NEW.twice);\n"
             "  ELSE\n"
             "    INSERT INTO {t}_log (ev, old_twice) VALUES (TG_WHEN || ' ' || TG_OP, OLD.twice);\n"
             "    RETURN OLD;\n"
             "  END IF;\n"
             "  RETURN NEW;\n"
             "END $$;\n"
             "CREATE FUNCTION {t}_all() RETURNS trigger LANGUAGE plpgsql AS $$\n"
             "BEGIN\n"
             "  INSERT INTO {t}_log (ev, old_twice, new_twice) SELECT 'STATEMENT', (SELECT sum(twice) FROM o), (SELECT sum(twice) FROM n);\n"
             "  RETURN NULL;\n"
             "END $$;\n"
             "CREATE TRIGGER {t}_b BEFORE INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_seen();\n"
             "CREATE TRIGGER {t}_a AFTER INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_seen();\n"
             "CREATE TRIGGER {t}_s AFTER UPDATE ON {t} REFERENCING OLD TABLE AS o NEW TABLE AS n FOR EACH STATEMENT "
             "EXECUTE FUNCTION {t}_all();\n")
TRIGGER_LOG = "SELECT ev, old_twice, new_twice FROM {t}_log ORDER BY n;"
TRIGGER_WRITES = [
    "INSERT INTO {t} VALUES (100, 7, 'i');",
    "MERGE INTO {t} USING (VALUES (8), (200)) v(id) ON {t}.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 "
    "WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');",
    "WITH u AS (UPDATE {t} SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;",
    "UPDATE {t} SET qty = qty + 1 WHERE id = 15 RETURNING twice;",
    "DELETE FROM {t} WHERE id = 16;",
    "INSERT INTO {t} VALUES (17, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;",
    "INSERT INTO {t} VALUES (300, 1, 'y') ON CONFLICT (id) DO NOTHING;",
    "COPY {t} (id, qty, note) FROM PROGRAM 'echo 400,9,c' WITH (FORMAT csv);",
]
TRIGGER_STATEMENTS = [step for write in TRIGGER_WRITES for step in ("DELETE FROM {t}_log;", write, TRIGGER_LOG)] + [
    "SELECT id, qty, twice FROM {t} WHERE id IN (8, 14, 15, 16, 17, 100, 200, 300, 400) ORDER BY id;"]

SHARED = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int, note text);\n"
          "INSERT INTO {t} SELECT k, 5, 'n' FROM generate_series(1, 60) k;\n")
SHARE_READ = "SELECT id, qty FROM {t} WHERE id = {k};"
SHARE_PAIRS = [
    ("UPDATE {t} SET qty = qty + 2 WHERE id = {k};", "SELECT id, qty FROM {t} WHERE id = {k} FOR KEY SHARE;"),
    ("UPDATE {t} SET qty = qty + 2 WHERE id = {k};", "SELECT id, qty FROM {t} WHERE id = {k} FOR KEY SHARE SKIP LOCKED;"),
    ("UPDATE {t} SET qty = qty + 2 WHERE id = {k};", "SELECT id, qty FROM {t} WHERE id = {k} FOR KEY SHARE NOWAIT;"),
    ("SELECT id FROM {t} WHERE id = {k} FOR NO KEY UPDATE;", "SELECT id, qty FROM {t} WHERE id = {k} FOR KEY SHARE NOWAIT;"),
    ("UPDATE {t} SET qty = qty + 2 WHERE id = {k};", "SELECT id, qty FROM {t} WHERE id = {k} FOR SHARE NOWAIT;"),
    ("DELETE FROM {t} WHERE id = {k};", "SELECT id, qty FROM {t} WHERE id = {k} FOR KEY SHARE;"),
]
SHARE_BASES = [0, 20, 40]

KIDS = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int, note text);\n"
        "INSERT INTO {t} SELECT k, 5, 'n' FROM generate_series(1, 60) k;\n"
        "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t});\n"
        "INSERT INTO {t}_kids SELECT k, k FROM generate_series(1, 60) k;\n")
KIDS_READ = "SELECT (SELECT count(*) FROM {t} WHERE id IN ({k}, {k} + 1000)), (SELECT count(*) FROM {t}_kids WHERE pid = {k});"
KIDS_PAIRS = [
    ("DELETE FROM {t}_kids WHERE id = {k};", "DELETE FROM {t} WHERE id = {k} RETURNING id;"),
    ("UPDATE {t}_kids SET pid = pid + 1 WHERE id = {k};", "DELETE FROM {t} WHERE id = {k} RETURNING id;"),
    ("DELETE FROM {t}_kids WHERE id = {k};", "UPDATE {t} SET id = id + 1000 WHERE id = {k} RETURNING id;"),
    ("UPDATE {t}_kids SET id = id + 500 WHERE id = {k};", "DELETE FROM {t} WHERE id = {k} RETURNING id;"),
]
KIDS_BASES = [0, 20, 40]

SEVERAL = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int, note text);\n"
           "INSERT INTO {t} SELECT k, k, 'n' || k FROM generate_series(1, 9) k;\n")
SEVERAL_ALTERS = [
    "ALTER TABLE {t} ADD COLUMN a int DEFAULT 1, ADD COLUMN b text;",
    "ALTER TABLE {t} ALTER COLUMN qty SET NOT NULL, ALTER COLUMN note SET DEFAULT 'd';",
    "ALTER TABLE {t} ADD CONSTRAINT {t}_qty CHECK (qty >= 0), ADD CONSTRAINT {t}_note UNIQUE (note);",
    "ALTER TABLE {t} DROP COLUMN a, ADD COLUMN c int DEFAULT 3;",
    "ALTER TABLE {t} ALTER COLUMN qty TYPE bigint, ALTER COLUMN b TYPE varchar(10);",
    "ALTER TABLE {t} DROP CONSTRAINT {t}_qty, DROP CONSTRAINT {t}_qty;",
    "ALTER TABLE {t} ADD COLUMN d int, ADD COLUMN d int;",
    "ALTER TABLE {t} DROP CONSTRAINT {t}_qty, ALTER COLUMN note DROP DEFAULT;",
]
SEVERAL_AFTER = [
    "INSERT INTO {t} (id, qty) VALUES (50, 1) RETURNING *;",
    "INSERT INTO {t} (id, qty) VALUES (51, NULL);",
    "INSERT INTO {t} (id, qty, note) VALUES (52, -1, 'n1');",
    "INSERT INTO {t} (id, qty, note, b) VALUES (53, -1, 'new', 'twelve chars');",
    "SELECT * FROM {t} ORDER BY id;",
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w22b.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    sun2.PLAIN = PLAIN
    w21.PLAIN = PLAIN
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


def check_virtual_fails_locks(cluster: "rb.Cluster") -> None:
    virtual_fails(cluster, "locks")


def check_virtual_fails_writes(cluster: "rb.Cluster") -> None:
    virtual_fails(cluster, "writes")


def virtual_fails(cluster: "rb.Cluster", name: str) -> None:
    statements, first, late, waited = FAILING_KINDS[name]
    cluster.ok(FAILING.format(t="shop") + FAILING.format(t="twin") + FAILING.format(t="fork") + (FAILING.format(t="spare") if PLAIN else ""))
    w21.enable(cluster, ["shop"])
    if not PLAIN:
        cluster.ok("UPDATE shop SET note = note WHERE id > 40;", "f")
    differences: list[str] = []
    w22.compare(cluster, differences, FAILING_COLUMN, "twin", "shop", None)
    cluster.ok(FAILING_COLUMN.format(t="fork") + (FAILING_COLUMN.format(t="spare") if PLAIN else ""))
    for branch, plain in ((None, "twin"), ("f", "fork")):
        for statement in statements:
            w22.compare(cluster, differences, statement, plain, "spare" if PLAIN and branch else "shop", branch)
    for (branch, kind), key in zip(GROUPS, FAILING_KEYS):
        w22.pair(cluster, differences, branch, kind, key, first, late, FAILING_READ)
    rb.expect(not differences, f"{len(differences)} differences from a plain table in `{FAILING_COLUMN.format(t='shop')}`, "
              f"{2 * len(statements)} statements after it on main and on branch f, and {len(FAILING_KEYS)} {waited} (shop is the enabled "
              "table and has 60 rows; branch f wrote the rows with id > 40 before the column was added; qty is 0 in every fourth row, so "
              "a statement that reads per of such a row raises 22012 and a statement that does not read it must not): "
              + "; ".join(differences))


def check_trigger_virtual(cluster: "rb.Cluster") -> None:
    differences = w22.side_by_side(cluster, TRIGGERED, [""], TRIGGER_STATEMENTS, "")
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {2 * len(TRIGGER_STATEMENTS)} statements (shop is the "
              "enabled table; twice is a virtual generated column, qty * 2; the row triggers shop_b and shop_a write OLD.twice and "
              "NEW.twice into the plain table shop_log, the statement trigger shop_s the sums of twice in its transition tables; the "
              "log is emptied before each write and read after it): " + "; ".join(differences))


def check_key_share_waits(cluster: "rb.Cluster") -> None:
    cluster.ok(SHARED.format(t="shop") + SHARED.format(t="twin"))
    w21.enable(cluster, ["shop"])
    cluster.ok("UPDATE shop SET qty = qty WHERE id > 40;", "f")
    differences: list[str] = []
    pairs = 0
    for (branch, kind), base in zip(GROUPS, SHARE_BASES):
        for number, (first, late) in enumerate(SHARE_PAIRS, start=1):
            pairs += 1
            w22.pair(cluster, differences, branch, kind, str(base + number), first, late, SHARE_READ)
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {pairs} pairs of sessions on one row (shop is the "
              "enabled table; the first session's statement is uncommitted when the second starts its locking read of the same row): "
              + "; ".join(differences))


def check_plain_child_waits(cluster: "rb.Cluster") -> None:
    cluster.ok(KIDS.format(t="shop") + KIDS.format(t="twin"))
    w21.enable(cluster, ["shop"])
    cluster.ok("UPDATE shop SET qty = qty WHERE id > 40;", "f")
    differences: list[str] = []
    pairs = 0
    for (branch, kind), base in zip(GROUPS, KIDS_BASES):
        for number, (first, late) in enumerate(KIDS_PAIRS, start=1):
            pairs += 1
            w22.pair(cluster, differences, branch, kind, str(base + 2 * number), first, late, KIDS_READ)
    rb.expect(not differences, f"{len(differences)} differences from plain tables in {pairs} pairs of sessions (shop is the enabled table; "
              "shop_kids stays plain, references shop.id and has one row for each row of shop; the first session's write of shop_kids is "
              "uncommitted when the second starts its DELETE or key UPDATE of the referenced row): " + "; ".join(differences))


def check_alter_several(cluster: "rb.Cluster") -> None:
    cluster.ok(SEVERAL.format(t="shop") + SEVERAL.format(t="twin") + SEVERAL.format(t="fork") + (SEVERAL.format(t="spare") if PLAIN else ""))
    w21.enable(cluster, ["shop"])
    if not PLAIN:
        cluster.ok("UPDATE shop SET qty = qty WHERE id > 5;", "f")
    differences: list[str] = []
    for statement in SEVERAL_ALTERS:
        w22.compare(cluster, differences, statement, "twin", "shop", None)
        cluster.run(statement.format(t="fork"))
        if PLAIN:
            cluster.run(statement.format(t="spare"))
    for branch, plain in ((None, "twin"), ("f", "fork")):
        for statement in SEVERAL_AFTER:
            w22.compare(cluster, differences, statement, plain, "spare" if PLAIN and branch else "shop", branch)
    rb.expect(not differences, f"{len(differences)} differences from plain tables in {len(SEVERAL_ALTERS)} ALTER TABLE statements with two "
              f"actions each and {2 * len(SEVERAL_AFTER)} statements after them on main and on branch f (shop is the enabled table): "
              + "; ".join(differences))


CHECKS = {
    "virtual_fails_locks": check_virtual_fails_locks,
    "virtual_fails_writes": check_virtual_fails_writes,
    "trigger_virtual": check_trigger_virtual,
    "key_share_waits": check_key_share_waits,
    "plain_child_waits": check_plain_child_waits,
    "alter_several": check_alter_several,
}


if __name__ == "__main__":
    sys.exit(main())
