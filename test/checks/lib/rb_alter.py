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


tables = load("rb_tables")
rb = tables.rb
as_role = tables.as_role


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_alter.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_owner_rename(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + rb.ITEMS + "\nINSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');\n"
               "CREATE ROLE newowner;\nCREATE ROLE reader;\nCREATE ROLE writer;\n"
               "GRANT SELECT ON items TO reader;\nGRANT SELECT, INSERT, UPDATE, DELETE ON items TO writer;\n"
               "SELECT rowbranch.enable('items');\nSELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE items SET val = 'B' WHERE id = 2;", "f")
    cluster.ok("ALTER TABLE items OWNER TO newowner;")
    rows = "SELECT id, val FROM items ORDER BY id;"
    on_f = [["1", "a"], ["2", "B"], ["3", "c"]]
    rb.expect_equal(cluster.ok(rows), [["1", "a"], ["2", "b"], ["3", "c"]], "main read by a superuser after OWNER TO")
    rb.expect_equal(cluster.ok(rows, "f"), on_f, "f read by a superuser after OWNER TO")
    rb.expect_equal(cluster.ok(as_role("newowner", rows), "f"), on_f, "f read by the new owner")
    rb.expect_equal(cluster.ok(as_role("reader", rows), "f"), on_f, "f read by a role granted SELECT before OWNER TO")
    cluster.fails(as_role("reader", "UPDATE items SET val = 'no' WHERE id = 1;"), "42501", "f")
    rb.expect_equal(cluster.ok(as_role("writer", "UPDATE items SET val = 'W' WHERE id = 1 RETURNING val;"), "f"), [["W"]],
                    "an UPDATE on f by a role granted UPDATE before OWNER TO")
    rb.expect_equal(cluster.ok(as_role("newowner", "UPDATE items SET val = 'O' WHERE id = 3 RETURNING val;"), "f"), [["O"]],
                    "an UPDATE on f by the new owner")
    cluster.ok(as_role("newowner", "GRANT UPDATE ON items TO reader;"))
    rb.expect_equal(cluster.ok(as_role("reader", "UPDATE items SET val = val || '!' WHERE id = 3 RETURNING val;"), "f"), [["O!"]],
                    "an UPDATE on f by a role the new owner granted UPDATE to")
    cluster.ok(as_role("newowner", "ALTER TABLE items ADD COLUMN qty int NOT NULL DEFAULT 5;"))
    cluster.ok(as_role("newowner", "ALTER TABLE items RENAME COLUMN val TO body;"))
    cluster.fails("SELECT val FROM items;", "42703", "f")
    cluster.ok(as_role("writer", "UPDATE items SET body = 'renamed' WHERE id = 1; INSERT INTO items (id, body) VALUES (9, 'nine'); "
                                 "DELETE FROM items WHERE id = 2;"), "f")
    rb.expect_equal(cluster.ok("INSERT INTO items (id, body) VALUES (9, 'again') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body "
                               "RETURNING body;", "f"), [["again"]], "an upsert on f under the new column name")
    all_rows = "SELECT id, body, qty FROM items ORDER BY id;"
    on_f = [["1", "renamed", "5"], ["3", "O!", "5"], ["9", "again", "5"]]
    rb.expect_equal(cluster.ok(all_rows, "f"), on_f, "f after writes under the new column name")
    rb.expect_equal(cluster.ok(all_rows), [["1", "a", "5"], ["2", "b", "5"], ["3", "c", "5"]], "main after writes on f under the new column name")
    rb.expect_equal(cluster.ok("SELECT pk ->> 'id', op, coalesce(new_row ->> 'body', '-'), (coalesce(new_row, old_row) ? 'val')::text "
                               "FROM rowbranch.diff('f') ORDER BY 1;"),
                    [["1", "update", "renamed", "false"], ["2", "delete", "-", "false"], ["3", "update", "O!", "false"],
                     ["9", "insert", "again", "false"]], "diff of f after RENAME COLUMN")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.conflicts('f');"), [["0"]], "conflicts of f after RENAME COLUMN")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["4"]], "rows applied by merging f after RENAME COLUMN")
    rb.expect_equal(cluster.ok(all_rows), on_f, "main after the merge")
    cluster.ok("SELECT rowbranch.create_branch('h');")
    cluster.ok(as_role("writer", "UPDATE items SET body = 'H' WHERE id = 9;"), "h")
    rb.expect_equal(cluster.ok("SELECT pk ->> 'id', op, new_row ->> 'body' FROM rowbranch.diff('h');"), [["9", "update", "H"]],
                    "diff of a branch made after OWNER TO and RENAME COLUMN")
    rb.expect_equal(cluster.ok(as_role("reader", all_rows), "h"), on_f[:2] + [["9", "H", "5"]], "h read by the role granted SELECT at the start")
    rb.expect_equal(cluster.ok(all_rows), on_f, "main at the end")


def check_upsert_star(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [(1, "a"), (2, "b"), (3, "c")])
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE items SET val = 'B' WHERE id = 2;", "f")
    for branch, second in (("f", "B"), (None, "b")):
        where = branch or "main"
        rb.expect_equal(cluster.ok("INSERT INTO items VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET val = items.val || '+' || EXCLUDED.val "
                                   "RETURNING *;", branch), [["2", f"{second}+x"]], f"RETURNING * of an upsert on {where} that updates a row")
        rb.expect_equal(sorted(cluster.ok("INSERT INTO items VALUES (7, 'n'), (1, 'y') ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val "
                                          "RETURNING *;", branch)), [["1", "y"], ["7", "n"]],
                        f"RETURNING * of an upsert on {where} that inserts one row and updates another")
        rb.expect_equal(cluster.ok("INSERT INTO items VALUES (7, 'no'), (8, 'e') ON CONFLICT DO NOTHING RETURNING *;", branch), [["8", "e"]],
                        f"RETURNING * of ON CONFLICT DO NOTHING on {where}")
        rb.expect_equal(cluster.ok("INSERT INTO items AS t VALUES (3, 'z') ON CONFLICT (id) DO UPDATE SET val = t.val || EXCLUDED.val "
                                   "RETURNING t.*;", branch), [["3", "cz"]], f"RETURNING t.* of an upsert on {where} with an alias")
        rb.expect_equal(cluster.ok("INSERT INTO items VALUES (3, '!') ON CONFLICT (id) DO UPDATE SET val = items.val || EXCLUDED.val "
                                   "RETURNING items.*, val AS again;", branch), [["3", "cz!", "cz!"]],
                        f"RETURNING items.* and a column of an upsert on {where}")
        rb.expect_equal(cluster.items(branch), [(1, "y"), (2, f"{second}+x"), (3, "cz!"), (7, "n"), (8, "e")], f"{where} after its upserts")


CHECKS = {
    "owner_rename": check_owner_rename,
    "upsert_star": check_upsert_star,
}


if __name__ == "__main__":
    sys.exit(main())
