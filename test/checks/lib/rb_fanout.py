import statistics
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_fanout.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_fanout(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [])
    cluster.ok("INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 10000) g; VACUUM ANALYZE;")
    timings: dict[int, list[float]] = {1: [], 16: []}
    for round_number in range(3):
        for children in (1, 16):
            timings[children].append(first_overwrite(cluster, children, f"r{round_number}c{children}"))
    few, many = statistics.median(timings[1]), statistics.median(timings[16])
    rb.expect_time(many <= 2 * few, f"the first overwrite of 10,000 rows on main took {many:.1f} ms with 16 child branches "
                               f"against {few:.1f} ms with 1 (target: at most 2 times)")


def first_overwrite(cluster: "rb.Cluster", children: int, tag: str) -> float:
    names = [f"{tag}n{index}" for index in range(children)]
    fingerprint = "SELECT count(*), md5(string_agg(id || ':' || val, ',' ORDER BY id)) FROM items;"
    before = cluster.ok(fingerprint)
    cluster.ok("".join(f"SELECT rowbranch.create_branch('{name}');\n" for name in names))
    elapsed = rb.timed(cluster, "UPDATE items SET val = val || 'x'")
    for name in (names[0], names[-1]):
        rb.expect_equal(cluster.ok(fingerprint, name), before, f"rows of {name} after main overwrote every row")
    rb.expect(cluster.ok(fingerprint) != before, "main still shows the old rows after its own update")
    cluster.ok("".join(f"SELECT rowbranch.drop_branch('{name}');\n" for name in names))
    return elapsed


def check_change_cost(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [])
    small = change_timings(cluster, 2000, 0)
    large = change_timings(cluster, 200000, 3)
    for step in ("diff", "conflicts", "merge"):
        rb.expect_time(large[step] <= max(3 * small[step], 5.0),
                  f"{step} of 20 changed rows took {large[step]:.1f} ms with 200,000 rows against {small[step]:.1f} ms "
                  f"with 2,000 rows (target: at most 3 times, or under 5 ms)")


def change_timings(cluster: "rb.Cluster", rows: int, first_round: int) -> dict[str, float]:
    cluster.ok(f"INSERT INTO items SELECT g, 'v' || g FROM generate_series("
               f"(SELECT coalesce(max(id), 0) + 1 FROM items WHERE id <= 200000), {rows}) g; VACUUM ANALYZE;")
    timings: dict[str, list[float]] = {"diff": [], "conflicts": [], "merge": []}
    for round_number in range(first_round, first_round + 3):
        for step, elapsed in change_round(cluster, round_number).items():
            timings[step].append(elapsed)
    return {step: statistics.median(values) for step, values in timings.items()}


def change_round(cluster: "rb.Cluster", round_number: int) -> dict[str, float]:
    name = f"b{round_number}"
    updated = f"id BETWEEN {10 * round_number + 1} AND {10 * round_number + 10}"
    deleted = f"id BETWEEN {1000 + 5 * round_number + 1} AND {1000 + 5 * round_number + 5}"
    parent_side = f"id BETWEEN {1500 + 10 * round_number + 1} AND {1500 + 10 * round_number + 10}"
    context = f"round {round_number}"
    cluster.ok(f"SELECT rowbranch.create_branch('{name}');")
    cluster.ok(f"UPDATE items SET val = 'branch{round_number}' WHERE {updated};\nDELETE FROM items WHERE {deleted};\n"
               f"INSERT INTO items SELECT g, 'new{round_number}' FROM generate_series({1000000 + 5 * round_number + 1}, "
               f"{1000000 + 5 * round_number + 5}) g;", name)
    cluster.ok(f"UPDATE items SET val = 'parent{round_number}' WHERE {parent_side};")
    rb.expect_equal(cluster.ok(f"SELECT op, count(*) FROM rowbranch.diff('{name}') GROUP BY op ORDER BY op;"),
                    [["delete", "5"], ["insert", "5"], ["update", "10"]], f"{context}: diff of {name}")
    rb.expect_equal(cluster.ok(f"SELECT count(*) FROM rowbranch.conflicts('{name}');"), [["0"]], f"{context}: conflicts of {name}")
    elapsed = {
        "diff": rb.timed(cluster, f"SELECT count(*) FROM rowbranch.diff('{name}')"),
        "conflicts": rb.timed(cluster, f"SELECT count(*) FROM rowbranch.conflicts('{name}')"),
        "merge": rb.timed(cluster, f"SELECT rowbranch.merge('{name}')"),
    }
    rb.expect_equal(cluster.ok(f"SELECT count(*) FROM items WHERE val IN ('branch{round_number}', 'new{round_number}');"), [["15"]],
                    f"{context}: merged rows on main")
    rb.expect_equal(cluster.ok(f"SELECT count(*) FROM items WHERE {deleted};"), [["0"]], f"{context}: rows the branch deleted, on main")
    rb.expect_equal(cluster.ok(f"SELECT count(*) FROM items WHERE val = 'parent{round_number}';"), [["10"]],
                    f"{context}: rows main changed itself")
    rb.expect_equal(cluster.ok(f"SELECT count(*) FROM rowbranch.diff('{name}');"), [["0"]], f"{context}: diff of {name} after the merge")
    cluster.ok(f"SELECT rowbranch.drop_branch('{name}');")
    return elapsed


CHECKS = {
    "fanout": check_fanout,
    "change_cost": check_change_cost,
}


if __name__ == "__main__":
    sys.exit(main())
