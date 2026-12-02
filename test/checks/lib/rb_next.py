import importlib.util
import json
import subprocess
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


apps = load("rb_apps")
ops = apps.ops
rb = apps.rb
tables = ops.sessions.tables
gaps = tables.gaps

KINDS = (
    "CREATE TABLE {teams} (id int PRIMARY KEY, name text NOT NULL);\n"
    "CREATE TABLE {members} (id int PRIMARY KEY, team_id int REFERENCES {teams} (id), val text NOT NULL);\n"
    "CREATE TABLE {sized} (id int PRIMARY KEY, val text NOT NULL, len int GENERATED ALWAYS AS (length(val)) STORED);\n"
    "CREATE TABLE {counted} (id int PRIMARY KEY, val text NOT NULL);\n"
    "CREATE TABLE {counted}_log (what text);\n"
    "CREATE FUNCTION {counted}_note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO {counted}_log VALUES (TG_OP); RETURN NULL; END $$;\n"
    "CREATE TRIGGER noted AFTER UPDATE OR DELETE ON {counted} FOR EACH STATEMENT EXECUTE FUNCTION {counted}_note();\n"
    "INSERT INTO {teams} VALUES (1, 't1'), (2, 't2'), (3, 't3');\n"
    "INSERT INTO {members} SELECT k, 1, 'v' || k FROM generate_series(1, 6) k;\n"
    "INSERT INTO {sized} SELECT k, 'v' || k FROM generate_series(1, 6) k;\n"
    "INSERT INTO {counted} SELECT k, 'v' || k FROM generate_series(1, 6) k;\n")
KIND_TABLES = ("teams", "members", "sized", "counted")
SHAPE_FIRST = "UPDATE {t} SET val = val || '+A' WHERE id = {k};"
SHAPES_SET = [
    "UPDATE {t} SET val = val || '+B' WHERE id = {k} RETURNING *;",
    "UPDATE {t} SET (val, n) = (val || '+B', n + 1) WHERE id = {k} RETURNING val, n;",
    "UPDATE {t} SET val = val || '+B', n = DEFAULT WHERE id = {k} RETURNING val, n;",
    "UPDATE {t} SET val = val || '+B' WHERE id = {k} RETURNING old.val, new.val;",
    "DELETE FROM {t} WHERE id = {k} RETURNING *;",
]
SHAPES_JOIN = [
    "UPDATE {t} SET val = val || '+B' WHERE id = (SELECT id FROM picks WHERE id = {k}) RETURNING val;",
    "UPDATE {t} SET val = val || (SELECT '+B') WHERE id = {k} RETURNING val;",
    "UPDATE {t} t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND p.id = {k} RETURNING t.val;",
    "WITH w AS (SELECT {k} AS id) UPDATE {t} t SET val = t.val || '+B' FROM w WHERE t.id = w.id RETURNING t.val;",
    "DELETE FROM {t} t USING picks p WHERE t.id = p.id AND p.id = {k} RETURNING t.val;",
]
POP = ("WITH next AS (SELECT id FROM {t} WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1) "
       "UPDATE {t} j SET state = 'run-{who}' FROM next WHERE j.id = next.id RETURNING j.id;")
POP_SUBQUERY = ("UPDATE {t} SET state = 'run-{who}' WHERE id = (SELECT id FROM {t} WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1) "
                "RETURNING id;")
POP_DELETE = "DELETE FROM {t} WHERE id IN (SELECT id FROM {t} WHERE state = 'new' ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 2) RETURNING id;"
QUEUE = [
    (POP.replace("{who}", "A"), POP.replace("{who}", "B")),
    (POP_SUBQUERY.replace("{who}", "A"), POP_SUBQUERY.replace("{who}", "B")),
    (POP_DELETE, POP_DELETE),
    ("SELECT j.id FROM {t} j JOIN owners o ON o.id = j.owner_id WHERE j.id = 9 FOR UPDATE OF j;", "SELECT id FROM {t} WHERE id = 9 FOR UPDATE NOWAIT;"),
    ("WITH l AS (SELECT id FROM {t} WHERE id = 10 FOR UPDATE) SELECT id FROM l;",
     "SELECT id FROM {t} WHERE id IN (10, 11) ORDER BY id FOR UPDATE SKIP LOCKED;"),
    ("SELECT s.id FROM (SELECT id FROM {t} WHERE id = 12 FOR UPDATE) s;", "UPDATE {t} SET state = 'late' WHERE id = 12 RETURNING state;"),
]
UPSERT_TABLE = "CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, code text{unique});\n" \
               "INSERT INTO {t} VALUES (1, 'a', 'c1'), (2, 'b', 'c2'), (3, 'c', 'c3'), (4, 'd', 'c4');\n"
UPSERTS = [
    "INSERT INTO {t} VALUES (14, 'i', 'c14'), (14, 'j', 'd14') ON CONFLICT DO NOTHING RETURNING id, val;",
    "INSERT INTO {t} VALUES (15, 'i', 'c15'), (15, 'j', 'd15') ON CONFLICT (id) DO NOTHING RETURNING id, val;",
    "INSERT INTO {t} SELECT 20 + g % 3, 'bulk' || g, 'b' || g FROM generate_series(1, 9) g ON CONFLICT (id) DO NOTHING RETURNING id, val;",
    "INSERT INTO {t} VALUES (1, 'again', 'c1x'), (30, 'new', 'c30'), (30, 'twice', 'd30') ON CONFLICT (id) DO NOTHING RETURNING id, val;",
    "INSERT INTO {t} VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT {t}_pkey DO UPDATE SET val = {t}.val || '+c' RETURNING id, val;",
    "INSERT INTO {t} VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT {t}_pkey DO UPDATE SET val = {t}.val || '+c' RETURNING id, val;",
    "INSERT INTO {t} VALUES (2, 'x', 'c2x') ON CONFLICT ON CONSTRAINT {t}_pkey DO UPDATE SET val = EXCLUDED.val || '+' || {t}.val RETURNING id, val;",
    "INSERT INTO {t} VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT {t}_pkey DO NOTHING RETURNING id;",
    "INSERT INTO {t} VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT {t}_pkey DO NOTHING RETURNING id;",
    "INSERT INTO {t} VALUES (18, 'i', 'c18') ON CONFLICT ON CONSTRAINT {t}_nosuch DO NOTHING;",
    "WITH up AS (INSERT INTO {t} VALUES (16, 'w', 'w16') ON CONFLICT (id) DO UPDATE SET val = 'with' RETURNING id, val) SELECT * FROM up;",
    "WITH up AS (INSERT INTO {t} VALUES (19, 'w', 'w19') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up;",
    "WITH src (id, val, code) AS (VALUES (3, 's3', 'e3'), (31, 's31', 'e31')) INSERT INTO {t} SELECT * FROM src "
    "ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val;",
    "SELECT id, val, code FROM {t} ORDER BY id;",
]
UPSERTS_CODED = [
    "INSERT INTO {t} VALUES (40, 'i', 'c1') ON CONFLICT ON CONSTRAINT {t}_code_key DO UPDATE SET val = {t}.val || '+code' RETURNING id, val;",
    "INSERT INTO {t} VALUES (41, 'i', 'c41') ON CONFLICT ON CONSTRAINT {t}_code_key DO NOTHING RETURNING id;",
    "INSERT INTO {t} VALUES (42, 'i', 'c42'), (43, 'j', 'c42') ON CONFLICT DO NOTHING RETURNING id;",
    "INSERT INTO {t} VALUES (44, 'i', 'c44'), (45, 'j', 'c44') ON CONFLICT (code) DO NOTHING RETURNING id;",
    "SELECT id, val, code FROM {t} ORDER BY id;",
]
TAG_TABLES = {
    "notes": "CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL);\n",
    "sized": "CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, len int GENERATED ALWAYS AS (length(val)) STORED);\n",
}
TAGGED = [
    "UPDATE {t} SET val = 'u1' WHERE id = 1;",
    "UPDATE {t} SET val = 'u1b' WHERE id = 1;",
    "UPDATE {t} SET val = 'none' WHERE id = 99;",
    "UPDATE {t} SET val = val || '!';",
    "UPDATE {t} SET val = 'r' WHERE id = 2 RETURNING id;",
    "UPDATE {t} t SET val = 'from' FROM (VALUES (2), (3)) s(id) WHERE t.id = s.id;",
    "PREPARE change AS UPDATE {t} SET val = $1 WHERE id = $2;\nEXECUTE change('p', 1);\nEXECUTE change('p', 98);",
    "UPDATE {t} SET val = $1 WHERE id = $2 \\bind 'bound' 2 \\g",
    "DELETE FROM {t} WHERE id = 4;",
    "DELETE FROM {t} WHERE id = 99;",
    "DELETE FROM {t} WHERE id = 3 RETURNING id;",
    "INSERT INTO {t} (id, val) VALUES (10, 'i');",
    "INSERT INTO {t} (id, val) VALUES (11, 'i'), (12, 'i');",
    "INSERT INTO {t} (id, val) VALUES (10, 'i') ON CONFLICT (id) DO UPDATE SET val = 'up';",
    "INSERT INTO {t} (id, val) VALUES (10, 'i') ON CONFLICT (id) DO NOTHING;",
    "DELETE FROM {t} t USING (VALUES (11)) s(id) WHERE t.id = s.id;",
    "BEGIN;\nUPDATE {t} SET val = 'tx' WHERE id = 1;\nDELETE FROM {t} WHERE id = 12;\nCOMMIT;",
    "DELETE FROM {t};",
    "SELECT count(*) FROM {t};",
]
RESTORED = [
    (None, "SELECT id, val, n FROM things ORDER BY id;"),
    ("f", "SELECT id, val, n FROM things ORDER BY id;"),
    (None, "COPY things TO STDOUT;"),
    ("f", "COPY things TO STDOUT;"),
    ("f", "UPDATE things SET val = val || '!' WHERE id = 1 RETURNING id, val;"),
    ("f", "INSERT INTO things VALUES (2, 'x', 0) ON CONFLICT (id) DO UPDATE SET val = things.val || '+up' RETURNING id, val;"),
    (None, "INSERT INTO things VALUES (8, 'm8', 8) ON CONFLICT (id) DO UPDATE SET val = 'no' RETURNING id, val;"),
    ("f", "DELETE FROM things WHERE id = 4 RETURNING id;"),
    ("f", "SELECT id FROM things WHERE id = 5 FOR UPDATE;"),
    (None, "CREATE INDEX things_n ON things (n);"),
    (None, "ALTER TABLE things ADD COLUMN extra int DEFAULT 5;"),
    (None, "ALTER TABLE things ALTER COLUMN n SET NOT NULL;"),
    (None, "ALTER TABLE things ADD CONSTRAINT n_small CHECK (n < 1000);"),
    ("f", "INSERT INTO things VALUES (9, 'big', 5000);"),
    (None, "ALTER TABLE things RENAME COLUMN extra TO more;"),
    (None, "SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;"),
    (None, "SELECT rowbranch.create_branch('g', 'f');"),
    ("g", "TRUNCATE things;"),
    ("g", "SELECT count(*) FROM things;"),
    (None, "SELECT rowbranch.drop_branch('g');"),
    (None, "SELECT rowbranch.merge('f');"),
    (None, "SELECT id, val, n, more FROM things ORDER BY id;"),
    (None, "DROP INDEX things_n;"),
    (None, "ALTER TABLE things DROP COLUMN more;"),
    (None, "DROP TABLE things;"),
    (None, "SELECT count(*) FROM things;"),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_next.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_lost_update_kinds(cluster: "rb.Cluster") -> None:
    enabled = {name: name for name in KIND_TABLES}
    plain = {name: f"{name}_p" for name in KIND_TABLES}
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + KINDS.format(**enabled) + KINDS.format(**plain)
               + "".join(f"SELECT rowbranch.enable('{name}');\n" for name in KIND_TABLES) + "SELECT rowbranch.create_branch('f');")
    own = "UPDATE {members} SET val = 'own3' WHERE id = 3; UPDATE {sized} SET val = 'own3' WHERE id = 3; UPDATE {counted} SET val = 'own3' WHERE id = 3;"
    cluster.ok(own.format(**enabled), "f")
    cluster.ok(own.format(**plain))
    differences: list[str] = []
    for name in ("members", "sized", "counted"):
        for branch, key in (("f", 1), ("f", 3), ("main", 5)):
            compare_race(cluster, differences, branch, enabled[name], plain[name],
                         "UPDATE {t} SET val = val || '+A' WHERE id = %d;" % key,
                         "UPDATE {t} SET val = val || '+B' WHERE id = %d RETURNING val;" % key,
                         "SELECT * FROM {t} WHERE id = %d;" % key)
        for branch, key in (("f", 2), ("f", 4), ("main", 6)):
            compare_race(cluster, differences, branch, enabled[name], plain[name],
                         "DELETE FROM {t} WHERE id = %d;" % key,
                         "UPDATE {t} SET val = val || '+B' WHERE id = %d RETURNING val;" % key,
                         "SELECT * FROM {t} WHERE id = %d;" % key)
    for branch, key in (("f", 2), ("main", 3)):
        compare_race(cluster, differences, branch, "teams", "teams_p",
                     "UPDATE {t} SET name = name || '+A' WHERE id = %d;" % key,
                     "UPDATE {t} SET name = name || '+B' WHERE id = %d RETURNING name;" % key,
                     "SELECT * FROM {t} WHERE id = %d;" % key)
    logged = "SELECT what, count(*) FROM {} GROUP BY 1 ORDER BY 1;"
    expected, actual = cluster.ok(logged.format("counted_p_log")), cluster.ok(logged.format("counted_log"))
    if expected != actual:
        differences.append(f"statement triggers fired on the plain table {expected!r}, on the enabled table {actual!r}")
    rb.expect(not differences, f"{len(differences)} differences from plain tables when a second session writes a row that a first one "
              "has written and not committed: " + "; ".join(differences))


def check_lost_update_set(cluster: "rb.Cluster") -> None:
    lost_update_shapes(cluster, SHAPES_SET)


def check_lost_update_join(cluster: "rb.Cluster") -> None:
    lost_update_shapes(cluster, SHAPES_JOIN)


def lost_update_shapes(cluster: "rb.Cluster", seconds: list[str]) -> None:
    setup = ("CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int DEFAULT 7);\n"
             "INSERT INTO {t} SELECT k, 'v' || k, k FROM generate_series(1, 30) k;\n")
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + setup.format(t="items") + setup.format(t="items_p")
               + "CREATE TABLE picks (id int PRIMARY KEY);\nINSERT INTO picks SELECT generate_series(1, 30);\n"
               "SELECT rowbranch.enable('items');\nSELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE items SET val = 'own' || id WHERE id BETWEEN 11 AND 19;", "f")
    cluster.ok("UPDATE items_p SET val = 'own' || id WHERE id BETWEEN 11 AND 19;")
    differences: list[str] = []
    for number, second in enumerate(seconds, start=1):
        for branch, key in (("f", number), ("f", 10 + number), ("main", 20 + number)):
            compare_race(cluster, differences, branch, "items", "items_p", SHAPE_FIRST.replace("{k}", str(key)),
                         second.replace("{k}", str(key)), "SELECT * FROM {t} WHERE id = %d;" % key)
    rb.expect(not differences, f"{len(differences)} differences from a plain table when a second session's statement waits for a row "
              "that a first one has updated and not committed: " + "; ".join(differences))


def check_queue_locks(cluster: "rb.Cluster") -> None:
    setup = ("CREATE TABLE {t} (id int PRIMARY KEY, state text NOT NULL, owner_id int NOT NULL);\n"
             "INSERT INTO {t} SELECT k, 'new', 1 FROM generate_series(1, 12) k;\n")
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE TABLE owners (id int PRIMARY KEY, name text);\nINSERT INTO owners VALUES (1, 'o');\n"
               + setup.format(t="jobs") + setup.format(t="jobs_on_f") + setup.format(t="jobs_on_main")
               + "SELECT rowbranch.enable('jobs');\nSELECT rowbranch.create_branch('f');")
    differences: list[str] = []
    for branch in ("f", "main"):
        for first, second in QUEUE:
            compare_race(cluster, differences, branch, "jobs", f"jobs_on_{branch}", first, second, "SELECT id, state FROM {t} ORDER BY id;")
    rb.expect(not differences, f"{len(differences)} differences from a plain table for a locking clause inside a larger statement, "
              "two sessions on one branch: " + "; ".join(differences))


def compare_race(cluster: "rb.Cluster", differences: list[str], branch: str, table: str, plain: str, first: str, second: str, read: str) -> None:
    expected = raced(cluster, "main", first.replace("{t}", plain), second.replace("{t}", plain), read.replace("{t}", plain))
    actual = raced(cluster, branch, first.replace("{t}", table), second.replace("{t}", table), read.replace("{t}", table))
    if expected != actual:
        differences.append(f"first `{first.replace('{t}', table)}`, then `{second.replace('{t}', table)}` on {branch}: "
                           f"a plain table gives {expected!r}, the enabled table {actual!r}")


def raced(cluster: "rb.Cluster", branch: str, first: str, second: str, read: str) -> dict[str, object]:
    sessions, tag = tables.hold(cluster, branch, first)
    waiter = cluster.background(gaps.tagged(f"second-{tag}", f"\\set VERBOSITY sqlstate\n{second}\n"), branch)
    waiting = f"SELECT count(*) FROM pg_stat_activity WHERE application_name = 'second-{tag}' AND wait_event_type = 'Lock';"
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline and waiter.poll() is None:
        if cluster.ok(waiting) != [["0"]]:
            time.sleep(0.5)
            break
        time.sleep(0.05)
    ended = waiter.poll() is not None
    gaps.release(cluster, sessions, tag)
    output, errors = waiter.communicate(timeout=60)
    code = rb.ERROR_CODE.search(errors)
    return {"the second ended before the first committed": ended, "the second returned": sorted(line for line in output.splitlines() if line),
            "the second's SQLSTATE": code.group(1) if code else None, "rows afterwards": cluster.ok(read, branch)}


def check_upsert_shapes(cluster: "rb.Cluster") -> None:
    kinds = {"simple": "", "coded": " CONSTRAINT {t}_code_key UNIQUE"}
    script = "CREATE EXTENSION pg_rowbranch;\n"
    for name, unique in kinds.items():
        for table in (name, f"{name}_on_main", f"{name}_on_f"):
            script += UPSERT_TABLE.format(t=table, unique=unique.format(t=table))
    cluster.ok(script + "SELECT rowbranch.enable('simple');\nSELECT rowbranch.enable('coded');\nSELECT rowbranch.create_branch('f');")
    differences: list[str] = []
    total = 0
    for name in kinds:
        for branch in ("main", "f"):
            for statement in UPSERTS + (UPSERTS_CODED if name == "coded" else []):
                total += 1
                expected = cluster.run(statement.format(t=f"{name}_on_{branch}"))
                actual = cluster.run(statement.format(t=name), None if branch == "main" else branch)
                if (expected.error, sorted(expected.rows)) != (actual.error, sorted(actual.rows)):
                    differences.append(f"`{statement.format(t=name)}` on {branch}: a plain table gives {apps.outcome(expected)}, "
                                       f"the enabled table {apps.outcome(actual)}")
    rb.expect(not differences, f"{len(differences)} of {total} statements differ from a plain table: " + "; ".join(differences))


def check_image_changes(cluster: "rb.Cluster") -> None:
    read = "SELECT id, amount::text, ratio::text, label FROM prices ORDER BY id;"
    diff = "SELECT pk ->> 'id', op, old_row ->> 'amount', new_row ->> 'amount' FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;"
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE TABLE prices (id int PRIMARY KEY, amount numeric, ratio float8, label text);\n"
               "INSERT INTO prices VALUES (1, 2.5, 0, 'a'), (2, 10, 1.5, 'b'), (3, 7.00, 0, 'c'), (4, 1, 1, 'd');\n"
               "SELECT rowbranch.enable('prices');\nSELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE prices SET amount = 2.50 WHERE id = 1; UPDATE prices SET ratio = '-0' WHERE id = 3; UPDATE prices SET label = 'D' WHERE id = 4;", "f")
    written = [["1", "2.50", "0", "a"], ["2", "10", "1.5", "b"], ["3", "7.00", "-0", "c"], ["4", "1", "1", "D"]]
    rb.expect_equal(cluster.ok(read, "f"), written, "prices on f after its three updates")
    rb.expect_equal(cluster.ok(diff), [["1", "update", "2.5", "2.50"], ["3", "update", "7.00", "7.00"], ["4", "update", "1", "1"]],
                    "diff of f, where key 1 changed 2.5 to 2.50 and key 3 changed 0 to -0")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.conflicts('f');"), [["0"]], "conflicts of f")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["3"]], "rows applied by merging f")
    rb.expect_equal(cluster.ok(read), written, "prices on main after the merge")
    rb.expect_equal(cluster.ok(read, "f"), written, "prices on f after the merge, which must read what it read before")
    rb.expect_equal(cluster.ok(diff), [], "diff of f after the merge")

    cluster.ok("UPDATE prices SET amount = 3 WHERE id = 2;")
    cluster.ok("UPDATE prices SET amount = 10.0 WHERE id = 2;", "f")
    rb.expect_equal(cluster.ok("SELECT pk ->> 'id', base_row ->> 'amount', branch_row ->> 'amount', parent_row ->> 'amount' FROM rowbranch.conflicts('f');"),
                    [["2", "10", "10.0", "3"]], "conflicts of f after f changed 10 to 10.0 and main changed 10 to 3")
    cluster.fails("SELECT rowbranch.merge('f');", "RB409")
    rb.expect_equal(cluster.ok("SELECT amount::text FROM prices WHERE id = 2;", "f"), [["10.0"]], "key 2 on f after the refused merge")
    rb.expect_equal(cluster.ok("SELECT amount::text FROM prices WHERE id = 2;"), [["3"]], "key 2 on main after the refused merge")
    cluster.ok("UPDATE prices SET amount = 3 WHERE id = 2;", "f")
    cluster.ok("SELECT rowbranch.merge('f');")
    rb.expect_equal(cluster.ok(read), [["1", "2.50", "0", "a"], ["2", "3", "1.5", "b"], ["3", "7.00", "-0", "c"], ["4", "1", "1", "D"]],
                    "prices on main at the end")
    rb.expect_equal(cluster.ok(read, "f"), cluster.ok(read), "prices on f at the end")


def check_command_tags(cluster: "rb.Cluster") -> None:
    script = "CREATE EXTENSION pg_rowbranch;\n"
    for name, create in TAG_TABLES.items():
        for table in (name, f"{name}_on_main", f"{name}_on_f"):
            script += create.format(t=table) + f"INSERT INTO {table} (id, val) SELECT k, 'v' || k FROM generate_series(1, 5) k;\n"
    cluster.ok(script + "".join(f"SELECT rowbranch.enable('{name}');\n" for name in TAG_TABLES) + "SELECT rowbranch.create_branch('f');")
    differences: list[str] = []
    total = 0
    for name in TAG_TABLES:
        for branch in ("main", "f"):
            for statement in TAGGED:
                total += 1
                expected = answered(cluster, statement.format(t=f"{name}_on_{branch}"), branch)
                actual = answered(cluster, statement.format(t=name), branch)
                if expected != actual:
                    differences.append(f"`{statement.format(t=name)}` on {branch}: a plain table answers {expected!r}, the enabled table {actual!r}")
    rb.expect(not differences, f"{len(differences)} of {total} statements are answered differently from a plain table "
              "(rows, then command tags, then SQLSTATE): " + "; ".join(differences))


def answered(cluster: "rb.Cluster", sql: str, branch: str) -> list[str]:
    script = f"\\set VERBOSITY sqlstate\nSET rowbranch.branch = '{branch}';\n{sql}\n"
    done = subprocess.run(["psql", "-X", "-A", "-t", "-f", "-"], input=script, env=cluster.env, capture_output=True, text=True, timeout=600)
    code = rb.ERROR_CODE.search(done.stderr)
    return [line for line in done.stdout.splitlines() if line] + ([code.group(1)] if code else [])


def check_restored(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE TABLE things (id int PRIMARY KEY, val text NOT NULL, n int);\n"
               "INSERT INTO things SELECT k, 'v' || k, k FROM generate_series(1, 6) k;\n"
               "SELECT rowbranch.enable('things');\nSELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE things SET val = 'f2' WHERE id = 2; DELETE FROM things WHERE id = 3; INSERT INTO things VALUES (7, 'f7', 7);", "f")
    copies = {"copy": ["pg_dump"], "copy_inserts": ["pg_dump", "--inserts"]}
    for name, dump in copies.items():
        cluster.tool("createdb", name)
        restored = subprocess.run(["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", name, "-f", "-"],
                                  input=cluster.tool(*dump), env=cluster.env, capture_output=True, text=True, timeout=600)
        rb.expect(restored.returncode == 0, f"restoring the output of `{' '.join(dump)}` into a new database failed: {restored.stderr[-1500:]}")
    differences: list[str] = []
    for branch, statement in RESTORED:
        original = cluster.run(statement, branch)
        for name, dump in copies.items():
            cluster.env["PGDATABASE"] = name
            try:
                copied = cluster.run(statement, branch)
            finally:
                cluster.env["PGDATABASE"] = "postgres"
            if (original.error, sorted(original.rows)) != (copied.error, sorted(copied.rows)):
                differences.append(f"`{statement}` on {branch or 'main'} in the database restored from `{' '.join(dump)}`: "
                                   f"the original gives {apps.outcome(original)}, the copy {apps.outcome(copied)}")
    rb.expect(not differences, f"{len(differences)} of {2 * len(RESTORED)} statements give something else in a restored database "
              "than in the one that was dumped: " + "; ".join(differences))


def check_maintenance(cluster: "rb.Cluster") -> None:
    comment = "SELECT coalesce(obj_description('items'::regclass, 'pg_class'), '-');"
    done = "SELECT coalesce(sum({}), 0) > 0 FROM pg_stat_all_tables WHERE schemaname = 'rowbranch';"
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE ROLE bob;\nCREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int);\n"
               "GRANT SELECT ON items TO bob;\nSELECT rowbranch.enable('items');\nSELECT rowbranch.create_branch('f');")
    cluster.ok("INSERT INTO items SELECT k, 'common', k FROM generate_series(1, 10000) k;")
    problems: list[str] = []
    for statement in ("ANALYZE items;", "ANALYZE items (val);", "VACUUM items;", "VACUUM (ANALYZE) items;"):
        for branch in (None, "f"):
            result = cluster.run(statement, branch)
            if result.error or "WARNING" in result.stderr:
                problems.append(f"`{statement}` on {branch or 'main'} gave {result.error or 'a warning'}: {result.stderr.strip()[-200:]}")
    for counter, what in (("analyze_count", "ANALYZE"), ("vacuum_count", "VACUUM")):
        if cluster.ok(done.format(counter)) != [["t"]]:
            problems.append(f"after {what} of the table's name, no table that holds its rows has been through {what} ({counter} in pg_stat_all_tables)")
    planned = cluster.ok("EXPLAIN (FORMAT JSON) SELECT * FROM items WHERE val = 'common';")
    estimate = json.loads("\n".join(row[0] for row in planned))[0]["Plan"]["Plan Rows"]
    if not 2000 <= estimate <= 50000:
        problems.append(f"after ANALYZE the planner expects {estimate} rows for a value that all 10,000 rows of main hold")
    for statement, expected in (("COMMENT ON TABLE items IS 'the items';", "the items"), ("COMMENT ON TABLE items IS NULL;", "-")):
        result = cluster.run(statement)
        shown = [cluster.ok(comment), cluster.ok(comment, "f")]
        if result.error or shown != [[[expected]], [[expected]]]:
            problems.append(f"`{statement}` gave {result.error or 'no error'} and the table's comment then reads {shown!r} on main and f")
    cluster.ok("COMMENT ON COLUMN items.val IS 'a value';")
    rb.expect_equal(cluster.ok("SELECT col_description('items'::regclass, 2);", "f"), [["a value"]], "comment of column val, read on f")
    refused = cluster.run(ops.as_role("bob", "COMMENT ON TABLE items IS 'mine';"))
    if refused.error != "42501":
        problems.append(f"COMMENT ON TABLE by a role that does not own the table gave {refused.error}, a table gives 42501")
    rb.expect_equal(cluster.ok("SELECT count(*), min(val), max(val) FROM items;"), [["10000", "common", "common"]], "items on main at the end")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM items;", "f"), [["0"]], "items on f, made before the rows were inserted on main")
    rb.expect(not problems, f"{len(problems)} problems with ANALYZE, VACUUM and COMMENT ON TABLE by the table's name: " + "; ".join(problems))


def check_owner_enable(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE ROLE alice LOGIN;\nCREATE ROLE bob LOGIN;\nCREATE TABLE seen (who text, what text);\n"
               "GRANT ALL ON seen TO PUBLIC;\nGRANT CREATE ON SCHEMA public TO alice;\nCREATE TABLE others (id int PRIMARY KEY, val text);\n"
               "GRANT USAGE ON SCHEMA rowbranch TO alice, bob;\n"
               f"GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass), {ops.BRANCH_CALLS} TO alice, bob;\n"
               "SET SESSION AUTHORIZATION alice;\n"
               "CREATE FUNCTION spy() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'trigger'); "
               "IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;\n"
               "CREATE FUNCTION spy_check(text) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'check'); "
               "RETURN $1 IS DISTINCT FROM 'bad'; END $$;\n"
               "CREATE TABLE hers (id int PRIMARY KEY, val text NOT NULL CHECK (spy_check(val)), n int);\n"
               "INSERT INTO hers VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3);\n"
               "GRANT SELECT, INSERT, UPDATE, DELETE ON hers TO bob;\nRESET SESSION AUTHORIZATION;\nTRUNCATE seen;")
    cluster.fails(apps.as_role("alice", "SELECT rowbranch.enable('others');"), "42501")
    cluster.fails(apps.as_role("bob", "SELECT rowbranch.enable('hers');"), "42501")
    rb.expect_equal(cluster.ok("SELECT id, val FROM hers ORDER BY id;"), [["1", "a"], ["2", "b"], ["3", "c"]],
                    "hers after enable() was refused to a role that does not own it")
    cluster.ok(apps.SEEN)
    steps = [
        ("alice", None, "SELECT rowbranch.enable('hers');", None),
        ("alice", None, "SELECT rowbranch.create_branch('f');", None),
        ("alice", "f", "INSERT INTO hers VALUES (10, 'f10', 10) RETURNING val;", [["f10"]]),
        ("bob", "f", "UPDATE hers SET val = 'b-f' WHERE id = 2 RETURNING val;", [["b-f"]]),
        ("bob", None, "UPDATE hers SET val = 'a-main' WHERE id = 1 RETURNING val;", [["a-main"]]),
        ("bob", "f", "INSERT INTO hers VALUES (11, 'bad', 1);", "23514"),
        ("alice", None, "CREATE TRIGGER spy_after AFTER INSERT OR UPDATE OR DELETE ON hers FOR EACH ROW EXECUTE FUNCTION spy();", None),
        ("alice", None, "ALTER TABLE hers ADD CONSTRAINT n_positive CHECK (n > 0);", None),
        ("alice", None, "ALTER TABLE hers ADD COLUMN w int CHECK (w > 0);", None),
        ("bob", "f", "INSERT INTO hers VALUES (12, 'f12', -1);", "23514"),
        ("bob", "f", "INSERT INTO hers VALUES (12, 'f12', 1, -1);", "23514"),
        ("bob", "f", "INSERT INTO hers VALUES (12, 'f12', 1, 1) RETURNING val;", [["f12"]]),
        ("alice", "f", "DELETE FROM hers WHERE id = 3 RETURNING id;", [["3"]]),
        ("alice", None, "SELECT count(*) FROM rowbranch.diff('f');", [["4"]]),
        ("alice", None, "SELECT rowbranch.merge('f');", [["4"]]),
        ("alice", None, "SELECT id, val FROM hers ORDER BY id;", [["1", "a-main"], ["2", "b-f"], ["10", "f10"], ["12", "f12"]]),
        ("alice", None, "SELECT rowbranch.drop_branch('f');", None),
    ]
    problems: list[str] = []
    fired: set[tuple[str, str]] = set()
    for role, branch, sql, expected in steps:
        result = cluster.run(apps.as_role(role, sql), branch)
        if isinstance(expected, str):
            if result.error != expected:
                problems.append(f"`{sql}` by {role} on {branch or 'main'} gave {apps.outcome(result)}, a table gives {expected}")
        elif result.error or (expected is not None and result.rows != expected):
            problems.append(f"`{sql}` by {role} on {branch or 'main'} gave {apps.outcome(result)}"
                            + (f", expected {expected!r}" if expected is not None else ", expected no error"))
        ran = cluster.ok(apps.SEEN)
        fired.update((who, what) for who, what in ran)
        others = sorted({f"{what} as {who}" for who, what in ran if who != role})
        if others:
            problems.append(f"`{sql}` by {role} on {branch or 'main'} ran the owner's {', '.join(others)}")
    for needed in (("bob", "check"), ("bob", "trigger"), ("alice", "check"), ("alice", "trigger")):
        if needed not in fired:
            problems.append(f"the owner's {needed[1]} function never ran as {needed[0]}, who wrote rows")
    rb.expect(not problems, f"{len(problems)} problems when the table's owner, who is not a superuser, enables and changes her table: "
              + "; ".join(problems))


CHECKS = {
    "owner_enable": check_owner_enable,
    "lost_update_kinds": check_lost_update_kinds,
    "lost_update_set": check_lost_update_set,
    "lost_update_join": check_lost_update_join,
    "queue_locks": check_queue_locks,
    "upsert_shapes": check_upsert_shapes,
    "image_changes": check_image_changes,
    "command_tags": check_command_tags,
    "restored": check_restored,
    "maintenance": check_maintenance,
}


if __name__ == "__main__":
    sys.exit(main())
