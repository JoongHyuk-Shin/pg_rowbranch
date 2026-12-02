import importlib.util
import statistics
import sys
from pathlib import Path
from types import ModuleType
from typing import Callable

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


reads = load("rb_reads")
rb = reads.rb

NOW = "SELECT extract(epoch FROM clock_timestamp());\n"
ROUNDS = 5
LOOP = "2,000 lookups by primary key in a PL/pgSQL loop"
SINGLE = "300 SELECT statements by primary key sent one by one in one session"
TARGETS = [("main", "items", None, "plain_main"), ("f", "items", "f", "plain_f"), ("h", "items", "h", "plain_h")]
LIMITS = {"main": {LOOP: 3.0, SINGLE: 3.0}, "f": {LOOP: 6.5}, "h": {}}
TWIN = {"main": "plain_main", "f": "plain_f", "h": "plain_h"}
KEYS = (5, 97, 100, 101, 102, 150, 2006, 194003, 200500, 300007, 400100)
QUIET_KEYS = (5, 97, 300007)
WRITE_KEY = {"main": 97, "f": 100, "h": 5}
SWITCHES = ("main", "f", "h", "main", "f", "h", "main")
HELPER = '\\! psql -X -q -At -v ON_ERROR_STOP=1 {commands} > /dev/null'
CACHED = ("PREPARE by_key(int) AS SELECT val FROM items WHERE id = $1;\n"
          "PREPARE totals AS SELECT count(*), sum(length(val)), sum(id::bigint) FROM items;\n"
          "PREPARE retag(int, text) AS UPDATE items SET val = val || $2 WHERE id = $1 RETURNING id, val;\n"
          "CREATE TEMP VIEW low AS SELECT id, val FROM items WHERE id < 1000;\n"
          "PREPARE low_key(int) AS SELECT val FROM low WHERE id = $1;\n"
          "CREATE FUNCTION pg_temp.seen(k int) RETURNS text LANGUAGE plpgsql AS $$ DECLARE v text; "
          "BEGIN SELECT val INTO v FROM items WHERE id = k; RETURN coalesce(v, 'no row'); END $$;\n"
          "CREATE FUNCTION pg_temp.seen_on_h(k int) RETURNS text LANGUAGE plpgsql SET rowbranch.branch = 'h' AS $$ DECLARE v text; "
          "BEGIN SELECT val INTO v FROM items WHERE id = k; RETURN coalesce(v, 'no row'); END $$;\n"
          "CREATE FUNCTION pg_temp.listed(k int) RETURNS text LANGUAGE sql AS "
          "$$ SELECT coalesce(string_agg(val, ',' ORDER BY id), 'none') FROM items WHERE id BETWEEN k AND k + 3 $$;\n")


class Session:
    def __init__(self, mode: str) -> None:
        self.mode = mode
        self.actual: list[str] = [f"SET plan_cache_mode = {mode};\n", CACHED]
        self.expected: list[str] = []
        self.labels: list[str] = []

    def both(self, label: str, actual: str, expected: str) -> None:
        number = len(self.labels)
        self.labels.append(label)
        self.actual.append(f"SELECT '#', {number};\n{actual}\n")
        self.expected.append(f"SELECT '#', {number};\n{expected}\n")

    def switch(self, statement: str) -> None:
        self.actual.append(statement + "\n")

    def elsewhere(self, commands: list[str], on_twin: str = "") -> None:
        self.actual.append(HELPER.format(commands=" ".join(f'-c "{command}"' for command in commands)) + "\n")
        if on_twin:
            self.expected.append(on_twin + "\n")

    def read(self, where: str, twin: str, keys: tuple[int, ...], totals: bool = True) -> None:
        for key in keys:
            self.both(f"{where}: EXECUTE by_key({key})", f"EXECUTE by_key({key});", f"SELECT val FROM {twin} WHERE id = {key};")
            self.both(f"{where}: a PL/pgSQL function reading key {key}", f"SELECT pg_temp.seen({key});",
                      f"SELECT coalesce((SELECT val FROM {twin} WHERE id = {key}), 'no row');")
            self.both(f"{where}: an SQL function reading keys {key} to {key + 3}", f"SELECT pg_temp.listed({key});",
                      f"SELECT coalesce(string_agg(val, ',' ORDER BY id), 'none') FROM {twin} WHERE id BETWEEN {key} AND {key + 3};")
            if key < 1000:
                self.both(f"{where}: EXECUTE low_key({key}), through a view made on main", f"EXECUTE low_key({key});",
                          f"SELECT val FROM {twin} WHERE id < 1000 AND id = {key};")
        if totals:
            self.both(f"{where}: EXECUTE totals", "EXECUTE totals;", f"SELECT count(*), sum(length(val)), sum(id::bigint) FROM {twin};")

    def parent_of(self, branch: str, parent: str, after: str) -> None:
        self.both(f"parent of {branch} {after}", f"SELECT name, parent FROM rowbranch.branches() WHERE name = '{branch}';",
                  f"SELECT '{branch}', '{parent}';")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_keyed.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_keyed_reads(cluster: "rb.Cluster") -> None:
    reads.setup_reads(cluster)
    slow = over_target(cluster)
    wrong = cached_plan_differences(cluster)
    limits = sum(len(by_shape) for by_shape in LIMITS.values())
    rb.expect(not wrong, f"{len(wrong)} differences from plain tables in statements run from cached plans: " + "; ".join(wrong))
    rb.expect_time(not slow, f"{len(slow)} of {limits} timings over their target: " + "; ".join(slow))


def over_target(cluster: "rb.Cluster") -> list[str]:
    shapes: dict[str, Callable[["rb.Cluster", str, str | None], float]] = {LOOP: loop_ms, SINGLE: single_ms}
    spent = {(where, shape): ([], []) for where, _, _, _ in TARGETS for shape in shapes}
    for _ in range(ROUNDS):
        for where, table, branch, twin in TARGETS:
            for shape, timed in shapes.items():
                plain_times, actual_times = spent[(where, shape)]
                plain_times.append(timed(cluster, twin, None))
                actual_times.append(timed(cluster, table, branch))
    slow = []
    for (where, shape), (plain_times, actual_times) in spent.items():
        plain, actual = statistics.median(plain_times), statistics.median(actual_times)
        limit = LIMITS[where].get(shape)
        print(f"{where}: {shape}: {actual:.1f} ms against {plain:.1f} ms on a plain table ({actual / plain:.1f} times, "
              + (f"limit {limit:g})" if limit else "no limit set)")
              + f"; rounds in ms: {[round(time, 1) for time in actual_times]}, plain {[round(time, 1) for time in plain_times]}")
        if limit and actual > limit * plain:
            slow.append(f"on {where}, {shape} took {actual:.1f} ms against {plain:.1f} ms on a plain table holding the same rows "
                        f"({actual / plain:.1f} times; target: at most {limit:g} times)")
    return slow


def loop_ms(cluster: "rb.Cluster", table: str, branch: str | None) -> float:
    return rb.timed(cluster, reads.SHAPES[reads.KEYED].format(t=table), branch)


def single_ms(cluster: "rb.Cluster", table: str, branch: str | None) -> float:
    marks = cluster.ok(NOW + "".join(f"SELECT val FROM {table} WHERE id = {97 * k};\n" for k in range(1, 301)) + NOW, branch)
    return (float(marks[-1][0]) - float(marks[0][0])) * 1000


def cached_plan_differences(cluster: "rb.Cluster") -> list[str]:
    wrong = session_differences(cluster, switching_session("auto", "a"))
    wrong += session_differences(cluster, moving_session(switching_session("force_generic_plan", "g")))
    gone = cluster.run("SET plan_cache_mode = force_generic_plan;\n" + CACHED + "SET rowbranch.branch = 'x';\nEXECUTE by_key(5);\n"
                       "SELECT pg_temp.seen(5);\nEXECUTE totals;\n"
                       + HELPER.format(commands="-c \"SELECT rowbranch.drop_branch('x')\"") + "\nEXECUTE by_key(5);\n")
    if gone.error != "RB404" or gone.rows[:2] != [["v5"], ["v5"]] or len(gone.rows) != 3:
        wrong.append("a session on branch x ran three statements from cached plans, another session dropped x, and the first ran EXECUTE by_key(5) "
                     f"again: expected the rows of key 5 twice, the totals and then RB404, got {gone.rows!r} and {gone.error}")
    for where, twin in TWIN.items():
        for query in reads.ANSWERS:
            actual = cluster.run(query.format(t="items"), None if where == "main" else where)
            expected = cluster.ok(query.format(t=twin))
            if actual.error or actual.rows != expected:
                wrong.append(f"`{query.format(t='items')}` on {where} after the sessions: a plain table that got the same writes gives {expected!r}, "
                             f"the enabled table {actual.error or actual.rows!r}")
    return wrong


def switching_session(mode: str, tag: str) -> Session:
    session = Session(mode)
    for number, where in enumerate(SWITCHES):
        session.switch(f"SET rowbranch.branch = '{where}';")
        session.read(f"after SET rowbranch.branch = '{where}' (switch {number + 1} of the session)", TWIN[where], KEYS)
        key = WRITE_KEY[where]
        session.both(f"on {where}: EXECUTE retag({key}, ...) in switch {number + 1}", f"EXECUTE retag({key}, '-{tag}{number}');",
                     f"UPDATE {TWIN[where]} SET val = val || '-{tag}{number}' WHERE id = {key} RETURNING id, val;")
    for where, ending in (("h", "ROLLBACK"), ("f", "COMMIT")):
        session.switch(f"BEGIN;\nSET LOCAL rowbranch.branch = '{where}';")
        session.read(f"after SET LOCAL rowbranch.branch = '{where}' in a transaction of a session on main", TWIN[where], KEYS)
        session.switch(f"{ending};")
        session.read(f"on main again after the {ending} that ended SET LOCAL rowbranch.branch = '{where}'", TWIN["main"], KEYS)
    session.both("one statement on main calling a function on main, a function with SET rowbranch.branch = 'h' and the first again",
                 "SELECT pg_temp.seen(5), pg_temp.seen_on_h(5), pg_temp.seen(5), pg_temp.seen_on_h(101), pg_temp.seen(101);",
                 "SELECT " + ", ".join(f"coalesce((SELECT val FROM {twin} WHERE id = {key}), 'no row')" for twin, key in (
                     ("plain_main", 5), ("plain_h", 5), ("plain_main", 5), ("plain_h", 101), ("plain_main", 101))) + ";")
    session.both("a read of the table on main that calls a function with SET rowbranch.branch = 'h' for each row",
                 "SELECT id, val, pg_temp.seen_on_h(id) FROM items WHERE id IN (5, 101, 105) ORDER BY id;",
                 "SELECT m.id, m.val, coalesce((SELECT h.val FROM plain_h h WHERE h.id = m.id), 'no row') FROM plain_main m "
                 "WHERE m.id IN (5, 101, 105) ORDER BY m.id;")
    return session


def moving_session(session: Session) -> Session:
    session.elsewhere(["SELECT rowbranch.create_branch('x')"])
    session.switch("SET rowbranch.branch = 'x';")
    session.parent_of("x", "main", "when another session has made it from main")
    session.read("on x, made from main by another session", "plain_main", KEYS)
    session.elsewhere(["SELECT rowbranch.drop_branch('x')", "SELECT rowbranch.create_branch('x', 'h')"])
    session.parent_of("x", "h", "after another session dropped it and made it again from h")
    session.read("on x after another session dropped it and made it again from h, with no SET in between", "plain_h", KEYS)
    session.elsewhere(["SELECT rowbranch.drop_branch('x')", "SELECT rowbranch.create_branch('x')"])
    session.parent_of("x", "main", "after another session dropped it and made it again from main")
    session.read("on x after another session dropped it and made it again from main, with no SET in between", "plain_main", KEYS)
    session.elsewhere(["SELECT rowbranch.create_branch('y')", "SET rowbranch.branch = 'y'",
                       "UPDATE items SET val = val || '-y' WHERE id IN (150, 2006)"])
    session.switch("SET rowbranch.branch = 'y';")
    session.read("on y, made from main by another session that changed keys 150 and 2006 there", "plain_main", QUIET_KEYS, totals=False)
    session.elsewhere(["SELECT rowbranch.merge('y')"], "UPDATE plain_main SET val = val || '-y' WHERE id IN (150, 2006);")
    session.read("on y after another session merged it into main, with no SET in between", "plain_main", KEYS)
    session.switch("SET rowbranch.branch = 'main';")
    session.read("on main after that merge", "plain_main", KEYS)
    return session


def session_differences(cluster: "rb.Cluster", session: Session) -> list[str]:
    actual = cluster.run("".join(session.actual))
    expected = cluster.ok("".join(session.expected))
    got, due = by_number(actual.rows), by_number(expected)
    rb.expect_equal(len(due), len(session.labels), f"numbered statements answered by the plain tables (plan_cache_mode {session.mode})")
    wrong = [f"{session.labels[number]} (plan_cache_mode {session.mode}): a plain table holding the branch's rows gives {due.get(number)!r}, "
             f"the enabled table {got.get(number, 'nothing, the session had ended')!r}"
             for number in range(len(session.labels)) if got.get(number) != due.get(number)]
    if actual.error:
        wrong.insert(0, f"the session with plan_cache_mode {session.mode} ended with {actual.error} after {len(got)} of {len(session.labels)} "
                        f"statements: {actual.stderr.strip()[-300:]}")
    return wrong[:12] + ([f"and {len(wrong) - 12} more in that session"] if len(wrong) > 12 else [])


def by_number(rows: list[list[str]]) -> dict[int, list[list[str]]]:
    numbered: dict[int, list[list[str]]] = {}
    current = None
    for row in rows:
        if len(row) == 2 and row[0] == "#":
            current = int(row[1])
            numbered[current] = []
        elif current is not None:
            numbered[current].append(row)
    return numbered


CHECKS = {
    "keyed_reads": check_keyed_reads,
}

if __name__ == "__main__":
    sys.exit(main())
