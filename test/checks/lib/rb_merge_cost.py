import statistics
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_join_cost as join_cost


PLAIN = False

MERGE_ROWS = 200000
MERGE_LIMIT = 30.0
MERGE_SHAPES = [(20000, 3), (100000, 1)]
BIG = ("CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int, grp int);\n"
       f"INSERT INTO {{t}} SELECT k, 'v' || k, k, k % 100 FROM generate_series(1, {MERGE_ROWS}) k;\n")
BIG_SUMS = "SELECT count(*), sum(id::bigint), sum(n::bigint), sum(length(val)::bigint) FROM {t};"
MIXED = ("UPDATE {t} SET n = n - 1 WHERE id BETWEEN 120001 AND 124000;\n"
         "INSERT INTO {t} SELECT k, 'new' || k, k, 1 FROM generate_series(900001, 902000) k;\n"
         "DELETE FROM {t} WHERE id BETWEEN 150001 AND 152000;\n")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_merge_cost.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def enable(cluster: "rb.Cluster", tables: list[str], branches: list[str]) -> None:
    if PLAIN:
        return
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + "".join(f"SELECT rowbranch.enable('{table}');\n" for table in tables))
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [[str(len(tables))]], "enabled tables")
    cluster.ok("".join(f"SELECT rowbranch.create_branch('{branch}');\n" for branch in branches))


def check_merge_cost(cluster: "rb.Cluster") -> None:
    cluster.ok("ALTER SYSTEM SET autovacuum = off;\nSELECT pg_reload_conf();\n" + BIG.format(t="big") + BIG.format(t="big_p"))
    enable(cluster, ["big"], [])
    cluster.ok("VACUUM ANALYZE;")
    problems, number = [], 0
    for changed, rounds in MERGE_SHAPES:
        plain, merge = [], []
        for _ in range(rounds):
            number += 1
            write = f"UPDATE {{t}} SET n = n + 1, val = val || '+' WHERE id BETWEEN 1 AND {changed};"
            spent, applied = merged_ms(cluster, f"m{number}", write.format(t="big"))
            merge.append(spent)
            rb.expect_equal(applied, str(changed), f"rows applied by the merge of m{number}")
            plain.append(timed_ms(cluster, write.format(t="big_p"), None)[0])
            problems += sum_problems(cluster, f"m{number}", f"after the merge of {changed} updated rows")
            cluster.ok(f"SELECT rowbranch.drop_branch('m{number}');\nVACUUM ANALYZE;")
        ratio = statistics.median(merge) / statistics.median(plain)
        print(f"merge of a branch that updated {changed} of {MERGE_ROWS} rows: {join_cost.rounded(merge)} ms; the same UPDATE on a plain table: "
              f"{join_cost.rounded(plain)} ms; {ratio:.1f} times by the medians", flush=True)
        if ratio > MERGE_LIMIT:
            rb.time_problem(problems, f"merge of a branch that updated {changed} of {MERGE_ROWS} rows took {ratio:.1f} times what the same UPDATE takes on a plain "
                            f"table (limit {MERGE_LIMIT:g}; merge {join_cost.rounded(merge)} ms, plain UPDATE {join_cost.rounded(plain)} ms)")
    spent, applied = merged_ms(cluster, "mixed", MIXED.format(t="big"))
    cluster.ok(MIXED.format(t="big_p"))
    rb.expect_equal(applied, "8000", "rows applied by the merge of a branch that updated 4000 rows, inserted 2000 and deleted 2000")
    print(f"merge of 4000 updates, 2000 inserts and 2000 deletes: {spent:.1f} ms (not held to the limit)", flush=True)
    problems += sum_problems(cluster, "mixed", "after the merge of updates, inserts and deletes")
    rb.expect(not problems, f"{len(problems)} problems: " + "; ".join(problems))


def merged_ms(cluster: "rb.Cluster", branch: str, write: str) -> tuple[float, str]:
    cluster.ok(f"SELECT rowbranch.create_branch('{branch}');")
    cluster.ok(write, branch)
    spent, rows = timed_ms(cluster, f"SELECT rowbranch.merge('{branch}');", None)
    rb.expect(len(rows) == 1, f"merge of {branch} returned {rows}")
    return spent, rows[0][0]


def timed_ms(cluster: "rb.Cluster", statement: str, branch: str | None) -> tuple[float, list[list[str]]]:
    done = cluster.run("\\timing on\n" + statement + "\n\\timing off\n", branch)
    rb.expect(done.error is None, f"`{statement}` failed with {done.error}: {done.stderr[-500:]}")
    times = [float(join_cost.TIME_LINE.match(row[0]).group(1)) for row in done.rows if join_cost.TIME_LINE.match(row[0])]
    rb.expect(len(times) == 1, f"`{statement}`: expected one timing line, got {done.rows}")
    return times[0], [row for row in done.rows if not join_cost.TIME_LINE.match(row[0])]


def sum_problems(cluster: "rb.Cluster", branch: str, when: str) -> list[str]:
    expected = cluster.ok(BIG_SUMS.format(t="big_p"))
    problems = []
    for where in (None, branch):
        actual = cluster.ok(BIG_SUMS.format(t="big"), where)
        if actual != expected:
            problems.append(f"rows of {where or 'main'} {when} (count, sums of id, n and length of val): {actual}, plain table {expected}")
    left = cluster.ok(f"SELECT count(*) FROM rowbranch.diff('{branch}');")
    if left != [["0"]]:
        problems.append(f"diff of {branch} {when} has {left[0][0]} rows, expected none")
    return problems


CHECKS = {
    "merge_cost": check_merge_cost,
}

if __name__ == "__main__":
    sys.exit(main())
