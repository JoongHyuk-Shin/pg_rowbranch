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


last = load("rb_last")
rb = last.rb
BOB = last.BOB
CAROL = last.CAROL

SHARING = ("CREATE TABLE items{x} (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);\n"
           "CREATE TABLE shares{x} (id int PRIMARY KEY, item_id int NOT NULL, reader text NOT NULL);\n"
           "CREATE TABLE IF NOT EXISTS staff (name text PRIMARY KEY, lead boolean NOT NULL);\n"
           "CREATE TABLE IF NOT EXISTS vault (id int PRIMARY KEY);\n"
           "INSERT INTO staff VALUES ('bob', false), ('carol', true) ON CONFLICT DO NOTHING;\n"
           "INSERT INTO vault VALUES (1), (2), (3) ON CONFLICT DO NOTHING;\n"
           "GRANT SELECT, INSERT, UPDATE, DELETE ON items{x}, shares{x} TO bob, carol;\n"
           "GRANT SELECT ON staff TO bob, carol;\n"
           "ALTER TABLE items{x} ENABLE ROW LEVEL SECURITY;\n"
           "CREATE POLICY own_rows ON items{x} USING (owner = current_user) WITH CHECK (owner = current_user);\n")
SHARING_ROWS = ("INSERT INTO items{x} VALUES (1, 'bob', 'b1'), (2, 'bob', 'b2'), (3, 'carol', 'c3'), (4, 'carol', 'c4'), (5, 'dave', 'd5'), (6, 'dave', 'd6');\n"
                "INSERT INTO shares{x} VALUES (1, 3, 'bob'), (2, 5, 'bob'), (3, 1, 'carol'), (4, 5, 'carol'), (5, 40, 'bob');\n")
SHARED_ROWS = ("CREATE POLICY shared_rows ON items{x} FOR SELECT "
               "USING (EXISTS (SELECT 1 FROM shares{x} s WHERE s.item_id = items{x}.id AND s.reader = current_user));")
LEAD_EDITS = "CREATE POLICY lead_edits ON items{x} FOR UPDATE USING ((SELECT lead FROM staff WHERE name = current_user)) WITH CHECK (true);"
SHARED_INSERTS = ("CREATE POLICY shared_inserts ON items{x} FOR INSERT "
                  "WITH CHECK (id IN (SELECT item_id FROM shares{x} WHERE reader = current_user));")
KEEP_SHARED = ("CREATE POLICY keep_shared ON items{x} AS RESTRICTIVE FOR DELETE "
               "USING (NOT EXISTS (SELECT 1 FROM shares{x} s WHERE s.item_id = items{x}.id));")
VAULT_ROWS = "CREATE POLICY vault_rows ON items{x} FOR SELECT TO carol USING (id IN (SELECT v.id FROM vault v));"
READS = [
    (BOB, "SELECT id, body FROM items{x} ORDER BY id;"),
    (CAROL, "SELECT id, body FROM items{x} ORDER BY id;"),
    (BOB, "SELECT count(*) FROM items{x} WHERE body LIKE 'd%';"),
    (CAROL, "SELECT i.id, s.reader FROM items{x} i JOIN shares{x} s ON s.item_id = i.id ORDER BY 1, 2;"),
]
WRITES = [
    (BOB, "UPDATE items{x} SET body = body || '-b' RETURNING id;"),
    (CAROL, "UPDATE items{x} SET body = body || '-c' RETURNING id;"),
    (BOB, "INSERT INTO items{x} VALUES (30, 'bob', 'own');"),
    (BOB, "INSERT INTO items{x} VALUES (40, 'dave', 'shared before it existed');"),
    (BOB, "INSERT INTO items{x} VALUES (41, 'dave', 'not shared');"),
    (CAROL, "INSERT INTO items{x} VALUES (40, 'carol', 'taken');"),
    (BOB, "DELETE FROM items{x} RETURNING id;"),
    (CAROL, "DELETE FROM items{x} WHERE id IN (3, 4) RETURNING id;"),
    (BOB, "SELECT id, owner, body FROM items{x} ORDER BY id;"),
    (CAROL, "SELECT id, owner, body FROM items{x} ORDER BY id;"),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_tail.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_policy_subqueries(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE ROLE bob LOGIN;\nCREATE ROLE carol LOGIN;")
    family = last.Family(cluster, ["items", "shares"], SHARING, SHARING_ROWS)
    family.branch("f")
    for policy in (SHARED_ROWS, LEAD_EDITS, SHARED_INSERTS, KEEP_SHARED):
        family.ddl(policy)
    family.write("f", "INSERT INTO shares{x} VALUES (10, 4, 'bob'); DELETE FROM shares{x} WHERE id = 2;")
    for branch in ("main", "f"):
        write_as(family, branch, READS)
    for branch in ("main", "f"):
        write_as(family, branch, WRITES)
    family.compare("after reads and writes under policies that read another enabled table and a plain table")
    family.branch("k", "f")
    family.write("k", "DELETE FROM shares{x} WHERE reader = 'carol';")
    write_as(family, "k", READS)
    family.ddl(VAULT_ROWS)
    for branch in ("main", "k"):
        family.write(branch, CAROL + "SELECT id FROM items{x} ORDER BY id;")
        family.write(branch, BOB + "SELECT id FROM items{x} ORDER BY id;")
    family.ddl("DROP POLICY vault_rows ON items{x};")
    family.branch("m")
    family.write("m", "INSERT INTO shares{x} VALUES (20, 6, 'bob');")
    write_as(family, "m", READS)
    family.write("m", BOB + "UPDATE items{x} SET body = 'm' WHERE id = 6 RETURNING id;")
    family.write("m", CAROL + "UPDATE items{x} SET body = 'lead on m' WHERE id = 5 RETURNING id;")
    family.merge("m")
    write_as(family, "main", READS)
    family.compare("after merging a branch made from main at the end, which changed what the policies read")
    family.finish("row-level security policies whose expressions read other tables")


def write_as(family: "last.Family", branch: str, statements: list[tuple[str, str]]) -> None:
    for role, sql in statements:
        family.write(branch, role + sql)


def check_late_sequences(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               "CREATE TABLE tickets (id int PRIMARY KEY, n int, val text);\n"
               "CREATE TABLE early (id int PRIMARY KEY, n serial, val text);\n"
               "INSERT INTO tickets VALUES (1, 101, 'x'), (2, 102, 'y');\n"
               "INSERT INTO early (id, val) VALUES (1, 'x'), (2, 'y');\n"
               "SELECT rowbranch.enable('tickets');\nSELECT rowbranch.enable('early');")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["2"]], "enabled tables")
    cluster.ok("CREATE SEQUENCE tickets_n_seq OWNED BY tickets.n;\n"
               "ALTER TABLE tickets ALTER COLUMN n SET DEFAULT nextval('tickets_n_seq');\n"
               "SELECT rowbranch.create_branch('f');")
    rb.expect_equal(cluster.ok("INSERT INTO tickets (id, val) VALUES (10, 'a'), (11, 'b') RETURNING n;"), [["1"], ["2"]],
                    "defaults of two rows inserted on main from the sequence made after enable()")
    rb.expect_equal(cluster.ok("INSERT INTO tickets (id, val) VALUES (12, 'c') RETURNING n;", "f"), [["3"]],
                    "default of a row inserted on f, from the same sequence")
    cluster.fails("TRUNCATE early RESTART IDENTITY;", "0A000")
    cluster.fails("TRUNCATE tickets RESTART IDENTITY;", "0A000")
    cluster.fails("TRUNCATE tickets RESTART IDENTITY;", "0A000", "f")
    expect_tickets(cluster, 4, 3, "after TRUNCATE ... RESTART IDENTITY was refused on main and on f")
    rb.expect_equal(cluster.ok("INSERT INTO tickets (id, val) VALUES (13, 'd') RETURNING n;"), [["4"]],
                    "default of the next row on main after the refused statements")
    cluster.ok("ALTER SEQUENCE tickets_n_seq OWNED BY NONE;\nCREATE SEQUENCE spare_seq;\nALTER SEQUENCE spare_seq OWNED BY tickets.val;")
    cluster.fails("TRUNCATE tickets RESTART IDENTITY;", "0A000")
    expect_tickets(cluster, 5, 3, "after TRUNCATE ... RESTART IDENTITY was refused for a sequence given to a column by ALTER SEQUENCE ... OWNED BY")
    cluster.ok("ALTER SEQUENCE spare_seq OWNED BY NONE;")
    cluster.ok("TRUNCATE tickets RESTART IDENTITY;", "f")
    expect_tickets(cluster, 5, 0, "after TRUNCATE ... RESTART IDENTITY on f, with no sequence owned by the table any more")
    cluster.ok("TRUNCATE tickets CONTINUE IDENTITY;")
    expect_tickets(cluster, 0, 0, "after TRUNCATE ... CONTINUE IDENTITY on main")
    rb.expect_equal(cluster.ok("INSERT INTO tickets (id, val) VALUES (14, 'e') RETURNING n;"), [["5"]],
                    "default of a row inserted on main at the end: no statement of this check restarts the sequence")


def expect_tickets(cluster: "rb.Cluster", on_main: int, on_f: int, when: str) -> None:
    rb.expect_equal(cluster.ok("SELECT count(*) FROM tickets;"), [[str(on_main)]], f"rows of tickets on main {when}")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM tickets;", "f"), [[str(on_f)]], f"rows of tickets on f {when}")


CHECKS = {
    "policy_subqueries": check_policy_subqueries,
    "late_sequences": check_late_sequences,
}


if __name__ == "__main__":
    sys.exit(main())
