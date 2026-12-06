import statistics
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_apps as apps


NOW = "SELECT extract(epoch FROM clock_timestamp());\n"
SINGLE_ROWS = 20000
SINGLE_STATEMENTS = 300
SINGLE_LIMITS = {"main": 10.0, "f": 25.0}


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_single_rows.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_single_rows(cluster: "rb.Cluster") -> None:
    spent = single_row_times(cluster, SINGLE_ROWS, 5)
    slow = [f"on {where} {spent[where]:.1f} ms (target: at most {limit:g} times)" for where, limit in SINGLE_LIMITS.items()
            if spent[where] > limit * spent["plain"]]
    rb.expect_time(not slow, f"{SINGLE_STATEMENTS} INSERT statements of one new row each, sent one by one in one session to a table of {SINGLE_ROWS} rows, "
              f"took {spent['plain']:.1f} ms on a plain table and " + "; ".join(slow))


def single_row_times(cluster: "rb.Cluster", rows: int, rounds: int) -> dict[str, float]:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               + "".join(f"CREATE TABLE {name} (id int PRIMARY KEY, val text NOT NULL, n int);\n"
                         f"INSERT INTO {name} SELECT k, 'v' || k, k FROM generate_series(1, {rows}) k;\n" for name in ("items", "items_p"))
               + "SELECT rowbranch.enable('items');\nSELECT rowbranch.create_branch('f');\nVACUUM ANALYZE;")
    targets = (("plain", "items_p", None, 0), ("main", "items", None, 0), ("f", "items", "f", 5000000))
    spent: dict[str, list[float]] = {name: [] for name, _, _, _ in targets}
    for number in range(rounds):
        for name, table, branch, offset in targets:
            first = 10000000 * (number + 1) + offset
            script = NOW + "".join(f"INSERT INTO {table} VALUES ({first + k}, 'one', {k});\n" for k in range(SINGLE_STATEMENTS)) + NOW
            marks = cluster.ok(script, branch)
            rb.expect_equal(len(marks), 2, f"rows printed by the timed script on {name}")
            spent[name].append((float(marks[1][0]) - float(marks[0][0])) * 1000)
    written = rows + rounds * SINGLE_STATEMENTS
    for name, table, branch, offset in targets:
        rb.expect_equal(cluster.ok(f"SELECT count(*), count(*) FILTER (WHERE val = 'one' AND id % 10000000 >= 5000000) FROM {table};", branch),
                        [[str(written), str(rounds * SINGLE_STATEMENTS if offset else 0)]], f"rows of {table} on {name} and those written on f")
    medians = {name: statistics.median(times) for name, times in spent.items()}
    for name in ("main", "f"):
        print(f"{name}: {SINGLE_STATEMENTS} single-row INSERT statements into {rows} rows: {medians[name]:.1f} ms against "
              f"{medians['plain']:.1f} ms on a plain table ({medians[name] / medians['plain']:.1f} times)")
    return medians


class PlainSide:
    def __init__(self, cluster: "rb.Cluster", tables: list[str], mark: str) -> None:
        self.cluster = cluster
        self.tables = tables
        self.mark = mark

    def suffix(self, branch: str) -> str:
        return f"{self.mark}{branch}"

    def create(self, schema: str, rows: str) -> None:
        self.cluster.ok(schema.replace("{x}", self.suffix("main")) + rows.replace("{x}", self.suffix("main")))

    def branch(self, schema: str, name: str, source: str) -> None:
        script = schema.replace("{x}", self.suffix(name)) + "SET session_replication_role = replica;\n"
        for table in self.tables:
            script += (f"INSERT INTO {table}{self.suffix(name)} SELECT * FROM {table}{self.suffix(source)};\n"
                       f"CREATE TABLE {table}{self.mark}base_of_{name} AS SELECT * FROM {table}{self.suffix(source)};\n")
        self.cluster.ok(script)

    def run(self, branch: str, sql: str) -> "rb.Result":
        return self.cluster.run(sql.replace("{x}", self.suffix(branch)))

    def ddl(self, branches: list[str], sql: str) -> "rb.Result":
        return self.cluster.run("BEGIN;\n" + "\n".join(sql.replace("{x}", self.suffix(branch)) for branch in branches) + "\nCOMMIT;")

    def rows(self, branch: str, table: str) -> "rb.Result":
        return self.cluster.run(f"SELECT to_jsonb(r) FROM {table}{self.suffix(branch)} r ORDER BY id;")

    def logged(self, branches: list[str], log: str) -> "rb.Result":
        union = " UNION ALL ".join(f"SELECT op, id, body FROM {log}{self.suffix(branch)}" for branch in branches)
        return self.cluster.run(f"SELECT * FROM ({union}) l ORDER BY 1, 2, 3;")

    def diff(self, branch: str, table: str) -> "rb.Result":
        return self.cluster.run(
            "SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END "
            f"FROM {table}{self.suffix(branch)} b FULL JOIN {table}{self.mark}base_of_{branch} o ON b.id = o.id "
            "WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;")

    def merge(self, branch: str, parent: str, refused: str | None) -> "rb.Result":
        if refused:
            return rb.Result([], refused, "")
        changed = sum(len(self.diff(branch, table).rows) for table in self.tables)
        script = "SET session_replication_role = replica;\n"
        for table in self.tables:
            plain, base, target = f"{table}{self.suffix(branch)}", f"{table}{self.mark}base_of_{branch}", f"{table}{self.suffix(parent)}"
            script += (f"CREATE TEMP TABLE moved_{table} AS SELECT coalesce(b.id, o.id) AS id FROM {plain} b FULL JOIN {base} o ON b.id = o.id "
                       "WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);\n"
                       f"DELETE FROM {target} WHERE id IN (SELECT id FROM moved_{table});\n"
                       f"INSERT INTO {target} SELECT * FROM {plain} WHERE id IN (SELECT id FROM moved_{table});\n"
                       f"DELETE FROM {plain};\nDELETE FROM {base};\n"
                       f"INSERT INTO {plain} SELECT * FROM {target};\nINSERT INTO {base} SELECT * FROM {target};\n")
        self.cluster.ok(script)
        return rb.Result([[str(changed)]], None, "")


class EnabledSide:
    def __init__(self, cluster: "rb.Cluster", tables: list[str], mark: str) -> None:
        self.cluster = cluster
        self.tables = tables

    def session(self, branch: str) -> str | None:
        return None if branch == "main" else branch

    def create(self, schema: str, rows: str) -> None:
        self.cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + schema.replace("{x}", "") + rows.replace("{x}", ""))
        self.cluster.ok("".join(f"SELECT rowbranch.enable('{table}');\n" for table in self.tables))
        rb.expect_equal(self.cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [[str(len(self.tables))]], "enabled tables")

    def branch(self, schema: str, name: str, source: str) -> None:
        self.cluster.ok(f"SELECT rowbranch.create_branch('{name}', '{source}');")

    def run(self, branch: str, sql: str) -> "rb.Result":
        return self.cluster.run(sql.replace("{x}", ""), self.session(branch))

    def ddl(self, branches: list[str], sql: str) -> "rb.Result":
        return self.cluster.run(sql.replace("{x}", ""))

    def rows(self, branch: str, table: str) -> "rb.Result":
        return self.cluster.run(f"SELECT to_jsonb(r) FROM {table} r ORDER BY id;", self.session(branch))

    def logged(self, branches: list[str], log: str) -> "rb.Result":
        return self.cluster.run(f"SELECT op, id, body FROM {log} ORDER BY 1, 2, 3;")

    def diff(self, branch: str, table: str) -> "rb.Result":
        return self.cluster.run(f"SELECT pk ->> 'id', op FROM rowbranch.diff('{branch}') WHERE tbl = '{table}'::regclass "
                                "ORDER BY (pk ->> 'id')::int;")

    def merge(self, branch: str, parent: str, refused: str | None) -> "rb.Result":
        return self.cluster.run(f"SELECT rowbranch.merge('{branch}');")


class Family:
    def __init__(self, cluster: "rb.Cluster", tables: list[str], schema: str, rows: str, log: str | None = None) -> None:
        self.schema = schema
        self.tables = tables
        self.log = log
        self.branches = ["main"]
        self.sources: dict[str, str] = {}
        self.differences: list[str] = []
        self.expected = PlainSide(cluster, tables, "_on_")
        self.actual = ACTUAL_SIDE(cluster, tables, "_as_")
        self.expected.create(schema, rows)
        self.actual.create(schema, rows)

    def branch(self, name: str, source: str = "main") -> None:
        self.expected.branch(self.schema, name, source)
        self.actual.branch(self.schema, name, source)
        self.branches.append(name)
        self.sources[name] = source

    def write(self, branch: str, sql: str) -> None:
        expected, actual = self.expected.run(branch, sql), self.actual.run(branch, sql)
        if (expected.error, sorted(expected.rows)) != (actual.error, sorted(actual.rows)):
            self.differences.append(f"`{sql.replace('{x}', '')}` on {branch}: plain tables holding that branch's rows give {apps.outcome(expected)}, "
                                    f"the enabled tables {apps.outcome(actual)}")

    def ddl(self, sql: str) -> None:
        expected, actual = self.expected.ddl(self.branches, sql), self.actual.ddl(self.branches, sql)
        if expected.error != actual.error:
            self.differences.append(f"`{sql.replace('{x}', '')}`: plain tables, one holding each branch's rows, give {apps.outcome(expected)}, "
                                    f"the enabled table {apps.outcome(actual)}")
        if expected.error is None:
            self.schema += sql + "\n"

    def compare(self, when: str) -> None:
        for branch in self.branches:
            for table in self.tables:
                self.same(self.expected.rows(branch, table), self.actual.rows(branch, table), f"rows of {table} on {branch} {when}")
        for branch in self.branches[1:]:
            for table in self.tables:
                self.same(self.expected.diff(branch, table), self.actual.diff(branch, table), f"diff of {branch} for {table} {when}")
        if self.log:
            self.same(self.expected.logged(self.branches, self.log), self.actual.logged(self.branches, self.log),
                      f"rows the triggers logged on all branches {when}")

    def same(self, expected: "rb.Result", actual: "rb.Result", what: str) -> None:
        rb.expect(expected.error is None, f"the plain tables failed with {expected.error} for {what}")
        if actual.error or actual.rows != expected.rows:
            self.differences.append(f"{what}: expected {expected.rows!r}, got {apps.outcome(actual)}")

    def merge(self, branch: str, refused: str | None = None) -> None:
        expected = self.expected.merge(branch, self.sources[branch], refused)
        actual = self.actual.merge(branch, self.sources[branch], refused)
        if (expected.error, expected.rows) != (actual.error, actual.rows):
            self.differences.append(f"merge of {branch}: expected {apps.outcome(expected)}, got {apps.outcome(actual)}")

    def finish(self, what: str) -> None:
        rb.expect(not self.differences, f"{len(self.differences)} differences from plain tables in {what}: " + "; ".join(self.differences))


ACTUAL_SIDE = EnabledSide


CHECKS = {
    "single_rows": check_single_rows,
}


if __name__ == "__main__":
    sys.exit(main())
