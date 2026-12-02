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
gaps = tables.gaps
rb = tables.rb

ACCOUNTS = ("CREATE TABLE accounts (id int PRIMARY KEY, owner text NOT NULL UNIQUE, balance int NOT NULL);\n"
            "INSERT INTO accounts VALUES (1, 'ann', 100), (2, 'bob', 50);\n")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_sessions.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_lost_update(cluster: "rb.Cluster") -> None:
    start(cluster)
    tables.stacked_writes(cluster, 3, "UPDATE items SET val = val || '+A' WHERE id = 3;", "UPDATE items SET val = val || '+B' WHERE id = 3;",
                          [["own3+A+B"]])
    tables.stacked_writes(cluster, 1, "UPDATE items SET val = val || '+A' WHERE id = 1;", "UPDATE items SET val = val || '+B' WHERE id = 1;",
                          [["v1+A+B"]])
    tables.stacked_writes(cluster, 2, "DELETE FROM items WHERE id = 2;", "UPDATE items SET val = val || '+B' WHERE id = 2;", [])
    key = "SELECT val FROM items WHERE id = {};"
    waited(cluster, "main", "UPDATE items SET val = val || '+A' WHERE id = 5;", "UPDATE items SET val = val || '+B' WHERE id = 5 RETURNING val;",
           ["v5+A+B"], key.format(5), [["v5+A+B"]])
    waited(cluster, "f", "UPDATE items SET val = 'moved' WHERE id = 4;", "UPDATE items SET val = val || '+B' WHERE val = 'v4' RETURNING val;",
           [], key.format(4), [["moved"]])
    waited(cluster, "f", "UPDATE items SET val = 'kept' WHERE id = 6;", "DELETE FROM items WHERE val = 'own6' RETURNING id;",
           [], key.format(6), [["kept"]])
    waited(cluster, "f", "UPDATE items SET val = val || '+C' WHERE id = 5;",
           "UPDATE items SET val = val || '+D' WHERE id IN (3, 5) RETURNING val;", ["own3+A+B+D", "v5+C+D"],
           "SELECT val FROM items WHERE id IN (3, 5) ORDER BY id;", [["own3+A+B+D"], ["v5+C+D"]])
    waited(cluster, "f", "DELETE FROM items WHERE id = 1;", "DELETE FROM items WHERE id IN (1, 4) RETURNING id;",
           ["4"], "SELECT id FROM items WHERE id IN (1, 4);", [])
    balance = "SELECT balance FROM accounts WHERE id = 1;"
    waited(cluster, "f", "UPDATE accounts SET balance = balance - 10 WHERE id = 1;",
           "UPDATE accounts SET balance = balance - 10 WHERE id = 1 RETURNING balance;", ["80"], balance, [["80"]])
    waited(cluster, "f", "UPDATE accounts SET balance = balance - 10 WHERE id = 1;",
           "UPDATE accounts SET balance = balance - 10 WHERE id = 1 RETURNING balance;", ["60"], balance, [["60"]])
    rb.expect_equal(cluster.items("f"), [(3, "own3+A+B+D"), (5, "v5+C+D"), (6, "kept")], "f at the end")
    rb.expect_equal(cluster.items(), [(1, "v1"), (2, "v2"), (3, "v3"), (4, "v4"), (5, "v5+A+B"), (6, "v6")], "main at the end")
    rb.expect_equal(cluster.items("g"), [(key, f"v{key}") for key in range(1, 7)], "g at the end")
    accounts = "SELECT id, owner, balance FROM accounts ORDER BY id;"
    rb.expect_equal(cluster.ok(accounts, "f"), [["1", "ann", "60"], ["2", "bob", "50"]], "accounts on f at the end")
    rb.expect_equal(cluster.ok(accounts), [["1", "ann", "100"], ["2", "bob", "50"]], "accounts on main at the end")
    rb.expect_equal(cluster.ok("SELECT tbl::text, pk ->> 'id', op, coalesce(new_row ->> 'val', new_row ->> 'balance', '-') "
                               "FROM rowbranch.diff('f') ORDER BY 1, 2;"),
                    [["accounts", "1", "update", "60"], ["items", "1", "delete", "-"], ["items", "2", "delete", "-"],
                     ["items", "3", "update", "own3+A+B+D"], ["items", "4", "delete", "-"], ["items", "5", "update", "v5+C+D"],
                     ["items", "6", "update", "kept"]], "diff of f at the end")


def check_row_locks(cluster: "rb.Cluster") -> None:
    start(cluster)
    waited(cluster, "f", "UPDATE items SET val = 'new1' WHERE id = 1;", "SELECT val FROM items WHERE id = 1 FOR UPDATE;",
           ["new1"], "SELECT val FROM items WHERE id = 1;", [["new1"]])
    waited(cluster, "f", "DELETE FROM items WHERE id = 2;", "SELECT val FROM items WHERE id = 2 FOR UPDATE;",
           [], "SELECT val FROM items WHERE id = 2;", [])
    tables.held_lock(cluster, 4, [1, 3, 5, 6])
    tables.held_lock(cluster, 6, [1, 3, 4, 5])
    waited(cluster, "f", "UPDATE items SET val = 'new3' WHERE id = 3;", "SELECT val FROM items WHERE id = 3 FOR UPDATE;",
           ["new3"], "SELECT val FROM items WHERE id = 3;", [["new3"]])
    rb.expect_equal(cluster.items("f"), [(1, "new1"), (3, "new3"), (4, "after4"), (5, "f-other"), (6, "after6")], "f at the end")
    rb.expect_equal(cluster.items(), [(1, "v1"), (2, "v2"), (3, "v3"), (4, "main4"), (5, "v5"), (6, "main6")], "main at the end")
    rb.expect_equal(cluster.items("g"), [(1, "v1"), (2, "v2"), (3, "v3"), (4, "g4"), (5, "v5"), (6, "g6")], "g at the end")


def start(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + rb.ITEMS + "\n"
               + "INSERT INTO items VALUES " + ", ".join(f"({key}, 'v{key}')" for key in range(1, 7)) + ";\n" + ACCOUNTS
               + "SELECT rowbranch.enable('items');\nSELECT rowbranch.enable('accounts');\n"
               "SELECT rowbranch.create_branch('f');\nSELECT rowbranch.create_branch('g');")
    cluster.ok("UPDATE items SET val = 'own' || id WHERE id IN (3, 6);", "f")


def waited(cluster: "rb.Cluster", branch: str, first: str, second: str, returned: list[str], read: str, expected: list[list[str]]) -> None:
    sessions, tag = tables.hold(cluster, branch, first)
    waiter = cluster.background(gaps.tagged(f"second-{tag}", f"{second}\n"), branch)
    gaps.wait_for(cluster, f"application_name = 'second-{tag}' AND wait_event_type = 'Lock'", "", 5.0)
    rb.expect(waiter.poll() is None, f"`{second}` on {branch} ended while `{first}` on {branch} was still uncommitted")
    gaps.release(cluster, sessions, tag)
    output, errors = waiter.communicate(timeout=60)
    context = f"`{second}` on {branch}, which had waited for `{first}` on {branch} to commit"
    rb.expect(waiter.returncode == 0, f"{context}, failed: {errors[-300:]}")
    rb.expect_equal(sorted(output.split()), sorted(returned), f"rows returned by {context}")
    rb.expect_equal(cluster.ok(read, branch), expected, f"`{read}` on {branch} after {context}")


CHECKS = {
    "lost_update": check_lost_update,
    "row_locks": check_row_locks,
}


if __name__ == "__main__":
    sys.exit(main())
