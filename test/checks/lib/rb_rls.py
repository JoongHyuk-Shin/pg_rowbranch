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
SCHEMA = last.POLICIES
ROWS = last.POLICY_ROWS

PEEK = "CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items{x};\n"
SEEN = ("CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN "
        "IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;\n")
GUARDED = [
    (BOB, "INSERT INTO items{x} (id, body) VALUES (5, 'skipped') ON CONFLICT DO NOTHING RETURNING id;"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (13, 'kept') ON CONFLICT (id) DO NOTHING RETURNING owner;"),
    (BOB, "INSERT INTO items{x} VALUES (14, 'carol', 'not mine') ON CONFLICT DO NOTHING;"),
    (BOB, "INSERT INTO items{x} VALUES (2, 'carol', 'not mine') ON CONFLICT (id) DO NOTHING;"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (5, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken';"),
    (BOB, "INSERT INTO items{x} VALUES (15, 'bob', 'ok'), (16, 'carol', 'not mine');"),
    (BOB, "WITH w AS (INSERT INTO items{x} VALUES (17, 'carol', 'not mine') RETURNING id) SELECT id FROM w;"),
    (BOB, "WITH w AS (INSERT INTO items{x} VALUES (18, 'carol', 'not mine') ON CONFLICT DO NOTHING RETURNING id) SELECT id FROM w;"),
    (BOB, "WITH w AS (UPDATE items{x} SET owner = 'carol' WHERE id = 2 RETURNING id) SELECT id FROM w;"),
    (BOB, "UPDATE items{x} SET body = (SELECT string_agg(o.body, ',' ORDER BY o.id) FROM items{x} o WHERE o.id IN (4, 5, 10)) WHERE id = 2 "
          "RETURNING body;"),
    (BOB, "MERGE INTO items{x} t USING (VALUES (2, '+'), (4, '+'), (5, '+')) s(id, body) ON t.id = s.id "
          "WHEN MATCHED THEN UPDATE SET body = t.body || s.body RETURNING t.id;"),
    (BOB, SEEN + "SELECT id FROM items{x} WHERE pg_temp.seen(body) ORDER BY id;"),
    (BOB, SEEN + "UPDATE items{x} SET body = body WHERE pg_temp.seen(body) RETURNING id;"),
    (BOB, SEEN + "DELETE FROM items{x} WHERE pg_temp.seen(body) AND id < 0 RETURNING id;"),
    (BOB, PEEK + "SELECT id FROM peek ORDER BY id;"),
    (BOB, PEEK + "UPDATE peek SET body = body || '~' RETURNING id;"),
    (BOB, PEEK + "DELETE FROM peek WHERE owner <> 'bob' RETURNING id;"),
    (BOB, PEEK + "INSERT INTO peek VALUES (19, 'carol', 'not mine');"),
    (BOB, "SELECT id FROM items_inv{x} ORDER BY id;"),
    (CAROL, "SELECT id FROM items_inv{x} ORDER BY id;"),
    (BOB, "DELETE FROM items_inv{x} WHERE owner <> 'bob' RETURNING id;"),
    (BOB, "SELECT count(*) FROM items_all{x};"),
]
VIEWS = [
    "CREATE VIEW items_inv{x} WITH (security_invoker = true) AS SELECT id, owner, body FROM items{x};",
    "GRANT SELECT, DELETE ON items_inv{x} TO bob, carol;",
    "CREATE VIEW items_all{x} AS SELECT id FROM items{x};",
    "GRANT SELECT ON items_all{x} TO bob, carol;",
]
UPSERTS = [
    (BOB, "INSERT INTO items{x} (id, body) VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body;"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (2, 'again') ON CONFLICT (id) DO UPDATE SET body = items{x}.body || '+' || EXCLUDED.body "
          "RETURNING body;"),
    (BOB, "UPDATE items{x} SET body = body || '!' WHERE id = 1 RETURNING id;"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (5, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken';"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (3, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken' RETURNING id;"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (10, 'new') ON CONFLICT (id) DO UPDATE SET body = 'never' RETURNING owner, body;"),
    (BOB, "INSERT INTO items{x} VALUES (11, 'carol', 'not his') ON CONFLICT (id) DO UPDATE SET body = 'never';"),
    (BOB, "INSERT INTO items{x} VALUES (2, 'carol', 'not his') ON CONFLICT (id) DO UPDATE SET body = 'kept';"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET owner = 'carol';"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (2, 'same') ON CONFLICT (id) DO UPDATE SET body = 'changed' WHERE items{x}.body = 'no such' "
          "RETURNING id;"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (12, 'a'), (5, 'b') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;"),
    (CAROL, "INSERT INTO items{x} (id, body) VALUES (1, 'hers') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;"),
    (CAROL, "INSERT INTO items{x} (id, body) VALUES (4, 'm4'), (13, 'm13') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body "
            "RETURNING id, owner, body;"),
    (BOB, "SELECT id, owner, body FROM items{x} ORDER BY id;"),
    (CAROL, "SELECT id, owner, body FROM items{x} ORDER BY id;"),
]
UPSERTS_LATER = [
    (BOB, "INSERT INTO items{x} (id, body) VALUES (2, 'later') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body;"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (5, 'later') ON CONFLICT (id) DO UPDATE SET body = 'taken';"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (14, 'later') ON CONFLICT (id) DO UPDATE SET body = 'never' RETURNING owner, body;"),
    (CAROL, "INSERT INTO items{x} (id, body) VALUES (13, 'later') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body;"),
]
UPSERTS_MERGED = [
    (BOB, "INSERT INTO items{x} (id, body) VALUES (1, 'merged') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (15, 'merged') ON CONFLICT (id) DO UPDATE SET body = 'never' RETURNING owner;"),
    (CAROL, "INSERT INTO items{x} (id, body) VALUES (3, 'merged') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;"),
    (CAROL, "INSERT INTO items{x} (id, body) VALUES (5, 'merged') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;"),
]

MERGE_BOTH = ("MERGE INTO items{{x}} t USING (VALUES {values}) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body "
              "WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body){returning};")
MERGES = [
    (BOB, MERGE_BOTH.format(values="(1, 'm1'), (30, 'm30')", returning=" RETURNING merge_action(), t.id, t.owner, t.body")),
    (BOB, MERGE_BOTH.format(values="(5, 'm5')", returning="")),
    (CAROL, "MERGE INTO items{x} t USING (VALUES (1, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body;"),
    (CAROL, "MERGE INTO items{x} t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;"),
    (CAROL, "MERGE INTO items{x} t USING (VALUES (31, 'bob', 'forged')) s(id, owner, body) ON t.id = s.id "
            "WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.owner, s.body);"),
    (BOB, "MERGE INTO items{x} t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = 'carol';"),
    (CAROL, MERGE_BOTH.format(values="(3, 'm3'), (32, 'm32')", returning=" RETURNING merge_action(), t.id, t.owner")),
    (BOB, "MERGE INTO items{x} t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.id;"),
    (BOB, "MERGE INTO items{x} t USING (VALUES (1, 'one')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body RETURNING t.body;"),
    (BOB, "MERGE INTO items{x} t USING (VALUES (1, 'x'), (4, 'x'), (5, 'x')) s(id, body) ON t.id = s.id "
          "WHEN MATCHED THEN UPDATE SET body = t.body || s.body RETURNING t.id;"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (1, 'q') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'sub') "
          "RETURNING body;"),
    (BOB, "INSERT INTO items{x} (id, body) VALUES (5, 'q') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'sub');"),
    (BOB, "SELECT id, owner, body FROM items{x} ORDER BY id;"),
    (CAROL, "SELECT id, owner, body FROM items{x} ORDER BY id;"),
]
MERGES_LATER = [
    (BOB, MERGE_BOTH.format(values="(1, 'later'), (33, 'later')", returning=" RETURNING merge_action(), t.id, t.owner, t.body")),
    (CAROL, "MERGE INTO items{x} t USING (VALUES (1, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body;"),
    (CAROL, MERGE_BOTH.format(values="(3, 'later'), (34, 'later')", returning=" RETURNING merge_action(), t.id, t.owner")),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_rls.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_policies_base(cluster: "rb.Cluster") -> None:
    family = policy_family(cluster)
    family.branch("f")
    family.branch("g")
    for view in VIEWS:
        family.ddl(view)
    for branch in ("main", "f"):
        family.write(branch, BOB + "SELECT id, body FROM items{x} ORDER BY id;")
        family.write(branch, CAROL + "SELECT id FROM items{x} ORDER BY id;")
        family.write(branch, BOB + f"UPDATE items{{x}} SET body = body || '-{branch}' RETURNING id;")
        family.write(branch, BOB + "UPDATE items{x} SET owner = 'carol' WHERE id = 1;")
        family.write(branch, BOB + "INSERT INTO items{x} (id, body) VALUES (10, 'mine') RETURNING owner;")
        family.write(branch, BOB + "INSERT INTO items{x} VALUES (11, 'carol', 'not mine');")
        family.write(branch, BOB + "INSERT INTO items{x} VALUES (3, 'bob', 'a key he cannot see');")
        family.write(branch, CAROL + "UPDATE items{x} SET body = 'c' WHERE id = 2 RETURNING id;")
        family.write(branch, CAROL + "DELETE FROM items{x} WHERE id IN (1, 3) RETURNING id;")
        write_all(family, (branch,), GUARDED)
        family.write(branch, BOB + "SELECT count(*) FROM items{x};")
    family.write("g", BOB + "DELETE FROM items{x} RETURNING id;")
    family.write("g", CAROL + "INSERT INTO items{x} (id, body) VALUES (12, 'hers') RETURNING owner;")
    family.compare("after writes under policies made before enable()")
    family.ddl("ALTER TABLE items{x} DISABLE ROW LEVEL SECURITY;")
    family.write("f", BOB + "SELECT count(*) FROM items{x};")
    family.ddl("ALTER TABLE items{x} ENABLE ROW LEVEL SECURITY;")
    family.ddl("CREATE POLICY bob_reads ON items{x} FOR SELECT TO bob USING (body LIKE 'c%');")
    family.ddl("CREATE POLICY bob_reads ON items{x} FOR SELECT TO bob USING (true);")
    family.ddl("DROP POLICY carol_reads ON items{x};")
    family.branch("k", "f")
    for branch in ("main", "f", "k"):
        family.write(branch, BOB + "SELECT id FROM items{x} ORDER BY id;")
        family.write(branch, CAROL + "SELECT id FROM items{x} ORDER BY id;")
        family.write(branch, BOB + "UPDATE items{x} SET body = 'x' WHERE id = 4 RETURNING id;")
        family.write(branch, BOB + f"INSERT INTO items{{x}} (id, body) VALUES (20, 'late {branch}') RETURNING owner;")
        family.write(branch, BOB + "SELECT id FROM items_inv{x} ORDER BY id;")
        family.write(branch, CAROL + "SELECT id FROM items_inv{x} ORDER BY id;")
        family.write(branch, BOB + PEEK + "DELETE FROM peek WHERE owner <> 'bob' RETURNING id;")
    family.compare("after DISABLE and ENABLE ROW LEVEL SECURITY, CREATE POLICY and DROP POLICY after enable(), and a branch made after them")
    family.branch("m")
    family.write("m", BOB + "UPDATE items{x} SET body = body || '-m' RETURNING id;")
    family.write("m", BOB + "INSERT INTO items{x} (id, body) VALUES (30, 'm') RETURNING owner;")
    family.write("m", CAROL + "DELETE FROM items{x} RETURNING id;")
    family.merge("m")
    family.compare("after merging a branch made from main at the end")
    family.finish("row-level security policies for SELECT, UPDATE, DELETE and INSERT, with ON CONFLICT DO NOTHING and through views")


def check_policies_upsert(cluster: "rb.Cluster") -> None:
    family = policy_family(cluster)
    family.branch("f")
    write_all(family, ("main", "f"), UPSERTS)
    family.compare("after INSERT ... ON CONFLICT DO UPDATE statements by two roles on main and f")
    family.branch("k", "f")
    write_all(family, ("k",), UPSERTS_LATER)
    family.compare("after the same on a branch made from f afterwards")
    family.branch("m")
    write_all(family, ("m",), UPSERTS_MERGED)
    family.merge("m")
    family.compare("after merging a branch made from main at the end")
    family.finish("INSERT ... ON CONFLICT DO UPDATE under row-level security policies")


def check_policies_merge(cluster: "rb.Cluster") -> None:
    family = policy_family(cluster)
    family.branch("f")
    write_all(family, ("main", "f"), MERGES)
    family.compare("after MERGE statements by two roles on main and f")
    family.branch("k", "f")
    write_all(family, ("k",), MERGES_LATER)
    family.compare("after MERGE on a branch made from f afterwards")
    family.branch("m")
    write_all(family, ("m",), MERGES_LATER)
    family.merge("m")
    family.compare("after merging a branch made from main at the end")
    family.finish("MERGE under row-level security policies")


def policy_family(cluster: "rb.Cluster") -> "last.Family":
    cluster.ok("CREATE ROLE bob LOGIN;\nCREATE ROLE carol LOGIN;")
    return last.Family(cluster, ["items"], SCHEMA, ROWS)


def write_all(family: "last.Family", branches: tuple[str, ...], statements: list[tuple[str, str]]) -> None:
    for branch in branches:
        for role, sql in statements:
            family.write(branch, role + sql)


CHECKS = {
    "policies_base": check_policies_base,
    "policies_upsert": check_policies_upsert,
    "policies_merge": check_policies_merge,
}


if __name__ == "__main__":
    sys.exit(main())
