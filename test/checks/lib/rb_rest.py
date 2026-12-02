import importlib.util
import json
import re
import subprocess
import sys
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


nxt = load("rb_next")
apps = nxt.apps
ops = nxt.ops
rb = nxt.rb

MANY_SETUP = ("CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int, tag text DEFAULT 'none');\n"
              "INSERT INTO {t} SELECT k, 'v' || k, k * 10 FROM generate_series(1, 6) k;\n")
MAINT_SETUP = ("CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, grp int, n int);\n"
               "COMMENT ON TABLE {t} IS 'made before';\nCOMMENT ON COLUMN {t}.val IS 'a value';\n"
               "CREATE INDEX {t}_n ON {t} (n);\n"
               "INSERT INTO {t} SELECT k, 'v' || k % 10, k % 100, k % 100 FROM generate_series(1, 5000) k;\n"
               "GRANT SELECT ON {t} TO bob;\n")
MAINT_FIRST = [
    (None, "SELECT coalesce(obj_description('{t}'::regclass, 'pg_class'), '-'), coalesce(col_description('{t}'::regclass, 2), '-');"),
    (None, "REINDEX TABLE {t};"),
    (None, "REINDEX INDEX {t}_n;"),
    (None, "REINDEX INDEX {t}_pkey;"),
    ("bob", "REINDEX TABLE {t};"),
    (None, "CLUSTER {t} USING {t}_n;"),
    (None, "CLUSTER {t};"),
    ("bob", "CLUSTER {t} USING {t}_pkey;"),
    (None, "CREATE STATISTICS {t}_stat (dependencies) ON grp, n FROM {t};"),
    (None, "CREATE STATISTICS {t}_stat (dependencies) ON grp, n FROM {t};"),
    ("bob", "CREATE STATISTICS {t}_bob ON grp, n FROM {t};"),
    (None, "ANALYZE {t};"),
]
MAINT_SECOND = [
    (None, "ALTER TABLE {t} SET (fillfactor = 70);"),
    (None, "ALTER TABLE {t} SET (autovacuum_enabled = false);"),
    (None, "ALTER TABLE {t} RESET (fillfactor);"),
    (None, "ALTER TABLE {t} SET (no_such_parameter = 1);"),
    ("bob", "ALTER TABLE {t} SET (fillfactor = 50);"),
    (None, "ALTER TABLE {t} ALTER COLUMN val SET STATISTICS 50;"),
    (None, "ALTER INDEX {t}_n RENAME TO {t}_n2;"),
    (None, "DROP INDEX {t}_n;"),
    (None, "CREATE INDEX {t}_n ON {t} (n);"),
    (None, "DROP INDEX {t}_n2;"),
    ("bob", "ALTER INDEX {t}_n RENAME TO {t}_bob;"),
    (None, "ALTER INDEX {t}_pkey RENAME TO {t}_pk;"),
    (None, "INSERT INTO {t} VALUES (1, 'dup', 0, 0) ON CONFLICT ON CONSTRAINT {t}_pk DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (1, 'dup', 0, 0) ON CONFLICT ON CONSTRAINT {t}_pkey DO NOTHING RETURNING id;"),
    (None, "REINDEX INDEX {t}_pk;"),
    (None, "DROP STATISTICS {t}_stat;"),
    (None, "DROP STATISTICS {t}_stat;"),
    (None, "SELECT count(*), sum(id), min(val), max(val) FROM {t};"),
]
REST_TABLE = ("CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int DEFAULT 7, tags text[] DEFAULT '{{a,b}}');\n"
              "INSERT INTO {t} (id, val, n) SELECT k, 'v' || k, k FROM generate_series(1, 60) k;\n")
REST_FIRST = "UPDATE {t} SET val = val || '+A' WHERE id = {k};"
REST_SECONDS = [
    "UPDATE {t} t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND p.id = {k} RETURNING t.val, p.id;",
    "UPDATE {t} t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND p.id = {k} RETURNING *;",
    "DELETE FROM {t} t USING picks p WHERE t.id = p.id AND p.id = {k} RETURNING t.val, p.id;",
    "WITH noted AS (INSERT INTO seen_keys VALUES ({k}) RETURNING k) UPDATE {t} SET val = val || '+B' WHERE id = {k} RETURNING val;",
    "UPDATE {t} SET (val, n) = (SELECT val || '+B', n + 1) WHERE id = {k} RETURNING val, n;",
    "UPDATE {t} SET val = val || '+B' WHERE id IN (SELECT s.id FROM {t} s WHERE s.id = {k}) RETURNING val;",
    "MERGE INTO {t} t USING (VALUES ({k})) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = t.val || '+B' RETURNING t.val;",
    "UPDATE {t} SET id = id + 100 WHERE id = {k} RETURNING id, val;",
    "UPDATE {t} SET tags[1] = tags[1] || '+B' WHERE id = {k} RETURNING val, tags;",
    "WITH l AS (SELECT id FROM {t} WHERE id = {k} + 1000 FOR UPDATE) UPDATE {t} SET val = val || '+B' WHERE id = {k} RETURNING val;",
]
UPSERT_TABLES = {
    "counted": "CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, code text, seq int GENERATED ALWAYS AS IDENTITY);\n",
    "noted": "CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, code text);\n"
             "CREATE FUNCTION {t}_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NULL; END $$;\n"
             "CREATE TRIGGER seen AFTER INSERT OR UPDATE ON {t} FOR EACH STATEMENT EXECUTE FUNCTION {t}_seen();\n",
    "coded": "CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, code text UNIQUE);\n",
    "simple": "CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, code text);\n",
}
UPSERT_A = "INSERT INTO {t} (id, val, code) VALUES ({k}, 'A', 'code{k}') ON CONFLICT (id) DO UPDATE SET val = {t}.val || '+A';"
UPSERT_B = "INSERT INTO {t} (id, val, code) VALUES ({k}, 'B', 'other{k}') ON CONFLICT (id) DO UPDATE SET val = {t}.val || '+B' RETURNING id, val;"
UPSERT_PAIRS = {
    "counted": [(UPSERT_A, UPSERT_B)],
    "noted": [(UPSERT_A, UPSERT_B)],
    "coded": [
        ("INSERT INTO {t} (id, val, code) VALUES ({k}, 'A', 'code{k}') ON CONFLICT DO NOTHING;",
         "INSERT INTO {t} (id, val, code) VALUES ({k}, 'B', 'other{k}') ON CONFLICT DO NOTHING RETURNING id, val;"),
        ("INSERT INTO {t} (id, val, code) VALUES ({k}, 'A', 'code{k}') ON CONFLICT DO NOTHING;",
         "INSERT INTO {t} (id, val, code) VALUES ({k} + 500, 'B', 'code{k}') ON CONFLICT DO NOTHING RETURNING id, val;"),
    ],
    "simple": [
        (UPSERT_A, "INSERT INTO {t} (id, val, code) VALUES ({k}, 'B', 'other{k}') ON CONFLICT (id) DO UPDATE SET val = (SELECT {t}.val || '+B') "
                   "RETURNING id, val;"),
        (UPSERT_A, "INSERT INTO {t} (id, val, code) VALUES ({k}, 'B', 'other{k}') ON CONFLICT (id) DO UPDATE SET val = {t}.val || '+B' "
                   "RETURNING old.val, new.val;"),
        (UPSERT_A, "INSERT INTO {t} (id, val, code) VALUES ({k}, 'B', 'other{k}') ON CONFLICT (id) DO UPDATE SET (val, code) = ({t}.val || '+B', 'set') "
                   "WHERE {t}.val <> 'never' RETURNING *;"),
    ],
}
FK_TABLES = ("CREATE TABLE authors{s} (id int PRIMARY KEY, name text);\n"
             "CREATE TABLE books{s} (id int PRIMARY KEY, author_id int CONSTRAINT books{s}_author_fk REFERENCES authors{s} (id) "
             "DEFERRABLE INITIALLY DEFERRED, title text);\n"
             "CREATE TABLE notes{s} (id int PRIMARY KEY, book_id int CONSTRAINT notes{s}_book_fk REFERENCES books{s} (id) "
             "DEFERRABLE INITIALLY IMMEDIATE);\n"
             "INSERT INTO authors{s} VALUES (1, 'a1'), (2, 'a2');\nINSERT INTO books{s} VALUES (1, 1, 'b1'), (2, 2, 'b2');\n"
             "INSERT INTO notes{s} VALUES (1, 1);\n")
FK_ONLY = {
    "main": ["DELETE FROM books{s} WHERE id = 2 RETURNING id;"],
    "f": ["INSERT INTO authors{s} VALUES (6, 'only on f') RETURNING id;"],
}
FK_STEPS = [
    "BEGIN;\nINSERT INTO books{s} VALUES (10, 5, 'early');\nINSERT INTO authors{s} VALUES (5, 'late');\nCOMMIT;\nSELECT count(*) FROM books{s} WHERE author_id = 5;",
    "BEGIN;\nINSERT INTO books{s} VALUES (11, 6, 'orphan unless its author is there') RETURNING id;\nCOMMIT;",
    "SELECT count(*) FROM books{s} WHERE id = 11;",
    "BEGIN;\nSET CONSTRAINTS ALL IMMEDIATE;\nINSERT INTO books{s} VALUES (12, 7, 'orphan') RETURNING id;\nSELECT 'not reached';\nCOMMIT;",
    "BEGIN;\nINSERT INTO books{s} VALUES (13, 7, 'pending') RETURNING id;\nSET CONSTRAINTS books{s}_author_fk IMMEDIATE;\nSELECT 'not reached';\nCOMMIT;",
    "BEGIN;\nDELETE FROM authors{s} WHERE id = 5;\nDELETE FROM books{s} WHERE author_id = 5;\nCOMMIT;\nSELECT count(*) FROM authors{s} WHERE id = 5;",
    "BEGIN;\nDELETE FROM authors{s} WHERE id = 2 RETURNING id;\nCOMMIT;",
    "SELECT count(*) FROM authors{s} WHERE id = 2;",
    "BEGIN;\nUPDATE authors{s} SET id = 100 WHERE id = 1;\nUPDATE books{s} SET author_id = 100 WHERE author_id = 1;\nCOMMIT;\n"
    "SELECT id, author_id FROM books{s} ORDER BY id;",
    "BEGIN;\nUPDATE authors{s} SET id = 101 WHERE id = 100 RETURNING id;\nCOMMIT;",
    "BEGIN;\nSAVEPOINT s;\nINSERT INTO books{s} VALUES (14, 8, 'gone');\nROLLBACK TO s;\nINSERT INTO books{s} VALUES (15, 100, 'kept');\nCOMMIT;\n"
    "SELECT id FROM books{s} WHERE id IN (14, 15);",
    "BEGIN;\nINSERT INTO notes{s} VALUES (20, 99) RETURNING id;\nSELECT 'not reached';\nCOMMIT;",
    "BEGIN;\nSET CONSTRAINTS notes{s}_book_fk DEFERRED;\nINSERT INTO notes{s} VALUES (21, 30);\nINSERT INTO books{s} VALUES (30, 100, 'for the note');\nCOMMIT;\n"
    "SELECT id, book_id FROM notes{s} ORDER BY id;",
    "BEGIN;\nSET CONSTRAINTS ALL DEFERRED;\nINSERT INTO notes{s} VALUES (22, 31) RETURNING id;\nCOMMIT;",
    "SELECT (SELECT count(*) FROM authors{s}), (SELECT count(*) FROM books{s}), (SELECT count(*) FROM notes{s});",
]
RAN_AS = re.compile(r"shift ran as <([^>]*)>")
CODE_STEPS = [
    ("alice", None, "INSERT INTO hers VALUES (10, 'x', 10);"),
    ("bob", None, "INSERT INTO hers VALUES (11, 'x', 11);"),
    ("bob", "f", "INSERT INTO hers VALUES (12, 'x', 12);"),
    ("bob", "f", "UPDATE hers SET n = n + 1 WHERE id = 1;"),
    ("alice", "f", "UPDATE hers SET val = 'y' WHERE id = 2;"),
    ("bob", "f", "DELETE FROM hers WHERE id = 3;"),
    ("bob", None, "INSERT INTO hers VALUES (11, 'x', 11) ON CONFLICT (id) DO UPDATE SET val = 'up';"),
    ("bob", "f", "SELECT count(*) FROM hers;"),
    ("alice", None, "SELECT rowbranch.merge('f');"),
    ("carol", None, "SELECT rowbranch.create_branch('g');"),
    ("bob", "g", "UPDATE hers SET n = 50 WHERE id = 10;"),
    ("carol", None, "SELECT rowbranch.merge('g');"),
    ("carol", None, "SELECT rowbranch.drop_branch('g');"),
]


DISABLE_TABLE = ("CREATE TABLE {t} (id serial PRIMARY KEY, val text NOT NULL DEFAULT 'none', code text UNIQUE, n int CHECK (n >= 0));\n"
                 "CREATE INDEX {t}_n ON {t} (n);\nCREATE TABLE {t}_log (what text);\n"
                 "CREATE FUNCTION {t}_note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO {t}_log VALUES (TG_OP); RETURN NEW; END $$;\n"
                 "CREATE TRIGGER noted AFTER INSERT ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_note();\n"
                 "INSERT INTO {t} (val, code, n) SELECT 'v' || k, 'c' || k, k FROM generate_series(1, 5) k;\n"
                 "GRANT SELECT, UPDATE ON {t} TO bob;\nCREATE VIEW {t}_view AS SELECT id, val FROM {t} WHERE n > 2;\n")
DISABLE_BEFORE = [
    "INSERT INTO {t} (val, code, n) VALUES ('new', 'c6', 6) RETURNING id;",
    "UPDATE {t} SET val = 'changed' WHERE id = 2 RETURNING val;",
    "DELETE FROM {t} WHERE id = 3 RETURNING id;",
    "ALTER TABLE {t} ADD COLUMN extra int DEFAULT 7;",
    "CREATE INDEX {t}_extra ON {t} (extra);",
    "COMMENT ON TABLE {t} IS 'kept';",
    "ALTER TABLE {t} ADD CONSTRAINT {t}_extra_small CHECK (extra < 100);",
]
DISABLE_ON_F = "UPDATE {t} SET val = 'from f' WHERE id = 4;\nINSERT INTO {t} (val, code, n) VALUES ('f7', 'c7', 7);"
DISABLE_SHAPE = [
    "SELECT relkind, relpersistence FROM pg_class WHERE oid = '{t}'::regclass;",
    "SELECT to_jsonb(r) FROM {t} r ORDER BY id;",
    "SELECT a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, coalesce(pg_get_expr(d.adbin, d.adrelid), '-') FROM pg_attribute a "
    "LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = '{t}'::regclass AND a.attnum > 0 "
    "AND NOT a.attisdropped ORDER BY a.attnum;",
    "SELECT indexname, indexdef FROM pg_indexes WHERE schemaname = 'public' AND tablename = '{t}' ORDER BY indexname;",
    "SELECT conname, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = '{t}'::regclass ORDER BY conname;",
    "SELECT tgname, pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid = '{t}'::regclass AND NOT tgisinternal ORDER BY tgname;",
    "SELECT grantee, privilege_type FROM information_schema.role_table_grants WHERE table_schema = 'public' AND table_name = '{t}' ORDER BY 1, 2;",
    "SELECT relowner::regrole, obj_description(oid, 'pg_class'), pg_get_serial_sequence('{t}', 'id') FROM pg_class WHERE oid = '{t}'::regclass;",
    "SELECT * FROM {t}_view ORDER BY id;",
]
DISABLE_AFTER = [
    (None, "INSERT INTO {t} (val, code, n) VALUES ('after', 'c8', 8) RETURNING id;"),
    (None, "INSERT INTO {t} (id, val, code, n) VALUES (1, 'dup', 'c9', 9);"),
    (None, "INSERT INTO {t} (val, code, n) VALUES ('dupcode', 'c1', 1);"),
    (None, "INSERT INTO {t} (val, code, n) VALUES ('neg', 'c10', -1);"),
    (None, "INSERT INTO {t} (code, n) VALUES ('c11', 11) RETURNING val, extra;"),
    (None, "UPDATE {t} SET val = NULL WHERE id = 1;"),
    (None, "SELECT what, count(*) FROM {t}_log GROUP BY 1 ORDER BY 1;"),
    (None, "ALTER TABLE {t} ADD COLUMN a int, ALTER COLUMN val SET DEFAULT 'x';"),
    (None, "REINDEX TABLE {t};"),
    (None, "SELECT count(*) FROM {t} TABLESAMPLE BERNOULLI (100);"),
    (None, "SELECT DISTINCT tableoid = '{t}'::regclass FROM {t};"),
    ("bob", "UPDATE {t} SET val = 'bob' WHERE id = 1 RETURNING val;"),
    ("bob", "DELETE FROM {t} WHERE id = 1;"),
    (None, "SELECT to_jsonb(r) FROM {t} r ORDER BY id;"),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_rest.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_alter_many(cluster: "rb.Cluster") -> None:
    mirror = apps.started(cluster, MANY_SETUP)
    mirror.write("f", "UPDATE {t} SET n = 21 WHERE id = 2 RETURNING n;")
    mirror.ddl("ALTER TABLE {t} ALTER COLUMN n TYPE bigint, ALTER COLUMN n SET DEFAULT 5, ALTER COLUMN n SET NOT NULL;")
    mirror.write("g", "INSERT INTO {t} (id, val) VALUES (10, 'g10') RETURNING n, pg_typeof(n);")
    mirror.write("f", "UPDATE {t} SET n = NULL WHERE id = 1;")
    mirror.write("f", "UPDATE {t} SET n = 5000000000 WHERE id = 1 RETURNING n;")
    mirror.compare("after TYPE, SET DEFAULT and SET NOT NULL of one column in one statement")

    mirror.ddl("ALTER TABLE {t} ADD COLUMN price numeric DEFAULT 1.5, ADD COLUMN note text, DROP COLUMN tag;")
    mirror.write("f", "INSERT INTO {t} (id, val) VALUES (11, 'f11') RETURNING price, note IS NULL;")
    mirror.write("main", "SELECT * FROM {t} WHERE id = 1;")
    mirror.ddl("ALTER TABLE {t} ADD CONSTRAINT price_positive CHECK (price > 0), ALTER COLUMN note SET DEFAULT 'n/a', ALTER COLUMN val DROP NOT NULL;")
    mirror.write("g", "UPDATE {t} SET price = -1 WHERE id = 3;")
    mirror.write("g", "INSERT INTO {t} (id) VALUES (12) RETURNING val IS NULL, note, price;")
    mirror.compare("after two ADD COLUMN with DROP COLUMN, and after ADD CONSTRAINT with SET DEFAULT and DROP NOT NULL")

    mirror.ddl("ALTER TABLE {t} ADD COLUMN extra int DEFAULT 0, ALTER COLUMN note SET NOT NULL;")
    mirror.write("main", "SELECT extra FROM {t} LIMIT 1;")
    mirror.write("f", "INSERT INTO {t} (id, val, note) VALUES (13, 'f13', NULL) RETURNING note IS NULL;")
    mirror.compare("after a statement whose second action fails, which must leave nothing of the first")

    mirror.ddl("ALTER TABLE {t} DROP CONSTRAINT price_positive, DROP COLUMN note, ADD COLUMN flag boolean NOT NULL DEFAULT false;")
    mirror.write("g", "UPDATE {t} SET price = -1 WHERE id = 3 RETURNING price, flag;")
    mirror.ddl("ALTER TABLE {t} ADD COLUMN code text, ADD CONSTRAINT {t}_code_key UNIQUE (code);")
    mirror.write("f", "INSERT INTO {t} (id, val, code) VALUES (14, 'f14', 'a') RETURNING code;")
    mirror.write("f", "INSERT INTO {t} (id, val, code) VALUES (15, 'f15', 'a');")
    mirror.write("g", "INSERT INTO {t} (id, val, code) VALUES (16, 'g16', 'b') RETURNING code;")
    mirror.branch("k")
    mirror.write("k", "INSERT INTO {t} (id, val) VALUES (17, 'k17') RETURNING flag, n, price;")
    mirror.compare("after DROP CONSTRAINT with DROP COLUMN and ADD COLUMN, ADD COLUMN with ADD CONSTRAINT UNIQUE, and a branch made after them")
    mirror.merge("f")
    mirror.merge("g")
    mirror.compare("after merging f and g")
    mirror.finish("ALTER TABLE with several actions in one statement")


def check_maintenance_more(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE ROLE bob;\n" + MAINT_SETUP.format(t="things") + MAINT_SETUP.format(t="things_p")
               + "SELECT rowbranch.enable('things');\nSELECT rowbranch.create_branch('f');")
    differences: list[str] = []
    maintained(cluster, differences, MAINT_FIRST)
    for table in ("things_p", "things"):
        planned = cluster.ok(f"EXPLAIN (FORMAT JSON) SELECT * FROM {table} WHERE grp = 7 AND n = 7;")
        estimate = json.loads("\n".join(row[0] for row in planned))[0]["Plan"]["Plan Rows"]
        if estimate < 20:
            differences.append(f"after CREATE STATISTICS (dependencies) ON grp, n and ANALYZE the planner expects {estimate} rows of {table} "
                               "for grp = 7 AND n = 7, which 50 of the 5,000 rows on main hold (without the statistics it expects about 1)")
    counted(cluster, differences, "indexes that CLUSTER has marked", "SELECT count(*) FROM pg_index WHERE indisclustered;")
    maintained(cluster, differences, MAINT_SECOND)
    counted(cluster, differences, "relations with autovacuum_enabled = false",
            "SELECT count(*) FROM pg_class WHERE reloptions @> ARRAY['autovacuum_enabled=false'];")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM things;", "f"), [["5000"]], "rows of things on f at the end")
    rb.expect_equal(cluster.ok("INSERT INTO things VALUES (6000, 'f', 1, 1) RETURNING id;", "f"), [["6000"]], "an insert on f at the end")
    rb.expect(not differences, f"{len(differences)} differences from a plain table for REINDEX, CLUSTER, CREATE STATISTICS, storage parameters, "
              "ALTER INDEX ... RENAME and comments made before enable(): " + "; ".join(differences))


def counted(cluster: "rb.Cluster", differences: list[str], what: str, query: str) -> None:
    found = int(cluster.ok(query)[0][0])
    if found < 2:
        differences.append(f"{found} {what} in the database, where the plain table has one and what holds the rows of the enabled table "
                           "must have another")


def maintained(cluster: "rb.Cluster", differences: list[str], statements: list[tuple[str | None, str]]) -> None:
    for role, statement in statements:
        outcomes = []
        for table in ("things_p", "things"):
            sql = statement.format(t=table)
            outcomes.append(cluster.run(apps.as_role(role, sql) if role else sql))
        expected, actual = outcomes
        if (expected.error, expected.rows) != (actual.error, actual.rows):
            differences.append(f"`{statement.format(t='things')}` by {role or 'the owner'}: a plain table gives {apps.outcome(expected)}, "
                               f"the enabled table {apps.outcome(actual)}")


def check_merge_unique(cluster: "rb.Cluster") -> None:
    read = "SELECT id, code, slot, val FROM codes ORDER BY id;"
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE TABLE codes (id int PRIMARY KEY, code text UNIQUE, slot int, val text);\n"
               "INSERT INTO codes SELECT k, 'c' || k, k, 'v' || k FROM generate_series(1, 9) k;\n"
               "SELECT rowbranch.enable('codes');\nALTER TABLE codes ADD CONSTRAINT codes_slot_key UNIQUE (slot);\n"
               "SELECT rowbranch.create_branch('f');\nSELECT rowbranch.create_branch('g');\nSELECT rowbranch.create_branch('h');")
    rows = {key: [f"c{key}", str(key), f"v{key}"] for key in range(1, 10)}

    def table() -> list[list[str]]:
        return [[str(key)] + rows[key] for key in sorted(rows)]

    def folded(branch: str, changed: int, what: str) -> None:
        rb.expect_equal(cluster.ok(f"SELECT count(*) FROM rowbranch.diff('{branch}');"), [[str(changed)]], f"diff rows of {branch} {what}")
        rb.expect_equal(cluster.ok(f"SELECT count(*) FROM rowbranch.conflicts('{branch}');"), [["0"]], f"conflicts of {branch} {what}")
        merged = cluster.run(f"SELECT rowbranch.merge('{branch}');")
        rb.expect(merged.error is None and merged.rows == [[str(changed)]],
                  f"merge of {branch} {what}: expected {changed} rows applied, got {apps.outcome(merged)}")
        rb.expect_equal(cluster.ok(read), table(), f"codes on main after merging {branch} {what}")
        rb.expect_equal(cluster.ok(read, branch), table(), f"codes on {branch} after its merge {what}")

    cluster.ok("UPDATE codes SET code = 'tmp' WHERE id = 1;\nUPDATE codes SET code = 'c1' WHERE id = 2;\nUPDATE codes SET code = 'c2' WHERE id = 1;\n"
               "UPDATE codes SET slot = NULL WHERE id = 3;\nUPDATE codes SET slot = 3 WHERE id = 4;\nUPDATE codes SET slot = 4 WHERE id = 5;\n"
               "UPDATE codes SET slot = 5 WHERE id = 3;", "f")
    rb.expect_equal(cluster.ok(read), table(), "codes on main before any merge")
    rows[1][0], rows[2][0], rows[3][1], rows[4][1], rows[5][1] = "c2", "c1", "5", "3", "4"
    rb.expect_equal(cluster.ok(read, "f"), table(), "codes on f after it swapped two codes and rotated three slots")
    folded("f", 5, "which swapped the codes of keys 1 and 2 and rotated the slots of keys 3, 4 and 5 while main did not change")

    cluster.ok("UPDATE codes SET id = 60 WHERE id = 6;\nDELETE FROM codes WHERE id = 7;\nINSERT INTO codes VALUES (70, 'c7', 7, 'again');", "g")
    rows[60], rows[70] = rows.pop(6), ["c7", "7", "again"]
    del rows[7]
    folded("g", 4, "which moved key 6 to 60 and gave the code and slot of the deleted key 7 to a new key 70")

    cluster.ok("INSERT INTO codes VALUES (80, 'cX', 80, 'h');", "h")
    cluster.ok("INSERT INTO codes VALUES (81, 'cX', 81, 'm');")
    rows[81] = ["cX", "81", "m"]
    cluster.fails("SELECT rowbranch.merge('h');", "23505")
    rb.expect_equal(cluster.ok(read), table(), "codes on main after a merge that would have given two rows the code cX")
    rb.expect_equal(cluster.ok("SELECT id, code FROM codes WHERE id >= 80 ORDER BY id;", "h"), [["80", "cX"]], "keys from 80 on h after the refused merge")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.diff('h');"), [["1"]], "diff rows of h after the refused merge")
    cluster.ok("UPDATE codes SET code = 'cY' WHERE id = 80;", "h")
    rows[80] = ["cY", "80", "h"]
    folded("h", 1, "after h gave its new row another code")

    cluster.ok("SELECT rowbranch.create_branch('k');")
    cluster.ok("UPDATE codes SET code = 'tmp' WHERE id = 8;\nUPDATE codes SET code = 'c8' WHERE id = 9;\nUPDATE codes SET code = 'c9' WHERE id = 8;", "k")
    cluster.ok("UPDATE codes SET val = 'main1' WHERE id = 1;")
    rows[1][2], rows[8][0], rows[9][0] = "main1", "c9", "c8"
    folded("k", 2, "which swapped the codes of keys 8 and 9 while main changed another row")
    cluster.fails("INSERT INTO codes VALUES (99, 'c9', 99, 'dup');", "23505")
    cluster.fails("INSERT INTO codes VALUES (98, 'c2', 4, 'dup');", "23505", "f")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM (SELECT code FROM codes GROUP BY code HAVING count(*) > 1) d;"), [["0"]],
                    "codes that two rows of main hold at the end")


def check_lost_update_joined(cluster: "rb.Cluster") -> None:
    lost_update_rest(cluster, (1, 2, 3, 4, 5))


def check_lost_update_shaped(cluster: "rb.Cluster") -> None:
    lost_update_rest(cluster, (6, 7, 9))


def check_lost_update_keyed(cluster: "rb.Cluster") -> None:
    lost_update_rest(cluster, (8, 10))


def lost_update_rest(cluster: "rb.Cluster", numbers: tuple[int, ...]) -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + REST_TABLE.format(t="items") + REST_TABLE.format(t="items_p")
               + "CREATE TABLE picks (id int PRIMARY KEY);\nINSERT INTO picks SELECT generate_series(1, 60);\nCREATE TABLE seen_keys (k int);\n"
               "SELECT rowbranch.enable('items');\nSELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE items SET val = 'own' || id WHERE id BETWEEN 21 AND 30;", "f")
    cluster.ok("UPDATE items_p SET val = 'own' || id WHERE id BETWEEN 21 AND 30;")
    differences: list[str] = []
    for number in numbers:
        second = REST_SECONDS[number - 1]
        for branch, key in (("f", number), ("f", 20 + number), ("main", 40 + number)):
            nxt.compare_race(cluster, differences, branch, "items", "items_p", REST_FIRST.replace("{k}", str(key)),
                             second.replace("{k}", str(key)), "SELECT * FROM {t} WHERE id IN (%d, %d) ORDER BY id;" % (key, key + 100))
    rb.expect(not differences, f"{len(differences)} of {3 * len(numbers)} pairs differ from a plain table when a second session's statement "
              "waits for a row that a first one has updated and not committed: " + "; ".join(differences))


def check_upsert_tables(cluster: "rb.Cluster") -> None:
    upsert_rest(cluster, ("counted", "noted", "coded"))


def check_upsert_statements(cluster: "rb.Cluster") -> None:
    upsert_rest(cluster, ("simple",))


def upsert_rest(cluster: "rb.Cluster", names: tuple[str, ...]) -> None:
    script = "CREATE EXTENSION pg_rowbranch;\n"
    for name in names:
        for table in (name, f"{name}_p"):
            script += (UPSERT_TABLES[name].format(t=table)
                       + f"INSERT INTO {table} (id, val, code) SELECT k, 'v' || k, 'code' || k FROM generate_series(1, 9) k;\n")
    cluster.ok(script + "".join(f"SELECT rowbranch.enable('{name}');\n" for name in names) + "SELECT rowbranch.create_branch('f');")
    differences: list[str] = []
    total = 0
    for name in names:
        for number, (first, second) in enumerate(UPSERT_PAIRS[name]):
            for branch, key in (("f", 50 + 10 * number), ("main", 51 + 10 * number), ("f", 1 + number)):
                total += 1
                nxt.compare_race(cluster, differences, branch, name, f"{name}_p", first.replace("{k}", str(key)), second.replace("{k}", str(key)),
                                 "SELECT id, val, code FROM {t} WHERE id IN (%d, %d) ORDER BY id;" % (key, key + 500))
    rb.expect(not differences, f"{len(differences)} of {total} pairs differ from a plain table when two sessions upsert one key on one branch: "
              + "; ".join(differences))


def check_deferred_fkeys(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + "".join(FK_TABLES.format(s=suffix) for suffix in ("", "_on_main", "_on_f")))
    problems: list[str] = []
    for table in ("authors", "books", "notes"):
        enabled = cluster.run(f"SELECT rowbranch.enable('{table}');")
        if enabled.error:
            problems.append(f"enable('{table}') gave {enabled.error}")
    rb.expect(not problems, "a table in a deferrable foreign key cannot be enabled: " + "; ".join(problems))
    cluster.ok("SELECT rowbranch.create_branch('f');")
    total = 0
    for branch in ("main", "f"):
        for statement in FK_ONLY[branch] + FK_STEPS:
            total += 1
            expected = cluster.run(statement.format(s=f"_on_{branch}"))
            actual = cluster.run(statement.format(s=""), None if branch == "main" else branch)
            if (expected.error, expected.rows) != (actual.error, actual.rows):
                problems.append(f"`{statement.format(s='')}` on {branch}: plain tables holding that branch's rows give {apps.outcome(expected)}, "
                                f"the enabled tables {apps.outcome(actual)}")
    rb.expect(not problems, f"{len(problems)} of {total} scripts differ from plain tables with the same deferrable foreign keys "
              "(rows printed before the error, then the SQLSTATE): " + "; ".join(problems))

    cluster.ok("SELECT rowbranch.create_branch('g');")
    cluster.ok("BEGIN;\nINSERT INTO books VALUES (40, 200, 'g');\nINSERT INTO authors VALUES (200, 'g');\nCOMMIT;", "g")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('g');"), [["2"]], "rows applied by merging g, which added a book and then its author")
    rb.expect_equal(cluster.ok("SELECT b.id, a.name FROM books b JOIN authors a ON a.id = b.author_id WHERE b.id = 40;"), [["40", "g"]],
                    "the book and author of g on main after the merge")
    cluster.ok("SELECT rowbranch.create_branch('k');")
    cluster.ok("BEGIN;\nDELETE FROM authors WHERE id = 200;\nDELETE FROM books WHERE id = 40;\nCOMMIT;", "k")
    cluster.ok("INSERT INTO books VALUES (42, 200, 'main');")
    cluster.fails("SELECT rowbranch.merge('k');", "23503")
    rb.expect_equal(cluster.ok("SELECT id FROM authors ORDER BY id;"), [["100"], ["200"]],
                    "authors on main after a merge that would have deleted the author of a book main added")
    cluster.ok("DELETE FROM books WHERE id = 42;")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('k');"), [["2"]], "rows applied by merging k once main dropped its book")
    rb.expect_equal(cluster.ok("SELECT id FROM authors ORDER BY id;"), [["100"]], "authors on main at the end")
    rb.expect_equal(cluster.ok("SELECT id FROM books ORDER BY id;"), [["1"], ["15"], ["30"]], "books on main at the end")


def check_index_code(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE ROLE alice LOGIN;\nCREATE ROLE bob LOGIN;\nCREATE ROLE carol LOGIN SUPERUSER;\n"
               "GRANT CREATE ON SCHEMA public TO alice;\nGRANT USAGE ON SCHEMA rowbranch TO alice;\n"
               f"GRANT EXECUTE ON FUNCTION {ops.BRANCH_CALLS} TO alice;\n"
               "SET SESSION AUTHORIZATION alice;\n"
               "CREATE FUNCTION shift(base int) RETURNS int LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RAISE NOTICE 'shift ran as <%>', current_user; "
               "RETURN base; END $$;\n"
               "CREATE TABLE hers (id int PRIMARY KEY, val text NOT NULL, n int);\nCREATE INDEX hers_shifted ON hers ((n + shift(100)));\n"
               "INSERT INTO hers VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3);\nGRANT SELECT, INSERT, UPDATE, DELETE ON hers TO bob;\n"
               "RESET SESSION AUTHORIZATION;\nSELECT rowbranch.enable('hers');\nSELECT rowbranch.create_branch('f');")
    problems: list[str] = []
    seen: set[str] = set()
    for role, branch, sql in CODE_STEPS:
        script = f"SET SESSION AUTHORIZATION {role};\nSET rowbranch.branch = '{branch or 'main'}';\n{sql}\n"
        done = subprocess.run(["psql", "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-f", "-"], input=script, env=cluster.env,
                              capture_output=True, text=True, timeout=600)
        ran = set(RAN_AS.findall(done.stderr))
        seen.update(ran)
        if done.returncode != 0:
            problems.append(f"`{sql}` by {role} on {branch or 'main'} failed: {done.stderr.strip()[-200:]}")
        if ran - {role}:
            problems.append(f"`{sql}` by {role} on {branch or 'main'} ran the owner's index function as {', '.join(sorted(ran - {role}))}")
    for role in ("alice", "bob"):
        if role not in seen:
            problems.append(f"the owner's index function never ran as {role}, who wrote rows (a plain table runs it as the writer in every session "
                            "that writes)")
    rb.expect_equal(cluster.ok("SELECT id, val, n FROM hers ORDER BY id;"),
                    [["1", "a", "2"], ["2", "y", "2"], ["10", "x", "50"], ["11", "up", "11"], ["12", "x", "12"]], "hers on main at the end")
    rb.expect(not problems, f"{len(problems)} problems with a function of the table's owner in an index expression, called with a constant: "
              + "; ".join(problems))


def check_disable(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE ROLE bob;\n" + DISABLE_TABLE.format(t="things") + DISABLE_TABLE.format(t="things_p")
               + "SELECT rowbranch.enable('things');")
    for statement in DISABLE_BEFORE:
        cluster.ok(statement.format(t="things_p"))
        cluster.ok(statement.format(t="things"))
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.ok(DISABLE_ON_F.format(t="things"), "f")
    cluster.ok(DISABLE_ON_F.format(t="things_p"))
    cluster.fails("SELECT rowbranch.disable('things');", "RB400")
    rb.expect_equal(cluster.ok("SELECT val FROM things WHERE id = 4;"), [["v4"]], "key 4 on main after disable() was refused while branch f exists")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["2"]], "rows applied by merging f")
    cluster.ok("SELECT rowbranch.drop_branch('f');")
    cluster.fails("SELECT rowbranch.disable('things_p');", "RB400")
    cluster.ok("SELECT rowbranch.disable('things');")
    differences: list[str] = []
    same_shape(cluster, differences, "after disable()")
    for role, statement in DISABLE_AFTER:
        plain, table = statement.format(t="things_p"), statement.format(t="things")
        expected = cluster.run(apps.as_role(role, plain) if role else plain)
        actual = cluster.run(apps.as_role(role, table) if role else table, "nosuch")
        wanted = renamed(expected.rows)
        if (expected.error, wanted) != (actual.error, actual.rows):
            differences.append(f"`{table}` by {role or 'the owner'} after disable(), in a session whose rowbranch.branch names no branch: "
                               f"the plain table gives {expected.error or wanted!r}, the table that was enabled and disabled {apps.outcome(actual)}")
    cluster.ok("SELECT rowbranch.enable('things');\nSELECT rowbranch.create_branch('g');")
    cluster.ok("UPDATE things SET val = 'from g' WHERE id = 5;", "g")
    cluster.ok("UPDATE things_p SET val = 'from g' WHERE id = 5;")
    rb.expect_equal(cluster.ok("SELECT val FROM things WHERE id = 5;"), [["v5"]], "key 5 on main, which only g changed after the table was enabled again")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('g');"), [["1"]], "rows applied by merging g")
    cluster.ok("SELECT rowbranch.drop_branch('g');\nSELECT rowbranch.disable('things');")
    same_shape(cluster, differences, "after a second enable(), a merge and a second disable()")
    dropped = cluster.run("DROP EXTENSION pg_rowbranch;")
    if dropped.error:
        differences.append(f"DROP EXTENSION pg_rowbranch with no table enabled gave {dropped.error}")
    same_shape(cluster, differences, "after DROP EXTENSION")
    rb.expect(not differences, f"{len(differences)} differences between a table that was enabled and disabled again and a plain table that took "
              "the same statements: " + "; ".join(differences))


def same_shape(cluster: "rb.Cluster", differences: list[str], when: str) -> None:
    for query in DISABLE_SHAPE:
        expected = cluster.run(query.format(t="things_p"))
        actual = cluster.run(query.format(t="things"))
        wanted = renamed(expected.rows)
        if expected.error or actual.error or actual.rows != wanted:
            differences.append(f"`{query.format(t='things')}` {when}: the plain table gives {expected.error or wanted!r} (its name replaced), "
                               f"the table that was enabled and disabled {apps.outcome(actual)}")


def renamed(rows: list[list[str]]) -> list[list[str]]:
    return [[cell.replace("things_p", "things") for cell in row] for row in rows]


CHECKS = {
    "disable": check_disable,
    "alter_many": check_alter_many,
    "maintenance_more": check_maintenance_more,
    "merge_unique": check_merge_unique,
    "lost_update_joined": check_lost_update_joined,
    "lost_update_shaped": check_lost_update_shaped,
    "lost_update_keyed": check_lost_update_keyed,
    "upsert_tables": check_upsert_tables,
    "upsert_statements": check_upsert_statements,
    "deferred_fkeys": check_deferred_fkeys,
    "index_code": check_index_code,
}


if __name__ == "__main__":
    sys.exit(main())
