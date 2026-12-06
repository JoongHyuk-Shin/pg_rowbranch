import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_apps as apps
import rb_flat_twin as flat_twin


SHIFT_ROWS = 10000
SHIFT_LIMIT = 12.0
SHIFT_DEFERRABLE = " DEFERRABLE"
SHIFT_BRANCH = None
SHIFTS =[("every value moved to a free one", "UPDATE {table} SET pos = pos + 1;"),
          ("every value moved to the next row's old one", "UPDATE {table} SET pos = pos + 2;")]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_deferrable_update.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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
    flat_twin.enable(cluster, ["seats"], ["f"])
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
    "deferrable_update_cost": check_deferrable_update_cost,
}

if __name__ == "__main__":
    sys.exit(main())
