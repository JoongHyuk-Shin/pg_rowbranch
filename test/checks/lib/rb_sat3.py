import importlib.util
import re
import statistics
import sys
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


sat2 = load("rb_sat2")
rb = sat2.rb

ROUNDS = 3
LIMIT = 40.0
TIME_LINE = re.compile(r"^Time: ([\d.]+) ms")
SHAPES = [
    ("branch", "SELECT with a join of the table with itself",
     "SELECT count(*), sum(b.slot::bigint) FROM {t} a JOIN {t} b ON b.id = a.sku WHERE a.id BETWEEN 30001 AND 31000;"),
    ("branch", "SELECT ... WHERE id IN (subquery on the table)",
     "SELECT count(*), sum(slot::bigint) FROM {t} WHERE id IN (SELECT sku FROM {t} WHERE id BETWEEN 10001 AND 11000);"),
    ("branch", "UPDATE ... FROM the table itself",
     "UPDATE {t} a SET note = 'j' FROM {t} b WHERE b.id = a.sku AND a.id BETWEEN 30001 AND 31000;"),
    ("branch", "UPDATE ... WHERE id IN (subquery on the table)",
     "UPDATE {t} SET note = 's' WHERE id IN (SELECT sku FROM {t} WHERE id BETWEEN 12001 AND 13000);"),
    ("branch", "DELETE ... WHERE id IN (subquery on the table)",
     "DELETE FROM {t} WHERE id IN (SELECT sku FROM {t} WHERE id BETWEEN 10001 AND 11000);"),
    ("branch", "DELETE ... USING the table itself",
     "DELETE FROM {t} a USING {t} b WHERE b.id = a.sku AND b.id BETWEEN 14001 AND 15000;"),
    ("branch", "DELETE ... WHERE EXISTS (subquery on the table)",
     "DELETE FROM {t} a WHERE EXISTS (SELECT 1 FROM {t} b WHERE b.sku = a.id AND b.id BETWEEN 26001 AND 27000);"),
    ("branch", "MERGE ... USING a subquery on the table",
     "MERGE INTO {t} d USING (SELECT id, sku FROM {t} WHERE id BETWEEN 32001 AND 33000) s ON d.id = s.sku WHEN MATCHED THEN UPDATE SET note = 'm';"),
    ("main", "DELETE ... USING the table itself",
     "DELETE FROM {t} a USING {t} b WHERE b.id = a.sku AND b.id BETWEEN 14001 AND 15000;"),
]
ROWS_BY_NOTE = "SELECT note, count(*), sum(id::bigint), sum(sku::bigint), sum(slot::bigint) FROM {t} GROUP BY note ORDER BY note;"
EXPECTED_AT_END = {"main": (["x"], 49000), "branch": (["j", "m", "s", "x", "y"], 47000)}


class State:
    def __init__(self, label: str, table: str, branch: str) -> None:
        self.label = label
        self.table = table
        self.branch = branch
        self.plain = {"main": f"{table}_main", "branch": f"{table}_{branch}"}

    def name(self, side: str) -> str:
        return "main" if side == "main" else self.branch

    def session(self, side: str) -> str | None:
        return None if side == "main" else self.branch


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_sat3.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_join_cost(cluster: "rb.Cluster") -> None:
    problems = []
    for state, prepare in ((State("loaded before enable()", "stock", "f"), "before"), (State("loaded after enable()", "depot", "g"), "after")):
        PREPARE[prepare](cluster, state)
        print(f"table {state.table}, {state.label}, branch {state.branch}", flush=True)
        found = timed_problems(cluster, state) + guard_problems(cluster, state)
        problems += [f"table {state.label}: {problem}" for problem in found]
    rb.expect(not problems, f"{len(problems)} problems: " + "; ".join(problems))


def prepare_loaded_before(cluster: "rb.Cluster", state: State) -> None:
    sat2.prepare_stock(cluster)
    rb.expect_equal(state.plain, {"main": sat2.PLAIN_OF["main"], "branch": sat2.PLAIN_OF["f"]}, "plain tables of the first state")


def prepare_loaded_after(cluster: "rb.Cluster", state: State) -> None:
    load_rows = f"SELECT g, g, g, 'x' FROM generate_series(1, {sat2.ROWS}) g"
    cluster.ok("SELECT rowbranch.drop_branch('f');")
    cluster.ok(f"CREATE TABLE {state.table} {sat2.COLUMNS};\nSELECT rowbranch.enable('{state.table}');")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["2"]], "enabled tables")
    cluster.ok(f"INSERT INTO {state.table} {load_rows};")
    for plain in state.plain.values():
        cluster.ok(f"CREATE TABLE {plain} {sat2.COLUMNS};\nINSERT INTO {plain} {load_rows};")
    cluster.ok(f"SELECT rowbranch.create_branch('{state.branch}');")
    rewrite = f"UPDATE {{t}} SET note = 'y' WHERE id <= {sat2.REWRITTEN};"
    cluster.ok(rewrite.format(t=state.plain["branch"]))
    cluster.ok(rewrite.format(t=state.table), state.branch)


PREPARE = {"before": prepare_loaded_before, "after": prepare_loaded_after}


def timed_problems(cluster: "rb.Cluster", state: State) -> list[str]:
    problems = []
    for side, what, statement in SHAPES:
        plain, enabled = [], []
        for _ in range(ROUNDS):
            plain.append(rolled_back_ms(cluster, statement.format(t=state.plain[side]), None))
            enabled.append(rolled_back_ms(cluster, statement.format(t=state.table), state.session(side)))
        ratio = statistics.median(enabled) / statistics.median(plain)
        print(f"{what}, on {state.name(side)}: plain table {rounded(plain)} ms, enabled table {rounded(enabled)} ms, {ratio:.1f} times by the medians", flush=True)
        if ratio > LIMIT:
            rb.time_problem(problems, f"{what}, on {state.name(side)}, 1000 rows of a table of {sat2.ROWS} whose statistics were never gathered, after branch {state.branch} "
                            f"rewrote {sat2.REWRITTEN} rows, took {ratio:.1f} times what it takes on a plain table with the rows of {state.name(side)} "
                            f"(limit {LIMIT:g}; plain {rounded(plain)} ms, enabled {rounded(enabled)} ms)")
    return problems


def rolled_back_ms(cluster: "rb.Cluster", statement: str, branch: str | None) -> float:
    done = cluster.run("BEGIN;\n\\timing on\n" + statement + "\n\\timing off\nROLLBACK;\n", branch)
    rb.expect(done.error is None, f"`{statement}` failed with {done.error}: {done.stderr[-500:]}")
    times = [float(TIME_LINE.match(row[0]).group(1)) for row in done.rows if TIME_LINE.match(row[0])]
    rb.expect(len(times) == 1, f"`{statement}`: expected one timing line, got {done.rows}")
    return times[0]


def rounded(times: list[float]) -> str:
    return ", ".join(f"{spent:.1f}" for spent in times)


def guard_problems(cluster: "rb.Cluster", state: State) -> list[str]:
    problems = []
    for side, what, statement in SHAPES:
        expected = cluster.ok(statement.format(t=state.plain[side]))
        actual = cluster.ok(statement.format(t=state.table), state.session(side))
        if actual != expected:
            problems.append(f"{what}, on {state.name(side)}, returned {actual}, plain table {expected}")
        problems += row_problems(cluster, state, f"after {what}, on {state.name(side)}")
    for side, (notes, count) in EXPECTED_AT_END.items():
        rows = cluster.ok(ROWS_BY_NOTE.format(t=state.plain[side]))
        rb.expect_equal([row[0] for row in rows], notes, f"notes of the plain table with the rows of {state.name(side)} at the end")
        rb.expect_equal(sum(int(row[1]) for row in rows), count, f"rows of the plain table with the rows of {state.name(side)} at the end")
    return problems


def row_problems(cluster: "rb.Cluster", state: State, when: str) -> list[str]:
    problems = []
    for side in ("main", "branch"):
        expected = cluster.ok(ROWS_BY_NOTE.format(t=state.plain[side]))
        actual = cluster.ok(ROWS_BY_NOTE.format(t=state.table), state.session(side))
        if actual != expected:
            problems.append(f"rows of {state.name(side)} {when} (note, count, sums of id, sku and slot): {actual}, plain table {expected}")
    return problems


CHECKS = {"join_cost": check_join_cost}

if __name__ == "__main__":
    sys.exit(main())
