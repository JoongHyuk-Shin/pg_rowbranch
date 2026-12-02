import importlib.util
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


sessions = load("rb_sessions")
tables = sessions.tables
rb = tables.rb
as_role = tables.as_role

LIBRARY = ("CREATE TABLE authors (id int PRIMARY KEY, name text NOT NULL);\n"
           "CREATE TABLE books (id int PRIMARY KEY, author_id int REFERENCES authors (id), title text NOT NULL);\n"
           "INSERT INTO authors VALUES (1, 'ann'), (2, 'bob'), (3, 'cat'), (4, 'dan');\n"
           "INSERT INTO books VALUES (10, 1, 'first');\n")
AUTHORS = "SELECT id, name FROM authors ORDER BY id;"
BOOKS = "SELECT id, author_id, title FROM books ORDER BY id;"
NOTES = "SELECT * FROM notes ORDER BY id;"
BRANCH_CALLS = ("rowbranch.create_branch(text, text), rowbranch.merge(text), rowbranch.drop_branch(text), rowbranch.diff(text), "
                "rowbranch.conflicts(text), rowbranch.branches()")
UPSERT = "INSERT INTO items VALUES ({key}, '{who}') ON CONFLICT (id) DO UPDATE SET val = items.val || '+{who}'{returning};"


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


def check_merge_fk(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + LIBRARY
               + "SELECT rowbranch.enable('authors');\nSELECT rowbranch.enable('books');\nSELECT rowbranch.create_branch('g');")
    cluster.ok("INSERT INTO authors VALUES (5, 'eve'); INSERT INTO books VALUES (15, 5, 'by eve');", "g")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('g');"), [["2"]], "rows applied by a merge that brings an author and a book of that author")
    rb.expect_equal(cluster.ok(BOOKS), [["10", "1", "first"], ["15", "5", "by eve"]], "books on main after that merge")

    cluster.ok("INSERT INTO books VALUES (11, 2, 'on g');", "g")
    cluster.ok("DELETE FROM authors WHERE id = 2;")
    refused(cluster, "g", "a book on g of an author that main deleted", 1)
    cluster.ok("UPDATE books SET author_id = 1 WHERE id = 11;", "g")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('g');"), [["1"]], "rows applied once the book on g names an author main still has")
    rb.expect_equal(cluster.ok(BOOKS), [["10", "1", "first"], ["11", "1", "on g"], ["15", "5", "by eve"]], "books on main after that merge")

    cluster.ok("DELETE FROM authors WHERE id = 3;", "g")
    cluster.ok("INSERT INTO books VALUES (12, 3, 'on main');")
    refused(cluster, "g", "g deleted an author that a book on main has referenced since", 1)
    cluster.ok("DELETE FROM books WHERE id = 12;")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('g');"), [["1"]], "rows applied once main no longer references the author g deleted")
    rb.expect_equal(cluster.ok(AUTHORS), [["1", "ann"], ["4", "dan"], ["5", "eve"]], "authors on main after that merge")

    cluster.ok("UPDATE authors SET id = 40 WHERE id = 4;", "g")
    cluster.ok("INSERT INTO books VALUES (13, 4, 'refers to 4');")
    refused(cluster, "g", "g changed the key of an author that a book on main has referenced since", 2)
    cluster.ok("UPDATE authors SET id = 4 WHERE id = 40;", "g")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('g');"), [["0"]], "rows applied once g put the key back")
    rb.expect_equal(cluster.ok(AUTHORS), [["1", "ann"], ["4", "dan"], ["5", "eve"]], "authors on main at the end")
    rb.expect_equal(cluster.ok(BOOKS), [["10", "1", "first"], ["11", "1", "on g"], ["13", "4", "refers to 4"], ["15", "5", "by eve"]],
                    "books on main at the end")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM books b WHERE author_id IS NOT NULL AND NOT EXISTS "
                               "(SELECT 1 FROM authors a WHERE a.id = b.author_id);"), [["0"]], "books on main without their author")


def refused(cluster: "rb.Cluster", branch: str, why: str, diff_rows: int) -> None:
    before = [cluster.ok(AUTHORS), cluster.ok(BOOKS), cluster.ok(AUTHORS, branch), cluster.ok(BOOKS, branch)]
    statement = cluster.run(f"SELECT rowbranch.merge('{branch}');")
    rb.expect_equal(statement.error, "23503", f"SQLSTATE of merge('{branch}') when {why}")
    after = [cluster.ok(AUTHORS), cluster.ok(BOOKS), cluster.ok(AUTHORS, branch), cluster.ok(BOOKS, branch)]
    rb.expect_equal(after, before, f"authors and books on main and on {branch} after the refused merge ({why})")
    rb.expect_equal(cluster.ok(f"SELECT count(*) FROM rowbranch.diff('{branch}');"), [[str(diff_rows)]],
                    f"rows in diff('{branch}') after the refused merge ({why})")


def check_drop_table(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + rb.ITEMS + "\nINSERT INTO items VALUES (1, 'a'), (2, 'b');\n"
               "CREATE TABLE notes (id int PRIMARY KEY, body text NOT NULL);\nINSERT INTO notes VALUES (1, 'n1'), (2, 'n2');\n"
               "CREATE ROLE other;\nGRANT SELECT ON notes TO other;\n"
               "SELECT rowbranch.enable('items');\nSELECT rowbranch.enable('notes');\nSELECT rowbranch.create_branch('f');\n"
               "CREATE VIEW item_names AS SELECT val FROM items;")
    cluster.ok("UPDATE notes SET body = 'f1' WHERE id = 1; INSERT INTO notes VALUES (3, 'f3'); UPDATE items SET val = 'B' WHERE id = 2;", "f")
    notes_on_f = [["1", "f1"], ["2", "n2"], ["3", "f3"]]
    cluster.ok("BEGIN; DROP TABLE notes; ROLLBACK;")
    rb.expect_equal(cluster.ok(NOTES), [["1", "n1"], ["2", "n2"]], "notes on main after a DROP TABLE that was rolled back")
    rb.expect_equal(cluster.ok(NOTES, "f"), notes_on_f, "notes on f after a DROP TABLE that was rolled back")
    cluster.fails(as_role("other", "DROP TABLE notes;"), "42501")
    cluster.fails("DROP TABLE items;", "2BP01")
    rb.expect_equal(cluster.items("f"), [(1, "a"), (2, "B")], "items on f after a DROP TABLE refused because a view needs the table")
    rb.expect_equal(cluster.ok(NOTES, "f"), notes_on_f, "notes on f before DROP TABLE")

    cluster.ok("DROP TABLE notes;")
    cluster.fails("SELECT * FROM notes;", "42P01")
    cluster.fails("SELECT * FROM notes;", "42P01", "f")
    rb.expect_equal(cluster.ok("SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('f');"), [["items", "2", "update"]],
                    "diff of f after DROP TABLE of another table it had written")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.conflicts('f');"), [["0"]], "conflicts of f after DROP TABLE")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["1"]], "rows applied by merging f after DROP TABLE")
    rb.expect_equal(cluster.items(), [(1, "a"), (2, "B")], "items on main after that merge")
    cluster.ok("SELECT rowbranch.create_branch('h');")
    cluster.ok("INSERT INTO items VALUES (3, 'c');", "h")
    rb.expect_equal(cluster.items("h"), [(1, "a"), (2, "B"), (3, "c")], "items on a branch made after DROP TABLE")

    cluster.ok("CREATE TABLE notes (id int PRIMARY KEY, body text NOT NULL, extra int);\nINSERT INTO notes VALUES (7, 'fresh', 1);")
    rb.expect_equal(cluster.ok(NOTES, "h"), [["7", "fresh", "1"]], "a new plain table with the dropped table's name, read on h")
    cluster.ok("SELECT rowbranch.drop_branch('f');\nSELECT rowbranch.drop_branch('h');\nSELECT rowbranch.enable('notes');\n"
               "SELECT rowbranch.create_branch('k');")
    cluster.ok("INSERT INTO notes VALUES (8, 'on k', 2); UPDATE items SET val = 'K' WHERE id = 1;", "k")
    rb.expect_equal(cluster.ok(NOTES, "k"), [["7", "fresh", "1"], ["8", "on k", "2"]], "the new notes on k after enable()")
    rb.expect_equal(cluster.ok(NOTES), [["7", "fresh", "1"]], "the new notes on main after enable()")

    cluster.ok("DROP TABLE items CASCADE;")
    cluster.fails("SELECT * FROM item_names;", "42P01")
    cluster.fails("SELECT * FROM items;", "42P01", "k")
    rb.expect_equal(cluster.ok("SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('k');"), [["notes", "8", "insert"]],
                    "diff of k after DROP TABLE ... CASCADE of a table it had written")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('k');"), [["1"]], "rows applied by merging k after DROP TABLE ... CASCADE")
    rb.expect_equal(cluster.ok(NOTES), [["7", "fresh", "1"], ["8", "on k", "2"]], "notes on main after that merge")
    cluster.ok("DROP TABLE IF EXISTS items, notes;")
    cluster.fails("SELECT * FROM notes;", "42P01", "k")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.diff('k');"), [["0"]], "diff of k when no enabled table is left")
    cluster.ok("SELECT rowbranch.drop_branch('k');\n" + rb.ITEMS + "\nSELECT rowbranch.enable('items');\nINSERT INTO items VALUES (1, 'again');")
    rb.expect_equal(cluster.items(), [(1, "again")], "a table created and enabled under a dropped table's name")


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


def check_branch_roles(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + rb.ITEMS + "\nINSERT INTO items VALUES (1, 'a'), (2, 'b');\n"
               "CREATE TABLE secrets (id int PRIMARY KEY, body text NOT NULL);\nINSERT INTO secrets VALUES (1, 's1');\n"
               "CREATE ROLE dev;\nCREATE ROLE keeper;\n"
               "GRANT SELECT, INSERT, UPDATE, DELETE ON items TO dev, keeper;\nGRANT SELECT, INSERT, UPDATE, DELETE ON secrets TO keeper;\n"
               "SELECT rowbranch.enable('items');\nSELECT rowbranch.enable('secrets');\n"
               f"GRANT USAGE ON SCHEMA rowbranch TO dev, keeper;\nGRANT EXECUTE ON FUNCTION {BRANCH_CALLS} TO dev, keeper;")
    cluster.ok(as_role("dev", "SELECT rowbranch.create_branch('d1');"))
    branch_list = "SELECT name, coalesce(parent, '-') FROM rowbranch.branches() ORDER BY name;"
    rb.expect_equal(cluster.ok(as_role("dev", branch_list)), [["d1", "main"], ["main", "-"]], "branches() called by a role that is not a superuser")
    cluster.ok(as_role("dev", "UPDATE items SET val = 'B' WHERE id = 2; INSERT INTO items VALUES (3, 'c');"), "d1")
    diff = "SELECT tbl::text, pk ->> 'id', op, coalesce(new_row ->> 'val', new_row ->> 'body') FROM rowbranch.diff('{}') ORDER BY 1, 2;"
    rb.expect_equal(cluster.ok(as_role("dev", diff.format("d1"))), [["items", "2", "update", "B"], ["items", "3", "insert", "c"]],
                    "diff('d1') called by the role that made d1")
    cluster.ok("UPDATE items SET val = 'M' WHERE id = 2;")
    cluster.fails(as_role("dev", "SELECT rowbranch.merge('d1');"), "RB409")
    conflicts = "SELECT tbl::text, pk ->> 'id' FROM rowbranch.conflicts('{}') ORDER BY 1, 2;"
    rb.expect_equal(cluster.ok(as_role("dev", conflicts.format("d1"))), [["items", "2"]], "conflicts('d1') called by the role that made d1")
    cluster.ok(as_role("dev", "UPDATE items SET val = 'M' WHERE id = 2;"), "d1")
    rb.expect_equal(cluster.ok(as_role("dev", "SELECT rowbranch.merge('d1');")), [["2"]], "rows applied by merge('d1') called by that role")
    rb.expect_equal(cluster.items(), [(1, "a"), (2, "M"), (3, "c")], "items on main after that merge")

    cluster.ok(as_role("keeper", "SELECT rowbranch.create_branch('d2');"))
    cluster.ok(as_role("keeper", "UPDATE secrets SET body = 'changed' WHERE id = 1; UPDATE items SET val = 'K' WHERE id = 1;"), "d2")
    rb.expect_equal(cluster.ok(as_role("keeper", diff.format("d2"))), [["items", "1", "update", "K"], ["secrets", "1", "update", "changed"]],
                    "diff('d2') called by a role that may read both tables")
    cluster.fails(as_role("dev", "SELECT * FROM rowbranch.diff('d2');"), "42501")
    cluster.ok("UPDATE secrets SET body = 'main-side' WHERE id = 1;")
    cluster.fails(as_role("dev", "SELECT * FROM rowbranch.conflicts('d2');"), "42501")
    cluster.fails(as_role("dev", "SELECT * FROM secrets;"), "42501", "d2")
    rb.expect_equal(cluster.ok(as_role("keeper", conflicts.format("d2"))), [["secrets", "1"]], "conflicts('d2') called by a role that may read both tables")
    cluster.ok(as_role("keeper", "UPDATE secrets SET body = 'main-side' WHERE id = 1;"), "d2")
    rb.expect_equal(cluster.ok(as_role("keeper", "SELECT rowbranch.merge('d2');")), [["2"]], "rows applied by merge('d2') called by that role")
    rb.expect_equal(cluster.ok(as_role("dev", diff.format("d1"))), [], "diff('d1') called by a role that cannot read every enabled table, when d1 holds no change")
    cluster.fails(as_role("dev", "SELECT rowbranch.merge('nope');"), "RB404")
    cluster.fails(as_role("dev", "SELECT rowbranch.create_branch('x', 'nope');"), "RB404")
    cluster.fails(as_role("dev", "SELECT rowbranch.create_branch('d1');"), "RB400")
    cluster.fails(as_role("dev", "SELECT rowbranch.drop_branch('main');"), "RB400")
    cluster.ok(as_role("dev", "SELECT rowbranch.drop_branch('d1');"))
    cluster.ok(as_role("keeper", "SELECT rowbranch.drop_branch('d2');"))
    rb.expect_equal(cluster.ok(as_role("keeper", branch_list)), [["main", "-"]], "branches() at the end")
    rb.expect_equal(cluster.items(), [(1, "K"), (2, "M"), (3, "c")], "items on main at the end")
    rb.expect_equal(cluster.ok("SELECT id, body FROM secrets;"), [["1", "main-side"]], "secrets on main at the end")


def check_upsert_race(cluster: "rb.Cluster") -> None:
    sessions.start(cluster)
    cluster.ok("DELETE FROM items WHERE id = 1;", "f")
    read = "SELECT val FROM items WHERE id = {};"
    for branch, key in (("f", 50), ("main", 51), ("f", 1), ("f", 2)):
        first, second = (UPSERT.format(key=key, who=who, returning=returning) for who, returning in (("A", ""), ("B", " RETURNING val")))
        expected = "v2+A+B" if key == 2 else "A+B"
        sessions.waited(cluster, branch, first, second, [expected], read.format(key), [[expected]])
    sessions.waited(cluster, "f", "INSERT INTO items VALUES (52, 'A') ON CONFLICT DO NOTHING;",
                    "INSERT INTO items VALUES (52, 'B') ON CONFLICT DO NOTHING RETURNING val;", [], read.format(52), [["A"]])
    rb.expect_equal(cluster.items("f"), [(1, "A+B"), (2, "v2+A+B"), (3, "own3"), (4, "v4"), (5, "v5"), (6, "own6"), (50, "A+B"), (52, "A")],
                    "f at the end")
    rb.expect_equal(cluster.items(), [(key, f"v{key}") for key in range(1, 7)] + [(51, "A+B")], "main at the end")
    rb.expect_equal(cluster.items("g"), [(key, f"v{key}") for key in range(1, 7)], "g at the end")


CHECKS = {
    "merge_fk": check_merge_fk,
    "drop_table": check_drop_table,
    "create_index": check_create_index,
    "branch_roles": check_branch_roles,
    "upsert_race": check_upsert_race,
}


if __name__ == "__main__":
    sys.exit(main())
