import importlib.util
import statistics
import sys
import time
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


last = load("rb_last")
rb = last.rb

ROWS = 50000
REWRITTEN = 5000
ROUNDS = 3
LIMIT = 40.0
PLAIN_OF = {"main": "stock_main", "f": "stock_f", "the base of f": "stock_base_f"}
COLUMNS = "(id int PRIMARY KEY, sku int NOT NULL, slot int NOT NULL, note text)"
TIMED = {
    "CREATE UNIQUE INDEX": ("CREATE UNIQUE INDEX {t}_sku ON {t} (sku);", "DROP INDEX {t}_sku;"),
    "ADD CONSTRAINT ... UNIQUE": ("ALTER TABLE {t} ADD CONSTRAINT {t}_slot_key UNIQUE (slot);", "ALTER TABLE {t} DROP CONSTRAINT {t}_slot_key;"),
}
FINGERPRINT = "SELECT count(*), sum(sku::bigint), sum(slot::bigint), count(*) FILTER (WHERE note = 'y') FROM {t};"


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_sat2.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_unique_index_cost(cluster: "rb.Cluster") -> None:
    prepare_stock(cluster)
    problems = timed_problems(cluster)
    problems += guard_problems(cluster)
    problems += row_problems(cluster)
    rb.expect(not problems, f"{len(problems)} problems: " + "; ".join(problems))


def prepare_stock(cluster: "rb.Cluster") -> None:
    cluster.ok("ALTER SYSTEM SET autovacuum = off;")
    cluster.ok("SELECT pg_reload_conf();")
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               f"CREATE TABLE stock {COLUMNS};\n"
               f"INSERT INTO stock SELECT g, g, g, 'x' FROM generate_series(1, {ROWS}) g;\n"
               + "".join(f"CREATE TABLE {plain} {COLUMNS};\nINSERT INTO {plain} SELECT * FROM stock;\n" for plain in PLAIN_OF.values())
               + "SELECT rowbranch.enable('stock');\n")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["1"]], "enabled tables")
    cluster.ok("SELECT rowbranch.create_branch('f');")
    write(cluster, "f", f"UPDATE {{t}} SET note = 'y' WHERE id <= {REWRITTEN};")


def write(cluster: "rb.Cluster", branch: str, statement: str) -> None:
    cluster.ok(statement.format(t=PLAIN_OF[branch]))
    cluster.ok(statement.format(t="stock"), None if branch == "main" else branch)


def timed_problems(cluster: "rb.Cluster") -> list[str]:
    problems = []
    for what, (statement, undo) in TIMED.items():
        plain, enabled = [], []
        for _ in range(ROUNDS):
            plain.append(elapsed_ms(cluster, statement.format(t="stock_main")))
            cluster.ok(undo.format(t="stock_main"))
            enabled.append(elapsed_ms(cluster, statement.format(t="stock")))
            cluster.ok(undo.format(t="stock"))
        ratio = statistics.median(enabled) / statistics.median(plain)
        print(f"{what}: plain table {rounded(plain)} ms, enabled table {rounded(enabled)} ms, {ratio:.1f} times by the medians", flush=True)
        if ratio > LIMIT:
            rb.time_problem(problems, f"{what} on a table of {ROWS} rows whose statistics were never gathered, after branch f rewrote {REWRITTEN} of them, "
                            f"took {ratio:.1f} times what it takes on a plain table with the rows of main (limit {LIMIT:g}; "
                            f"plain {rounded(plain)} ms, enabled {rounded(enabled)} ms)")
    return problems


def elapsed_ms(cluster: "rb.Cluster", statement: str) -> float:
    started = time.monotonic()
    done = cluster.run(statement)
    spent = (time.monotonic() - started) * 1000
    rb.expect(done.error is None, f"`{statement}` failed with {done.error}: {done.stderr[-500:]}")
    return spent


def rounded(times: list[float]) -> str:
    return ", ".join(f"{spent:.0f}" for spent in times)


def guard_problems(cluster: "rb.Cluster") -> list[str]:
    problems = []
    write(cluster, "f", "UPDATE {t} SET sku = 7 WHERE id = 8;")
    problems += index_problems(cluster, "while f holds sku 7 in two rows")
    write(cluster, "f", "UPDATE {t} SET sku = 8 WHERE id = 8;")
    write(cluster, "f", "UPDATE {t} SET sku = 100009 WHERE id = 9;")
    write(cluster, "f", "UPDATE {t} SET sku = 9 WHERE id = 10;")
    problems += index_problems(cluster, "after f moved sku 9 from row 9 to row 10")
    write(cluster, "main", "UPDATE {t} SET sku = 100011 WHERE id = 11;")
    write(cluster, "main", "UPDATE {t} SET sku = 11 WHERE id = 12;")
    problems += index_problems(cluster, "after main moved sku 11 from row 11 to row 12, f being older")
    write(cluster, "main", "UPDATE {t} SET sku = 13 WHERE id = 14;")
    problems += index_problems(cluster, "while main holds sku 13 in two rows")
    write(cluster, "main", "UPDATE {t} SET sku = 14 WHERE id = 14;")
    problems += index_problems(cluster, "after both duplicates were taken back", keep=True)
    for branch, statement in (("f", "UPDATE {t} SET sku = 9 WHERE id = 20;"), ("f", "UPDATE {t} SET sku = 10 WHERE id = 20;"),
                              ("main", "UPDATE {t} SET sku = 11 WHERE id = 20;"), ("main", "UPDATE {t} SET sku = 100011 WHERE id = 20;"),
                              ("f", "INSERT INTO {t} VALUES (900001, 11, 900001, 'new');"), ("main", "INSERT INTO {t} VALUES (900002, 9, 900002, 'new');"),
                              ("main", "INSERT INTO {t} VALUES (900003, 100009, 900003, 'new');"), ("f", "INSERT INTO {t} VALUES (900004, 100011, 900004, 'new');")):
        expected = cluster.run(statement.format(t=PLAIN_OF[branch])).error
        actual = cluster.run(statement.format(t="stock"), None if branch == "main" else branch).error
        if actual != expected:
            problems.append(f"with the unique index in place, `{statement.format(t='stock')}` on {branch}: {outcome(actual)}, plain table {outcome(expected)}")
    return problems


def index_problems(cluster: "rb.Cluster", when: str, keep: bool = False) -> list[str]:
    statement, undo = TIMED["CREATE UNIQUE INDEX"]
    refused = []
    for holder, plain in PLAIN_OF.items():
        error = cluster.run(statement.format(t=plain)).error
        if error is not None:
            refused.append((holder, error))
        elif not keep or holder == "the base of f":
            cluster.ok(undo.format(t=plain))
    expected = refused[0][1] if refused else None
    actual = cluster.run(statement.format(t="stock")).error
    if actual is None and not keep:
        cluster.ok(undo.format(t="stock"))
    if actual == expected:
        return []
    why = f"the plain table with the rows of {refused[0][0]} gives {refused[0][1]}" if refused else "the plain tables with the rows of main, of f and of the base of f all take it"
    return [f"CREATE UNIQUE INDEX {when}: {outcome(actual)}, but {why}"]


def outcome(error: str | None) -> str:
    return "accepted" if error is None else error


def row_problems(cluster: "rb.Cluster") -> list[str]:
    problems = []
    for branch in ("main", "f"):
        expected = cluster.ok(FINGERPRINT.format(t=PLAIN_OF[branch]))
        actual = cluster.ok(FINGERPRINT.format(t="stock"), None if branch == "main" else branch)
        if actual != expected:
            problems.append(f"rows of {branch} at the end (count, sum of sku, sum of slot, rows with note y): {actual[0]}, plain table {expected[0]}")
    return problems


CHECKS = {"unique_index_cost": check_unique_index_cost}

if __name__ == "__main__":
    sys.exit(main())
