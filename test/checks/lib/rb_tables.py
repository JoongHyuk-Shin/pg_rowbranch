import importlib.util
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


gaps = load("rb_gaps")
rb = gaps.rb

VIEWS_BEFORE_ENABLE = ("CREATE SCHEMA app;\n"
                       "CREATE VIEW low AS SELECT id, val FROM items WHERE id < 100;\n"
                       "CREATE VIEW low_count AS SELECT count(*) AS n FROM low;\n"
                       "CREATE VIEW app.shout AS SELECT i.id, upper(i.val) AS val FROM public.items i;\n"
                       "GRANT SELECT ON low TO reader;\n")
ENABLE_ITEMS = "SELECT rowbranch.enable('items');\n"
FOREIGN_KEY = "author_id int REFERENCES authors (id)"
TRIGGER_TABLES = ("CREATE TABLE docs (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0, slug text);\n"
                  "CREATE TABLE doc_log (seq serial PRIMARY KEY, op text, doc int, old_body text, new_body text);\n"
                  "CREATE FUNCTION set_slug() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.slug := lower(NEW.body); RETURN NEW; END $$;\n"
                  "CREATE FUNCTION bump() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.body = 'skip' THEN RETURN NULL; END IF; "
                  "NEW.rev := OLD.rev + 1; NEW.slug := lower(NEW.body); RETURN NEW; END $$;\n"
                  "CREATE FUNCTION log_doc() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
                  "INSERT INTO doc_log (op, doc, old_body, new_body) VALUES (TG_OP, coalesce(NEW.id, OLD.id), OLD.body, NEW.body); "
                  "RETURN NULL; END $$;\n"
                  "CREATE TRIGGER docs_slug BEFORE INSERT ON docs FOR EACH ROW EXECUTE FUNCTION set_slug();\n"
                  "CREATE TRIGGER docs_bump BEFORE UPDATE ON docs FOR EACH ROW EXECUTE FUNCTION bump();\n"
                  "CREATE TRIGGER docs_log AFTER INSERT OR UPDATE OR DELETE ON docs FOR EACH ROW EXECUTE FUNCTION log_doc();\n"
                  "INSERT INTO docs (id, body) VALUES (1, 'One'), (2, 'Two'), (3, 'Three');\nTRUNCATE doc_log;\n")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_tables.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_views(cluster: "rb.Cluster") -> None:
    cluster.ok(f"CREATE EXTENSION pg_rowbranch;\n{rb.ITEMS}\nINSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c'), (200, 'far');\n"
               "CREATE ROLE reader;\n" + VIEWS_BEFORE_ENABLE + ENABLE_ITEMS
               + "CREATE VIEW late AS SELECT id, val FROM items WHERE id < 100;\nSELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE items SET val = 'B' WHERE id = 2; DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (4, 'd');", "f")
    cluster.ok("INSERT INTO items VALUES (5, 'e');")
    on_main = [["1", "a"], ["2", "b"], ["3", "c"], ["5", "e"]]
    on_f = [["1", "a"], ["2", "B"], ["4", "d"]]
    for view, made in (("late", "after"), ("low", "before")):
        rows = f"SELECT id, val FROM {view} ORDER BY id;"
        rb.expect_equal(cluster.ok(rows), on_main, f"rows on main of a view created {made} enable()")
        rb.expect_equal(cluster.ok(rows, "f"), on_f, f"rows on f of a view created {made} enable()")
    rb.expect_equal(cluster.ok("SELECT n FROM low_count;"), [["4"]], "main through a view over a view created before enable()")
    rb.expect_equal(cluster.ok("SELECT n FROM low_count;", "f"), [["3"]], "f through a view over a view created before enable()")
    rb.expect_equal(cluster.ok("SELECT id, val FROM app.shout ORDER BY id;", "f"), [["1", "A"], ["2", "B"], ["4", "D"], ["200", "FAR"]],
                    "f through a view in another schema created before enable()")
    rb.expect_equal(cluster.ok(as_role("reader", "SELECT id, val FROM low ORDER BY id;"), "f"), on_f,
                    "f as read by a role that was granted SELECT on the view before enable()")
    cluster.fails(as_role("reader", "SELECT * FROM items;"), "42501", "f")
    cluster.fails(as_role("reader", "SELECT * FROM low_count;"), "42501", "f")
    cluster.fails("SELECT * FROM low;", "RB404", "nope")
    cluster.ok("UPDATE late SET val = 'L' WHERE id = 1;", "f")
    rb.expect_equal(cluster.items("f"), [(1, "L"), (2, "B"), (4, "d"), (200, "far")], "f after an UPDATE through a view created after enable()")
    cluster.ok("UPDATE low SET val = 'W' WHERE id = 4; INSERT INTO low VALUES (6, 'six'); DELETE FROM low WHERE id = 2;", "f")
    rb.expect_equal(cluster.items("f"), [(1, "L"), (4, "W"), (6, "six"), (200, "far")], "f after writes through a view created before enable()")
    rb.expect_equal(cluster.items(), [(1, "a"), (2, "b"), (3, "c"), (5, "e"), (200, "far")], "main after writes on f through the views")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["5"]], "rows applied by merging f")
    rb.expect_equal(cluster.ok("SELECT id, val FROM low ORDER BY id;"), [["1", "L"], ["4", "W"], ["5", "e"], ["6", "six"]],
                    "main after the merge, through a view created before enable()")
    rb.expect_equal(cluster.ok("SELECT n FROM low_count;"), [["4"]], "main after the merge, through the view over a view")


def check_generated(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               "CREATE TABLE calc (id int PRIMARY KEY, a int NOT NULL, twice int GENERATED ALWAYS AS (a * 2) STORED, "
               "next int GENERATED ALWAYS AS (a + 1) VIRTUAL);\n"
               "CREATE TABLE tickets (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, body text NOT NULL);\n"
               "INSERT INTO calc (id, a) VALUES (1, 10), (2, 20);\nINSERT INTO tickets (body) VALUES ('first');\n"
               "SELECT rowbranch.enable('calc');\nSELECT rowbranch.enable('tickets');")
    calc = "SELECT id, a, twice, next FROM calc ORDER BY id;"
    rb.expect_equal(cluster.ok("INSERT INTO calc (id, a) VALUES (3, 30) RETURNING id, a, twice, next;"), [["3", "30", "60", "31"]],
                    "INSERT ... RETURNING on main of a table with generated columns")
    main_rows = [["1", "10", "20", "11"], ["2", "20", "40", "21"], ["3", "30", "60", "31"]]
    rb.expect_equal(cluster.ok(calc), main_rows, "calc on main after an insert")
    cluster.ok("SELECT rowbranch.create_branch('f');")
    rb.expect_equal(cluster.ok("UPDATE calc SET a = 15 WHERE id = 1 RETURNING id, a, twice, next;", "f"), [["1", "15", "30", "16"]],
                    "UPDATE ... RETURNING on f of a table with generated columns")
    cluster.ok("DELETE FROM calc WHERE id = 2; INSERT INTO calc (id, a) VALUES (4, 40);", "f")
    rb.expect_equal(cluster.ok(calc, "f"), [["1", "15", "30", "16"], ["3", "30", "60", "31"], ["4", "40", "80", "41"]], "calc on f after its writes")
    rb.expect_equal(cluster.ok(calc), main_rows, "calc on main after writes on f")
    rb.expect_equal(cluster.ok("SELECT id FROM calc WHERE twice = 80 OR next = 16 ORDER BY id;", "f"), [["1"], ["4"]], "f filtered on generated columns")
    rb.expect_equal(cluster.ok("SELECT id FROM calc WHERE twice = 80 OR next = 16 ORDER BY id;"), [], "main filtered on generated columns")
    rb.expect_equal(cluster.ok("SELECT pk ->> 'id', op, coalesce(old_row ->> 'twice', '-'), coalesce(new_row ->> 'twice', '-') "
                               "FROM rowbranch.diff('f') WHERE tbl::text = 'calc' ORDER BY 1;"),
                    [["1", "update", "20", "30"], ["2", "delete", "40", "-"], ["4", "insert", "-", "80"]], "diff of f for calc")
    cluster.ok("UPDATE calc SET a = 31 WHERE id = 3;")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["3"]], "rows applied by merging f")
    rb.expect_equal(cluster.ok(calc), [["1", "15", "30", "16"], ["3", "31", "62", "32"], ["4", "40", "80", "41"]], "calc on main after the merge")
    keys = [1, generated_key(cluster, "INSERT INTO tickets (body) VALUES ('second') RETURNING id, body;", None, ["second"]),
            generated_key(cluster, "INSERT INTO tickets (body) VALUES ('on-f') RETURNING id, body;", "f", ["on-f"]),
            generated_key(cluster, "INSERT INTO tickets (body) VALUES ('third') RETURNING id, body;", None, ["third"])]
    rb.expect(len(set(keys)) == len(keys), f"keys of a GENERATED ALWAYS identity column repeat across branches: {keys}")
    cluster.ok("UPDATE tickets SET body = 'edited' WHERE id = 1;", "f")
    bodies = "SELECT body FROM tickets ORDER BY body;"
    rb.expect_equal(cluster.ok(bodies, "f"), [["edited"], ["on-f"]], "tickets on f")
    rb.expect_equal(cluster.ok(bodies), [["first"], ["second"], ["third"]], "tickets on main")
    cluster.ok("DELETE FROM tickets WHERE id = 1;", "f")
    rb.expect_equal(cluster.ok(bodies, "f"), [["on-f"]], "tickets on f after a delete")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["2"]], "rows applied by merging f a second time")
    rb.expect_equal(cluster.ok(bodies), [["on-f"], ["second"], ["third"]], "tickets on main after the merge")


def generated_key(cluster: "rb.Cluster", sql: str, branch: str | None, rest: list[str]) -> int:
    rows = cluster.ok(sql, branch)
    rb.expect(len(rows) == 1 and rows[0][0].isdigit() and rows[0][1:] == rest,
              f"`{sql}` on {branch or 'main'}: expected one row with a generated key followed by {rest!r}, got {rows!r}")
    return int(rows[0][0])


def check_utility(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [(1, "a"), (2, "b"), (3, "c")])
    cluster.ok("CREATE TABLE plain (id int PRIMARY KEY, val text);\nINSERT INTO plain VALUES (1, 'p');\n"
               "CREATE ROLE cleaner;\nCREATE ROLE stranger;\nGRANT SELECT, DELETE ON items TO cleaner;\n"
               "SELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE items SET val = 'B' WHERE id = 2; DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (4, 'd');", "f")
    rb.expect_equal(sorted(cluster.ok("COPY items TO STDOUT;", "f")), [["1", "a"], ["2", "B"], ["4", "d"]], "COPY items TO STDOUT on f")
    rb.expect_equal(sorted(cluster.ok("COPY items TO STDOUT;")), [["1", "a"], ["2", "b"], ["3", "c"]], "COPY items TO STDOUT on main")
    rb.expect_equal(sorted(cluster.ok("COPY items (val, id) TO STDOUT WITH (FORMAT csv);", "f")), [["B,2"], ["a,1"], ["d,4"]],
                    "COPY with a column list and csv format on f")
    rb.expect_equal(sorted(cluster.ok(as_role("cleaner", "COPY items TO STDOUT;"), "f")), [["1", "a"], ["2", "B"], ["4", "d"]],
                    "COPY items TO STDOUT on f by a role with SELECT")
    cluster.fails(as_role("stranger", "COPY items TO STDOUT;"), "42501", "f")
    cluster.fails("COPY items TO STDOUT;", "RB404", "nope")
    cluster.ok("BEGIN; TRUNCATE items; ROLLBACK;", "f")
    rb.expect_equal(cluster.items("f"), [(1, "a"), (2, "B"), (4, "d")], "f after a rolled back TRUNCATE")
    cluster.fails(as_role("cleaner", "TRUNCATE items;"), "42501", "f")
    cluster.fails("TRUNCATE items;", "RB404", "nope")
    cluster.ok("TRUNCATE items;", "f")
    rb.expect_equal(cluster.items("f"), [], "f after TRUNCATE on f")
    rb.expect_equal(cluster.items(), [(1, "a"), (2, "b"), (3, "c")], "main after TRUNCATE on f")
    rb.expect_equal(cluster.ok("SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY 1;"),
                    [["1", "delete"], ["2", "delete"], ["3", "delete"]], "diff of f after TRUNCATE")
    cluster.ok("INSERT INTO items VALUES (1, 'again');", "f")
    cluster.ok("SELECT rowbranch.create_branch('g');")
    cluster.ok("TRUNCATE TABLE items, plain;")
    rb.expect_equal(cluster.items(), [], "main after TRUNCATE on main")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM plain;"), [["0"]], "a plain table truncated in the same statement")
    rb.expect_equal(cluster.items("g"), [(1, "a"), (2, "b"), (3, "c")], "g, created before main was truncated")
    rb.expect_equal(cluster.items("f"), [(1, "again")], "f after TRUNCATE on main")
    cluster.ok("GRANT TRUNCATE ON items TO cleaner;")
    cluster.ok(as_role("cleaner", "TRUNCATE items;"), "g")
    rb.expect_equal(cluster.items("g"), [], "g after TRUNCATE by a role granted TRUNCATE")
    cluster.fails("SELECT rowbranch.merge('f');", "RB409")
    rb.expect_equal(cluster.ok("SELECT pk ->> 'id' FROM rowbranch.conflicts('f');"), [["1"]], "conflicts of f after main was truncated")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('g');"), [["3"]], "rows applied by merging g, which was truncated like main")
    cluster.ok("INSERT INTO items VALUES (1, 'new');")
    rb.expect_equal(cluster.items(), [(1, "new")], "main accepts a truncated key again")


def check_fkeys(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               "CREATE TABLE authors (id int PRIMARY KEY, name text NOT NULL);\n"
               f"CREATE TABLE books (id int PRIMARY KEY, {FOREIGN_KEY}, title text NOT NULL);\n"
               "INSERT INTO authors VALUES (1, 'ann'), (2, 'bob');\nINSERT INTO books VALUES (10, 1, 'a1');\n"
               "SELECT rowbranch.enable('authors');\nSELECT rowbranch.enable('books');")
    cluster.fails("INSERT INTO books VALUES (11, 99, 'x');", "23503")
    cluster.ok("INSERT INTO books VALUES (11, 2, 'b1'); INSERT INTO books VALUES (12, NULL, 'anon');")
    cluster.fails("DELETE FROM authors WHERE id = 2;", "23503")
    cluster.fails("UPDATE authors SET id = 20 WHERE id = 2;", "23503")
    cluster.fails("UPDATE books SET author_id = 99 WHERE id = 10;", "23503")
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.ok("INSERT INTO authors VALUES (3, 'cy'); INSERT INTO books VALUES (13, 3, 'c1');", "f")
    cluster.fails("INSERT INTO books VALUES (14, 3, 'ghost');", "23503")
    cluster.ok("INSERT INTO authors VALUES (4, 'dee');")
    cluster.fails("INSERT INTO books VALUES (16, 4, 'x');", "23503", "f")
    cluster.fails("DELETE FROM authors WHERE id = 1;", "23503", "f")
    cluster.ok("DELETE FROM books WHERE id = 11; DELETE FROM authors WHERE id = 2;", "f")
    cluster.fails("DELETE FROM authors WHERE id = 2;", "23503")
    cluster.fails("INSERT INTO books VALUES (15, 2, 'late');", "23503", "f")
    cluster.ok("UPDATE books SET author_id = 3 WHERE id = 10; DELETE FROM authors WHERE id = 1;", "f")
    authors = "SELECT id, name FROM authors ORDER BY id;"
    books = "SELECT id, coalesce(author_id::text, '-'), title FROM books ORDER BY id;"
    rb.expect_equal(cluster.ok(authors, "f"), [["3", "cy"]], "authors on f")
    rb.expect_equal(cluster.ok(books, "f"), [["10", "3", "a1"], ["12", "-", "anon"], ["13", "3", "c1"]], "books on f")
    rb.expect_equal(cluster.ok(authors), [["1", "ann"], ["2", "bob"], ["4", "dee"]], "authors on main")
    rb.expect_equal(cluster.ok(books), [["10", "1", "a1"], ["11", "2", "b1"], ["12", "-", "anon"]], "books on main")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["6"]], "rows applied by merging f, whose result keeps the foreign key")
    rb.expect_equal(cluster.ok(authors), [["3", "cy"], ["4", "dee"]], "authors on main after the merge")
    rb.expect_equal(cluster.ok(books), [["10", "3", "a1"], ["12", "-", "anon"], ["13", "3", "c1"]], "books on main after the merge")
    cluster.fails("DELETE FROM authors WHERE id = 3;", "23503")
    cluster.ok("DELETE FROM authors WHERE id = 4;")
    rb.expect_equal(cluster.ok(authors, "f"), [["3", "cy"], ["4", "dee"]], "authors on f, which the merge reset before main's delete")


def check_triggers(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + TRIGGER_TABLES + "SELECT rowbranch.enable('docs');\nSELECT rowbranch.create_branch('f');")
    docs = "SELECT id, body, rev, coalesce(slug, '-') FROM docs ORDER BY id;"
    log = "SELECT op, doc, coalesce(old_body, '-'), coalesce(new_body, '-') FROM doc_log ORDER BY seq;"
    start = [["1", "One", "0", "one"], ["2", "Two", "0", "two"], ["3", "Three", "0", "three"]]
    rb.expect_equal(cluster.ok(docs, "f"), start, "docs on f before any write")
    rb.expect_equal(cluster.ok("UPDATE docs SET body = 'ONE!' WHERE id = 1 RETURNING rev, slug;", "f"), [["1", "one!"]],
                    "UPDATE ... RETURNING on f shows what the BEFORE UPDATE trigger set")
    rb.expect_equal(cluster.ok(docs, "f"), [["1", "ONE!", "1", "one!"]] + start[1:], "docs on f after an update")
    rb.expect_equal(cluster.ok(docs), start, "docs on main after an update on f")
    logged = [["UPDATE", "1", "One", "ONE!"]]
    rb.expect_equal(cluster.ok(log), logged, "rows logged by the AFTER trigger after one update on f")
    cluster.ok("UPDATE docs SET body = 'Deux' WHERE id = 2;")
    rb.expect_equal(cluster.ok(docs), [start[0], ["2", "Deux", "1", "deux"], start[2]], "docs on main after an update of a row f inherits")
    rb.expect_equal(cluster.ok(docs, "f"), [["1", "ONE!", "1", "one!"]] + start[1:], "docs on f after that update on main")
    logged.append(["UPDATE", "2", "Two", "Deux"])
    rb.expect_equal(cluster.ok(log), logged, "rows logged after one update on main of a row f inherits")
    rb.expect_equal(cluster.ok("INSERT INTO docs (id, body) VALUES (4, 'Four') RETURNING rev, slug;", "f"), [["0", "four"]],
                    "INSERT ... RETURNING on f shows what the BEFORE INSERT trigger set")
    cluster.ok("DELETE FROM docs WHERE id = 3;", "f")
    logged += [["INSERT", "4", "-", "Four"], ["DELETE", "3", "Three", "-"]]
    rb.expect_equal(cluster.ok(log), logged, "rows logged after an insert and a delete on f")
    rb.expect_equal(cluster.ok("UPDATE docs SET body = 'skip' WHERE id = 2 RETURNING id;", "f"), [],
                    "an UPDATE on f whose BEFORE trigger returns NULL")
    cluster.ok("BEGIN; UPDATE docs SET body = 'gone' WHERE id = 1; ROLLBACK;", "f")
    rb.expect_equal(cluster.ok(log), logged, "rows logged after a skipped update and a rolled back update")
    cluster.ok("UPDATE docs SET body = body || '?' WHERE id IN (1, 4);", "f")
    after_two = cluster.ok(log)
    rb.expect_equal(after_two[:len(logged)], logged, "earlier log rows after a two-row update on f")
    rb.expect_equal(sorted(after_two[len(logged):]), [["UPDATE", "1", "ONE!", "ONE!?"], ["UPDATE", "4", "Four", "Four?"]],
                    "rows logged by a two-row update on f")
    rb.expect_equal(cluster.ok(docs, "f"), [["1", "ONE!?", "2", "one!?"], ["2", "Two", "0", "two"], ["4", "Four?", "1", "four?"]], "docs on f at the end")
    rb.expect_equal(cluster.ok(docs), [start[0], ["2", "Deux", "1", "deux"], start[2]], "docs on main at the end")
    rb.expect_equal(cluster.ok("SELECT pk ->> 'id', op, coalesce(new_row ->> 'slug', '-'), coalesce(new_row ->> 'rev', '-') "
                               "FROM rowbranch.diff('f') ORDER BY 1;"),
                    [["1", "update", "one!?", "2"], ["3", "delete", "-", "-"], ["4", "insert", "four?", "1"]], "diff of f")


def check_columns(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [(1, "a"), (2, "b"), (3, "c")])
    cluster.ok("CREATE ROLE writer;\nGRANT SELECT, INSERT, UPDATE, DELETE ON items TO writer;\nSELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE items SET val = 'B' WHERE id = 2; INSERT INTO items VALUES (4, 'd');", "f")
    cluster.fails(as_role("writer", "ALTER TABLE items ADD COLUMN qty int;"), "42501")
    cluster.ok("BEGIN; ALTER TABLE items ADD COLUMN qty int; ROLLBACK;")
    rb.expect_equal(cluster.ok("SELECT * FROM items ORDER BY id;", "f"), [["1", "a"], ["2", "B"], ["3", "c"], ["4", "d"]],
                    "f after a rolled back ADD COLUMN")
    cluster.ok("ALTER TABLE items ADD COLUMN qty int NOT NULL DEFAULT 5;")
    cluster.fails("ALTER TABLE items ADD COLUMN qty int;", "42701")
    rows = "SELECT * FROM items ORDER BY id;"
    rb.expect_equal(cluster.ok(rows), [["1", "a", "5"], ["2", "b", "5"], ["3", "c", "5"]], "main after ADD COLUMN with a default")
    rb.expect_equal(cluster.ok(rows, "f"), [["1", "a", "5"], ["2", "B", "5"], ["3", "c", "5"], ["4", "d", "5"]], "f after ADD COLUMN with a default")
    rb.expect_equal(cluster.ok("SELECT pk ->> 'id', op, coalesce(old_row ->> 'qty', '-'), coalesce(new_row ->> 'qty', '-') "
                               "FROM rowbranch.diff('f') ORDER BY 1;"),
                    [["2", "update", "5", "5"], ["4", "insert", "-", "5"]], "diff of f after ADD COLUMN")
    cluster.ok("UPDATE items SET qty = 9 WHERE id = 1; INSERT INTO items VALUES (6, 'six', 1); INSERT INTO items (id, val) VALUES (7, 'seven');", "f")
    rb.expect_equal(cluster.ok(as_role("writer", "UPDATE items SET qty = qty + 1 WHERE id = 3 RETURNING qty;"), "f"), [["6"]],
                    "an UPDATE of the new column on f by a role granted UPDATE before the column existed")
    on_f = [["1", "a", "9"], ["2", "B", "5"], ["3", "c", "6"], ["4", "d", "5"], ["6", "six", "1"], ["7", "seven", "5"]]
    rb.expect_equal(cluster.ok(rows, "f"), on_f, "f after writes of the new column")
    rb.expect_equal(cluster.ok(rows), [["1", "a", "5"], ["2", "b", "5"], ["3", "c", "5"]], "main after writes of the new column on f")
    cluster.ok("SELECT rowbranch.create_branch('g', 'f');")
    cluster.ok("DELETE FROM items WHERE id = 7; UPDATE items SET qty = 0 WHERE id = 6;", "g")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["6"]], "rows applied by merging f")
    rb.expect_equal(cluster.ok(rows), on_f, "main after the merge")
    cluster.fails(as_role("writer", "ALTER TABLE items DROP COLUMN val;"), "42501")
    cluster.ok("ALTER TABLE items DROP COLUMN val;")
    rb.expect_equal(cluster.ok(rows), [["1", "9"], ["2", "5"], ["3", "6"], ["4", "5"], ["6", "1"], ["7", "5"]], "main after DROP COLUMN")
    rb.expect_equal(cluster.ok(rows, "g"), [["1", "9"], ["2", "5"], ["3", "6"], ["4", "5"], ["6", "0"]], "g after DROP COLUMN")
    cluster.ok("INSERT INTO items VALUES (8, 2);", "g")
    rb.expect_equal(cluster.ok("SELECT pk ->> 'id', op, coalesce(old_row ->> 'qty', '-'), coalesce(new_row ->> 'qty', '-'), "
                               "(coalesce(old_row, new_row) ? 'val')::text FROM rowbranch.diff('g') ORDER BY 1;"),
                    [["6", "update", "1", "0", "false"], ["7", "delete", "5", "-", "false"], ["8", "insert", "-", "2", "false"]],
                    "diff of g after DROP COLUMN")
    rb.expect_equal(cluster.ok(as_role("writer", "UPDATE items SET qty = 3 WHERE id = 8 RETURNING id, qty;"), "g"), [["8", "3"]],
                    "an UPDATE on g by a role granted UPDATE before the columns changed")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('g');"), [["3"]], "rows applied by merging g into f")
    rb.expect_equal(cluster.ok(rows, "f"), [["1", "9"], ["2", "5"], ["3", "6"], ["4", "5"], ["6", "0"], ["8", "3"]], "f after merging g")


def check_sessions(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [(key, f"v{key}") for key in range(1, 7)])
    cluster.ok("SELECT rowbranch.create_branch('f');\nSELECT rowbranch.create_branch('g');")
    cluster.ok("UPDATE items SET val = 'own' || id WHERE id IN (3, 6);", "f")
    stacked_writes(cluster, 3, "UPDATE items SET val = val || '+A' WHERE id = 3;", "UPDATE items SET val = val || '+B' WHERE id = 3;", [["own3+A+B"]])
    stacked_writes(cluster, 1, "UPDATE items SET val = val || '+A' WHERE id = 1;", "UPDATE items SET val = val || '+B' WHERE id = 1;", [["v1+A+B"]])
    stacked_writes(cluster, 2, "DELETE FROM items WHERE id = 2;", "UPDATE items SET val = val || '+B' WHERE id = 2;", [])
    held_lock(cluster, 6, [1, 3, 4, 5])
    held_lock(cluster, 4, [1, 3, 5, 6])
    rb.expect_equal(cluster.items("f"), [(1, "v1+A+B"), (3, "own3+A+B"), (4, "after4"), (5, "f-other"), (6, "after6")], "f at the end")
    rb.expect_equal(cluster.items(), [(1, "v1"), (2, "v2"), (3, "v3"), (4, "main4"), (5, "v5"), (6, "main6")], "main at the end")
    rb.expect_equal(cluster.items("g"), [(1, "v1"), (2, "v2"), (3, "v3"), (4, "g4"), (5, "v5"), (6, "g6")], "g at the end")


def stacked_writes(cluster: "rb.Cluster", key: int, first: str, second: str, expected: list[list[str]]) -> None:
    sessions, tag = hold(cluster, "f", first)
    waiter = cluster.background(gaps.tagged(f"second-{tag}", f"{second}\n"), "f")
    gaps.wait_for(cluster, f"application_name = 'second-{tag}' AND wait_event_type = 'Lock'", "", 5.0)
    rb.expect(waiter.poll() is None, f"`{second}` on f ended while `{first}` on f was still uncommitted")
    gaps.release(cluster, sessions, tag)
    _, errors = waiter.communicate(timeout=60)
    rb.expect(waiter.returncode == 0, f"`{second}` on f failed after `{first}` committed: {errors[-300:]}")
    rb.expect_equal(cluster.ok(f"SELECT val FROM items WHERE id = {key};", "f"), expected,
                    f"key {key} on f after `{first}` committed and `{second}`, which had waited for it, finished")


def held_lock(cluster: "rb.Cluster", key: int, other_keys: list[int]) -> None:
    locking = f"SELECT * FROM items WHERE id = {key} FOR UPDATE;"
    sessions, tag = hold(cluster, "f", locking)
    context = f"while a transaction on f holds `{locking}`"
    cluster.fails(f"SELECT id FROM items WHERE id = {key} FOR UPDATE NOWAIT;", "55P03", "f")
    rb.expect_equal(cluster.ok("SELECT id FROM items ORDER BY id FOR UPDATE SKIP LOCKED;", "f"), [[str(other)] for other in other_keys],
                    f"rows of f returned by FOR UPDATE SKIP LOCKED {context}")
    cluster.fails(f"SET lock_timeout = '1s';\nUPDATE items SET val = 'blocked' WHERE id = {key};", "55P03", "f")
    cluster.fails(f"SET lock_timeout = '1s';\nDELETE FROM items WHERE id = {key};", "55P03", "f")
    for branch, statement in (("f", "UPDATE items SET val = 'f-other' WHERE id = 5;"),
                              ("main", f"UPDATE items SET val = 'main{key}' WHERE id = {key};"),
                              ("g", f"UPDATE items SET val = 'g{key}' WHERE id = {key};")):
        done = cluster.run(f"SET statement_timeout = '10s';\n{statement}", branch)
        rb.expect(done.error is None, f"`{statement}` on {branch} did not finish {context} (SQLSTATE {done.error}; 57014 means it waited 10 s)")
    rb.expect(gaps.wait_for(cluster, in_place(tag), "", 0.2), f"the transaction on f ended early instead of holding `{locking}`")
    gaps.release(cluster, sessions, tag)
    cluster.ok(f"UPDATE items SET val = 'after{key}' WHERE id = {key};", "f")


def hold(cluster: "rb.Cluster", branch: str, sql: str) -> tuple[tuple, str]:
    tag = f"held-{time.monotonic_ns()}"
    gate = cluster.background(gaps.tagged(f"gate-{tag}", "SELECT pg_advisory_lock(1);\nSELECT pg_sleep(600);\n"), "main")
    gaps.must_wait_for(cluster, gaps.parked(f"gate-{tag}"), "the gate session")
    holder = cluster.background(gaps.tagged(tag, f"BEGIN;\n{sql}\nSELECT pg_advisory_lock(1);\nCOMMIT;\n"), branch)
    gaps.must_wait_for(cluster, in_place(tag), f"the session on {branch} to hold `{sql}` uncommitted")
    return (gate, holder), tag


def in_place(tag: str) -> str:
    return f"application_name = '{tag}' AND wait_event_type = 'Lock' AND wait_event = 'advisory'"


def as_role(role: str, sql: str) -> str:
    return f"SET SESSION AUTHORIZATION {role};\n{sql}"


CHECKS = {
    "views": check_views,
    "generated": check_generated,
    "utility": check_utility,
    "fkeys": check_fkeys,
    "triggers": check_triggers,
    "columns": check_columns,
    "sessions": check_sessions,
}


if __name__ == "__main__":
    sys.exit(main())
