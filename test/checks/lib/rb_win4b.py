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

ACCT = ("CREATE TABLE {t} (id int PRIMARY KEY, email text NOT NULL, slot int, gone boolean NOT NULL DEFAULT false, body text);\n"
        "CREATE UNIQUE INDEX {t}_email_key ON {t} (lower(email));\n"
        "CREATE UNIQUE INDEX {t}_slot_key ON {t} (slot) WHERE NOT gone;\n"
        "INSERT INTO {t} VALUES (1, 'a@x.org', 1, false, 'a'), (2, 'b@x.org', 2, false, 'b'), (3, 'c@x.org', 3, true, 'c'), "
        "(4, 'd@x.org', 4, false, 'd'), (5, 'e@x.org', 5, false, 'e');\n")
ACCT_STATEMENTS = [
    "INSERT INTO {t} (id, email, slot) VALUES (10, 'A@X.org', 10) ON CONFLICT (lower(email)) DO UPDATE SET body = 'again' "
    "RETURNING id, email, slot, body;",
    "INSERT INTO {t} (id, email, slot) VALUES (11, 'new@x.org', 11) ON CONFLICT (lower(email)) DO UPDATE SET body = 'again' RETURNING id, email, body;",
    "INSERT INTO {t} (id, email, slot) VALUES (12, 'B@x.org', 12) ON CONFLICT (lower(email)) DO NOTHING RETURNING id;",
    "INSERT INTO {t} (id, email, slot, body) VALUES (13, 'm@x.org', 2, 'taken') ON CONFLICT (slot) WHERE NOT gone DO UPDATE SET body = EXCLUDED.body "
    "RETURNING id, slot, body;",
    "INSERT INTO {t} (id, email, slot, gone) VALUES (14, 'f@x.org', 2, true) ON CONFLICT (slot) WHERE NOT gone DO NOTHING RETURNING id, slot, gone;",
    "INSERT INTO {t} (id, email, slot) VALUES (15, 'g@x.org', 3) ON CONFLICT (slot) WHERE NOT gone DO NOTHING RETURNING id, slot;",
    "INSERT INTO {t} (id, email, slot) VALUES (1, 'h@x.org', 20) ON CONFLICT (lower(email)) DO NOTHING;",
    "INSERT INTO {t} (id, email, slot) VALUES (16, 'i@x.org', 4) ON CONFLICT (slot) DO NOTHING;",
    "INSERT INTO {t} (id, email, slot) VALUES (17, 'j@x.org', 4) ON CONFLICT (slot) WHERE NOT gone AND slot > 0 DO UPDATE SET body = 'implied' "
    "RETURNING id, body;",
    "INSERT INTO {t} (id, email, slot) VALUES (18, 'k@x.org', 18), (19, 'K@x.org', 19) ON CONFLICT (lower(email)) DO NOTHING RETURNING id;",
    "INSERT INTO {t} (id, email, slot) VALUES (20, 'A@x.org', 20) ON CONFLICT (lower(email)) DO UPDATE SET email = EXCLUDED.email, slot = EXCLUDED.slot "
    "WHERE {t}.body IS NOT NULL RETURNING id, email, slot;",
    "INSERT INTO {t} (id, email, slot) VALUES (21, 'l@x.org', 21) ON CONFLICT (upper(email)) DO NOTHING;",
    "INSERT INTO {t} (id, email, slot) VALUES (22, 'n@x.org', 5) ON CONFLICT (lower(email)) DO UPDATE SET body = 'other index';",
    "DELETE FROM {t} WHERE id = 2 RETURNING id;",
    "INSERT INTO {t} (id, email, slot) VALUES (23, 'B@X.ORG', 2) ON CONFLICT (lower(email)) DO UPDATE SET body = 'never' RETURNING id, email, slot, body;",
    "UPDATE {t} SET gone = true WHERE id = 4 RETURNING id;",
    "INSERT INTO {t} (id, email, slot) VALUES (24, 'o@x.org', 4) ON CONFLICT (slot) WHERE NOT gone DO UPDATE SET body = 'never' RETURNING id, slot, body;",
    "INSERT INTO {t} AS a (id, email, slot) VALUES (25, 'E@x.org', 25) ON CONFLICT (lower(email)) DO UPDATE SET body = a.body || '+' || EXCLUDED.email "
    "RETURNING old.body, new.body;",
    "SELECT to_jsonb(r) FROM {t} r ORDER BY id;",
]
CHANGED = ("SELECT coalesce(cur.id, was.id), CASE WHEN was.id IS NULL THEN 'insert' WHEN cur.id IS NULL THEN 'delete' ELSE 'update' END "
           "FROM {now} cur FULL JOIN {start} was ON cur.id = was.id "
           "WHERE cur.id IS NULL OR was.id IS NULL OR to_jsonb(cur) IS DISTINCT FROM to_jsonb(was) ORDER BY 1;")

STOCK = ("CREATE TABLE {t} (id int PRIMARY KEY, sku text NOT NULL UNIQUE, qty int NOT NULL DEFAULT 1 CHECK (qty >= 0), note text DEFAULT 'none', "
         "total int GENERATED ALWAYS AS (qty * 2) STORED);\n"
         "CREATE INDEX {t}_note_idx ON {t} (note);\nCOMMENT ON COLUMN {t}.sku IS 'stock unit';\n"
         "INSERT INTO {t} (id, sku) VALUES (1, 'a'), (2, 'b');\n")


def columns_of(suffix: str) -> str:
    return ("SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a "
            "LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum "
            "WHERE a.attrelid = '{t}_" + suffix + "'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;")


def constraints_of(suffix: str) -> str:
    return ("SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, '{t}', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint "
            "WHERE conrelid = '{t}_" + suffix + "'::regclass ORDER BY 2, 3, 1;")


def indexes_of(suffix: str) -> str:
    return "SELECT replace(indexdef, '{t}', 'T') FROM pg_indexes WHERE tablename = '{t}_" + suffix + "' ORDER BY 1;"


STOCK_STATEMENTS = [
    "ALTER TABLE {t} ADD COLUMN added int DEFAULT 5;",
    "ALTER TABLE {t} ADD CONSTRAINT {t}_added_check CHECK (added < 100);",
    "CREATE INDEX {t}_added_idx ON {t} (added);",
    "ALTER TABLE {t} ALTER COLUMN note SET NOT NULL;",
    "CREATE TABLE {t}_like (LIKE {t} INCLUDING ALL);",
    columns_of("like"),
    constraints_of("like"),
    indexes_of("like"),
    "INSERT INTO {t}_like (id, sku) VALUES (1, 'a') RETURNING *;",
    "INSERT INTO {t}_like (id, sku) VALUES (2, 'a');",
    "INSERT INTO {t}_like (id, sku, qty) VALUES (3, 'c', -1);",
    "INSERT INTO {t}_like (id, sku, added) VALUES (4, 'd', 100);",
    "INSERT INTO {t}_like (id, sku, note) VALUES (5, 'e', NULL);",
    "INSERT INTO {t}_like (id, sku, total) VALUES (6, 'f', 1);",
    "SELECT col_description('{t}_like'::regclass, 2);",
    "CREATE TABLE {t}_bare (LIKE {t});",
    columns_of("bare"),
    "INSERT INTO {t}_bare (id, sku) VALUES (1, 'a');",
    "CREATE TABLE {t}_some (LIKE {t} INCLUDING DEFAULTS INCLUDING CONSTRAINTS INCLUDING INDEXES);",
    columns_of("some"),
    constraints_of("some"),
    indexes_of("some"),
    "CREATE TEMP TABLE {t}_stage (LIKE {t} INCLUDING ALL);\nINSERT INTO {t}_stage (id, sku) VALUES (1, 'a'), (1, 'b');",
    "CREATE TABLE {t}_more (LIKE {t} INCLUDING ALL, extra int CHECK (extra > 0));\nINSERT INTO {t}_more (id, sku, extra) VALUES (1, 'a', 0);",
    constraints_of("more"),
    "SELECT id, sku, qty, note, total, added FROM {t} ORDER BY id;",
]

COLUMNS_SETUP = ("CREATE TABLE {log} (id int PRIMARY KEY, name text);\nINSERT INTO {log} VALUES (1, 'one'), (2, 'two'), (3, 'three');\n"
                 "CREATE TABLE {t} (id int PRIMARY KEY, n int, body text);\n"
                 "INSERT INTO {t} SELECT g, g, 'row ' || g FROM generate_series(1, 6) g;\n")
EARLY_WRITES = [
    ("f", "UPDATE {t} SET n = 60, body = 'f6' WHERE id = 6 RETURNING id, n;"),
    ("f", "INSERT INTO {t} VALUES (7, 7, 'f7') RETURNING id;"),
    ("f", "DELETE FROM {t} WHERE id = 5 RETURNING id;"),
    ("main", "UPDATE {t} SET n = 10 WHERE id = 1 RETURNING id, n;"),
]
KEYED_COLUMNS = [
    "ALTER TABLE {t} ADD COLUMN code text UNIQUE;",
    "ALTER TABLE {t} ADD COLUMN dflt int DEFAULT 7 UNIQUE;",
    "ALTER TABLE {t} ADD COLUMN ref int REFERENCES {log};",
    "ALTER TABLE {t} ADD COLUMN badref int DEFAULT 9 REFERENCES {log};",
    "ALTER TABLE {t} ADD COLUMN owner int DEFAULT 2 REFERENCES {log};",
    "ALTER TABLE {t} ADD COLUMN IF NOT EXISTS ref int REFERENCES {log};",
]
KEYED_WRITES = [
    ("main", "UPDATE {t} SET code = 'm' WHERE id = 3 RETURNING id, code;"),
    ("f", "UPDATE {t} SET code = 'm' WHERE id = 4 RETURNING id, code;"),
    ("f", "UPDATE {t} SET code = 'a' WHERE id = 2 RETURNING id, code;"),
    ("f", "INSERT INTO {t} (id, n, body, code) VALUES (8, 8, 'f8', 'a');"),
    ("main", "INSERT INTO {t} (id, n, body, code) VALUES (9, 9, 'm9', 'm');"),
    ("main", "UPDATE {t} SET code = 'n' WHERE id = 3 RETURNING id, code;"),
    ("g", "INSERT INTO {t} (id, n, body, code, ref) VALUES (20, 20, 'g20', 'g', 3) RETURNING id, code, ref, owner;"),
    ("g", "INSERT INTO {t} (id, n, body, code, ref) VALUES (21, 21, 'g21', 'g', 1);"),
    ("g", "INSERT INTO {t} (id, n, body, code, ref) VALUES (22, 22, 'g22', 'h', 4);"),
    ("f", "INSERT INTO {t} (id, n, body, code) VALUES (30, 0, 'x', 'a') ON CONFLICT ON CONSTRAINT {t}_code_key DO UPDATE SET body = 'by name' "
          "RETURNING id, code, body;"),
    ("f", "UPDATE {t} SET ref = 3 WHERE id = 2 RETURNING id, ref;"),
    ("f", "UPDATE {t} SET ref = 4 WHERE id = 2;"),
    ("main", "INSERT INTO {t} (id, n, body, ref) VALUES (10, 10, 'm10', 5);"),
    ("main", "INSERT INTO {t} (id, n, body, ref) VALUES (10, 10, 'm10', 1) RETURNING id, ref, owner;"),
    ("f", "DELETE FROM {log} WHERE id = 3;"),
    ("main", "DELETE FROM {log} WHERE id = 2;"),
    ("f", "INSERT INTO {t} (id, n, body) VALUES (13, 13, 'f13') RETURNING id, code, ref, owner;"),
]
GENERATED_WRITES = [
    ("f", "UPDATE {t} SET n = 21 WHERE id = 2 RETURNING id, n, twice;"),
    ("main", "INSERT INTO {t} (id, n, body) VALUES (11, 11, 'm11') RETURNING id, twice;"),
    ("f", "INSERT INTO {t} (id, n, body, twice) VALUES (12, 1, 'x', 5);"),
    ("main", "UPDATE {t} SET twice = 1 WHERE id = 1;"),
    ("g", "SELECT id, n, twice FROM {t} ORDER BY id;"),
    ("f", "INSERT INTO {t} (id, n, body) VALUES (14, NULL, 'f14') RETURNING id, twice;"),
    ("main", "UPDATE {t} SET twice = DEFAULT, n = 3 WHERE id = 3 RETURNING id, twice;"),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_win4b.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_upsert_index_targets(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               + "".join(ACCT.format(t=name) for name in ("acct", "acct_m", "acct_f_plain", "acct_m_plain", "acct_start"))
               + "SELECT rowbranch.enable('acct');\nSELECT rowbranch.enable('acct_m');\nSELECT rowbranch.create_branch('f');")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["2"]], "tables enabled before the statements run")
    differences = twin_differences(cluster, ACCT_STATEMENTS, (("acct", "acct_f_plain", "f"), ("acct_m", "acct_m_plain", None)))
    start = cluster.ok("SELECT to_jsonb(r) FROM acct_start r ORDER BY id;")
    untouched = cluster.run("SELECT to_jsonb(r) FROM acct r ORDER BY id;")
    if untouched.error or untouched.rows != start:
        differences.append(f"acct on main, which only f wrote to: expected the starting rows, got {outcome(untouched)}")
    changed = cluster.ok(CHANGED.format(now="acct_f_plain", start="acct_start"))
    diff = cluster.run("SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'acct'::regclass ORDER BY (pk ->> 'id')::int;")
    if diff.error or diff.rows != changed:
        differences.append(f"diff of f after the statements: expected {changed!r}, got {outcome(diff)}")
    merged = cluster.run("SELECT rowbranch.merge('f');")
    if merged.error or merged.rows != [[str(len(changed))]]:
        differences.append(f"merge of f: expected {len(changed)} rows applied, got {outcome(merged)}")
    expected = cluster.ok("SELECT to_jsonb(r) FROM acct_f_plain r ORDER BY id;")
    after = cluster.run("SELECT to_jsonb(r) FROM acct r ORDER BY id;")
    if after.error or after.rows != expected:
        differences.append(f"acct on main after merging f: expected {expected!r}, got {outcome(after)}")
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {2 * len(ACCT_STATEMENTS)} statements with a conflict target "
              "on a partial or expression unique index, the rows of main, the diff of f and its merge: " + "; ".join(differences))


def check_add_column_kinds(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;")
    mirror = apps.Mirror(cluster, "items", COLUMNS_SETUP)
    cluster.ok("SELECT rowbranch.enable('items_log');")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["2"]], "tables enabled before the first branch")
    mirror.branch("f")
    cluster.ok(referenced_copy(mirror, "f"))
    for branch, statement in EARLY_WRITES:
        mirror.write(branch, statement)
    for statement in KEYED_COLUMNS:
        mirror.ddl(statement)
    mirror.compare("after ADD COLUMN with UNIQUE and with REFERENCES")
    mirror.branch("g")
    cluster.ok(referenced_copy(mirror, "g")
               + "".join(f"ALTER TABLE {copy} ADD FOREIGN KEY (ref) REFERENCES {mirror.log('g')}, ADD FOREIGN KEY (owner) REFERENCES {mirror.log('g')};\n"
                         for copy in (mirror.plain("g"), mirror.base("g"))))
    for branch, statement in KEYED_WRITES:
        mirror.write(branch, statement)
    mirror.ddl("ALTER TABLE {t} DROP CONSTRAINT {t}_owner_fkey;")
    mirror.write("main", "UPDATE {t} SET owner = 99 WHERE id = 10 RETURNING id, owner;")
    mirror.compare("after writes to the new columns")
    mirror.merge("f")
    mirror.compare("after merging f")
    mirror.ddl("ALTER TABLE {t} ADD COLUMN twice int GENERATED ALWAYS AS (n * 2) STORED;")
    for branch, statement in GENERATED_WRITES:
        mirror.write(branch, statement)
    mirror.compare("after ADD COLUMN ... GENERATED ALWAYS AS (...) STORED and writes")
    mirror.finish("ADD COLUMN with UNIQUE, REFERENCES and GENERATED ... STORED on an enabled table")


def check_like_enabled(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               + "".join(STOCK.format(t=name) for name in ("stock", "stock_m", "stock_f_plain", "stock_m_plain"))
               + "SELECT rowbranch.enable('stock');\nSELECT rowbranch.enable('stock_m');\nSELECT rowbranch.create_branch('f');")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["2"]], "tables enabled before the statements run")
    differences = twin_differences(cluster, STOCK_STATEMENTS, (("stock", "stock_f_plain", "f"), ("stock_m", "stock_m_plain", None)))
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {2 * len(STOCK_STATEMENTS)} statements around "
              "CREATE TABLE ... (LIKE <enabled table>): " + "; ".join(differences))


def check_refused_inputs(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               "CREATE TABLE par (id int PRIMARY KEY, v text);\nCREATE TABLE kid (extra int) INHERITS (par);\n"
               "INSERT INTO par VALUES (1, 'p');\nINSERT INTO kid VALUES (2, 'k', 9);\n"
               "CREATE TABLE top (id int PRIMARY KEY, v text);\nCREATE TABLE sub (id int PRIMARY KEY, v text, extra int);\n"
               "ALTER TABLE sub INHERIT top;\nINSERT INTO sub VALUES (3, 's', 1);\n"
               "CREATE TABLE lone (id int PRIMARY KEY, v text);\nINSERT INTO lone VALUES (1, 'l');")
    cluster.fails("SELECT rowbranch.enable('par');", "RB400")
    cluster.fails("SELECT rowbranch.enable('sub');", "RB400")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["0"]], "tables enabled after enable() of a parent and of a child")
    rb.expect_equal(cluster.ok("SELECT relname, relkind FROM pg_class WHERE oid IN ('par'::regclass, 'kid'::regclass, 'top'::regclass, 'sub'::regclass) "
                               "ORDER BY 1;"),
                    [["kid", "r"], ["par", "r"], ["sub", "r"], ["top", "r"]], "the four tables after the refused enable() calls")
    rb.expect_equal(cluster.ok("SELECT * FROM par ORDER BY id;"), [["1", "p"], ["2", "k"]], "rows read through the parent after the refused enable()")
    rb.expect_equal(cluster.ok("SELECT * FROM kid;"), [["2", "k", "9"]], "rows and columns of the child after the refused enable() of its parent")
    rb.expect_equal(cluster.ok("SELECT * FROM top;"), [["3", "s"]], "rows read through the parent after the refused enable() of its child")
    rb.expect_equal(cluster.ok("SELECT * FROM sub;"), [["3", "s", "1"]], "rows and columns of the child after its refused enable()")
    cluster.ok("SELECT rowbranch.enable('lone');")
    cluster.fails("SELECT rowbranch.create_branch('');", "RB400")
    cluster.fails("SELECT rowbranch.create_branch(NULL);", "RB400")
    rb.expect_equal(cluster.ok("SELECT name, parent FROM rowbranch.branches() ORDER BY 1;"), [["main", ""]], "branches after the refused calls")
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.ok("INSERT INTO lone VALUES (2, 'f');", "f")
    rb.expect_equal(cluster.ok("SELECT id FROM lone ORDER BY id;"), [["1"]], "rows of lone on main after a write on f")
    rb.expect_equal(cluster.ok("SELECT id FROM lone ORDER BY id;", "f"), [["1"], ["2"]], "rows of lone on f")
    rb.expect_equal(cluster.ok("SELECT name, parent FROM rowbranch.branches() ORDER BY 1;"), [["f", "main"], ["main", ""]], "branches at the end")


def twin_differences(cluster: "rb.Cluster", statements: list[str], pairs: tuple[tuple[str, str, str | None], ...]) -> list[str]:
    differences: list[str] = []
    for table, plain, branch in pairs:
        for statement in statements:
            expected = cluster.run(statement.format(t=plain))
            actual = cluster.run(statement.format(t=table), branch)
            if (expected.error, sorted(expected.rows)) != (actual.error, sorted(actual.rows)):
                differences.append(f"`{statement.format(t=table)}` on {branch or 'main'}: a plain table gives {outcome(expected)}, "
                                   f"the enabled table {outcome(actual)}")
    return differences


def referenced_copy(mirror: "apps.Mirror", branch: str) -> str:
    return (f"CREATE TABLE {mirror.log(branch)} (LIKE {mirror.log('main')} INCLUDING ALL);\n"
            f"INSERT INTO {mirror.log(branch)} SELECT * FROM {mirror.log('main')};\n")


CHECKS = {
    "upsert_index_targets": check_upsert_index_targets,
    "add_column_kinds": check_add_column_kinds,
    "like_enabled": check_like_enabled,
    "refused_inputs": check_refused_inputs,
}

if __name__ == "__main__":
    sys.exit(main())
