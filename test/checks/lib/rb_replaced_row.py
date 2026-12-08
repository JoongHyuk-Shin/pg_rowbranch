import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_enable_f as enable_f
import rb_flat_twin as flat_twin
import rb_pairs as pairs


PLAIN = pairs.PLAIN
FAILURES = rb.CheckFailure

REPLACED = ("CREATE TABLE {t} (id int PRIMARY KEY, val text);\n"
            "INSERT INTO {t} SELECT k, 'v' FROM generate_series(1, 65) k;\n")
REPLACED_ON_F = "UPDATE shop SET val = val WHERE id >= 43;"
REPLACED_FIRST = "DELETE FROM {t} WHERE id = {k}; INSERT INTO {t} VALUES ({k}, 'n');"
REPLACED_LATE = {
    "an UPDATE of the range": "UPDATE {t} SET val = val || 'B' WHERE id BETWEEN {k} - 2 AND {k} + 2;",
    "a DELETE of the range": "DELETE FROM {t} WHERE id BETWEEN {k} - 2 AND {k} + 2;",
    "an UPDATE by key": "UPDATE {t} SET val = val || 'B' WHERE id = {k};",
    "a locking read of the range": "SELECT id, val FROM {t} WHERE id BETWEEN {k} - 2 AND {k} + 2 ORDER BY id FOR UPDATE;",
}
REPLACED_READ = "SELECT id, val FROM {t} WHERE id BETWEEN {k} - 2 AND {k} + 2 ORDER BY id;"
REPLACED_GROUPS = [("main", 5, "a row of main"), ("f", 25, "a row f inherits"), ("f", 45, "a row f wrote before")]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_replaced_row.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    flat_twin.PLAIN = PLAIN
    enable_f.PLAIN = PLAIN
    cluster = rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[name](cluster)
    except FAILURES as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_replaced_row_then_write(cluster: "rb.Cluster") -> None:
    cluster.ok(REPLACED.format(t="shop") + REPLACED.format(t="twin"))
    enable_f.enable(cluster, ["shop"])
    if not PLAIN:
        cluster.ok(REPLACED_ON_F, "f")
    differences: list[str] = []
    for branch, base, what in REPLACED_GROUPS:
        for number, (kind, late) in enumerate(REPLACED_LATE.items()):
            pairs.pair(cluster, differences, branch, f"{kind}, {what}", str(base + 5 * number), REPLACED_FIRST, late, REPLACED_READ)
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {len(REPLACED_GROUPS) * len(REPLACED_LATE)} pairs of "
              "sessions at READ COMMITTED: the first deletes a row and inserts a row of the same key in one transaction, the second starts "
              "a statement that reaches that key while the first is uncommitted, then the first commits (compared: whether the second "
              "waited, what it returned, its SQLSTATE and the rows of the range afterwards): " + "; ".join(differences))


CHECKS = {
    "replaced_row_then_write": check_replaced_row_then_write,
}


if __name__ == "__main__":
    sys.exit(main())
