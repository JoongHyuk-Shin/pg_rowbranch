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


reads = load("rb_reads")
win5 = load("rb_win5")

DEEP_LIMITS = {reads.FULL: 45.0, reads.KEYED: 25.0, reads.INDEXED: 50.0, reads.RANGE: 100.0}
G_WRITES = "UPDATE {t} SET val = val || '-g' WHERE id % 10 = 4;\nDELETE FROM {t} WHERE id % 1000 = 150;\n"
FEW_LIMITS = {win5.TWO_ROWS: {"main": 15.0, "f": 25.0}, win5.TEN_ROWS: {"main": 15.0, "f": 25.0}}
BULK_LIMITS = {win5.BY_SELECT: {"main": 40.0, "f": 40.0}}
MOVED = 5000


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_cost5.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    library, check = CHECKS[name]
    cluster = library.Cluster(with_extension=True)
    try:
        cluster.open()
        check(cluster)
    except (reads.rb.JudgeFailure, win5.rb.JudgeFailure) as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_read_deep(cluster: "reads.rb.Cluster") -> None:
    reads.setup_reads(cluster)
    cluster.ok(reads.plain_copy("plain_g", "plain_f") + G_WRITES.format(t="plain_g") + "VACUUM ANALYZE plain_g;")
    for branch, mirror in ((None, "plain_main"), ("f", "plain_f"), ("g", "plain_g"), ("h", "plain_h")):
        reads.same_answers(cluster, branch, mirror)
    slow = []
    for branch, mirror in (("g", "plain_g"), ("h", "plain_h")):
        try:
            reads.within(cluster, branch, mirror, DEEP_LIMITS)
        except reads.rb.JudgeFailure as failure:
            slow.append(str(failure))
    reads.rb.expect(not slow, "; ".join(slow))


def check_insert_unique(cluster: "win5.rb.Cluster") -> None:
    insert_unique(cluster, False)


def check_insert_unique_late(cluster: "win5.rb.Cluster") -> None:
    insert_unique(cluster, True)


def insert_unique(cluster: "win5.rb.Cluster", late: bool) -> None:
    rb = win5.rb
    shapes = {
        win5.TWO_ROWS: lambda table, first, folder: "".join(
            f"INSERT INTO {table} VALUES ({first + 2 * k}, 'two{first + 2 * k}', {k}), ({first + 2 * k + 1}, 'two{first + 2 * k + 1}', {k});\n"
            for k in range(150)),
        win5.TEN_ROWS: lambda table, first, folder: "".join(
            f"INSERT INTO {table} VALUES " + ", ".join(f"({first + 1000 + 10 * k + j}, 'ten{first + 1000 + 10 * k + j}', {k})" for j in range(10)) + ";\n"
            for k in range(60)),
    }
    bulk = {win5.BY_SELECT: lambda table, first, folder:
            f"INSERT INTO {table} SELECT g, 'bulk' || g, g FROM generate_series({first + 5000}, {first + 5000 + win5.BULK - 1}) g;\n"}
    prepare_unique(cluster, late)
    fresh = "right after VACUUM ANALYZE"
    aged = f"after main gave {MOVED} rows a new value in the unique column and f changed {MOVED} other rows"
    states = {fresh: win5.timed_rounds(cluster, shapes, range(0, 3), fresh)}
    cluster.ok(f"UPDATE items_p SET val = 'moved' || id WHERE id <= {MOVED};")
    cluster.ok(f"UPDATE items SET val = 'moved' || id WHERE id <= {MOVED};")
    cluster.ok(f"UPDATE items SET n = n + 1 WHERE id BETWEEN {MOVED + 1} AND {2 * MOVED};", "f")
    states[aged] = win5.timed_rounds(cluster, shapes, range(3, 6), aged)
    bulk_states = {aged: win5.timed_rounds(cluster, bulk, range(6, 9), aged)}
    written = 6 * 900 + 3 * win5.BULK
    win5.expect_rows(cluster, win5.ROWS + written, "(val LIKE 'two%' OR val LIKE 'ten%' OR val LIKE 'bulk%') AND id % 10000000 >= 5000000", written)
    still_unique(cluster)
    slow = []
    for found, limits, how in ((states, FEW_LIMITS, "sent one by one in one session"), (bulk_states, BULK_LIMITS, "one statement")):
        try:
            win5.expect_within(found, limits, f"{how}, into a table of {win5.ROWS} rows at the start whose second column "
                               + ("got a unique index after enable() and create_branch()" if late else "is UNIQUE"))
        except rb.JudgeFailure as failure:
            slow.append(str(failure))
    rb.expect(not slow, "; ".join(slow))


def prepare_unique(cluster: "win5.rb.Cluster", late: bool) -> None:
    column = "val text NOT NULL" if late else "val text NOT NULL UNIQUE"
    cluster.ok("ALTER SYSTEM SET autovacuum = off;\nSELECT pg_reload_conf();\nCREATE EXTENSION pg_rowbranch;\n"
               + "".join(f"CREATE TABLE {name} (id int PRIMARY KEY, {column}, n int);\n"
                         f"INSERT INTO {name} SELECT k, 'v' || k, k FROM generate_series(1, {win5.ROWS}) k;\n" for name in ("items", "items_p"))
               + "SELECT rowbranch.enable('items');\nSELECT rowbranch.create_branch('f');\n"
               + ("CREATE UNIQUE INDEX items_val_late ON items (val);\nCREATE UNIQUE INDEX items_p_val_late ON items_p (val);\n" if late else "")
               + "VACUUM ANALYZE;")
    win5.rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["1"]], "tables enabled before the timed statements")
    win5.rb.expect_equal(cluster.ok("SELECT count(*) FROM pg_indexes WHERE tablename = 'items_p' AND indexdef LIKE 'CREATE UNIQUE%';"), [["2"]],
                         "unique indexes of the plain table before the timed statements")


def still_unique(cluster: "win5.rb.Cluster") -> None:
    refused = (
        ("f", "INSERT INTO items VALUES (800000001, 'v42', 0);", "the value of a row that main changed after f was made, which f still sees"),
        ("f", "INSERT INTO items VALUES (800000002, 'v12000', 0);", "the value of a row nobody changed since f was made"),
        ("f", "INSERT INTO items VALUES (800000003, 'v7000', 0);", "the value of a row f changed in another column"),
        ("f", "INSERT INTO items VALUES (800000004, 'ten15001000', 0);", "the value of a row f inserted"),
        ("f", "INSERT INTO items VALUES (800000005, 'free5', 0), (800000006, 'v43', 0), (800000007, 'free7', 0);",
         "three rows, the second with a value f still sees"),
        (None, "INSERT INTO items VALUES (800000011, 'moved42', 0);", "the value main gave a row after f was made"),
        (None, "INSERT INTO items VALUES (800000012, 'v12000', 0);", "the value of a row nobody changed"),
        (None, "INSERT INTO items VALUES (800000013, 'bulk70005000', 0);", "the value of a row main inserted in the timed statements"),
    )
    accepted = (
        ("f", "INSERT INTO items VALUES (800000021, 'moved42', 0);", "the value main gave a row after f was made, which f does not see"),
        ("f", "INSERT INTO items VALUES (800000022, 'ten10001000', 0);", "the value of a row main inserted after f was made"),
        (None, "INSERT INTO items VALUES (800000023, 'v42', 0);", "the value a row had before main changed it"),
        (None, "INSERT INTO items VALUES (800000024, 'ten15001000', 0);", "the value of a row only f has"),
    )
    wrong = []
    for branch, statement, what in refused:
        outcome = cluster.run(statement, branch)
        if outcome.error != "23505":
            wrong.append(f"`{statement}` on {branch or 'main'} ({what}) gave {outcome.error or 'no error'}, expected 23505")
    for branch, statement, what in accepted:
        outcome = cluster.run(statement, branch)
        if outcome.error is not None:
            wrong.append(f"`{statement}` on {branch or 'main'} ({what}) gave {outcome.error}, expected no error")
    counts = (cluster.ok("SELECT count(*) FROM items WHERE id >= 800000000;", "f"), cluster.ok("SELECT count(*) FROM items WHERE id >= 800000000;"))
    if counts != ([["2"]], [["2"]]):
        wrong.append(f"rows left by the 12 single statements on f and on main: {counts}, expected 2 and 2")
    win5.rb.expect(not wrong, f"{len(wrong)} wrong answers of the UNIQUE column after the timed statements: " + "; ".join(wrong))


CHECKS = {
    "read_deep": (reads.rb, check_read_deep),
    "insert_unique": (win5.rb, check_insert_unique),
    "insert_unique_late": (win5.rb, check_insert_unique_late),
}

if __name__ == "__main__":
    sys.exit(main())
