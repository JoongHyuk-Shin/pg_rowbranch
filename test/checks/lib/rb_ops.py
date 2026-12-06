import statistics
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_tables as tables


as_role = tables.as_role


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_ops.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_create_index(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, code text);\n"
               "CREATE INDEX items_code_old ON items (code);\n"
               "INSERT INTO items SELECT g, 'v' || g, 'c' || g FROM generate_series(1, 100000) g;\nCREATE ROLE other;\n"
               "SELECT rowbranch.enable('items');\nSELECT rowbranch.create_branch('f');\nSELECT rowbranch.create_branch('g');")
    cluster.ok("UPDATE items SET val = 'on-f' WHERE id = 500; INSERT INTO items VALUES (100001, 'new-f', 'cf');", "f")
    cluster.ok("VACUUM ANALYZE;")
    lookups = ("DO $$ DECLARE n bigint; BEGIN FOR k IN 1..20 LOOP SELECT count(*) INTO n FROM items WHERE val = 'v' || (k * 4001); "
               "END LOOP; END $$")
    before = statistics.median(rb.timed(cluster, lookups, "f") for _ in range(3))
    cluster.fails(as_role("other", "CREATE INDEX items_val ON items (val);"), "42501")
    cluster.ok("CREATE INDEX items_val ON items (val);")
    cluster.fails("CREATE INDEX items_val ON items (val);", "42P07")
    cluster.ok("VACUUM ANALYZE;")
    after = statistics.median(rb.timed(cluster, lookups, "f") for _ in range(3))
    rb.expect_time(after * 5 <= before, f"20 lookups by val on f took {after:.1f} ms after CREATE INDEX on that column against {before:.1f} ms before "
                                   f"(target: at most a fifth)")
    rb.expect_equal(cluster.ok("SELECT id FROM items WHERE val = 'on-f';", "f"), [["500"]], "a lookup on f through the new index")
    rb.expect_equal(cluster.ok("SELECT id FROM items WHERE val = 'on-f';"), [], "the same lookup on main")
    rb.expect_equal(cluster.ok("SELECT id FROM items WHERE val = 'v500';", "g"), [["500"]], "a lookup of the inherited value on g")

    cluster.ok("UPDATE items SET code = 'dup' WHERE id = 1;", "f")
    cluster.ok("UPDATE items SET code = 'dup' WHERE id = 2;", "g")
    cluster.ok("CREATE UNIQUE INDEX items_code_u ON items (code);")
    cluster.fails("UPDATE items SET code = 'dup' WHERE id = 3;", "23505", "f")
    cluster.fails("INSERT INTO items VALUES (200000, 'x', 'c7');", "23505", "f")
    cluster.fails("UPDATE items SET code = 'dup' WHERE id = 3;", "23505", "g")
    cluster.ok("UPDATE items SET code = 'dup' WHERE id = 3;")
    cluster.ok("UPDATE items SET code = 'c7-moved' WHERE id = 7; INSERT INTO items VALUES (200000, 'x', 'c7');", "f")
    cluster.ok("SELECT rowbranch.create_branch('k');")
    cluster.fails("INSERT INTO items VALUES (200001, 'y', 'dup');", "23505", "k")
    cluster.ok("INSERT INTO items VALUES (200001, 'y', 'free');", "k")

    cluster.ok("UPDATE items SET val = 'same' WHERE id IN (10, 11);", "g")
    cluster.fails("CREATE UNIQUE INDEX items_val_u ON items (val);", "23505")
    cluster.ok("UPDATE items SET val = 'same' WHERE id = 12;", "g")
    cluster.ok("CREATE UNIQUE INDEX items_val_u ON items (val, id);")
    cluster.fails("DROP INDEX items_pkey;", "2BP01")
    cluster.fails(as_role("other", "DROP INDEX items_code_u;"), "42501")
    cluster.ok("DROP INDEX items_code_u;")
    cluster.ok("UPDATE items SET code = 'dup' WHERE id = 4;", "f")
    cluster.ok("DROP INDEX items_code_old;")
    cluster.fails("DROP INDEX items_code_old;", "42704")
    cluster.ok("DROP INDEX IF EXISTS items_code_old;")
    cluster.ok("DROP INDEX items_val, items_val_u;")
    rb.expect_equal(cluster.ok("SELECT id, val, code FROM items WHERE id IN (1, 3, 4, 7, 500, 100001, 200000) ORDER BY id;", "f"),
                    [["1", "v1", "dup"], ["3", "v3", "c3"], ["4", "v4", "dup"], ["7", "v7", "c7-moved"], ["500", "on-f", "c500"],
                     ["100001", "new-f", "cf"], ["200000", "x", "c7"]], "rows on f at the end")
    rb.expect_equal(cluster.ok("SELECT count(*), count(DISTINCT code) FROM items;"), [["100000", "100000"]], "rows and codes on main at the end")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM items WHERE val = 'same';", "g"), [["3"]], "rows on g holding the repeated value at the end")


CHECKS = {
    "create_index": check_create_index,
}


if __name__ == "__main__":
    sys.exit(main())
