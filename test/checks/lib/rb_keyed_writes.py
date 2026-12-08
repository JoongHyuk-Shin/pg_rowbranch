import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_inserts as inserts


SLICE = 300
ROUNDS = 5
HALF = inserts.ROWS // 2
FIRST_UPDATE = f"{SLICE} UPDATE statements by primary key, each of a row nobody wrote since the branch was made"
AGAIN_UPDATE = f"{SLICE} UPDATE statements by primary key of the rows the statements before changed"
DELETES = f"{SLICE} DELETE statements by primary key, each of a row nobody wrote since the branch was made"
KEYED_LIMITS = {FIRST_UPDATE: {"main": 5.0, "f": 6.0}, AGAIN_UPDATE: {"main": 5.0, "f": 6.0}, DELETES: {"main": 5.0, "f": 6.0}}
FINGERPRINT = "SELECT count(*), sum(n - id), count(*) FILTER (WHERE val = 'again') FROM {table} WHERE id BETWEEN {low} AND {high};"


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_keyed_writes.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    library, check = CHECKS[name]
    cluster = library.Cluster(with_extension=True)
    try:
        cluster.open()
        check(cluster)
    except rb.CheckFailure as failure:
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
    inserts.prepare(cluster)
    fresh = "right after VACUUM ANALYZE"
    grown = f"after {inserts.BULK} more rows were inserted there in one statement"
    states = {fresh: inserts.timed_rounds(cluster, shapes, range(0, ROUNDS), fresh)}
    for _, table, branch, offset in inserts.TARGETS:
        cluster.ok(f"INSERT INTO {table} SELECT g, 'grown', g FROM generate_series({900000000 + offset}, {900000000 + offset + inserts.BULK - 1}) g;", branch)
    states[grown] = inserts.timed_rounds(cluster, shapes, range(ROUNDS, 2 * ROUNDS), grown)
    expect_same_rows(cluster)
    inserts.expect_within(states, KEYED_LIMITS, f"sent one by one in one session to a table of {inserts.ROWS} rows at the start")


def keys_of(first: int, start: int) -> range:
    number, offset = first // 10000000 - 1, first % 10000000
    low = start + 1000 * number + (HALF if offset else 0)
    return range(low, low + SLICE)


def expect_same_rows(cluster: "rb.Cluster") -> None:
    touched = 2 * ROUNDS * SLICE
    written = cluster.ok(FINGERPRINT.format(table="items_p", low=1, high=HALF))
    untouched = cluster.ok(FINGERPRINT.format(table="items_p", low=HALF + 1, high=inserts.ROWS))
    rb.expect_equal(untouched, [[str(HALF), "0", "0"]], "rows of the plain table outside the keys the timed statements name")
    rb.expect_equal(written, [[str(HALF - touched), str(touched), str(touched)]], "rows of the plain table after the timed statements")
    for branch, low, high, expected, what in (
            (None, 1, HALF, written, "rows of main that the timed statements on main wrote"),
            (None, HALF + 1, inserts.ROWS, untouched, "rows of main with the keys that only f wrote"),
            ("f", HALF + 1, inserts.ROWS, written, "rows of f that the timed statements on f wrote"),
            ("f", 1, HALF, untouched, "rows of f with the keys that only main wrote after f was made")):
        rb.expect_equal(cluster.ok(FINGERPRINT.format(table="items", low=low, high=high), branch), expected, what)
    rb.expect_equal(cluster.ok("SELECT op, count(*) FROM rowbranch.diff('f') GROUP BY op ORDER BY op;"),
                    [["delete", str(touched)], ["insert", str(inserts.BULK)], ["update", str(touched)]], "diff of f after the timed statements")


CHECKS = {
    "keyed_writes": (rb, check_keyed_writes),
}

if __name__ == "__main__":
    sys.exit(main())
