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


twins = load("rb_win4b")
rb = twins.rb

NOW = "SELECT extract(epoch FROM clock_timestamp());\n"
DIAGNOSTICS = ("CREATE FUNCTION failure_of(statement text) RETURNS text LANGUAGE plpgsql AS $$\n"
               "DECLARE code text; said text; in_schema text; in_table text; in_column text; by_constraint text;\n"
               "BEGIN\n  EXECUTE statement;\n  RETURN 'no error';\nEXCEPTION WHEN OTHERS THEN\n"
               "  GET STACKED DIAGNOSTICS code = RETURNED_SQLSTATE, said = MESSAGE_TEXT, in_schema = SCHEMA_NAME, in_table = TABLE_NAME, "
               "in_column = COLUMN_NAME, by_constraint = CONSTRAINT_NAME;\n"
               "  RETURN format('%s schema=%s table=%s column=%s constraint=%s message=%s', code, in_schema, in_table, in_column, by_constraint, said);\n"
               "END $$;\n")
SHOP = ("CREATE TABLE {t} (id int PRIMARY KEY, sku text NOT NULL UNIQUE, qty int CHECK (qty >= 0), CONSTRAINT {t}_sane CHECK (qty < 1000000));\n"
        "CREATE TABLE {t}_kid (id int PRIMARY KEY, parent int NOT NULL REFERENCES {t}, note text);\n"
        "INSERT INTO {t} VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3);\nINSERT INTO {t}_kid VALUES (1, 1, 'k1');\n")


def failing(statement: str) -> str:
    return "SELECT replace(failure_of($q$" + statement + "$q$), '{t}', 'T');"


SHOP_STATEMENTS = [
    "UPDATE {t} SET qty = 30 WHERE id = 3 RETURNING id;",
    "INSERT INTO {t} VALUES (4, 'd', 4) RETURNING id;",
    failing("INSERT INTO {t} VALUES (1, 'again', 1)"),
    failing("INSERT INTO {t} VALUES (4, 'again', 1)"),
    failing("INSERT INTO {t} VALUES (9, 'a', 1)"),
    failing("INSERT INTO {t} VALUES (9, 'd', 1)"),
    failing("UPDATE {t} SET id = 2 WHERE id = 3"),
    failing("UPDATE {t} SET sku = 'a' WHERE id = 2"),
    failing("INSERT INTO {t} (id, sku) VALUES (10, 'j'), (10, 'k')"),
    failing("INSERT INTO {t} VALUES (1, 'again', 1) ON CONFLICT (sku) DO NOTHING"),
    failing("INSERT INTO {t} VALUES (9, 'z', -1)"),
    failing("UPDATE {t} SET qty = 2000000 WHERE id = 2"),
    failing("INSERT INTO {t} VALUES (9, NULL, 1)"),
    failing("UPDATE {t} SET sku = NULL WHERE id = 2"),
    failing("INSERT INTO {t}_kid VALUES (2, 777, 'x')"),
    failing("UPDATE {t}_kid SET parent = 777 WHERE id = 1"),
    failing("INSERT INTO {t}_kid VALUES (3, NULL, 'x')"),
    failing("DELETE FROM {t} WHERE id = 1"),
    failing("UPDATE {t} SET id = 50 WHERE id = 1"),
    "CREATE UNIQUE INDEX {t}_qty_idx ON {t} (qty);",
    failing("UPDATE {t} SET qty = 1 WHERE id = 2"),
    "ALTER TABLE {t} ADD CONSTRAINT {t}_qty_low CHECK (qty < 500);",
    failing("INSERT INTO {t} VALUES (9, 'z', 600)"),
    "SELECT id, sku, qty FROM {t} ORDER BY id;",
    "SELECT id, parent FROM {t}_kid ORDER BY id;",
]
DEPOT = "CREATE TABLE {t} (id int PRIMARY KEY, sku text NOT NULL, qty int);\nINSERT INTO {t} VALUES (1, 'a', 1), (2, 'b', 2);\n"
DEPOT_STATEMENTS = [
    "ALTER TABLE {t} ADD COLUMN later int CHECK (later > 0);",
    "INSERT INTO {t} (id, sku, later) VALUES (9, 'z', -1);",
    "ALTER TABLE {t} DROP CONSTRAINT {t}_later_check;",
    "INSERT INTO {t} (id, sku, later) VALUES (9, 'z', -1) RETURNING id, later;",
    "ALTER TABLE {t} ADD COLUMN lo int CHECK (lo > 0) CHECK (lo < 10);",
    "ALTER TABLE {t} DROP CONSTRAINT {t}_lo_check1;",
    "INSERT INTO {t} (id, sku, lo) VALUES (10, 'y', 50) RETURNING id, lo;",
    "INSERT INTO {t} (id, sku, lo) VALUES (11, 'x', 0);",
    "ALTER TABLE {t} ADD COLUMN IF NOT EXISTS lo int CHECK (lo > 5);",
    "ALTER TABLE {t} ADD CONSTRAINT {t}_lo_check1 CHECK (lo < 100);",
    "ALTER TABLE {t} ADD CONSTRAINT {t}_lo_check CHECK (lo < 100);",
    "INSERT INTO {t} (id, sku, lo) VALUES (12, 'w', 200);",
    "ALTER TABLE {t} ADD COLUMN a1 int CHECK (a1 > 0), ADD COLUMN a2 int DEFAULT 3 CHECK (a2 > 0);",
    "ALTER TABLE {t} DROP CONSTRAINT {t}_a1_check, DROP CONSTRAINT {t}_a2_check;",
    "INSERT INTO {t} (id, sku, a1, a2) VALUES (13, 'v', -1, -1) RETURNING id, a1, a2;",
    "ALTER TABLE {t} ADD COLUMN named int CONSTRAINT {t}_positive CHECK (named > 0);",
    "ALTER TABLE {t} DROP CONSTRAINT {t}_positive;",
    "CREATE TABLE {t}_kid (id int PRIMARY KEY);\nINSERT INTO {t}_kid VALUES (1);",
    "ALTER TABLE {t}_kid ADD COLUMN bad int DEFAULT 999 REFERENCES {t};",
    "ALTER TABLE {t}_kid ADD COLUMN parent int DEFAULT 1 REFERENCES {t};",
    "ALTER TABLE {t}_kid ADD COLUMN other int REFERENCES {t} (id);",
    "INSERT INTO {t}_kid VALUES (2, 2, 2) RETURNING *;",
    "INSERT INTO {t}_kid VALUES (3, 777, NULL);",
    "INSERT INTO {t}_kid VALUES (4, 2, 777);",
    "DELETE FROM {t} WHERE id = 1;",
    "DELETE FROM {t} WHERE id = 9 RETURNING id;",
    "INSERT INTO {t}_kid VALUES (5, 9, NULL);",
    "ALTER TABLE {t}_kid DROP CONSTRAINT {t}_kid_parent_fkey;",
    "DELETE FROM {t} WHERE id = 1 RETURNING id;",
    "DELETE FROM {t} WHERE id = 2;",
    "ALTER TABLE {t}_kid DROP CONSTRAINT {t}_kid_other_fkey;",
    "DELETE FROM {t} WHERE id = 2 RETURNING id;",
    "SELECT id, sku, qty, later, lo, a1, a2, named FROM {t} ORDER BY id;",
    "SELECT * FROM {t}_kid ORDER BY id;",
]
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
        print(f"usage: rb_win5.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_error_names(cluster: "rb.Cluster") -> None:
    names = ("shop", "shop_m", "shop_f_plain", "shop_m_plain")
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + DIAGNOSTICS + "".join(SHOP.format(t=name) for name in names))
    enable_all(cluster, ("shop", "shop_kid", "shop_m", "shop_m_kid"))
    differences = twins.twin_differences(cluster, SHOP_STATEMENTS, (("shop", "shop_f_plain", "f"), ("shop_m", "shop_m_plain", None)))
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {2 * len(SHOP_STATEMENTS)} statements, most of them refused writes "
              "whose SQLSTATE, schema, table, column and constraint names and message are compared: " + "; ".join(differences))


def check_add_column_names(cluster: "rb.Cluster") -> None:
    names = ("depot", "depot_m", "depot_f_plain", "depot_m_plain")
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + "".join(DEPOT.format(t=name) for name in names))
    enable_all(cluster, ("depot", "depot_m"))
    differences = twins.twin_differences(cluster, DEPOT_STATEMENTS, (("depot", "depot_f_plain", "f"), ("depot_m", "depot_m_plain", None)))
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {2 * len(DEPOT_STATEMENTS)} statements around ADD COLUMN with CHECK "
              "on an enabled table and ADD COLUMN with REFERENCES <enabled table> on a plain one: " + "; ".join(differences))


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
    "error_names": check_error_names,
    "add_column_names": check_add_column_names,
}

if __name__ == "__main__":
    sys.exit(main())
