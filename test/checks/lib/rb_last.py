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


rest = load("rb_rest")
apps = rest.apps
rb = rest.rb

NOW = "SELECT extract(epoch FROM clock_timestamp());\n"
SINGLE_ROWS = 20000
SINGLE_STATEMENTS = 300
SINGLE_LIMITS = {"main": 10.0, "f": 25.0}

FORGED_TABLE = ("CREATE TABLE {t} (n int PRIMARY KEY, val text, grp int, secret text);\n"
                "INSERT INTO {t} SELECT k, 'v' || k, k % 3, 's' || k FROM generate_series(1, 12) k;\n"
                "GRANT SELECT (val, grp), UPDATE (val) ON {t} TO bob;\n")
FORGED_STEPS = [
    ("bob", "UPDATE {t} t SET val = (SELECT max(i.secret) AS rowbranch_paired FROM {t} i) WHERE t.val = 'v6' RETURNING t.val;"),
    ("bob", "UPDATE {t} t SET val = (SELECT max(i.secret) AS rowbranch_paired FROM {t} i) FROM groups g WHERE t.grp = g.grp AND t.val = 'v5' "
            "RETURNING t.val;"),
    ("bob", "UPDATE {t} t SET val = t.val || '+x' FROM groups g WHERE t.grp = g.grp AND t.val = 'v2' "
            "AND EXISTS (SELECT 1 AS rowbranch_paired FROM {t} i WHERE i.n = 2) RETURNING t.val;"),
    ("bob", "UPDATE {t} t SET val = t.val || '+y' FROM groups g WHERE t.grp = g.grp AND t.val = 'v3' "
            "AND EXISTS (SELECT 1 AS rowbranch_paired FROM {t} i WHERE i.secret = 's3') RETURNING t.val;"),
    ("bob", "SELECT val FROM {t} t WHERE val = 'v4' AND EXISTS (SELECT 1 AS rowbranch_paired FROM {t} i WHERE i.secret = 's4');"),
    ("bob", "UPDATE {t} t SET val = (SELECT max(i.val) AS rowbranch_paired FROM {t} i WHERE i.grp = 1) WHERE t.val = 'v7' RETURNING t.val;"),
    ("bob", "UPDATE {t} t SET val = g.label FROM groups g WHERE t.grp = g.grp AND t.val = 'v8' "
            "AND EXISTS (SELECT 1 AS rowbranch_paired FROM {t} i WHERE i.val = 'v1') RETURNING t.val;"),
    ("bob", "UPDATE {t} SET val = rowbranch_old.secret WHERE val = 'v9' RETURNING val;"),
    ("bob", "UPDATE {t} SET val = rowbranch_assigned.secret WHERE val = 'v9' RETURNING val;"),
    ("bob", "UPDATE {t} SET val = rowbranch_default WHERE val = 'v9' RETURNING val;"),
    ("bob", "UPDATE {t} SET val = rowbranch_null WHERE val = 'v9' RETURNING val;"),
    ("bob", "UPDATE {t} t SET val = rowbranch_joined.\"0\" FROM groups g WHERE t.grp = g.grp AND t.val = 'v9' RETURNING t.val;"),
    ("bob", "UPDATE {t} t SET val = 'z' FROM (SELECT secret FROM {t} rowbranch_before WHERE n = 1) s WHERE t.val = 'v9' AND s.secret = 's1' "
            "RETURNING t.val;"),
    ("bob", "UPDATE {t} t SET val = 'z' FROM (SELECT secret FROM {t} rowbranch_inherited WHERE n = 1) s WHERE t.val = 'v9' AND s.secret = 's1' "
            "RETURNING t.val;"),
    ("bob", "UPDATE {t} t SET val = s.val || '?' FROM (SELECT val FROM {t} rowbranch_before WHERE val = 'v1') s WHERE t.val = 'v10' RETURNING t.val;"),
    ("bob", "WITH rowbranch_moved AS (SELECT max(secret) AS val FROM {t}) UPDATE {t} t SET val = m.val FROM rowbranch_moved m WHERE t.val = 'v12' "
            "RETURNING t.val;"),
    ("bob", "WITH rowbranch_write_target AS (SELECT val FROM {t} WHERE val = 'v1') UPDATE {t} t SET val = w.val || '!' FROM rowbranch_write_target w "
            "WHERE t.val = 'v11' RETURNING t.val;"),
    (None, "SELECT n, val, secret FROM {t} ORDER BY n;"),
]

OWNERS = ("CREATE TABLE owners{x} (id int PRIMARY KEY, name text NOT NULL);\n"
          "CREATE TABLE pets{x} (id int PRIMARY KEY, owner_id int REFERENCES owners{x} ON DELETE CASCADE, name text NOT NULL);\n"
          "CREATE TABLE toys{x} (id int PRIMARY KEY, pet_id int NOT NULL REFERENCES pets{x} ON DELETE CASCADE, label text);\n")
OWNER_ROWS = ("INSERT INTO owners{x} SELECT k, 'owner' || k FROM generate_series(1, 5) k;\n"
              "INSERT INTO pets{x} VALUES (10, 1, 'p10'), (11, 1, 'p11'), (20, 2, 'p20'), (30, 3, 'p30'), (40, NULL, 'stray');\n"
              "INSERT INTO toys{x} VALUES (100, 10, 't100'), (101, 10, 't101'), (200, 20, 't200'), (300, 30, 't300');\n")
TEAMS = ("CREATE TABLE teams{x} (id int PRIMARY KEY, name text NOT NULL);\n"
         "CREATE TABLE members{x} (id int PRIMARY KEY, team_id int REFERENCES teams{x} ON DELETE SET NULL ON UPDATE CASCADE, name text NOT NULL);\n"
         "CREATE TABLE badges{x} (id int PRIMARY KEY, team_id int DEFAULT 1 REFERENCES teams{x} ON DELETE SET DEFAULT ON UPDATE CASCADE, label text);\n")
TEAM_ROWS = ("INSERT INTO teams{x} SELECT k, 'team' || k FROM generate_series(1, 5) k;\n"
             "INSERT INTO members{x} VALUES (10, 1, 'a'), (11, 1, 'b'), (20, 2, 'c'), (30, 3, 'd'), (40, 4, 'e'), (50, NULL, 'f');\n"
             "INSERT INTO badges{x} VALUES (100, 1, 'x'), (200, 2, 'y'), (300, 3, 'z'), (400, 4, 'w');\n")
PARTIAL = ("CREATE TABLE items{x} (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);\n"
           "CREATE UNIQUE INDEX items{x}_email ON items{x} (lower(email));\n"
           "CREATE UNIQUE INDEX items{x}_slot ON items{x} (slot) WHERE NOT gone;\n")
PARTIAL_ROWS = "INSERT INTO items{x} VALUES (1, 'Ann@x', false, 1), (2, 'bob@x', false, 2), (3, 'cy@x', true, 3), (4, 'dee@x', false, NULL);\n"
WHEN_FUNCTIONS = (
    "CREATE FUNCTION bump() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.rev := OLD.rev + 1; RETURN NEW; END $$;\n"
    "CREATE FUNCTION stamp() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.body := NEW.body || TG_ARGV[0]; RETURN NEW; END $$;\n"
    "CREATE FUNCTION log_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
    "EXECUTE format('INSERT INTO %I VALUES ($1, $2, $3)', TG_ARGV[0]) USING TG_NAME || ' ' || TG_OP, coalesce(NEW.id, OLD.id), "
    "coalesce(NEW.body, OLD.body); RETURN NULL; END $$;\n")
WHEN = ("CREATE TABLE items{x} (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0, note text);\n"
        "CREATE TABLE items_log{x} (op text, id int, body text);\n"
        "CREATE TRIGGER bump_changed BEFORE UPDATE ON items{x} FOR EACH ROW WHEN (OLD.body IS DISTINCT FROM NEW.body) EXECUTE FUNCTION bump();\n"
        "CREATE TRIGGER log_body AFTER UPDATE OF body ON items{x} FOR EACH ROW EXECUTE FUNCTION log_row('items_log{x}');\n"
        "CREATE TRIGGER log_big AFTER INSERT ON items{x} FOR EACH ROW WHEN (NEW.id >= 100) EXECUTE FUNCTION log_row('items_log{x}');\n"
        "CREATE TRIGGER log_gone AFTER DELETE ON items{x} FOR EACH ROW WHEN (OLD.rev > 0) EXECUTE FUNCTION log_row('items_log{x}');\n")
WHEN_ROWS = "INSERT INTO items{x} (id, body) SELECT k, 'b' || k FROM generate_series(1, 8) k;\n"
ROOMS = ("CREATE TABLE items{x} (id int PRIMARY KEY, during int4range NOT NULL, note text,\n"
         "  CONSTRAINT items{x}_no_overlap EXCLUDE USING gist (during WITH &&));\n")
ROOM_ROWS = "INSERT INTO items{x} VALUES (1, '[1,5)', 'a'), (2, '[10,20)', 'b'), (3, '[30,40)', 'c');\n"
POLICIES = ("CREATE TABLE items{x} (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);\n"
            "GRANT SELECT, INSERT, UPDATE, DELETE ON items{x} TO bob, carol;\n"
            "ALTER TABLE items{x} ENABLE ROW LEVEL SECURITY;\n"
            "CREATE POLICY own_rows ON items{x} USING (owner = current_user) WITH CHECK (owner = current_user);\n"
            "CREATE POLICY carol_reads ON items{x} FOR SELECT TO carol USING (true);\n")
POLICY_ROWS = "INSERT INTO items{x} VALUES (1, 'bob', 'b1'), (2, 'bob', 'b2'), (3, 'carol', 'c3'), (4, 'carol', 'c4'), (5, 'dave', 'd5');\n"
BOB = "SET SESSION AUTHORIZATION bob;\n"
CAROL = "SET SESSION AUTHORIZATION carol;\n"
RACE_TABLE = ("CREATE TABLE {t} (id int PRIMARY KEY, code text UNIQUE, n int NOT NULL DEFAULT 0);\n"
              "INSERT INTO {t} SELECT k, 'c' || k, 0 FROM generate_series(1, 16) k;\n")
RACE_PAIRS = [
    ("UPDATE {t} SET n = n + 1 WHERE id = {k};", "UPDATE {t} SET code = code || '-b' WHERE id = {k} RETURNING code, n;"),
    ("UPDATE {t} SET code = 'first{k}' WHERE id = {k};", "UPDATE {t} SET code = code || '-b' WHERE id = {k} RETURNING code;"),
    ("UPDATE {t} SET code = 'moved{k}' WHERE id = {k};", "UPDATE {t} SET code = 'late{k}', n = n + 5 WHERE code = 'c{k}' RETURNING id;"),
    ("DELETE FROM {t} WHERE id = {k};", "UPDATE {t} SET code = 'gone{k}' WHERE id = {k} RETURNING id;"),
    ("UPDATE {t} SET n = n + 1 WHERE id = {k};", "UPDATE {t} SET code = upper(code), n = n + 10 WHERE id = {k} RETURNING code, n;"),
    ("UPDATE {t} SET n = n + 1 WHERE id = {k};",
     "UPDATE {t} t SET id = t.id + 100 FROM (VALUES ({k})) v(k) WHERE t.id = v.k RETURNING t.id, t.n;"),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_last.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_forged_names(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE ROLE bob LOGIN;\nCREATE TABLE groups (grp int PRIMARY KEY, label text);\n"
               "INSERT INTO groups VALUES (0, 'zero'), (1, 'one'), (2, 'two');\nGRANT SELECT ON groups TO bob;\n"
               + "".join(FORGED_TABLE.replace("{t}", name) for name in ("sec", "sec_p", "sec_q"))
               + "SELECT rowbranch.enable('sec');\nSELECT rowbranch.create_branch('f');")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["1"]], "enabled tables")
    differences: list[str] = []
    twinned(cluster, differences, "sec", (("sec_p", None), ("sec_q", "f")), FORGED_STEPS)
    rb.expect(not differences, f"{len(differences)} differences from a plain table for statements that use names the extension uses inside its "
              "rewritten statements, run by a role that may read val and grp and update val: " + "; ".join(differences))


def twinned(cluster: "rb.Cluster", differences: list[str], table: str, pairs: tuple[tuple[str, str | None], ...],
            steps: list[tuple[str | None, str]]) -> None:
    for role, statement in steps:
        for twin, branch in pairs:
            plain_sql, table_sql = statement.replace("{t}", twin), statement.replace("{t}", table)
            expected = cluster.run(apps.as_role(role, plain_sql) if role else plain_sql)
            actual = cluster.run(apps.as_role(role, table_sql) if role else table_sql, branch)
            if (expected.error, sorted(expected.rows)) != (actual.error, sorted(actual.rows)):
                differences.append(f"`{table_sql}` by {role or 'the owner'} on {branch or 'main'}: a plain table holding that branch's rows gives "
                                   f"{apps.outcome(expected)}, the enabled table {apps.outcome(actual)}")


def check_single_rows(cluster: "rb.Cluster") -> None:
    spent = single_row_times(cluster, SINGLE_ROWS, 5)
    slow = [f"on {where} {spent[where]:.1f} ms (target: at most {limit:g} times)" for where, limit in SINGLE_LIMITS.items()
            if spent[where] > limit * spent["plain"]]
    rb.expect_time(not slow, f"{SINGLE_STATEMENTS} INSERT statements of one new row each, sent one by one in one session to a table of {SINGLE_ROWS} rows, "
              f"took {spent['plain']:.1f} ms on a plain table and " + "; ".join(slow))


def single_row_times(cluster: "rb.Cluster", rows: int, rounds: int) -> dict[str, float]:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               + "".join(f"CREATE TABLE {name} (id int PRIMARY KEY, val text NOT NULL, n int);\n"
                         f"INSERT INTO {name} SELECT k, 'v' || k, k FROM generate_series(1, {rows}) k;\n" for name in ("items", "items_p"))
               + "SELECT rowbranch.enable('items');\nSELECT rowbranch.create_branch('f');\nVACUUM ANALYZE;")
    targets = (("plain", "items_p", None, 0), ("main", "items", None, 0), ("f", "items", "f", 5000000))
    spent: dict[str, list[float]] = {name: [] for name, _, _, _ in targets}
    for number in range(rounds):
        for name, table, branch, offset in targets:
            first = 10000000 * (number + 1) + offset
            script = NOW + "".join(f"INSERT INTO {table} VALUES ({first + k}, 'one', {k});\n" for k in range(SINGLE_STATEMENTS)) + NOW
            marks = cluster.ok(script, branch)
            rb.expect_equal(len(marks), 2, f"rows printed by the timed script on {name}")
            spent[name].append((float(marks[1][0]) - float(marks[0][0])) * 1000)
    written = rows + rounds * SINGLE_STATEMENTS
    for name, table, branch, offset in targets:
        rb.expect_equal(cluster.ok(f"SELECT count(*), count(*) FILTER (WHERE val = 'one' AND id % 10000000 >= 5000000) FROM {table};", branch),
                        [[str(written), str(rounds * SINGLE_STATEMENTS if offset else 0)]], f"rows of {table} on {name} and those written on f")
    medians = {name: statistics.median(times) for name, times in spent.items()}
    for name in ("main", "f"):
        print(f"{name}: {SINGLE_STATEMENTS} single-row INSERT statements into {rows} rows: {medians[name]:.1f} ms against "
              f"{medians['plain']:.1f} ms on a plain table ({medians[name] / medians['plain']:.1f} times)")
    return medians


class PlainSide:
    def __init__(self, cluster: "rb.Cluster", tables: list[str], mark: str) -> None:
        self.cluster = cluster
        self.tables = tables
        self.mark = mark

    def suffix(self, branch: str) -> str:
        return f"{self.mark}{branch}"

    def create(self, schema: str, rows: str) -> None:
        self.cluster.ok(schema.replace("{x}", self.suffix("main")) + rows.replace("{x}", self.suffix("main")))

    def branch(self, schema: str, name: str, source: str) -> None:
        script = schema.replace("{x}", self.suffix(name)) + "SET session_replication_role = replica;\n"
        for table in self.tables:
            script += (f"INSERT INTO {table}{self.suffix(name)} SELECT * FROM {table}{self.suffix(source)};\n"
                       f"CREATE TABLE {table}{self.mark}base_of_{name} AS SELECT * FROM {table}{self.suffix(source)};\n")
        self.cluster.ok(script)

    def run(self, branch: str, sql: str) -> "rb.Result":
        return self.cluster.run(sql.replace("{x}", self.suffix(branch)))

    def ddl(self, branches: list[str], sql: str) -> "rb.Result":
        return self.cluster.run("BEGIN;\n" + "\n".join(sql.replace("{x}", self.suffix(branch)) for branch in branches) + "\nCOMMIT;")

    def rows(self, branch: str, table: str) -> "rb.Result":
        return self.cluster.run(f"SELECT to_jsonb(r) FROM {table}{self.suffix(branch)} r ORDER BY id;")

    def logged(self, branches: list[str], log: str) -> "rb.Result":
        union = " UNION ALL ".join(f"SELECT op, id, body FROM {log}{self.suffix(branch)}" for branch in branches)
        return self.cluster.run(f"SELECT * FROM ({union}) l ORDER BY 1, 2, 3;")

    def diff(self, branch: str, table: str) -> "rb.Result":
        return self.cluster.run(
            "SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END "
            f"FROM {table}{self.suffix(branch)} b FULL JOIN {table}{self.mark}base_of_{branch} o ON b.id = o.id "
            "WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;")

    def merge(self, branch: str, parent: str, refused: str | None) -> "rb.Result":
        if refused:
            return rb.Result([], refused, "")
        changed = sum(len(self.diff(branch, table).rows) for table in self.tables)
        script = "SET session_replication_role = replica;\n"
        for table in self.tables:
            plain, base, target = f"{table}{self.suffix(branch)}", f"{table}{self.mark}base_of_{branch}", f"{table}{self.suffix(parent)}"
            script += (f"CREATE TEMP TABLE moved_{table} AS SELECT coalesce(b.id, o.id) AS id FROM {plain} b FULL JOIN {base} o ON b.id = o.id "
                       "WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);\n"
                       f"DELETE FROM {target} WHERE id IN (SELECT id FROM moved_{table});\n"
                       f"INSERT INTO {target} SELECT * FROM {plain} WHERE id IN (SELECT id FROM moved_{table});\n"
                       f"DELETE FROM {plain};\nDELETE FROM {base};\n"
                       f"INSERT INTO {plain} SELECT * FROM {target};\nINSERT INTO {base} SELECT * FROM {target};\n")
        self.cluster.ok(script)
        return rb.Result([[str(changed)]], None, "")


class EnabledSide:
    def __init__(self, cluster: "rb.Cluster", tables: list[str], mark: str) -> None:
        self.cluster = cluster
        self.tables = tables

    def session(self, branch: str) -> str | None:
        return None if branch == "main" else branch

    def create(self, schema: str, rows: str) -> None:
        self.cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + schema.replace("{x}", "") + rows.replace("{x}", ""))
        self.cluster.ok("".join(f"SELECT rowbranch.enable('{table}');\n" for table in self.tables))
        rb.expect_equal(self.cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [[str(len(self.tables))]], "enabled tables")

    def branch(self, schema: str, name: str, source: str) -> None:
        self.cluster.ok(f"SELECT rowbranch.create_branch('{name}', '{source}');")

    def run(self, branch: str, sql: str) -> "rb.Result":
        return self.cluster.run(sql.replace("{x}", ""), self.session(branch))

    def ddl(self, branches: list[str], sql: str) -> "rb.Result":
        return self.cluster.run(sql.replace("{x}", ""))

    def rows(self, branch: str, table: str) -> "rb.Result":
        return self.cluster.run(f"SELECT to_jsonb(r) FROM {table} r ORDER BY id;", self.session(branch))

    def logged(self, branches: list[str], log: str) -> "rb.Result":
        return self.cluster.run(f"SELECT op, id, body FROM {log} ORDER BY 1, 2, 3;")

    def diff(self, branch: str, table: str) -> "rb.Result":
        return self.cluster.run(f"SELECT pk ->> 'id', op FROM rowbranch.diff('{branch}') WHERE tbl = '{table}'::regclass "
                                "ORDER BY (pk ->> 'id')::int;")

    def merge(self, branch: str, parent: str, refused: str | None) -> "rb.Result":
        return self.cluster.run(f"SELECT rowbranch.merge('{branch}');")


class Family:
    def __init__(self, cluster: "rb.Cluster", tables: list[str], schema: str, rows: str, log: str | None = None) -> None:
        self.schema = schema
        self.tables = tables
        self.log = log
        self.branches = ["main"]
        self.sources: dict[str, str] = {}
        self.differences: list[str] = []
        self.expected = PlainSide(cluster, tables, "_on_")
        self.actual = ACTUAL_SIDE(cluster, tables, "_as_")
        self.expected.create(schema, rows)
        self.actual.create(schema, rows)

    def branch(self, name: str, source: str = "main") -> None:
        self.expected.branch(self.schema, name, source)
        self.actual.branch(self.schema, name, source)
        self.branches.append(name)
        self.sources[name] = source

    def write(self, branch: str, sql: str) -> None:
        expected, actual = self.expected.run(branch, sql), self.actual.run(branch, sql)
        if (expected.error, sorted(expected.rows)) != (actual.error, sorted(actual.rows)):
            self.differences.append(f"`{sql.replace('{x}', '')}` on {branch}: plain tables holding that branch's rows give {apps.outcome(expected)}, "
                                    f"the enabled tables {apps.outcome(actual)}")

    def ddl(self, sql: str) -> None:
        expected, actual = self.expected.ddl(self.branches, sql), self.actual.ddl(self.branches, sql)
        if expected.error != actual.error:
            self.differences.append(f"`{sql.replace('{x}', '')}`: plain tables, one holding each branch's rows, give {apps.outcome(expected)}, "
                                    f"the enabled table {apps.outcome(actual)}")
        if expected.error is None:
            self.schema += sql + "\n"

    def compare(self, when: str) -> None:
        for branch in self.branches:
            for table in self.tables:
                self.same(self.expected.rows(branch, table), self.actual.rows(branch, table), f"rows of {table} on {branch} {when}")
        for branch in self.branches[1:]:
            for table in self.tables:
                self.same(self.expected.diff(branch, table), self.actual.diff(branch, table), f"diff of {branch} for {table} {when}")
        if self.log:
            self.same(self.expected.logged(self.branches, self.log), self.actual.logged(self.branches, self.log),
                      f"rows the triggers logged on all branches {when}")

    def same(self, expected: "rb.Result", actual: "rb.Result", what: str) -> None:
        rb.expect(expected.error is None, f"the plain tables failed with {expected.error} for {what}")
        if actual.error or actual.rows != expected.rows:
            self.differences.append(f"{what}: expected {expected.rows!r}, got {apps.outcome(actual)}")

    def merge(self, branch: str, refused: str | None = None) -> None:
        expected = self.expected.merge(branch, self.sources[branch], refused)
        actual = self.actual.merge(branch, self.sources[branch], refused)
        if (expected.error, expected.rows) != (actual.error, actual.rows):
            self.differences.append(f"merge of {branch}: expected {apps.outcome(expected)}, got {apps.outcome(actual)}")

    def finish(self, what: str) -> None:
        rb.expect(not self.differences, f"{len(self.differences)} differences from plain tables in {what}: " + "; ".join(self.differences))


ACTUAL_SIDE = EnabledSide


def check_cascade_delete(cluster: "rb.Cluster") -> None:
    family = Family(cluster, ["owners", "pets", "toys"], OWNERS, OWNER_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "DELETE FROM owners{x} WHERE id = 1 RETURNING id;")
    family.write("f", "SELECT count(*) FROM pets{x} WHERE owner_id = 1;")
    family.write("main", "INSERT INTO pets{x} VALUES (12, 1, 'late') RETURNING id;")
    family.write("main", "DELETE FROM owners{x} WHERE id = 3 RETURNING id;")
    family.write("g", "INSERT INTO toys{x} VALUES (301, 30, 'g toy') RETURNING id;")
    family.write("g", "DELETE FROM pets{x} WHERE owner_id = 2 RETURNING id;")
    family.write("f", "INSERT INTO pets{x} VALUES (13, 1, 'orphan');")
    family.write("f", "UPDATE owners{x} SET id = 22 WHERE id = 2;")
    family.write("f", "DELETE FROM owners{x} WHERE id IN (4, 5) RETURNING id;")
    family.write("f", "INSERT INTO owners{x} VALUES (6, 'six');")
    family.write("f", "INSERT INTO pets{x} VALUES (60, 6, 'p60'), (61, 6, 'p61') RETURNING id;")
    family.write("f", "INSERT INTO toys{x} VALUES (600, 60, 't600') RETURNING id;")
    family.write("f", "DELETE FROM owners{x} WHERE id = 6 RETURNING id;")
    family.write("f", "INSERT INTO toys{x} VALUES (601, 60, 'late');")
    family.compare("after deletes that cascade through two keys")
    family.branch("k", "f")
    family.write("k", "DELETE FROM owners{x} RETURNING id;")
    family.write("k", "SELECT (SELECT count(*) FROM pets{x}), (SELECT count(*) FROM toys{x});")
    family.compare("after a branch made from f deleted every owner")
    family.merge("g", "23503")
    family.compare("after a merge of g was refused, because main no longer has the pet that g gave a toy")
    family.write("g", "DELETE FROM toys{x} WHERE id = 301 RETURNING id;")
    family.merge("g")
    family.compare("after merging g")
    family.merge("f", "23503")
    family.compare("after a merge of f was refused, because main gave a pet to the owner that f deleted")
    family.write("main", "DELETE FROM pets{x} WHERE id = 12 RETURNING id;")
    family.merge("f")
    family.compare("after merging f")
    family.finish("foreign keys with ON DELETE CASCADE between enabled tables")


def check_cascade_more(cluster: "rb.Cluster") -> None:
    family = Family(cluster, ["teams", "members", "badges"], TEAMS, TEAM_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "DELETE FROM teams{x} WHERE id = 2 RETURNING id;")
    family.write("f", "UPDATE teams{x} SET id = 30 WHERE id = 3 RETURNING id;")
    family.write("main", "UPDATE teams{x} SET id = 40 WHERE id = 4 RETURNING id;")
    family.write("g", "DELETE FROM teams{x} WHERE id = 1;")
    family.write("g", "UPDATE badges{x} SET team_id = 5 WHERE id = 100 RETURNING team_id;")
    family.write("g", "DELETE FROM teams{x} WHERE id = 1 RETURNING id;")
    family.write("g", "DELETE FROM teams{x} WHERE id = 2;")
    family.write("g", "UPDATE teams{x} SET id = id + 100 RETURNING id;")
    family.write("f", "INSERT INTO members{x} VALUES (60, 30, 'new') RETURNING team_id;")
    family.write("f", "INSERT INTO members{x} VALUES (61, 3, 'old key');")
    family.write("f", "UPDATE teams{x} SET id = 31 WHERE id = 30 RETURNING id;")
    family.write("main", "DELETE FROM teams{x} WHERE id = 5 RETURNING id;")
    family.compare("after ON DELETE SET NULL, ON DELETE SET DEFAULT and ON UPDATE CASCADE")
    family.branch("k", "f")
    family.write("k", "DELETE FROM teams{x} WHERE id = 31 RETURNING id;")
    family.write("k", "SELECT id, team_id FROM members{x} WHERE id IN (30, 60) UNION ALL SELECT id, team_id FROM badges{x} WHERE id = 300;")
    family.compare("after a branch made from f deleted a team")
    family.merge("g", "RB409")
    family.compare("after a merge of g was refused, because main and g moved team 4 to different keys")
    family.merge("f")
    family.compare("after merging f")
    family.finish("foreign keys with ON DELETE SET NULL, ON DELETE SET DEFAULT and ON UPDATE CASCADE between enabled tables")


def check_partial_unique(cluster: "rb.Cluster") -> None:
    family = Family(cluster, ["items"], PARTIAL, PARTIAL_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "INSERT INTO items{x} VALUES (5, 'ANN@X', false, 5);")
    family.write("f", "INSERT INTO items{x} VALUES (5, 'eve@x', false, 1);")
    family.write("f", "INSERT INTO items{x} VALUES (5, 'eve@x', true, 1) RETURNING id;")
    family.write("f", "INSERT INTO items{x} VALUES (6, 'fay@x', false, 3) RETURNING id;")
    family.write("f", "UPDATE items{x} SET gone = false WHERE id = 3;")
    family.write("f", "UPDATE items{x} SET gone = false WHERE id = 5;")
    family.write("f", "UPDATE items{x} SET gone = true WHERE id = 1 RETURNING id;")
    family.write("f", "UPDATE items{x} SET gone = false WHERE id = 5 RETURNING slot;")
    family.write("g", "UPDATE items{x} SET email = 'BOB@X' WHERE id = 1;")
    family.write("g", "DELETE FROM items{x} WHERE id = 2 RETURNING id;")
    family.write("g", "INSERT INTO items{x} VALUES (7, 'Bob@X', false, 2) RETURNING id;")
    family.write("g", "INSERT INTO items{x} VALUES (8, 'gil@x', false, NULL), (9, 'hal@x', false, NULL) RETURNING id;")
    family.write("main", "INSERT INTO items{x} VALUES (10, 'Eve@x', false, 1);")
    family.write("main", "INSERT INTO items{x} VALUES (10, 'Eve@x', false, 9) RETURNING id;")
    family.write("main", "UPDATE items{x} SET slot = 2 WHERE id = 4;")
    family.compare("after writes against a unique index on an expression and a partial unique index made before enable()")
    family.ddl("CREATE UNIQUE INDEX items{x}_upper ON items{x} (upper(email));")
    family.ddl("CREATE UNIQUE INDEX items{x}_gone ON items{x} (gone) WHERE gone;")
    family.ddl("CREATE UNIQUE INDEX items{x}_big ON items{x} ((slot / 10)) WHERE slot >= 10;")
    family.write("main", "INSERT INTO items{x} VALUES (11, 'ian@x', false, 15) RETURNING id;")
    family.write("main", "INSERT INTO items{x} VALUES (12, 'jo@x', false, 17);")
    family.write("f", "INSERT INTO items{x} VALUES (12, 'jo@x', false, 17) RETURNING id;")
    family.write("f", "INSERT INTO items{x} VALUES (13, 'kim@x', false, 19);")
    family.branch("k", "f")
    family.write("k", "INSERT INTO items{x} VALUES (14, 'KIM@x', false, 12);")
    family.write("k", "INSERT INTO items{x} VALUES (14, 'ANN@x', false, 25);")
    family.write("k", "INSERT INTO items{x} VALUES (14, 'lee@x', false, 25) RETURNING id;")
    family.compare("after CREATE UNIQUE INDEX on an expression and with WHERE after enable(), and a branch made after them")
    family.merge("g")
    family.compare("after merging g")
    family.merge("f", "23505")
    family.compare("after a merge of f was refused, because main and f each hold an address that differs only in case")
    family.write("f", "DELETE FROM items{x} WHERE id IN (5, 12) RETURNING id;")
    family.merge("f")
    family.compare("after merging f")
    family.finish("unique indexes that are partial or on an expression")


def check_trigger_when(cluster: "rb.Cluster") -> None:
    cluster.ok(WHEN_FUNCTIONS)
    family = Family(cluster, ["items"], WHEN, WHEN_ROWS, "items_log")
    family.branch("f")
    family.branch("g")
    for branch in ("main", "f", "g"):
        family.write(branch, "UPDATE items{x} SET body = body WHERE id = 1 RETURNING rev;")
        family.write(branch, f"UPDATE items{{x}} SET body = body || '-{branch}' WHERE id = 2 RETURNING body, rev;")
        family.write(branch, "UPDATE items{x} SET note = 'n' WHERE id = 3 RETURNING rev;")
        family.write(branch, f"INSERT INTO items{{x}} (id, body) VALUES (50, 'small {branch}'), (150, 'big {branch}') RETURNING id;")
    family.write("f", "UPDATE items{x} SET body = CASE WHEN id % 2 = 0 THEN body || '+' ELSE body END, note = 'both' WHERE id <= 6 RETURNING id, rev;")
    family.write("f", "DELETE FROM items{x} WHERE id IN (1, 2, 4) RETURNING id;")
    family.write("g", "DELETE FROM items{x} WHERE id IN (2, 5, 150) RETURNING id;")
    family.write("g", "INSERT INTO items{x} (id, body) VALUES (2, 'again') RETURNING rev;")
    family.compare("after writes against triggers with WHEN and UPDATE OF made before enable()")
    family.ddl("CREATE TRIGGER late_when BEFORE INSERT OR UPDATE ON items{x} FOR EACH ROW WHEN (NEW.note = 'stamp') EXECUTE FUNCTION stamp('!');")
    family.ddl("CREATE TRIGGER late_of AFTER UPDATE OF note, rev ON items{x} FOR EACH ROW EXECUTE FUNCTION log_row('items_log{x}');")
    family.ddl("CREATE TRIGGER late_when BEFORE UPDATE ON items{x} FOR EACH ROW WHEN (NEW.note = 'x') EXECUTE FUNCTION stamp('?');")
    family.branch("k", "f")
    for branch in ("main", "f", "k"):
        family.write(branch, "UPDATE items{x} SET note = 'stamp' WHERE id = 6 RETURNING body, rev;")
        family.write(branch, "UPDATE items{x} SET body = body || '.' WHERE id = 6 RETURNING body, rev;")
        family.write(branch, "UPDATE items{x} SET note = NULL WHERE id = 7 RETURNING body;")
        family.write(branch, f"INSERT INTO items{{x}} (id, body, note) VALUES (200, 'late {branch}', 'stamp') RETURNING body;")
    family.compare("after CREATE TRIGGER with WHEN and with UPDATE OF after enable(), and a branch made after them")
    family.ddl("DROP TRIGGER log_body ON items{x};")
    family.ddl("DROP TRIGGER late_when ON items{x};")
    family.ddl("ALTER TABLE items{x} DISABLE TRIGGER bump_changed;")
    family.write("f", "UPDATE items{x} SET body = 'quiet', note = 'stamp' WHERE id = 8 RETURNING body, rev;")
    family.ddl("ALTER TABLE items{x} ENABLE TRIGGER bump_changed;")
    family.write("f", "UPDATE items{x} SET body = 'loud' WHERE id = 8 RETURNING body, rev;")
    family.compare("after DROP TRIGGER, DISABLE TRIGGER and ENABLE TRIGGER of such triggers")
    family.branch("m")
    family.write("m", "UPDATE items{x} SET body = body || '-m', note = 'm' WHERE id IN (5, 7) RETURNING id, rev;")
    family.write("m", "DELETE FROM items{x} WHERE id = 2 RETURNING id;")
    family.write("m", "INSERT INTO items{x} (id, body) VALUES (300, 'big m') RETURNING id;")
    family.merge("m")
    family.compare("after merging a branch made from main at the end")
    family.finish("triggers with WHEN and UPDATE OF")


def check_exclusion(cluster: "rb.Cluster") -> None:
    family = Family(cluster, ["items"], ROOMS, ROOM_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "INSERT INTO items{x} VALUES (4, '[3,8)', 'f');")
    family.write("f", "INSERT INTO items{x} VALUES (4, '[5,10)', 'f') RETURNING id;")
    family.write("main", "INSERT INTO items{x} VALUES (5, '[6,9)', 'm') RETURNING id;")
    family.write("f", "DELETE FROM items{x} WHERE id = 2 RETURNING id;")
    family.write("f", "INSERT INTO items{x} VALUES (6, '[12,15)', 'f') RETURNING id;")
    family.write("main", "INSERT INTO items{x} VALUES (7, '[12,15)', 'm');")
    family.write("g", "UPDATE items{x} SET during = '[1,12)' WHERE id = 1;")
    family.write("g", "UPDATE items{x} SET during = '[1,10)' WHERE id = 1 RETURNING id;")
    family.write("g", "UPDATE items{x} SET during = '[25,45)', note = 'wider' WHERE id = 3 RETURNING id;")
    family.write("g", "INSERT INTO items{x} VALUES (8, '[20,25)', 'g'), (9, '[22,24)', 'g');")
    family.compare("after writes against an exclusion constraint made before enable()")
    family.branch("k", "f")
    family.write("k", "UPDATE items{x} SET note = 'same range' WHERE id = 3 RETURNING id;")
    family.write("k", "INSERT INTO items{x} VALUES (10, '[13,14)', 'k');")
    family.write("k", "INSERT INTO items{x} VALUES (10, '[10,12)', 'k') RETURNING id;")
    family.compare("after writes on a branch made from f")
    family.merge("g", "23P01")
    family.compare("after a merge of g was refused, because a range that g widened overlaps one that main added")
    family.write("main", "DELETE FROM items{x} WHERE id = 5 RETURNING id;")
    family.merge("g")
    family.compare("after merging g")
    family.merge("f", "23P01")
    family.compare("after a merge of f was refused, because a range that f added overlaps one that main now holds")
    family.finish("an exclusion constraint")


def check_policies(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE ROLE bob LOGIN;\nCREATE ROLE carol LOGIN;")
    family = Family(cluster, ["items"], POLICIES, POLICY_ROWS)
    family.branch("f")
    family.branch("g")
    for branch in ("main", "f"):
        family.write(branch, BOB + "SELECT id, body FROM items{x} ORDER BY id;")
        family.write(branch, CAROL + "SELECT id FROM items{x} ORDER BY id;")
        family.write(branch, BOB + f"UPDATE items{{x}} SET body = body || '-{branch}' RETURNING id;")
        family.write(branch, BOB + "UPDATE items{x} SET owner = 'carol' WHERE id = 1;")
        family.write(branch, BOB + "INSERT INTO items{x} (id, body) VALUES (10, 'mine') RETURNING owner;")
        family.write(branch, BOB + "INSERT INTO items{x} VALUES (11, 'carol', 'not mine');")
        family.write(branch, BOB + "INSERT INTO items{x} VALUES (3, 'bob', 'a key he cannot see');")
        family.write(branch, BOB + "INSERT INTO items{x} (id, body) VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;")
        family.write(branch, BOB + "INSERT INTO items{x} (id, body) VALUES (5, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken';")
        family.write(branch, CAROL + "UPDATE items{x} SET body = 'c' WHERE id = 2 RETURNING id;")
        family.write(branch, CAROL + "DELETE FROM items{x} WHERE id IN (1, 3) RETURNING id;")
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
    family.compare("after DISABLE and ENABLE ROW LEVEL SECURITY, CREATE POLICY and DROP POLICY after enable(), and a branch made after them")
    family.branch("m")
    family.write("m", BOB + "UPDATE items{x} SET body = body || '-m' RETURNING id;")
    family.write("m", BOB + "INSERT INTO items{x} (id, body) VALUES (30, 'm') RETURNING owner;")
    family.write("m", CAROL + "DELETE FROM items{x} RETURNING id;")
    family.merge("m")
    family.compare("after merging a branch made from main at the end")
    family.finish("row-level security policies")


def check_lost_update_unique(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + RACE_TABLE.format(t="codes") + RACE_TABLE.format(t="codes_p")
               + "SELECT rowbranch.enable('codes');\nSELECT rowbranch.create_branch('f');")
    differences: list[str] = []
    for branch, first_key in (("main", 1), ("f", 9)):
        read = (f"SELECT id, code, n FROM {{t}} WHERE id BETWEEN {first_key} AND {first_key + 7} "
                f"OR id BETWEEN {first_key + 100} AND {first_key + 107} ORDER BY id;")
        for number, (first, second) in enumerate(RACE_PAIRS):
            key = str(first_key + number)
            rest.nxt.compare_race(cluster, differences, branch, "codes", "codes_p", first.replace("{k}", key), second.replace("{k}", key), read)
    rb.expect(not differences, f"{len(differences)} differences from a plain table when a second session sets a UNIQUE column that is not the key, "
              "or changes the key in an UPDATE with FROM, on a row that a first session has written and not committed: " + "; ".join(differences))


CHECKS = {
    "lost_update_unique": check_lost_update_unique,
    "exclusion": check_exclusion,
    "policies": check_policies,
    "forged_names": check_forged_names,
    "single_rows": check_single_rows,
    "cascade_delete": check_cascade_delete,
    "cascade_more": check_cascade_more,
    "partial_unique": check_partial_unique,
    "trigger_when": check_trigger_when,
}


if __name__ == "__main__":
    sys.exit(main())
