import statistics
import sys
from pathlib import Path
from typing import Callable

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb


NOW = "SELECT extract(epoch FROM clock_timestamp());\n"


ROWS = 20000
BULK = 20000
TARGETS = (("plain", "items_p", None, 0), ("main", "items", None, 0), ("f", "items", "f", 5000000))
TWO_ROWS = "150 INSERT statements of 2 new rows each"
TEN_ROWS = "60 INSERT statements of 10 new rows each"
BY_SELECT = f"one INSERT ... SELECT of {BULK} new rows"
BY_COPY = f"one COPY ... FROM a file of {BULK} new rows"
FEW_LIMITS = {TWO_ROWS: {"main": 15.0, "f": 25.0}, TEN_ROWS: {"main": 15.0, "f": 25.0}}
BULK_LIMITS = {BY_SELECT: {"main": 25.0, "f": 25.0}, BY_COPY: {"main": 25.0, "f": 25.0}}
Shape = Callable[[str, int, Path], str]
Medians = dict[str, dict[str, float]]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_inserts.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    cluster = rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[name](cluster)
    except rb.CheckFailure as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_insert_few_rows(cluster: "rb.Cluster") -> None:
    shapes: dict[str, Shape] = {
        TWO_ROWS: lambda table, first, folder: "".join(
            f"INSERT INTO {table} VALUES ({first + 2 * k}, 'two', {k}), ({first + 2 * k + 1}, 'two', {k});\n" for k in range(150)),
        TEN_ROWS: lambda table, first, folder: "".join(
            f"INSERT INTO {table} VALUES " + ", ".join(f"({first + 1000 + 10 * k + j}, 'ten', {k})" for j in range(10)) + ";\n" for k in range(60)),
    }
    prepare(cluster)
    fresh = "right after VACUUM ANALYZE"
    grown = f"after {BULK} more rows were inserted there in one statement"
    states = {fresh: timed_rounds(cluster, shapes, range(0, 3), fresh)}
    for _, table, branch, offset in TARGETS:
        cluster.ok(f"INSERT INTO {table} SELECT g, 'grown', g FROM generate_series({900000000 + offset}, {900000000 + offset + BULK - 1}) g;", branch)
    states[grown] = timed_rounds(cluster, shapes, range(3, 6), grown)
    expect_rows(cluster, ROWS + BULK + 6 * 900, "val IN ('two', 'ten', 'grown') AND id % 10000000 >= 5000000", BULK + 6 * 900)
    expect_within(states, FEW_LIMITS, f"sent one by one in one session to a table of {ROWS} rows at the start")


def check_insert_bulk(cluster: "rb.Cluster") -> None:
    shapes: dict[str, Shape] = {
        BY_SELECT: lambda table, first, folder: f"INSERT INTO {table} SELECT g, 'bulk', g FROM generate_series({first}, {first + BULK - 1}) g;\n",
        BY_COPY: lambda table, first, folder: f"COPY {table} FROM '{folder / f'rows-{first + BULK}.tsv'}';\n",
    }
    prepare(cluster)
    for number in range(6):
        for _, _, _, offset in TARGETS:
            first = 10000000 * (number + 1) + offset + BULK
            cluster.ok(f"COPY (SELECT g, 'copied', g FROM generate_series({first}, {first + BULK - 1}) g) TO '{cluster.root / f'rows-{first}.tsv'}';")
    fresh = "right after VACUUM ANALYZE"
    aged = "after one UPDATE of 10,000 of its first rows and one DELETE of 5,000 others"
    states = {fresh: timed_rounds(cluster, shapes, range(0, 3), fresh)}
    for _, table, branch, _ in TARGETS:
        cluster.ok(f"UPDATE {table} SET n = n + 1 WHERE id <= 10000;\nDELETE FROM {table} WHERE id > 15000 AND id <= {ROWS};", branch)
    states[aged] = timed_rounds(cluster, shapes, range(3, 6), aged)
    expect_rows(cluster, ROWS - 5000 + 12 * BULK, "val IN ('bulk', 'copied') AND id % 10000000 >= 5000000", 12 * BULK)
    for name, table, branch, _ in TARGETS:
        rb.expect_equal(cluster.ok(f"SELECT count(*) FILTER (WHERE id <= 10000 AND n = id + 1), count(*) FILTER (WHERE id BETWEEN 10001 AND {ROWS}) FROM {table};",
                                   branch), [["10000", "5000"]], f"updated rows and rows left of the starting ones in {table} on {name}")
    expect_within(states, BULK_LIMITS, f"into a table of {ROWS} rows at the start")


def enable_all(cluster: "rb.Cluster", tables: tuple[str, ...]) -> None:
    cluster.ok("".join(f"SELECT rowbranch.enable('{table}');\n" for table in tables) + "SELECT rowbranch.create_branch('f');")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [[str(len(tables))]], "tables enabled before the statements run")


def prepare(cluster: "rb.Cluster") -> None:
    cluster.ok("ALTER SYSTEM SET autovacuum = off;\nSELECT pg_reload_conf();\nCREATE EXTENSION pg_rowbranch;\n"
               + "".join(f"CREATE TABLE {name} (id int PRIMARY KEY, val text NOT NULL, n int);\n"
                         f"INSERT INTO {name} SELECT k, 'v' || k, k FROM generate_series(1, {ROWS}) k;\n" for name in ("items", "items_p"))
               + "SELECT rowbranch.enable('items');\nSELECT rowbranch.create_branch('f');\nVACUUM ANALYZE;")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["1"]], "tables enabled before the timed statements")


def timed_rounds(cluster: "rb.Cluster", shapes: dict[str, Shape], rounds: range, state: str) -> Medians:
    spent: dict[str, dict[str, list[float]]] = {shape: {name: [] for name, _, _, _ in TARGETS} for shape in shapes}
    for number in rounds:
        for name, table, branch, offset in TARGETS:
            for shape, statements in shapes.items():
                marks = cluster.ok(NOW + statements(table, 10000000 * (number + 1) + offset, cluster.root) + NOW, branch)
                rb.expect_equal(len(marks), 2, f"rows printed by the timed script of {shape} on {name}")
                spent[shape][name].append((float(marks[1][0]) - float(marks[0][0])) * 1000)
    medians = {shape: {name: statistics.median(times) for name, times in by_target.items()} for shape, by_target in spent.items()}
    for shape, by_target in medians.items():
        for name in ("main", "f"):
            print(f"{state}, on {name}: {shape}: {by_target[name]:.1f} ms against {by_target['plain']:.1f} ms on a plain table "
                  f"({by_target[name] / by_target['plain']:.1f} times); rounds in ms: {[round(time) for time in spent[shape][name]]}, "
                  f"plain {[round(time) for time in spent[shape]['plain']]}")
    return medians


def expect_rows(cluster: "rb.Cluster", total: int, written_on_f: str, written: int) -> None:
    for name, table, branch, offset in TARGETS:
        rb.expect_equal(cluster.ok(f"SELECT count(*), count(*) FILTER (WHERE {written_on_f}) FROM {table};", branch),
                        [[str(total), str(written if offset else 0)]], f"rows of {table} on {name} and those written on f")


def expect_within(states: dict[str, Medians], limits: dict[str, dict[str, float]], how: str) -> None:
    slow = [f"{shape}, {how}, timed {state}: {by_target[where]:.1f} ms on {where} against {by_target['plain']:.1f} ms on a plain table "
            f"({by_target[where] / by_target['plain']:.1f} times; target: at most {limit:g} times)"
            for state, medians in states.items() for shape, by_target in medians.items() for where, limit in limits[shape].items()
            if by_target[where] > limit * by_target["plain"]]
    rb.expect_time(not slow, f"{len(slow)} of {sum(len(by_where) for by_where in limits.values()) * len(states)} timings over their target: " + "; ".join(slow))


CHECKS = {
    "insert_few_rows": check_insert_few_rows,
    "insert_bulk": check_insert_bulk,
}

if __name__ == "__main__":
    sys.exit(main())
