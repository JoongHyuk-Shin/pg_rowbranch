import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_flat_twin as flat_twin


MIXED = ("CREATE TABLE {t}_towns (id int PRIMARY KEY, name text);\n"
         "INSERT INTO {t}_towns SELECT k, 'town' || k FROM generate_series(1, 5) k;\n"
         "CREATE TABLE {t} (id int PRIMARY KEY, code int NOT NULL UNIQUE, town_id int, val text);\n"
         "INSERT INTO {t} SELECT k, k * 10, k % 5 + 1, 'v' || k FROM generate_series(1, 8) k;\n"
         "CREATE TABLE {t}_notes (id int PRIMARY KEY, ref int REFERENCES {t} (code), body text);\n"
         "INSERT INTO {t}_notes VALUES (1, 10, 'n1'), (2, 20, 'n2');\n")
PLAIN_KEY_TYPE = [
    (None, "ALTER TABLE {t} ADD CONSTRAINT {t}_town_fk FOREIGN KEY (town_id) REFERENCES {t}_towns;"),
    (None, "ALTER TABLE {t} ALTER COLUMN code TYPE bigint;"),
    (None, "INSERT INTO {t} VALUES (20, 5000000000, 1, 'big') RETURNING code;"),
    (None, "INSERT INTO {t}_notes VALUES (3, 999, 'orphan');"),
    (None, "ALTER TABLE {t}_notes ALTER COLUMN ref TYPE bigint;"),
    (None, "INSERT INTO {t}_notes VALUES (3, 5000000000, 'n3') RETURNING id;"),
    (None, "DELETE FROM {t} WHERE id = 20;"),
    ("f", "DELETE FROM {t} WHERE code = 20;"),
    (None, "ALTER TABLE {t} ALTER COLUMN town_id TYPE bigint;"),
    ("f", "INSERT INTO {t} VALUES (1001, 10010, 99, 'f');"),
    ("f", "INSERT INTO {t} VALUES (1001, 10010, 2, 'f') RETURNING pg_typeof(town_id);"),
    (None, "ALTER TABLE {t}_towns ALTER COLUMN id TYPE bigint;"),
    (None, "DELETE FROM {t}_towns WHERE id = 3;"),
    (None, "ALTER TABLE {t} ALTER COLUMN town_id TYPE text;"),
    (None, "ALTER TABLE {t}_notes ALTER COLUMN ref TYPE text USING ref::text;"),
    (None, "INSERT INTO {t} VALUES (21, 210, 98, 'x');"),
    (None, "INSERT INTO {t} VALUES (21, 210, 4, 'x') RETURNING pg_typeof(code), pg_typeof(town_id);"),
    (None, "SELECT id, ref, pg_typeof(ref) FROM {t}_notes ORDER BY id;"),
]


COST_ROWS = 8000
COST_LIMIT = 10.0
COST_DEFERRABLE = ""


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_exclusion_cost.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_plain_key_type(cluster: "rb.Cluster") -> None:
    flat_twin.flat_twin(cluster, "", MIXED, [""], PLAIN_KEY_TYPE, 3,
                   "statements that change the type of the columns of foreign keys between an enabled table and plain tables, and writes against those keys")


def timed(cluster: "rb.Cluster", sql: str, branch: str | None) -> float:
    started = time.monotonic()
    cluster.ok(sql, branch)
    return time.monotonic() - started


def check_exclusion_cost(cluster: "rb.Cluster") -> None:
    rows = COST_ROWS
    cluster.ok("ALTER SYSTEM SET autovacuum = off;\nSELECT pg_reload_conf();\nCREATE EXTENSION pg_rowbranch;\n")
    for table in ("spans", "plain_spans"):
        cluster.ok(f"CREATE TABLE {table} (id int PRIMARY KEY, r int4range NOT NULL, note text, "
                   f"CONSTRAINT {table}_apart EXCLUDE USING gist (r WITH &&){COST_DEFERRABLE});\n"
                   f"INSERT INTO {table} SELECT k, int4range(k * 10, k * 10 + 5), 'main' FROM generate_series(1, {2 * rows}) k;\n")
    cluster.ok("SELECT rowbranch.enable('spans');\nSELECT rowbranch.create_branch('g');\nSELECT rowbranch.create_branch('h');\n")
    problems: list[str] = []
    figures: list[str] = []
    for state, branch, first in (("without statistics", "g", 2 * rows), ("after ANALYZE", "h", 2 * rows)):
        if state == "after ANALYZE":
            cluster.ok("DELETE FROM plain_spans WHERE note = 'branch';\nANALYZE spans;\nANALYZE plain_spans;\n")
        insert = ("INSERT INTO {table} SELECT k, int4range(k * 10, k * 10 + 5), 'branch' "
                  f"FROM generate_series({first + 1}, {first + rows}) k;")
        plain = timed(cluster, insert.format(table="plain_spans"), None)
        enabled = timed(cluster, insert.format(table="spans"), branch)
        ratio = enabled / plain
        figures.append(f"{state}: {enabled * 1000:.0f} ms on branch {branch} against {plain * 1000:.0f} ms on a plain table, {ratio:.1f} times")
        if ratio > COST_LIMIT:
            rb.time_problem(problems, f"{state}, an INSERT of {rows} rows on branch {branch}, which inherits {2 * rows} rows, took {enabled * 1000:.0f} ms, "
                            f"{ratio:.1f} times the {plain * 1000:.0f} ms of the same INSERT into a plain table that holds {2 * rows} rows "
                            f"(limit {COST_LIMIT:.0f} times)")
        inherited = cluster.run("INSERT INTO spans VALUES (9000001, '[12,13)', 'x');", branch)
        own = cluster.run(f"INSERT INTO spans VALUES (9000002, int4range({(first + 5) * 10 + 1}, {(first + 5) * 10 + 2}), 'x');", branch)
        batch = cluster.run(f"INSERT INTO spans SELECT 9000010 + k, int4range({(first + rows) * 10 + 100} + k * 10, {(first + rows) * 10 + 105} + k * 10), 'x' "
                            f"FROM generate_series(1, 50) k UNION ALL SELECT 9000099, int4range({rows * 10 + 1}, {rows * 10 + 2}), 'x';", branch)
        free = cluster.run("INSERT INTO spans VALUES (9000003, '[6,8)', 'x') RETURNING id;", branch)
        for what, got, wanted in (("a row that overlaps an inherited row", inherited.error, "23P01"),
                                  ("a row that overlaps a row the branch inserted", own.error, "23P01"),
                                  ("51 rows of which the last overlaps an inherited row", batch.error, "23P01"),
                                  ("a row that overlaps nothing", free.error, None)):
            if got != wanted:
                problems.append(f"{state}, on branch {branch} an INSERT of {what} gave {got or 'no error'}, expected {wanted or 'no error'}")
        count = cluster.ok("SELECT count(*) FROM spans;", branch)
        if count != [[str(3 * rows + 1)]]:
            problems.append(f"{state}, branch {branch} holds {count[0][0]} rows, expected {3 * rows + 1}")
    print("exclusion_cost: " + "; ".join(figures))
    rb.expect(not problems, f"{len(problems)} problems with INSERT on a branch under an exclusion constraint: " + "; ".join(problems))


CHECKS = {
    "plain_key_type": check_plain_key_type,
    "exclusion_cost": check_exclusion_cost,
}

if __name__ == "__main__":
    sys.exit(main())
