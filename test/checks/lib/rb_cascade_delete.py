import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_apps as apps
import rb_flat_twin as flat_twin


CASCADE_ROWS = 2000
CASCADE_LIMIT = 20.0
CASCADE_BRANCH = None


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_cascade_delete.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def timed(cluster: "rb.Cluster", sql: str, branch: str | None) -> float:
    started = time.monotonic()
    cluster.ok(sql, branch)
    return time.monotonic() - started


def check_cascade_delete_cost(cluster: "rb.Cluster") -> None:
    rows = CASCADE_ROWS
    cluster.ok("ALTER SYSTEM SET autovacuum = off;\nSELECT pg_reload_conf();\n")
    for table in ("orders", "plain_orders"):
        cluster.ok(f"CREATE TABLE {table} (id int PRIMARY KEY, note text);\n"
                   f"INSERT INTO {table} SELECT k, 'o' FROM generate_series(1, {rows * 6}) k;\n"
                   f"CREATE TABLE {table}_lines (id int PRIMARY KEY, order_id int NOT NULL REFERENCES {table} ON DELETE CASCADE, qty int);\n"
                   f"INSERT INTO {table}_lines SELECT k, (k + 1) / 2, k FROM generate_series(1, {rows * 12}) k;\n"
                   f"CREATE INDEX {table}_lines_order ON {table}_lines (order_id);\n")
    flat_twin.enable(cluster, ["orders", "orders_lines"], ["f"])
    where = CASCADE_BRANCH or "main"
    problems: list[str] = []
    figures: list[str] = []
    first = 1
    for state in ("without statistics", "after ANALYZE"):
        if state == "after ANALYZE":
            cluster.ok("ANALYZE orders;\nANALYZE orders_lines;\nANALYZE plain_orders;\nANALYZE plain_orders_lines;\n")
        for _ in range(2):
            delete = f"DELETE FROM {{table}} WHERE id BETWEEN {first} AND {first + rows - 1};"
            first += rows
            plain = timed(cluster, delete.format(table="plain_orders"), None)
            enabled = timed(cluster, delete.format(table="orders"), CASCADE_BRANCH)
            ratio = enabled / plain
            figures.append(f"{state}: {enabled * 1000:.0f} ms against {plain * 1000:.0f} ms, {ratio:.1f} times")
            if ratio > CASCADE_LIMIT:
                rb.time_problem(problems, f"{state}, `{delete.format(table='orders')}` on {where} ({rows} rows, each referenced by two rows under ON DELETE "
                                f"CASCADE) took {enabled * 1000:.0f} ms, {ratio:.1f} times the {plain * 1000:.0f} ms of the same DELETE of a plain "
                                f"table (limit {CASCADE_LIMIT:.0f} times)")
        for guard in ("SELECT count(*), min(id), sum(qty) FROM {table}_lines;",
                      "SELECT count(*), min(id) FROM {table};",
                      f"INSERT INTO {{table}}_lines VALUES (-1, {first - 1}, 0);",
                      f"DELETE FROM {{table}} WHERE id = {first} RETURNING id;",
                      f"SELECT count(*) FROM {{table}}_lines WHERE order_id = {first};"):
            expected = cluster.run(guard.format(table="plain_orders"))
            actual = cluster.run(guard.format(table="orders"), CASCADE_BRANCH)
            if (expected.error, expected.rows) != (actual.error, actual.rows):
                problems.append(f"{state}, `{guard.format(table='orders')}` on {where}: a plain table gives {expected.error or expected.rows!r}, "
                                f"the enabled table {apps.outcome(actual)}")
        first += 1
    print("cascade_delete_cost: " + "; ".join(figures))
    rb.expect(not problems, f"{len(problems)} problems with DELETE of {rows} referenced rows under ON DELETE CASCADE, on {where}: "
              + "; ".join(problems))


CHECKS = {
    "cascade_delete_cost": check_cascade_delete_cost,
}

if __name__ == "__main__":
    sys.exit(main())
