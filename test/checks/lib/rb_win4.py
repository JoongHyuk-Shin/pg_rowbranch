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


apps = load("rb_apps")
rb = apps.rb
outcome = apps.outcome

TYPES = "CREATE TYPE mood AS ENUM ('sad', 'ok', 'happy');\nCREATE DOMAIN small AS int CHECK (VALUE < 1000);\n"
TYPED = ("CREATE TABLE {t} (id int PRIMARY KEY, during int4range, d date, n int, j jsonb, a int[], ok boolean, num numeric(6,2), "
         "u uuid, b bytea, e mood, c char(3), v varchar(5), s small, t text);\n"
         "INSERT INTO {t} SELECT g, int4range(g, g + 3), DATE '2026-01-01' + g, g, jsonb_build_object('k', g), ARRAY[g, g + 1], g % 2 = 0, "
         "g + 0.25, NULL, decode('00ff', 'hex'), 'ok', 'abc', 'v' || g, g, 'row ' || g FROM generate_series(1, 24) g;\n")
TYPED_STATEMENTS = [
    "UPDATE {t} SET during = '[5,12)', d = '2027-02-03', num = '1.005' WHERE id = 1 RETURNING id, during, d, num;",
    "UPDATE {t} SET id = 101, during = '[5,12)' WHERE id = 2 RETURNING id, during;",
    "UPDATE {t} SET id = 102, d = '2027-02-03' WHERE id = 3 RETURNING id, d;",
    "UPDATE {t} SET id = 103, n = '7' WHERE id = 4 RETURNING id, n;",
    "UPDATE {t} SET id = 104, j = '{{\"a\": [1, 2]}}' WHERE id = 5 RETURNING id, j;",
    "UPDATE {t} SET id = 105, a = '{{7,8,9}}' WHERE id = 6 RETURNING id, a;",
    "UPDATE {t} SET id = 106, ok = 'yes' WHERE id = 7 RETURNING id, ok;",
    "UPDATE {t} SET id = 107, num = '1.005' WHERE id = 8 RETURNING id, num;",
    "UPDATE {t} SET id = 108, u = 'a0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11' WHERE id = 9 RETURNING id, u;",
    "UPDATE {t} SET id = 109, b = '\\x0102' WHERE id = 10 RETURNING id, b;",
    "UPDATE {t} SET id = 110, e = 'happy' WHERE id = 11 RETURNING id, e;",
    "UPDATE {t} SET id = 111, c = 'x', v = 'vw' WHERE id = 12 RETURNING id, c, v, length(c);",
    "UPDATE {t} SET id = 112, s = '5' WHERE id = 13 RETURNING id, s;",
    "UPDATE {t} SET id = 113, s = '5000' WHERE id = 14 RETURNING id, s;",
    "UPDATE {t} SET id = 114, v = 'too long' WHERE id = 14 RETURNING id, v;",
    "UPDATE {t} SET id = 115, e = 'angry' WHERE id = 14 RETURNING id, e;",
    "UPDATE {t} SET id = 116, d = NULL, n = DEFAULT, t = 'plain text' WHERE id = 15 RETURNING id, d, n, t;",
    "UPDATE {t} SET (id, during, d) = (117, '[1,2)', '2027-03-04') WHERE id = 16 RETURNING id, during, d;",
    "UPDATE {t} SET id = id + 200, d = '2027-05-05', num = '2.5' WHERE id IN (17, 18) RETURNING id, d, num;",
    "UPDATE {t} x SET id = w.new, during = '[8,9)', ok = 'f' FROM (VALUES (19, 119)) w(old, new) WHERE x.id = w.old RETURNING x.id, during, ok;",
    "PREPARE move AS UPDATE {t} SET id = $1, during = $2, d = $3 WHERE id = $4 RETURNING id, during, d;\n"
    "EXECUTE move(120, '[3,4)', '2027-06-07', 20);",
    "UPDATE {t} SET id = 121, a[2] = '42' WHERE id = 21 RETURNING id, a;",
    "UPDATE {t} SET id = 122, num = '12345.678' WHERE id = 22 RETURNING id, num;",
    "UPDATE {t} SET id = 123, d = '2027-13-45' WHERE id = 22 RETURNING id, d;",
    "INSERT INTO {t} (id, during, d, num, c) VALUES (300, '[1,5)', '2027-08-09', '3.14159', 'q') RETURNING id, during, d, num, c;",
    "INSERT INTO {t} (id, during, d) VALUES (300, '[2,6)', '2027-09-10') ON CONFLICT (id) DO UPDATE SET during = '[7,8)', d = '2027-10-11' "
    "RETURNING id, during, d;",
    "DELETE FROM {t} WHERE during = '[23,26)' RETURNING id;",
    "SELECT to_jsonb(r) FROM {t} r ORDER BY id;",
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_win4.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_typed_literals(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + TYPES
               + "".join(TYPED.format(t=name) for name in ("typed", "typed_m", "plain_f", "plain_m", "plain_start"))
               + "SELECT rowbranch.enable('typed');\nSELECT rowbranch.enable('typed_m');\nSELECT rowbranch.create_branch('f');")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["2"]], "tables enabled before the statements run")
    differences: list[str] = []
    for table, plain, branch in (("typed", "plain_f", "f"), ("typed_m", "plain_m", None)):
        for statement in TYPED_STATEMENTS:
            expected = cluster.run(statement.format(t=plain))
            actual = cluster.run(statement.format(t=table), branch)
            if (expected.error, sorted(expected.rows)) != (actual.error, sorted(actual.rows)):
                differences.append(f"`{statement.format(t=table)}` on {branch or 'main'}: a plain table gives {outcome(expected)}, "
                                   f"the enabled table {outcome(actual)}")
    untouched = cluster.run("SELECT to_jsonb(r) FROM typed r ORDER BY id;")
    start = cluster.ok("SELECT to_jsonb(r) FROM plain_start r ORDER BY id;")
    if untouched.error or untouched.rows != start:
        differences.append(f"typed on main, which only f wrote to: expected the starting rows, got {outcome(untouched)}")
    diff = cluster.run("SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'typed'::regclass ORDER BY (pk ->> 'id')::int;")
    changed = cluster.ok("SELECT coalesce(cur.id, was.id), "
                         "CASE WHEN was.id IS NULL THEN 'insert' WHEN cur.id IS NULL THEN 'delete' ELSE 'update' END "
                         "FROM plain_f cur FULL JOIN plain_start was ON cur.id = was.id "
                         "WHERE cur.id IS NULL OR was.id IS NULL OR to_jsonb(cur) IS DISTINCT FROM to_jsonb(was) ORDER BY 1;")
    if diff.error or diff.rows != changed:
        differences.append(f"diff of f after the statements: expected {changed!r}, got {outcome(diff)}")
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {2 * len(TYPED_STATEMENTS)} statements, the rows of main and "
              "the diff of f: " + "; ".join(differences))


CHECKS = {
    "typed_literals": check_typed_literals,
}

if __name__ == "__main__":
    sys.exit(main())
