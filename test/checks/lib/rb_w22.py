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


w21 = load("rb_w21")
rb = w21.rb
nxt = w21.nxt
sun2 = w21.sun2

PLAIN = os.environ.get("RB_PLAIN") == "1"
GROUPS = [("main", 0, "a row of main"), ("f", 20, "a row f inherits"), ("f", 40, "a row f wrote before")]

KEYED = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int, note text);\n"
         "INSERT INTO {t} SELECT k, 5, 'n' FROM generate_series(1, 60) k;\n"
         "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t});\n"
         "INSERT INTO {t}_kids VALUES (1, 59);\n")
KEYED_FIRST = "UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};"
KEYED_READ = "SELECT id, qty, note FROM {t} WHERE id = {k};"
KEYED_LATE = [
    "UPDATE {t} SET id = id, qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note;",
    "UPDATE {t} SET id = id, note = note || 'B' WHERE id = {k} AND qty = 5 RETURNING id;",
    "UPDATE {t} SET (id, note) = (id, note || 'B') WHERE id = {k} RETURNING note;",
    "UPDATE {t} SET id = {k}, qty = qty * 3 WHERE id = {k} AND note = 'nA' RETURNING qty;",
]

VIRTUAL = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL);\n"
           "INSERT INTO {t} SELECT k, k + 2, 'n' FROM generate_series(1, 60) k;\n")
VIRTUAL_READS = [
    "SELECT id, qty, twice FROM {t} WHERE id = 3 FOR UPDATE;",
    "SELECT twice FROM {t} WHERE id IN (4, 5) ORDER BY id FOR SHARE;",
    "SELECT id, twice + 1 FROM {t} WHERE twice = 16 FOR NO KEY UPDATE;",
    "SELECT t.twice, t.note FROM {t} t WHERE t.id = 7 FOR KEY SHARE OF t;",
    "SELECT id, qty, twice FROM {t} WHERE id = 8 FOR UPDATE SKIP LOCKED;",
    "SELECT id, qty, twice FROM {t} WHERE id = 9 FOR UPDATE NOWAIT;",
    "SELECT id, qty, twice FROM {t} WHERE id = 45 FOR UPDATE;",
    "SELECT id, qty, twice FROM {t} WHERE id = 10;",
]
VIRTUAL_FIRST = "UPDATE {t} SET qty = qty + 5 WHERE id = {k};"
VIRTUAL_LATE = "SELECT id, qty, twice FROM {t} WHERE id = {k} FOR UPDATE;"
VIRTUAL_READ = "SELECT id, qty, twice FROM {t} WHERE id = {k};"

BACK = [
    ("a primary key constraint with a name of its own",
     "CREATE TABLE {t} (id int CONSTRAINT {t}_k PRIMARY KEY, note text);\nINSERT INTO {t} VALUES (1, 'a');\n", "",
     ["SELECT conname, contype::text, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = '{t}'::regclass ORDER BY 1;",
      "SELECT indexrelid::regclass::text FROM pg_index WHERE indrelid = '{t}'::regclass ORDER BY 1;"]),
    ("a column default set after enable()",
     "CREATE TABLE {t} (id int PRIMARY KEY, note text DEFAULT 'x');\nINSERT INTO {t} VALUES (1);\n",
     "ALTER TABLE {t} ALTER COLUMN note SET DEFAULT 'y';\n",
     ["INSERT INTO {t} VALUES (2) RETURNING id, note;", "SELECT id, note FROM {t} ORDER BY id;"]),
    ("a table that has column grants and no table grant",
     "CREATE ROLE {t}_reader;\nCREATE TABLE {t} (id int PRIMARY KEY, note text);\nINSERT INTO {t} VALUES (1, 'a');\n"
     "GRANT SELECT (id) ON {t} TO {t}_reader;\n", "",
     ["SELECT relacl IS NULL FROM pg_class WHERE oid = '{t}'::regclass;",
      "SELECT attname, attacl::text FROM pg_attribute WHERE attrelid = '{t}'::regclass AND attacl IS NOT NULL ORDER BY attnum;",
      "SET ROLE {t}_reader; SELECT id FROM {t};", "SET ROLE {t}_reader; SELECT note FROM {t};"]),
    ("a partial unique index whose predicate holds a quote and parentheses",
     "CREATE TABLE {t} (id int PRIMARY KEY, u int, note text);\nINSERT INTO {t} VALUES (1, 1, 'a');\n"
     "CREATE UNIQUE INDEX {t}_u ON {t} (u) WHERE note <> 'x) WHERE ((NOT rb_dead) AND (y';\n", "",
     ["SELECT pg_get_indexdef(indexrelid) FROM pg_index WHERE indrelid = '{t}'::regclass ORDER BY 1;",
      "INSERT INTO {t} VALUES (2, 1, 'b');", "SELECT id, u, note FROM {t} ORDER BY id;"]),
]

LONG = "a" * 50
CHILD = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
         "INSERT INTO {t} VALUES (1, 'a'), (2, 'b');\n"
         "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int CONSTRAINT {t}_kids_fk REFERENCES {t}, qid int);\n"
         "INSERT INTO {t}_kids VALUES (1, 1, 1);\n")
CHILD_STATEMENTS = [
    "ALTER TABLE {t}_kids RENAME CONSTRAINT {t}_kids_fk TO {t}_kids_fk2;",
    "INSERT INTO {t}_kids VALUES (2, 9, 1);",
    "DELETE FROM {t} WHERE id = 1;",
    f"ALTER TABLE {{t}}_kids ADD CONSTRAINT {LONG}1 FOREIGN KEY (qid) REFERENCES {{t}};",
    f"ALTER TABLE {{t}}_kids ADD CONSTRAINT {LONG}2 FOREIGN KEY (qid) REFERENCES {{t}};",
    "INSERT INTO {t}_kids VALUES (3, 1, 9);",
    f"ALTER TABLE {{t}}_kids DROP CONSTRAINT {LONG}2;",
    "INSERT INTO {t}_kids VALUES (4, 2, 9);",
    f"ALTER TABLE {{t}}_kids DROP CONSTRAINT {LONG}1;",
    "INSERT INTO {t}_kids VALUES (5, 2, 9);",
    "ALTER TABLE {t}_kids DROP CONSTRAINT {t}_kids_fk2;",
    "INSERT INTO {t}_kids VALUES (6, 9, 9);",
    "SELECT id, pid, qid FROM {t}_kids ORDER BY id;",
    "SELECT id, note FROM {t} ORDER BY id;",
]

VARIABLES = ("CREATE TABLE {t} (id int PRIMARY KEY, code text, amount int);\n"
             "INSERT INTO {t} SELECT k, 'c' || k, k * 10 FROM generate_series(1, 9) k;\n"
             "CREATE TABLE {t}_source (k int PRIMARY KEY, x int);\n"
             "INSERT INTO {t}_source VALUES (4, 400), (5, 500), (6, 600);\n"
             "CREATE FUNCTION {t}_moved() RETURNS trigger LANGUAGE plpgsql AS $$\n"
             "DECLARE v int;\n"
             "BEGIN\n"
             "  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL THEN\n"
             "    UPDATE {t} t SET amount = s.x FROM {t}_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;\n"
             "    UPDATE {t} SET code = code || v WHERE id = 5;\n"
             "  END IF;\n"
             "  RETURN NULL;\n"
             "END $$;\n"
             "CREATE TRIGGER {t}_moved AFTER UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_moved();\n"
             "CREATE FUNCTION {t}_set(p_k int, p_x int) RETURNS int LANGUAGE plpgsql AS $$\n"
             "DECLARE old record; v int;\n"
             "BEGIN\n"
             "  SELECT * INTO old FROM {t} WHERE id = p_k;\n"
             "  UPDATE {t} t SET amount = s.x + p_x FROM {t}_source s WHERE s.k = t.id AND t.id = p_k RETURNING t.amount INTO v;\n"
             "  RETURN v + old.amount;\n"
             "END $$;\n")
VARIABLE_STATEMENTS = [
    "UPDATE {t} SET amount = amount + 1 WHERE id = 1 RETURNING id, amount;",
    "SELECT id, code, amount FROM {t} ORDER BY id;",
    "SELECT {t}_set(6, 1);",
    "DO $$ DECLARE old record; v int; BEGIN SELECT * INTO old FROM {t} WHERE id = 7; "
    "UPDATE {t} SET amount = amount + old.id WHERE id = 7 RETURNING amount INTO v; RAISE NOTICE '%', v; END $$;",
    "SELECT id, code, amount FROM {t} ORDER BY id;",
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w22.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_key_set_waits(cluster: "rb.Cluster") -> None:
    cluster.ok(KEYED.format(t="shop") + KEYED.format(t="twin"))
    w21.enable(cluster, ["shop", "shop_kids"])
    cluster.ok("UPDATE shop SET qty = qty WHERE id > 40;", "f")
    differences: list[str] = []
    pairs = 0
    for branch, base, kind in GROUPS:
        for number, late in enumerate(KEYED_LATE, start=1):
            pairs += 1
            pair(cluster, differences, branch, kind, str(base + number), KEYED_FIRST, late, KEYED_READ)
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {pairs} pairs of sessions on one row (shop and shop_kids, "
              "which references shop.id, are enabled; the second session's UPDATE names id in its SET list without changing it, starts "
              "while the first is uncommitted, and must act on what the first committed): " + "; ".join(differences))


def check_virtual_locked(cluster: "rb.Cluster") -> None:
    differences = side_by_side(cluster, VIRTUAL, [""], VIRTUAL_READS, "UPDATE shop SET note = note WHERE id > 40;")
    pairs = 0
    for branch, base, kind in GROUPS:
        pairs += 1
        pair(cluster, differences, branch, kind, str(base + 11), VIRTUAL_FIRST, VIRTUAL_LATE, VIRTUAL_READ)
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {2 * len(VIRTUAL_READS)} reads, most with a locking clause, "
              f"and {pairs} locking reads that waited for another session's update (shop is the enabled table; twice is a virtual generated "
              "column, qty * 2): " + "; ".join(differences))


def check_disable_gives_back(cluster: "rb.Cluster") -> None:
    if not PLAIN:
        cluster.ok("CREATE EXTENSION pg_rowbranch;")
    differences: list[str] = []
    for number, (kind, setup, later, reads) in enumerate(BACK):
        shop, twin = f"shop{number}", f"twin{number}"
        cluster.ok(setup.format(t=shop) + setup.format(t=twin))
        if not PLAIN:
            cluster.ok(f"SELECT rowbranch.enable('{shop}');")
        cluster.ok(later.format(t=shop) + later.format(t=twin))
        if not PLAIN:
            disabled = cluster.run(f"SELECT rowbranch.disable('{shop}');")
            if disabled.error:
                differences.append(f"{kind}: rowbranch.disable('{shop}') raises {disabled.error} (made by `{setup.format(t=shop).strip()}`)")
                continue
        for read in reads:
            expected = cluster.run(read.format(t=twin))
            actual = cluster.run(read.format(t=shop))
            wanted = [[cell.replace(twin, shop) for cell in row] for row in expected.rows]
            if (expected.error, wanted) != (actual.error, actual.rows):
                differences.append(f"{kind}: `{read.format(t=shop)}` after enable() and disable(): a table that was never enabled gives "
                                   f"{expected.error or wanted!r}, this one {actual.error or actual.rows!r}")
    rb.expect(not differences, f"{len(differences)} differences between a table that went through rowbranch.enable() and rowbranch.disable() "
              f"and a twin that was never enabled, in {len(BACK)} tables: " + "; ".join(differences))


def check_plain_child_names(cluster: "rb.Cluster") -> None:
    cluster.ok(CHILD.format(t="shop") + CHILD.format(t="twin"))
    w21.enable(cluster, ["shop"])
    differences: list[str] = []
    for statement in CHILD_STATEMENTS:
        compare(cluster, differences, statement, "twin", "shop", None)
    rb.expect(not differences, f"{len(differences)} differences from plain tables in {len(CHILD_STATEMENTS)} statements on a plain table and "
              "the table it references (shop is the enabled table, shop_kids stays plain and has the foreign key shop_kids_fk to it; the two "
              "long constraint names share their first 50 characters): " + "; ".join(differences))


def check_function_variables(cluster: "rb.Cluster") -> None:
    differences = side_by_side(cluster, VARIABLES, [""], VARIABLE_STATEMENTS, "")
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {2 * len(VARIABLE_STATEMENTS)} statements that run PL/pgSQL "
              "code with a record of its own beside a write (shop is the enabled table; shop_moved is its AFTER UPDATE row trigger, whose "
              "function reads OLD.id, OLD.code and OLD.amount and runs UPDATE ... FROM ... RETURNING ... INTO; shop_set and the DO block "
              "have a record variable named old): " + "; ".join(differences))


def side_by_side(cluster: "rb.Cluster", setup: str, suffixes: list[str], statements: list[str], on_f_first: str) -> list[str]:
    cluster.ok(setup.format(t="shop") + setup.format(t="twin") + setup.format(t="fork") + (setup.format(t="spare") if PLAIN else ""))
    w21.enable(cluster, [f"shop{suffix}" for suffix in suffixes])
    if on_f_first and not PLAIN:
        cluster.ok(on_f_first, "f")
    differences: list[str] = []
    for branch, plain in ((None, "twin"), ("f", "fork")):
        for statement in statements:
            compare(cluster, differences, statement, plain, "spare" if PLAIN and branch else "shop", branch)
    return differences


def compare(cluster: "rb.Cluster", differences: list[str], statement: str, plain: str, table: str, branch: str | None) -> None:
    expected = cluster.run(statement.format(t=plain))
    actual = cluster.run(statement.format(t=table), branch)
    wanted = [[cell.replace(plain, "shop") for cell in row] for row in expected.rows]
    got = [[cell.replace(table, "shop") for cell in row] for row in actual.rows]
    if (expected.error, wanted) != (actual.error, got):
        differences.append(f"`{statement.format(t='shop')}` on {branch or 'main'}: a plain table gives {expected.error or wanted!r}, "
                           f"the enabled table {actual.error or got!r}")


def pair(cluster: "rb.Cluster", differences: list[str], branch: str, kind: str, key: str, first: str, late: str, read: str) -> None:
    before = len(differences)
    first, late, read = (text.replace("{k}", key) for text in (first, late, read))
    try:
        nxt.compare_race(cluster, differences, branch, "shop", "twin", first, late, read)
    except rb.JudgeFailure as failure:
        differences.append(f"first `{first.replace('{t}', 'shop')}`, then `{late.replace('{t}', 'shop')}` on {branch}: {str(failure)[:300]}")
    if len(differences) > before:
        differences[-1] = f"{kind}: {differences[-1]}"


CHECKS = {
    "key_set_waits": check_key_set_waits,
    "virtual_locked": check_virtual_locked,
    "disable_gives_back": check_disable_gives_back,
    "plain_child_names": check_plain_child_names,
    "function_variables": check_function_variables,
}


if __name__ == "__main__":
    sys.exit(main())
