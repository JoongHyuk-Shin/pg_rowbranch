import importlib.util
import sys
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


win5 = load("rb_win5")
last = load("rb_last")
rb = win5.rb

SLICE = 300
ROUNDS = 5
HALF = win5.ROWS // 2
FIRST_UPDATE = f"{SLICE} UPDATE statements by primary key, each of a row nobody wrote since the branch was made"
AGAIN_UPDATE = f"{SLICE} UPDATE statements by primary key of the rows the statements before changed"
DELETES = f"{SLICE} DELETE statements by primary key, each of a row nobody wrote since the branch was made"
KEYED_LIMITS = {FIRST_UPDATE: {"main": 5.0, "f": 6.0}, AGAIN_UPDATE: {"main": 5.0, "f": 6.0}, DELETES: {"main": 5.0, "f": 6.0}}
FINGERPRINT = "SELECT count(*), sum(n - id), count(*) FILTER (WHERE val = 'again') FROM {table} WHERE id BETWEEN {low} AND {high};"

KENNEL = ("CREATE TABLE owners{x} (id int PRIMARY KEY, name text NOT NULL);\n"
          "CREATE TABLE pets{x} (id int PRIMARY KEY, owner_id int, name text NOT NULL);\n")
KENNEL_ROWS = ("INSERT INTO owners{x} SELECT k, 'owner' || k FROM generate_series(1, 6) k;\n"
               "INSERT INTO pets{x} VALUES (1, 1, 'p1'), (2, 2, 'p2'), (3, 3, 'p3'), (4, NULL, 'stray'), (5, 5, 'p5');\n")
ADD_KEY = "ALTER TABLE pets{x} ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners{x} (id) NOT VALID;"
VALIDATE_KEY = "ALTER TABLE pets{x} VALIDATE CONSTRAINT pets_owner_fk;"


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_mon.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    library, check = CHECKS[name]
    cluster = library.Cluster(with_extension=True)
    try:
        cluster.open()
        check(cluster)
    except (win5.rb.JudgeFailure, last.rb.JudgeFailure) as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_keyed_writes(cluster: "rb.Cluster") -> None:
    shapes = {
        FIRST_UPDATE: lambda table, first, folder: "".join(f"UPDATE {table} SET n = n + 1 WHERE id = {key};\n" for key in keys_of(first, 1)),
        AGAIN_UPDATE: lambda table, first, folder: "".join(f"UPDATE {table} SET val = 'again' WHERE id = {key};\n" for key in keys_of(first, 1)),
        DELETES: lambda table, first, folder: "".join(f"DELETE FROM {table} WHERE id = {key};\n" for key in keys_of(first, 501)),
    }
    win5.prepare(cluster)
    fresh = "right after VACUUM ANALYZE"
    grown = f"after {win5.BULK} more rows were inserted there in one statement"
    states = {fresh: win5.timed_rounds(cluster, shapes, range(0, ROUNDS), fresh)}
    for _, table, branch, offset in win5.TARGETS:
        cluster.ok(f"INSERT INTO {table} SELECT g, 'grown', g FROM generate_series({900000000 + offset}, {900000000 + offset + win5.BULK - 1}) g;", branch)
    states[grown] = win5.timed_rounds(cluster, shapes, range(ROUNDS, 2 * ROUNDS), grown)
    expect_same_rows(cluster)
    win5.expect_within(states, KEYED_LIMITS, f"sent one by one in one session to a table of {win5.ROWS} rows at the start")


def keys_of(first: int, start: int) -> range:
    number, offset = first // 10000000 - 1, first % 10000000
    low = start + 1000 * number + (HALF if offset else 0)
    return range(low, low + SLICE)


def expect_same_rows(cluster: "rb.Cluster") -> None:
    touched = 2 * ROUNDS * SLICE
    written = cluster.ok(FINGERPRINT.format(table="items_p", low=1, high=HALF))
    untouched = cluster.ok(FINGERPRINT.format(table="items_p", low=HALF + 1, high=win5.ROWS))
    rb.expect_equal(untouched, [[str(HALF), "0", "0"]], "rows of the plain table outside the keys the timed statements name")
    rb.expect_equal(written, [[str(HALF - touched), str(touched), str(touched)]], "rows of the plain table after the timed statements")
    for branch, low, high, expected, what in (
            (None, 1, HALF, written, "rows of main that the timed statements on main wrote"),
            (None, HALF + 1, win5.ROWS, untouched, "rows of main with the keys that only f wrote"),
            ("f", HALF + 1, win5.ROWS, written, "rows of f that the timed statements on f wrote"),
            ("f", 1, HALF, untouched, "rows of f with the keys that only main wrote after f was made")):
        rb.expect_equal(cluster.ok(FINGERPRINT.format(table="items", low=low, high=high), branch), expected, what)
    rb.expect_equal(cluster.ok("SELECT op, count(*) FROM rowbranch.diff('f') GROUP BY op ORDER BY op;"),
                    [["delete", str(touched)], ["insert", str(win5.BULK)], ["update", str(touched)]], "diff of f after the timed statements")


def check_fkey_not_valid(cluster: "last.rb.Cluster") -> None:
    family = last.Family(cluster, ["owners", "pets"], KENNEL, KENNEL_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "INSERT INTO pets{x} VALUES (10, 99, 'no owner') RETURNING id;")
    family.write("main", "DELETE FROM owners{x} WHERE id = 5 RETURNING id;")
    family.ddl(ADD_KEY)
    family.ddl(ADD_KEY)
    for number, branch in enumerate(("main", "f", "g")):
        checked_writes(family, branch, 20 + 10 * number)
    family.compare("after ADD CONSTRAINT ... FOREIGN KEY ... NOT VALID and the writes it checks")
    family.ddl(VALIDATE_KEY)
    family.write("main", "UPDATE pets{x} SET owner_id = NULL WHERE id = 5 RETURNING id;")
    family.ddl(VALIDATE_KEY)
    family.write("f", "DELETE FROM pets{x} WHERE id = 10 RETURNING id;")
    family.ddl(VALIDATE_KEY)
    family.ddl(VALIDATE_KEY)
    family.ddl("ALTER TABLE pets{x} VALIDATE CONSTRAINT no_such_key;")
    for number, branch in enumerate(("main", "f", "g")):
        checked_writes(family, branch, 60 + 10 * number)
    family.compare("after VALIDATE CONSTRAINT went through")
    family.branch("h")
    family.write("h", "INSERT INTO owners{x} VALUES (90, 'late owner') RETURNING id;")
    family.write("h", "INSERT INTO pets{x} VALUES (91, 90, 'late pet') RETURNING id;")
    family.write("h", "INSERT INTO pets{x} VALUES (92, 404, 'bad') RETURNING id;")
    family.write("h", "DELETE FROM pets{x} WHERE id = 3 RETURNING id;")
    family.write("h", "DELETE FROM owners{x} WHERE id = 3 RETURNING id;")
    family.merge("h")
    family.branch("k")
    family.write("k", "INSERT INTO pets{x} VALUES (95, 90, 'second pet') RETURNING id;")
    family.write("main", "DELETE FROM pets{x} WHERE id = 91 RETURNING id;")
    family.write("main", "DELETE FROM owners{x} WHERE id = 90 RETURNING id;")
    family.merge("k", refused="23503")
    family.compare("after a merge that keeps the key and one that would break it")
    family.ddl("ALTER TABLE pets{x} DROP CONSTRAINT pets_owner_fk;")
    family.write("g", "INSERT INTO pets{x} VALUES (99, 404, 'free again') RETURNING id;")
    family.compare("at the end")
    family.finish("ADD CONSTRAINT ... FOREIGN KEY ... NOT VALID between enabled tables, the writes it checks, VALIDATE CONSTRAINT while a branch "
                  "still breaks the key and after none does, merge under the validated key, and DROP CONSTRAINT")


def checked_writes(family: "last.Family", branch: str, first: int) -> None:
    family.write(branch, f"INSERT INTO pets{{x}} VALUES ({first}, 77, 'bad') RETURNING id;")
    family.write(branch, f"INSERT INTO pets{{x}} VALUES ({first + 1}, 1, 'good') RETURNING id;")
    family.write(branch, "UPDATE pets{x} SET owner_id = 78 WHERE id = 1 RETURNING id;")
    family.write(branch, "UPDATE pets{x} SET name = name || '!' WHERE id = 5 RETURNING id, owner_id;")
    family.write(branch, f"UPDATE pets{{x}} SET owner_id = 2 WHERE id = {first + 1} RETURNING id;")
    family.write(branch, "DELETE FROM owners{x} WHERE id = 2 RETURNING id;")
    family.write(branch, "UPDATE owners{x} SET id = 12 WHERE id = 1 RETURNING id;")
    family.write(branch, "DELETE FROM owners{x} WHERE id = 6 RETURNING id;")
    family.write(branch, f"INSERT INTO owners{{x}} VALUES (6, 'owner6 again') RETURNING id;")


CHECKS = {
    "keyed_writes": (win5.rb, check_keyed_writes),
    "fkey_not_valid": (last.rb, check_fkey_not_valid),
}

if __name__ == "__main__":
    sys.exit(main())
