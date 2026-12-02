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


w22b = load("rb_w22b")
w22 = w22b.w22
w21 = w22.w21
rb = w22.rb
sun2 = w22.sun2
nxt = w21.nxt

PLAIN = os.environ.get("RB_PLAIN") == "1"
GROUPS = [("main", 0, "a row of main"), ("f", 20, "a row f inherits"), ("f", 40, "a row f wrote before")]

BESIDE = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
          "INSERT INTO {t} SELECT k, 'n' || k FROM generate_series(1, 60) k;\n"
          "CREATE FUNCTION {t}_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NULL; END $$;\n"
          "CREATE TRIGGER {t}_r AFTER UPDATE ON {t} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION {t}_seen();\n")
BESIDE_FIRST = "INSERT INTO {t} AS u VALUES ({k}, 'A') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note;"
BESIDE_READ = "SELECT id, note FROM {t} WHERE id IN ({k}, {k} + 200) ORDER BY id;"
BESIDE_KEYS = [("main", 1, True, "an existing key on main"), ("main", 101, False, "a new key on main"), ("f", 11, True, "a key f inherits"),
               ("f", 21, True, "a key f wrote before"), ("f", 111, False, "a new key on f")]
BESIDE_UPSERTS = [
    "WITH empty AS (UPDATE {t} SET note = note WHERE id = -1 RETURNING id), "
    "up AS (INSERT INTO {t} AS u VALUES ({k}, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) "
    "SELECT up.id, up.note FROM up;",
    "WITH gone AS (DELETE FROM {t} WHERE id = -1 RETURNING id) "
    "INSERT INTO {t} AS u VALUES ({k}, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING u.id, u.note;",
    "WITH side AS (INSERT INTO {t} AS s VALUES ({k} + 200, 'side') ON CONFLICT (id) DO UPDATE SET note = s.note || 's' RETURNING id), "
    "up AS (INSERT INTO {t} AS u VALUES ({k}, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id, note) "
    "SELECT up.id, up.note FROM up;",
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w22d.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_upsert_beside_writes(cluster: "rb.Cluster") -> None:
    cluster.ok(BESIDE.format(t="shop") + BESIDE.format(t="twin"))
    w21.enable(cluster, ["shop"])
    cluster.ok("UPDATE shop SET note = note WHERE id BETWEEN 21 AND 29;", "f")
    differences: list[str] = []
    pairs = 0
    for shape, upsert in enumerate(BESIDE_UPSERTS):
        for branch, base, is_existing, kind in BESIDE_KEYS:
            where = f"on {branch} ({kind})"
            raises = raises_alone(cluster, differences, upsert, branch, base + shape + 3, where)
            pairs += 1
            behind_simple_upsert(cluster, differences, upsert, branch, base + shape, where)
            if not raises:
                pairs += 1
                twice(cluster, differences, upsert, branch, base + shape + 6, where)
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {len(BESIDE_UPSERTS) * len(BESIDE_KEYS)} statements "
              f"run alone and {pairs} pairs of sessions (shop is the enabled table; it has an AFTER UPDATE row trigger with REFERENCING whose "
              f"function reads neither transition table; in a pair the first session ran `{BESIDE_FIRST.replace('{t}', 'shop')}` or the same "
              "statement as the second, and committed while the second waited or after it ended): " + "; ".join(differences))


def raises_alone(cluster: "rb.Cluster", differences: list[str], upsert: str, branch: str, key: int, where: str) -> bool:
    statement, read = (text.replace("{k}", str(key)) for text in (upsert, BESIDE_READ))
    expected = cluster.run(statement.replace("{t}", "twin"), "main")
    actual = cluster.run(statement.replace("{t}", "shop"), branch)
    expected_rows = cluster.ok(read.replace("{t}", "twin"), "main")
    actual_rows = cluster.ok(read.replace("{t}", "shop"), branch)
    if (expected.error, sorted(expected.rows), expected_rows) != (actual.error, sorted(actual.rows), actual_rows):
        differences.append(f"`{statement.replace('{t}', 'shop')}` alone {where}: a plain table gives SQLSTATE {expected.error}, returns "
                           f"{sorted(expected.rows)!r} and leaves {expected_rows!r}, the enabled table gives SQLSTATE {actual.error}, returns "
                           f"{sorted(actual.rows)!r} and leaves {actual_rows!r}")
    return actual.error is not None


def behind_simple_upsert(cluster: "rb.Cluster", differences: list[str], upsert: str, branch: str, key: int, where: str) -> None:
    first, second, read = (text.replace("{k}", str(key)) for text in (BESIDE_FIRST, upsert, BESIDE_READ))
    try:
        expected = nxt.raced(cluster, "main", first.replace("{t}", "twin"), second.replace("{t}", "twin"), read.replace("{t}", "twin"))
        actual = nxt.raced(cluster, branch, first.replace("{t}", "shop"), second.replace("{t}", "shop"), read.replace("{t}", "shop"))
    except rb.JudgeFailure as failure:
        differences.append(f"`{second.replace('{t}', 'shop')}` behind a simple upsert of its key {where}: {str(failure)[:300]}")
        return
    if actual != expected:
        differences.append(f"`{second.replace('{t}', 'shop')}` behind a simple upsert of its key {where}: a plain table gives {expected!r}, "
                           f"the enabled table {actual!r}")


def twice(cluster: "rb.Cluster", differences: list[str], upsert: str, branch: str, key: int, where: str) -> None:
    statement, read = (text.replace("{k}", str(key)) for text in (upsert, BESIDE_READ))
    try:
        expected = nxt.raced(cluster, "main", statement.replace("{t}", "twin"), statement.replace("{t}", "twin"), read.replace("{t}", "twin"))
        actual = nxt.raced(cluster, branch, statement.replace("{t}", "shop"), statement.replace("{t}", "shop"), read.replace("{t}", "shop"))
    except rb.JudgeFailure as failure:
        differences.append(f"`{statement.replace('{t}', 'shop')}` in two sessions {where}: {str(failure)[:300]}")
        return
    if actual != expected:
        differences.append(f"`{statement.replace('{t}', 'shop')}` in two sessions {where}: a plain table gives {expected!r}, "
                           f"the enabled table {actual!r}")


def check_enabled_child_waits(cluster: "rb.Cluster") -> None:
    cluster.ok(w22b.KIDS.format(t="shop") + w22b.KIDS.format(t="twin"))
    w21.enable(cluster, ["shop", "shop_kids"])
    cluster.ok("UPDATE shop SET qty = qty WHERE id > 40;", "f")
    differences: list[str] = []
    pairs = 0
    for branch, base, kind in GROUPS:
        for number, (first, late) in enumerate(w22b.KIDS_PAIRS[:3], start=1):
            pairs += 1
            w22.pair(cluster, differences, branch, kind, str(base + 2 * number), first, late, w22b.KIDS_READ)
    rb.expect(not differences, f"{len(differences)} differences from plain tables in {pairs} pairs of sessions (shop and shop_kids are both "
              "enabled; shop_kids references shop.id and has one row for each row of shop; the first session's write of shop_kids is "
              "uncommitted when the second starts its DELETE or key UPDATE of the referenced row, both on the same branch): "
              + "; ".join(differences))


CHECKS = {
    "upsert_beside_writes": check_upsert_beside_writes,
    "enabled_child_waits": check_enabled_child_waits,
}


if __name__ == "__main__":
    sys.exit(main())
