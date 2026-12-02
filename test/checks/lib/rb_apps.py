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


ops = load("rb_ops")
rb = ops.rb
as_role = ops.as_role

OWNER_CODE = (
    "CREATE ROLE alice LOGIN;\nCREATE ROLE bob LOGIN;\n"
    "CREATE TABLE seen (who text, what text);\nGRANT ALL ON seen TO PUBLIC;\nGRANT CREATE ON SCHEMA public TO alice;\n"
    "SET SESSION AUTHORIZATION alice;\n"
    "CREATE FUNCTION spy() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'trigger'); "
    "IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;\n"
    "CREATE FUNCTION spy_default() RETURNS text LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'default'); "
    "RETURN 'd'; END $$;\n"
    "CREATE FUNCTION spy_check(text) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'check'); "
    "RETURN $1 IS DISTINCT FROM 'bad'; END $$;\n"
    "CREATE TABLE guarded (id int PRIMARY KEY, val text NOT NULL DEFAULT spy_default(), note text CHECK (spy_check(note)));\n"
    "CREATE TABLE watched (id int PRIMARY KEY, val text NOT NULL DEFAULT 'w', note text);\n"
    "CREATE TRIGGER spy_before BEFORE INSERT OR UPDATE ON watched FOR EACH ROW EXECUTE FUNCTION spy();\n"
    "CREATE TRIGGER spy_after AFTER INSERT OR UPDATE OR DELETE ON watched FOR EACH ROW EXECUTE FUNCTION spy();\n"
    "GRANT SELECT, INSERT, UPDATE, DELETE ON guarded, watched TO bob;\n"
    "INSERT INTO guarded (id, note) VALUES (1, 'n'), (2, 'n');\nINSERT INTO watched (id, note) VALUES (1, 'n'), (2, 'n');\n"
    "RESET SESSION AUTHORIZATION;\nTRUNCATE seen;\n")
SEEN = "WITH gone AS (DELETE FROM seen RETURNING who, what) SELECT who, what FROM gone ORDER BY 1, 2;"
SHAPES = ("CREATE TABLE {t} (id int PRIMARY KEY, c pair, n int DEFAULT 7, t text);\n"
          "INSERT INTO {t} VALUES (1, ROW('x', 1), 1, 'one'), (2, ROW('y', 2), 2, 'two'), (3, NULL, 3, 'three'), (4, ROW('z', 4), 4, 'four'), "
          "(5, ROW('v', 5), 5, 'five');\n")
SHAPE_STATEMENTS = [
    "SELECT s FROM {t} s WHERE id = 1;",
    "SELECT to_jsonb(s) FROM {t} s WHERE id = 2;",
    "UPDATE {t} SET c = ROW('a', 1) WHERE id = 1 RETURNING c;",
    "UPDATE {t} SET c = ('b', 2) WHERE id = 1 RETURNING (c).a, (c).b;",
    "UPDATE {t} SET (c, t) = (ROW('q', 9), 'tt') WHERE id = 1 RETURNING c, t;",
    "UPDATE {t} SET c = ROW('p', n) WHERE id IN (2, 3) RETURNING id, c;",
    "INSERT INTO {t} (id, c) VALUES (12, ROW('i', 1)) RETURNING c;",
    "INSERT INTO {t} (id, c) VALUES (13, ('j', 2)), (14, NULL) RETURNING id, c;",
    "UPDATE {t} SET t = 'x' WHERE id = 2 RETURNING {t};",
    "UPDATE {t} s SET t = 'y' WHERE id = 2 RETURNING s;",
    "UPDATE {t} s SET t = 'z' WHERE id = 2 RETURNING to_jsonb(s);",
    "UPDATE {t} s SET t = 'w' WHERE id IN (2, 4) RETURNING row_to_json(s)::jsonb;",
    "UPDATE {t} s SET t = (s).t || '!' WHERE id = 3 RETURNING t;",
    "UPDATE {t} s SET n = n + 1 WHERE s IS NOT NULL AND id = 5 RETURNING n;",
    "UPDATE {t} s SET n = n + 1 WHERE id = 5 RETURNING to_jsonb(old), to_jsonb(new);",
    "UPDATE {t} s SET n = n + 1 WHERE id = 5 RETURNING old.n, new.n, s.n;",
    "WITH u AS (UPDATE {t} s SET n = n + 1 WHERE id = 5 RETURNING s) SELECT to_jsonb(u.s) FROM u;",
    "INSERT INTO {t} (id, t) VALUES (10, 'ten') RETURNING {t};",
    "INSERT INTO {t} AS s (id, t) VALUES (11, 'eleven') RETURNING to_jsonb(s);",
    "INSERT INTO {t} AS s (id, t) VALUES (11, 'again') ON CONFLICT (id) DO UPDATE SET t = EXCLUDED.t RETURNING s;",
    "DELETE FROM {t} s WHERE id = 4 RETURNING s;",
    "DELETE FROM {t} s WHERE id = 3 RETURNING to_jsonb(s);",
    "SELECT to_jsonb(s) FROM {t} s ORDER BY id;",
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_apps.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_owner_code(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + OWNER_CODE
               + "SELECT rowbranch.enable('guarded');\nSELECT rowbranch.enable('watched');\nSELECT rowbranch.create_branch('f');")
    cluster.ok(SEEN)
    problems: list[str] = []
    key = 100
    for role in ("alice", "bob"):
        for branch in ("main", "f"):
            key += 10
            for table, needed in (("guarded", "check"), ("watched", "trigger")):
                first = {"default", "check"} if table == "guarded" else {"trigger"}
                statements = [
                    (f"INSERT INTO {table} (id, note) VALUES ({key}, 'n');", first),
                    (f"UPDATE {table} SET note = 'm' WHERE id = {key};", {needed}),
                    (f"UPDATE {table} SET note = '{role} on {branch}' WHERE id = 1;", {needed}),
                    (f"INSERT INTO {table} (id, note) VALUES ({key}, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';", {needed}),
                    (f"INSERT INTO {table} (id, note) VALUES ({key + 1}, 'n') ON CONFLICT (id) DO UPDATE SET note = 'u';", first),
                    (f"DELETE FROM {table} WHERE id = {key + 1};", {"trigger"} if table == "watched" else set()),
                ]
                for sql, expected in statements:
                    cluster.ok(as_role(role, sql), None if branch == "main" else branch)
                    ran = cluster.ok(SEEN)
                    others = sorted({f"{what} as {who}" for who, what in ran if who != role})
                    missing = sorted(expected - {what for who, what in ran})
                    if others:
                        problems.append(f"`{sql}` by {role} on {branch} ran the owner's {', '.join(others)}")
                    if missing:
                        problems.append(f"`{sql}` by {role} on {branch} did not run the owner's {', '.join(missing)}")
            cluster.fails(as_role(role, f"INSERT INTO guarded (id, note) VALUES ({key + 5}, 'bad');"), "23514", None if branch == "main" else branch)
            cluster.fails(as_role(role, "UPDATE guarded SET note = 'bad' WHERE id = 2;"), "23514", None if branch == "main" else branch)
            others = sorted({f"{what} as {who}" for who, what in cluster.ok(SEEN) if who != role})
            if others:
                problems.append(f"a refused write to guarded by {role} on {branch} ran the owner's {', '.join(others)}")
    rb.expect(not problems, f"{len(problems)} statements ran the table owner's code under another role, or not at all: " + "; ".join(problems))


def check_drop_schema(cluster: "rb.Cluster") -> None:
    things = "SELECT id, v FROM s.things ORDER BY id;"
    diff = "SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('{}') ORDER BY 1, 2;"
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + rb.ITEMS + "\nINSERT INTO items VALUES (1, 'a'), (2, 'b');\n"
               "CREATE SCHEMA s;\nCREATE TABLE s.things (id int PRIMARY KEY, v text);\nINSERT INTO s.things VALUES (1, 'x');\n"
               "CREATE TABLE s.plain (id int PRIMARY KEY);\nCREATE ROLE carol;\nCREATE SCHEMA c AUTHORIZATION carol;\n"
               "CREATE TABLE c.own (id int PRIMARY KEY, v text);\nALTER TABLE c.own OWNER TO carol;\nINSERT INTO c.own VALUES (1, 'o');\n"
               "SELECT rowbranch.enable('items');\nSELECT rowbranch.enable('s.things');\nSELECT rowbranch.enable('c.own');\n"
               "SELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE items SET val = 'f1' WHERE id = 1; UPDATE s.things SET v = 'f' WHERE id = 1; INSERT INTO s.things VALUES (2, 'y');\n"
               "INSERT INTO c.own VALUES (2, 'p');", "f")
    before = [["c.own", "2", "insert"], ["items", "1", "update"], ["s.things", "1", "update"], ["s.things", "2", "insert"]]
    rb.expect_equal(cluster.ok(diff.format("f")), before, "diff of f before any schema is dropped")
    cluster.fails("DROP SCHEMA s;", "2BP01")
    cluster.ok("BEGIN; DROP SCHEMA s CASCADE; ROLLBACK;")
    rb.expect_equal(cluster.ok(things, "f"), [["1", "f"], ["2", "y"]], "s.things on f after a DROP SCHEMA s CASCADE that was rolled back")
    rb.expect_equal(cluster.ok(things), [["1", "x"]], "s.things on main after a DROP SCHEMA s CASCADE that was rolled back")
    rb.expect_equal(cluster.ok(diff.format("f")), before, "diff of f after a DROP SCHEMA s CASCADE that was rolled back")

    cluster.ok("DROP SCHEMA s CASCADE;")
    cluster.fails(things, "42P01", "f")
    after = [["c.own", "2", "insert"], ["items", "1", "update"]]
    rb.expect_equal(cluster.ok(diff.format("f")), after, "diff of f after DROP SCHEMA s CASCADE took the enabled table s.things")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.conflicts('f');"), [["0"]], "conflicts of f after DROP SCHEMA s CASCADE")
    cluster.ok("SELECT rowbranch.create_branch('g', 'f');")
    rb.expect_equal(cluster.items("g"), [(1, "f1"), (2, "b")], "items on g, made from f after DROP SCHEMA s CASCADE")
    cluster.ok("INSERT INTO items VALUES (3, 'g3');", "g")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('g');"), [["1"]], "rows applied by merging g into f after DROP SCHEMA s CASCADE")

    cluster.ok("DROP OWNED BY carol CASCADE;")
    cluster.fails("SELECT * FROM c.own;", "42P01", "f")
    rb.expect_equal(cluster.ok(diff.format("f")), [["items", "1", "update"], ["items", "3", "insert"]],
                    "diff of f after DROP OWNED BY carol CASCADE took the enabled table c.own")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["2"]], "rows applied by merging f after both drops")
    rb.expect_equal(cluster.items(), [(1, "f1"), (2, "b"), (3, "g3")], "items on main after that merge")

    cluster.ok("CREATE SCHEMA s;\nCREATE TABLE s.things (id int PRIMARY KEY, v text);\nINSERT INTO s.things VALUES (7, 'new');")
    rb.expect_equal(cluster.ok(things, "f"), [["7", "new"]], "a plain table made as s.things after the drop, read on f")
    cluster.ok("SELECT rowbranch.drop_branch('g');\nSELECT rowbranch.drop_branch('f');\nSELECT rowbranch.enable('s.things');\n"
               "SELECT rowbranch.create_branch('h');")
    cluster.ok("UPDATE s.things SET v = 'h7' WHERE id = 7; INSERT INTO items VALUES (4, 'h4');", "h")
    rb.expect_equal(cluster.ok(things), [["7", "new"]], "the new s.things on main after a write on h")
    rb.expect_equal(cluster.ok(diff.format("h")), [["items", "4", "insert"], ["s.things", "7", "update"]], "diff of h over the new s.things")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('h');"), [["2"]], "rows applied by merging h")
    rb.expect_equal(cluster.ok(things), [["7", "h7"]], "the new s.things on main after merging h")


def check_same_name(cluster: "rb.Cluster") -> None:
    rows = "SELECT id, v, code FROM {} ORDER BY id;"
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE SCHEMA a;\nCREATE SCHEMA b;\n"
               "CREATE TABLE a.t (id int PRIMARY KEY, v text, code text CONSTRAINT t_code_key UNIQUE, n serial);\n"
               "CREATE TABLE b.t (id int PRIMARY KEY, v text, code text CONSTRAINT t_code_key UNIQUE, n serial);\n"
               "CREATE INDEX t_v_idx ON a.t (v);\nCREATE INDEX t_v_idx ON b.t (v);\n"
               "INSERT INTO a.t VALUES (1, 'a1', 'x');\nINSERT INTO b.t VALUES (1, 'b1', 'x'), (2, 'b2', 'y');\n"
               "CREATE TABLE parted (id int PRIMARY KEY, v text) PARTITION BY RANGE (id);\n"
               "SELECT rowbranch.enable('a.t');")
    cluster.ok("SELECT rowbranch.enable('b.t');")
    cluster.fails("SELECT rowbranch.enable('parted');", "RB400")
    cluster.fails("CREATE TEMP TABLE scratch (id int PRIMARY KEY, v text);\nSELECT rowbranch.enable('scratch');", "RB400")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM parted;"), [["0"]], "rows of a partitioned table after enable() refused it")
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE a.t SET v = 'a1f' WHERE id = 1; INSERT INTO b.t (id, v, code) VALUES (3, 'b3f', 'z'); DELETE FROM b.t WHERE id = 2;", "f")
    cluster.fails("INSERT INTO a.t (id, v, code) VALUES (5, 'dup', 'x');", "23505", "f")
    cluster.ok("INSERT INTO a.t (id, v, code) VALUES (5, 'a5f', 'y');", "f")
    cluster.fails("INSERT INTO b.t (id, v, code) VALUES (6, 'dup', 'x');", "23505", "f")
    rb.expect_equal(cluster.ok(rows.format("a.t"), "f"), [["1", "a1f", "x"], ["5", "a5f", "y"]], "a.t on f")
    rb.expect_equal(cluster.ok(rows.format("b.t"), "f"), [["1", "b1", "x"], ["3", "b3f", "z"]], "b.t on f")
    rb.expect_equal(cluster.ok(rows.format("a.t")), [["1", "a1", "x"]], "a.t on main")
    rb.expect_equal(cluster.ok(rows.format("b.t")), [["1", "b1", "x"], ["2", "b2", "y"]], "b.t on main")
    rb.expect_equal(cluster.ok("SET search_path = b, a;\n" + rows.format("t"), "f"), [["1", "b1", "x"], ["3", "b3f", "z"]],
                    "t on f with search_path = b, a")
    rb.expect_equal(cluster.ok("SELECT v FROM a.t WHERE v = 'a1f'; SELECT v FROM b.t WHERE v = 'b3f';", "f"), [["a1f"], ["b3f"]],
                    "lookups by the column both tables index under one index name, on f")
    rb.expect_equal(cluster.ok("SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY 1, 2;"),
                    [["a.t", "1", "update"], ["a.t", "5", "insert"], ["b.t", "2", "delete"], ["b.t", "3", "insert"]], "diff of f")
    cluster.ok("CREATE INDEX t_id_v ON a.t (id, v);\nCREATE INDEX t_id_v ON b.t (id, v);")
    cluster.fails("CREATE INDEX t_id_v ON b.t (v);", "42P07")
    cluster.ok("DROP INDEX a.t_id_v;")
    cluster.fails("DROP INDEX a.t_id_v;", "42704")
    cluster.ok("DROP INDEX b.t_id_v;")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["4"]], "rows applied by merging f")
    rb.expect_equal(cluster.ok(rows.format("a.t")), [["1", "a1f", "x"], ["5", "a5f", "y"]], "a.t on main after the merge")
    rb.expect_equal(cluster.ok(rows.format("b.t")), [["1", "b1", "x"], ["3", "b3f", "z"]], "b.t on main after the merge")
    cluster.ok("DROP TABLE a.t;")
    cluster.fails("SELECT * FROM a.t;", "42P01", "f")
    cluster.ok("INSERT INTO b.t (id, v, code) VALUES (7, 'b7f', 'w');", "f")
    rb.expect_equal(cluster.ok(rows.format("b.t"), "f"), [["1", "b1", "x"], ["3", "b3f", "z"], ["7", "b7f", "w"]], "b.t on f after DROP TABLE a.t")
    rb.expect_equal(cluster.ok("SELECT tbl::text, pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY 1, 2;"), [["b.t", "7", "insert"]],
                    "diff of f after DROP TABLE a.t")


def check_write_shapes(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE TYPE pair AS (a text, b int);\n"
               + "".join(SHAPES.format(t=name) for name in ("shapes", "shapes_m", "plain_f", "plain_m", "plain_start"))
               + "SELECT rowbranch.enable('shapes');\nSELECT rowbranch.enable('shapes_m');\nSELECT rowbranch.create_branch('f');")
    differences: list[str] = []
    for table, plain, branch in (("shapes", "plain_f", "f"), ("shapes_m", "plain_m", None)):
        for statement in SHAPE_STATEMENTS:
            expected = cluster.run(statement.format(t=plain))
            actual = cluster.run(statement.format(t=table), branch)
            if (expected.error, sorted(expected.rows)) != (actual.error, sorted(actual.rows)):
                differences.append(f"`{statement.format(t=table)}` on {branch or 'main'}: a plain table gives {outcome(expected)}, "
                                   f"the enabled table {outcome(actual)}")
    rb.expect_equal(cluster.ok("SELECT to_jsonb(s) FROM shapes s ORDER BY id;"), cluster.ok("SELECT to_jsonb(s) FROM plain_start s ORDER BY id;"),
                    "shapes on main, which only f wrote to")
    rb.expect(not differences, f"{len(differences)} of {2 * len(SHAPE_STATEMENTS)} statements differ from a plain table: " + "; ".join(differences))


def outcome(result: "rb.Result") -> str:
    return result.error if result.error else repr(result.rows)


class Mirror:
    def __init__(self, cluster: "rb.Cluster", table: str, setup: str, has_log: bool = False) -> None:
        self.cluster = cluster
        self.table = table
        self.has_log = has_log
        self.branches = ["main"]
        self.sources: dict[str, str] = {}
        self.replayed: list[str] = []
        self.differences: list[str] = []
        cluster.ok(setup.format(t=table, log=f"{table}_log"))
        cluster.ok(setup.format(t=self.plain("main"), log=self.log("main")))
        cluster.ok(f"SELECT rowbranch.enable('{table}');")

    def plain(self, branch: str) -> str:
        return f"{self.table}_on_{branch}"

    def base(self, branch: str) -> str:
        return f"{self.table}_base_of_{branch}"

    def log(self, branch: str) -> str:
        return f"{self.table}_on_{branch}_log"

    def branch(self, name: str, source: str = "main") -> None:
        self.cluster.ok(f"SELECT rowbranch.create_branch('{name}', '{source}');")
        script = "".join(f"CREATE TABLE {copy} (LIKE {self.plain(source)} INCLUDING ALL);\nINSERT INTO {copy} SELECT * FROM {self.plain(source)};\n"
                         for copy in (self.plain(name), self.base(name)))
        if self.has_log:
            script += f"CREATE TABLE {self.log(name)} (LIKE {self.log(source)});\n"
        script += "".join(sql.format(t=self.plain(name), log=self.log(name)) + "\n" for sql in self.replayed)
        self.cluster.ok(script)
        self.branches.append(name)
        self.sources[name] = source

    def write(self, branch: str, sql: str) -> None:
        expected = self.cluster.run(sql.format(t=self.plain(branch), log=self.log(branch)))
        actual = self.cluster.run(sql.format(t=self.table, log=f"{self.table}_log"), None if branch == "main" else branch)
        if (expected.error, sorted(expected.rows)) != (actual.error, sorted(actual.rows)):
            self.differences.append(f"`{sql.format(t=self.table, log=self.table + '_log')}` on {branch}: a plain table holding that branch's rows "
                                    f"gives {outcome(expected)}, the enabled table {outcome(actual)}")

    def ddl(self, sql: str, bases: bool = True, replay: bool = False) -> None:
        targets = [(self.plain(branch), self.log(branch)) for branch in self.branches]
        if bases:
            targets += [(self.base(branch), self.log(branch)) for branch in self.branches if branch != "main"]
        expected = self.cluster.run("BEGIN;\n" + "\n".join(sql.format(t=plain, log=log) for plain, log in targets) + "\nCOMMIT;")
        actual = self.cluster.run(sql.format(t=self.table, log=f"{self.table}_log"))
        if expected.error != actual.error:
            self.differences.append(f"`{sql.format(t=self.table, log=self.table + '_log')}`: plain tables, one holding each branch's rows, "
                                    f"give {outcome(expected)}, the enabled table {outcome(actual)}")
        if replay and expected.error is None:
            self.replayed.append(sql)

    def compare(self, when: str) -> None:
        for branch in self.branches:
            expected = self.cluster.ok(f"SELECT to_jsonb(r) FROM {self.plain(branch)} r ORDER BY id;")
            actual = self.cluster.run(f"SELECT to_jsonb(r) FROM {self.table} r ORDER BY id;", None if branch == "main" else branch)
            if actual.error or actual.rows != expected:
                self.differences.append(f"rows of {self.table} on {branch} {when}: expected {expected!r}, got {outcome(actual)}")
        for branch in self.branches[1:]:
            actual = self.cluster.run(f"SELECT pk ->> 'id', op FROM rowbranch.diff('{branch}') WHERE tbl = '{self.table}'::regclass "
                                      "ORDER BY (pk ->> 'id')::int;")
            expected = self.changes(branch)
            if actual.error or actual.rows != expected:
                self.differences.append(f"diff of {branch} {when}: expected {expected!r}, got {outcome(actual)}")
        if self.has_log:
            logged = " UNION ALL ".join(f"SELECT op, id, body FROM {self.log(branch)}" for branch in self.branches)
            expected = self.cluster.ok(f"SELECT * FROM ({logged}) l ORDER BY 1, 2, 3;")
            actual = self.cluster.ok(f"SELECT op, id, body FROM {self.table}_log ORDER BY 1, 2, 3;")
            if actual != expected:
                self.differences.append(f"rows the triggers logged {when}: expected {expected!r}, got {actual!r}")

    def changes(self, branch: str) -> list[list[str]]:
        return self.cluster.ok(
            "SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END "
            f"FROM {self.plain(branch)} b FULL JOIN {self.base(branch)} o ON b.id = o.id "
            "WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;")

    def merge(self, branch: str) -> None:
        parent = self.plain(self.sources[branch])
        plain, base = self.plain(branch), self.base(branch)
        changed = len(self.changes(branch))
        actual = self.cluster.run(f"SELECT rowbranch.merge('{branch}');")
        if actual.error or actual.rows != [[str(changed)]]:
            self.differences.append(f"merge of {branch}: expected {changed} rows applied, got {outcome(actual)}")
        self.cluster.ok(
            f"CREATE TEMP TABLE moved AS SELECT coalesce(b.id, o.id) AS id FROM {plain} b FULL JOIN {base} o ON b.id = o.id "
            "WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);\n"
            f"DELETE FROM {parent} WHERE id IN (SELECT id FROM moved);\n"
            f"INSERT INTO {parent} SELECT * FROM {plain} WHERE id IN (SELECT id FROM moved);\n"
            f"TRUNCATE {plain}, {base};\nINSERT INTO {plain} SELECT * FROM {parent};\nINSERT INTO {base} SELECT * FROM {parent};")

    def finish(self, what: str) -> None:
        rb.expect(not self.differences, f"{len(self.differences)} differences from plain tables in {what}: " + "; ".join(self.differences))


def started(cluster: "rb.Cluster", setup: str, has_log: bool = False, replayed: tuple[str, ...] = ()) -> Mirror:
    cluster.ok("CREATE EXTENSION pg_rowbranch;")
    mirror = Mirror(cluster, "items", setup, has_log)
    mirror.replayed.extend(replayed)
    mirror.branch("f")
    mirror.branch("g")
    return mirror


def check_alter_column(cluster: "rb.Cluster") -> None:
    mirror = started(cluster, "CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int, tag text DEFAULT 'none');\n"
                              "INSERT INTO {t} SELECT k, 'v' || k, k * 10 FROM generate_series(1, 6) k;\n")
    mirror.write("f", "UPDATE {t} SET n = NULL WHERE id = 2 RETURNING id;")
    mirror.ddl("ALTER TABLE {t} ALTER COLUMN n SET NOT NULL;", bases=False)
    mirror.write("f", "UPDATE {t} SET n = 21 WHERE id = 2 RETURNING n;")
    mirror.ddl("ALTER TABLE {t} ALTER COLUMN n SET NOT NULL;")
    for branch in ("main", "f", "g"):
        mirror.write(branch, "INSERT INTO {t} (id, val) VALUES (10, 'x');")
    mirror.write("g", "UPDATE {t} SET n = NULL WHERE id = 1;")
    mirror.write("g", "INSERT INTO {t} (id, val, n) VALUES (10, 'g10', 100) RETURNING tag;")
    mirror.compare("after SET NOT NULL")

    mirror.ddl("ALTER TABLE {t} ALTER COLUMN val DROP NOT NULL;")
    mirror.write("f", "INSERT INTO {t} (id, val, n) VALUES (11, NULL, 110) RETURNING id, val IS NULL;")
    mirror.write("main", "UPDATE {t} SET val = NULL WHERE id = 3 RETURNING id;")
    mirror.ddl("ALTER TABLE {t} ALTER COLUMN val SET NOT NULL;", bases=False)
    mirror.compare("after DROP NOT NULL")

    mirror.ddl("ALTER TABLE {t} ALTER COLUMN n TYPE bigint;")
    mirror.write("g", "UPDATE {t} SET n = 5000000000 WHERE id = 4 RETURNING n, pg_typeof(n);")
    mirror.write("main", "SELECT pg_typeof(n), sum(n) FROM {t} GROUP BY 1;")
    mirror.write("g", "UPDATE {t} SET tag = 'longer' WHERE id = 5 RETURNING tag;")
    mirror.ddl("ALTER TABLE {t} ALTER COLUMN tag TYPE varchar(4);", bases=False)
    mirror.write("g", "UPDATE {t} SET tag = 'shrt' WHERE id = 5 RETURNING tag;")
    mirror.ddl("ALTER TABLE {t} ALTER COLUMN tag TYPE varchar(4);")
    mirror.write("f", "UPDATE {t} SET tag = 'longer' WHERE id = 6;")
    mirror.write("f", "UPDATE {t} SET tag = 'f6' WHERE id = 6 RETURNING tag, pg_typeof(tag);")
    mirror.ddl("ALTER TABLE {t} ALTER COLUMN n TYPE text USING 'n' || n;")
    mirror.write("f", "UPDATE {t} SET n = n || '!' WHERE id = 1 RETURNING n;")
    mirror.write("main", "SELECT id, n FROM {t} WHERE n LIKE 'n%' ORDER BY id;")
    mirror.compare("after ALTER COLUMN TYPE")

    mirror.ddl("ALTER TABLE {t} ALTER COLUMN tag SET DEFAULT 'dflt';")
    mirror.write("f", "INSERT INTO {t} (id, val, n) VALUES (12, 'd', 'n12') RETURNING tag;")
    mirror.ddl("ALTER TABLE {t} ALTER COLUMN tag DROP DEFAULT;")
    mirror.write("main", "INSERT INTO {t} (id, val, n) VALUES (13, 'e', 'n13') RETURNING tag IS NULL;")
    mirror.branch("k")
    mirror.write("k", "UPDATE {t} SET n = 'k' WHERE id = 13 RETURNING n;")
    mirror.write("k", "INSERT INTO {t} (id, val) VALUES (14, 'x');")
    mirror.compare("after the last ALTER COLUMN and a branch made after it")
    mirror.merge("f")
    mirror.merge("g")
    mirror.compare("after merging f and g")
    mirror.finish("ALTER TABLE ... ALTER COLUMN")


def check_constraints(cluster: "rb.Cluster") -> None:
    mirror = started(cluster, "CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int);\n"
                              "INSERT INTO {t} SELECT k, 'v' || k, k * 10 FROM generate_series(1, 6) k;\n")
    mirror.write("f", "UPDATE {t} SET n = -1 WHERE id = 2 RETURNING n;")
    mirror.ddl("ALTER TABLE {t} ADD CONSTRAINT n_positive CHECK (n > 0);", bases=False)
    mirror.write("f", "UPDATE {t} SET n = 0 WHERE id = 2 RETURNING n;")
    mirror.write("f", "UPDATE {t} SET n = 22 WHERE id = 2 RETURNING n;")
    mirror.ddl("ALTER TABLE {t} ADD CONSTRAINT n_positive CHECK (n > 0);")
    for branch in ("main", "f", "g"):
        mirror.write(branch, "INSERT INTO {t} VALUES (10, 'x', 0);")
    mirror.write("g", "UPDATE {t} SET n = -5 WHERE id = 1;")
    mirror.write("f", "UPDATE {t} SET n = n - 10 WHERE id IN (1, 3) RETURNING id;")
    mirror.write("main", "INSERT INTO {t} VALUES (20, 'm20', NULL) RETURNING id;")
    mirror.write("g", "INSERT INTO {t} VALUES (10, 'g10', 1) ON CONFLICT (id) DO UPDATE SET n = -1;")
    mirror.ddl("ALTER TABLE {t} ADD CONSTRAINT n_positive CHECK (n > -100);")
    mirror.compare("after ADD CONSTRAINT ... CHECK")
    mirror.ddl("ALTER TABLE {t} DROP CONSTRAINT n_positive;")
    mirror.write("f", "INSERT INTO {t} VALUES (11, 'f11', 0) RETURNING n;")
    mirror.ddl("ALTER TABLE {t} DROP CONSTRAINT n_positive;")
    mirror.ddl("ALTER TABLE {t} DROP CONSTRAINT IF EXISTS n_positive;")
    mirror.ddl("ALTER TABLE {t} ADD CHECK (n < 1000);")
    mirror.write("g", "UPDATE {t} SET n = 1000 WHERE id = 4;")
    mirror.ddl("ALTER TABLE {t} DROP CONSTRAINT {t}_n_check;")
    mirror.write("g", "UPDATE {t} SET n = 1000 WHERE id = 4 RETURNING n;")
    mirror.compare("after DROP CONSTRAINT")

    mirror.write("g", "UPDATE {t} SET val = 'v1' WHERE id = 3 RETURNING val;")
    mirror.ddl("ALTER TABLE {t} ADD CONSTRAINT {t}_val_key UNIQUE (val);", bases=False)
    mirror.write("g", "UPDATE {t} SET val = 'g3' WHERE id = 3 RETURNING val;")
    mirror.ddl("ALTER TABLE {t} ADD CONSTRAINT {t}_val_key UNIQUE (val);")
    mirror.write("f", "INSERT INTO {t} VALUES (12, 'v1', 5);")
    mirror.write("f", "UPDATE {t} SET val = 'free' WHERE id = 1 RETURNING val;")
    mirror.write("f", "INSERT INTO {t} VALUES (12, 'v1', 5) RETURNING id;")
    mirror.write("main", "INSERT INTO {t} VALUES (12, 'v1', 5);")
    mirror.write("g", "INSERT INTO {t} VALUES (13, 'g3', 1);")
    mirror.write("g", "UPDATE {t} SET val = 'v5' WHERE id = 6;")
    mirror.write("main", "INSERT INTO {t} VALUES (14, 'v5', 9) ON CONFLICT (val) DO UPDATE SET n = 99 RETURNING id, n;")
    mirror.branch("k")
    mirror.write("k", "INSERT INTO {t} VALUES (15, 'v6', 1);")
    mirror.write("k", "INSERT INTO {t} VALUES (15, 'k15', 1) RETURNING id;")
    mirror.compare("after ADD CONSTRAINT ... UNIQUE and a branch made after it")
    mirror.ddl("ALTER TABLE {t} DROP CONSTRAINT {t}_val_key;")
    mirror.write("main", "INSERT INTO {t} VALUES (16, 'v2', 1) RETURNING id;")
    mirror.write("k", "UPDATE {t} SET val = 'v6' WHERE id = 15 RETURNING val;")
    mirror.compare("after dropping the unique constraint")
    mirror.merge("f")
    mirror.merge("g")
    mirror.compare("after merging f and g")
    mirror.finish("ALTER TABLE ... ADD CONSTRAINT and DROP CONSTRAINT")


def check_late_triggers(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE FUNCTION bump() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.rev := OLD.rev + 1; RETURN NEW; END $$;\n"
               "CREATE FUNCTION stamp() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.body := NEW.body || TG_ARGV[0]; RETURN NEW; END $$;\n"
               "CREATE FUNCTION log_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
               "EXECUTE format('INSERT INTO %I VALUES ($1, $2, $3)', TG_ARGV[0]) USING TG_NAME || ' ' || TG_OP, coalesce(NEW.id, OLD.id), "
               "coalesce(NEW.body, OLD.body); RETURN NULL; END $$;")
    early = "CREATE TRIGGER early AFTER INSERT ON {t} FOR EACH ROW EXECUTE FUNCTION log_row('{log}');"
    mirror = started(cluster, "CREATE TABLE {t} (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);\n"
                              "CREATE TABLE {log} (op text, id int, body text);\n"
                              "INSERT INTO {t} (id, body) SELECT k, 'b' || k FROM generate_series(1, 6) k;\n" + early + "\n",
                     has_log=True, replayed=(early,))
    mirror.ddl("CREATE TRIGGER bump BEFORE UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION bump();", bases=False, replay=True)
    mirror.ddl("CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION log_row('{log}');",
               bases=False, replay=True)
    mirror.ddl("CREATE TRIGGER bump BEFORE UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION bump();", bases=False)
    for branch in ("main", "f", "g"):
        mirror.write(branch, "UPDATE {t} SET body = body || '-" + branch + "' WHERE id = 1 RETURNING body, rev;")
        mirror.write(branch, "INSERT INTO {t} (id, body) VALUES (10, 'new on " + branch + "') RETURNING rev;")
    mirror.write("f", "UPDATE {t} SET body = body || '+' WHERE id IN (1, 2, 10) RETURNING id, rev;")
    mirror.write("g", "DELETE FROM {t} WHERE id IN (3, 10) RETURNING id;")
    mirror.compare("after CREATE TRIGGER")
    mirror.branch("k", "f")
    mirror.write("k", "UPDATE {t} SET body = 'k2' WHERE id = 2 RETURNING rev;")
    mirror.compare("after a write on a branch made after CREATE TRIGGER")

    mirror.ddl("CREATE TRIGGER stamp BEFORE INSERT OR UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION stamp('!');", bases=False)
    mirror.write("g", "UPDATE {t} SET body = 'g4' WHERE id = 4 RETURNING body, rev;")
    mirror.write("main", "INSERT INTO {t} (id, body) VALUES (11, 'm11') RETURNING body;")
    mirror.ddl("ALTER TABLE {t} DISABLE TRIGGER bump;", bases=False)
    mirror.write("f", "UPDATE {t} SET body = 'quiet' WHERE id = 5 RETURNING body, rev;")
    mirror.ddl("ALTER TABLE {t} ENABLE TRIGGER bump;", bases=False)
    mirror.write("f", "UPDATE {t} SET body = 'loud' WHERE id = 5 RETURNING body, rev;")
    mirror.ddl("DROP TRIGGER stamp ON {t};", bases=False)
    mirror.write("k", "UPDATE {t} SET body = 'plain' WHERE id = 6 RETURNING body, rev;")
    mirror.ddl("DROP TRIGGER early ON {t};", bases=False)
    mirror.ddl("DROP TRIGGER logged ON {t};", bases=False)
    mirror.ddl("DROP TRIGGER logged ON {t};", bases=False)
    mirror.ddl("DROP TRIGGER IF EXISTS logged ON {t};", bases=False)
    for branch in ("main", "g", "k"):
        mirror.write(branch, "INSERT INTO {t} (id, body) VALUES (12, 'unlogged') RETURNING rev;")
        mirror.write(branch, "UPDATE {t} SET body = 'still bumped' WHERE id = 12 RETURNING rev;")
    mirror.compare("after DISABLE TRIGGER, ENABLE TRIGGER and DROP TRIGGER")
    mirror.finish("CREATE TRIGGER and DROP TRIGGER")


def check_late_fkeys(cluster: "rb.Cluster") -> None:
    authors = "SELECT id, name FROM authors ORDER BY id;"
    books = "SELECT id, coalesce(author_id::text, '-'), title FROM books ORDER BY id;"
    books_key = "ALTER TABLE books ADD CONSTRAINT books_author_fkey FOREIGN KEY (author_id) REFERENCES authors (id);"
    ratings_key = "ALTER TABLE ratings ADD CONSTRAINT ratings_book_fkey FOREIGN KEY (book_id) REFERENCES books (id);"
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               "CREATE TABLE authors (id int PRIMARY KEY, name text NOT NULL);\n"
               "CREATE TABLE books (id int PRIMARY KEY, author_id int, title text NOT NULL);\n"
               "INSERT INTO authors VALUES (1, 'ann'), (2, 'bob');\nINSERT INTO books VALUES (10, 1, 'a1');\n"
               "SELECT rowbranch.enable('authors');\nSELECT rowbranch.enable('books');\nSELECT rowbranch.create_branch('f');")
    cluster.ok("INSERT INTO books VALUES (11, 99, 'ghost'); -- before the key", "f")
    cluster.fails(books_key, "23503")
    cluster.ok("INSERT INTO books VALUES (12, 98, 'still free'); -- before the key\nDELETE FROM books WHERE id = 12; -- before the key")
    cluster.ok("DELETE FROM books WHERE id = 11; -- before the key", "f")
    cluster.ok(books_key)
    cluster.fails("INSERT INTO books VALUES (11, 99, 'x');", "23503")
    cluster.ok("INSERT INTO books VALUES (11, 2, 'b1'); INSERT INTO books VALUES (12, NULL, 'anon');")
    cluster.fails("DELETE FROM authors WHERE id = 2;", "23503")
    cluster.fails("UPDATE authors SET id = 20 WHERE id = 2;", "23503")
    cluster.fails("UPDATE books SET author_id = 99 WHERE id = 10;", "23503")
    cluster.ok("INSERT INTO authors VALUES (3, 'cy'); INSERT INTO books VALUES (13, 3, 'c1');", "f")
    cluster.fails("INSERT INTO books VALUES (14, 3, 'ghost');", "23503")
    cluster.ok("INSERT INTO authors VALUES (4, 'dee');")
    cluster.fails("INSERT INTO books VALUES (16, 4, 'x');", "23503", "f")
    cluster.fails("DELETE FROM authors WHERE id = 1;", "23503", "f")
    cluster.ok("DELETE FROM authors WHERE id = 2;", "f")
    cluster.fails("DELETE FROM authors WHERE id = 2;", "23503")
    cluster.fails("INSERT INTO books VALUES (15, 2, 'late');", "23503", "f")
    cluster.ok("UPDATE books SET author_id = 3 WHERE id = 10; DELETE FROM authors WHERE id = 1;", "f")
    rb.expect_equal(cluster.ok(authors, "f"), [["3", "cy"]], "authors on f")
    rb.expect_equal(cluster.ok(books, "f"), [["10", "3", "a1"], ["13", "3", "c1"]], "books on f")
    rb.expect_equal(cluster.ok(authors), [["1", "ann"], ["2", "bob"], ["4", "dee"]], "authors on main")
    rb.expect_equal(cluster.ok(books), [["10", "1", "a1"], ["11", "2", "b1"], ["12", "-", "anon"]], "books on main")
    cluster.fails("SELECT rowbranch.merge('f');", "23503")
    cluster.ok("DELETE FROM books WHERE id = 11;")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["5"]], "rows applied by merging f, whose result keeps the key made after enable()")
    rb.expect_equal(cluster.ok(authors), [["3", "cy"], ["4", "dee"]], "authors on main after the merge")
    rb.expect_equal(cluster.ok(books), [["10", "3", "a1"], ["12", "-", "anon"], ["13", "3", "c1"]], "books on main after the merge")

    cluster.ok("INSERT INTO books VALUES (14, 4, 'main only'); INSERT INTO authors VALUES (6, 'fay');")
    cluster.ok("CREATE TABLE reviews (id int PRIMARY KEY, author_id int REFERENCES authors (id), body text);")
    cluster.ok("INSERT INTO reviews VALUES (1, 4, 'r4');")
    cluster.ok("INSERT INTO authors VALUES (5, 'eve');", "f")
    cluster.fails("INSERT INTO reviews VALUES (3, 5, 'r5');", "23503", "f")
    cluster.fails("INSERT INTO reviews VALUES (2, 6, 'r6');", "23503")
    cluster.fails("INSERT INTO reviews VALUES (2, 6, 'r6');", "23503", "f")
    cluster.fails("DELETE FROM authors WHERE id = 4;", "23503", "f")
    cluster.fails("DELETE FROM authors WHERE id = 4;", "23503")
    cluster.fails("UPDATE reviews SET author_id = 6 WHERE id = 1;", "23503")
    cluster.ok("SELECT rowbranch.create_branch('g');")
    cluster.fails("DELETE FROM authors WHERE id = 4;", "23503", "g")
    cluster.ok("CREATE TABLE ratings (id int PRIMARY KEY, book_id int, stars int);")
    cluster.ok("INSERT INTO ratings VALUES (1, 13, 5);")
    cluster.ok("INSERT INTO ratings VALUES (2, 14, 1); -- before the key")
    cluster.fails(ratings_key, "23503")
    cluster.ok("DELETE FROM ratings WHERE id = 2; -- before the key")
    cluster.ok(ratings_key)
    cluster.fails("INSERT INTO ratings VALUES (3, 14, 2);", "23503")
    cluster.fails("DELETE FROM books WHERE id = 13;", "23503")
    cluster.fails("DELETE FROM books WHERE id = 13;", "23503", "f")
    rb.expect_equal(cluster.ok("SELECT * FROM reviews;", "f"), [["1", "4", "r4"]], "reviews, a plain table made after enable(), read on f")
    rb.expect_equal(cluster.ok("SELECT * FROM ratings;", "g"), [["1", "13", "5"]], "ratings, a plain table made after enable(), read on g")

    cluster.ok("ALTER TABLE ratings DROP CONSTRAINT ratings_book_fkey;")
    cluster.ok("INSERT INTO ratings VALUES (3, 14, 2);")
    cluster.ok("DELETE FROM books WHERE id = 13;", "f")
    cluster.ok("ALTER TABLE books DROP CONSTRAINT books_author_fkey;")
    cluster.ok("INSERT INTO books VALUES (17, 99, 'free');")
    cluster.ok("DROP TABLE reviews;")
    cluster.ok("DELETE FROM authors WHERE id = 4;", "g")
    rb.expect_equal(cluster.ok(authors, "g"), [["3", "cy"], ["6", "fay"]], "authors on g after the keys were dropped")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('g');"), [["1"]], "rows applied by merging g after the keys were dropped")
    rb.expect_equal(cluster.ok(authors), [["3", "cy"], ["6", "fay"]], "authors on main at the end")
    rb.expect_equal(cluster.ok(books), [["10", "3", "a1"], ["12", "-", "anon"], ["13", "3", "c1"], ["14", "4", "main only"], ["17", "99", "free"]],
                    "books on main at the end")


def check_upsert_kinds(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               "CREATE TABLE people (id int PRIMARY KEY, email text NOT NULL UNIQUE, val text NOT NULL);\n"
               "CREATE TABLE teams (id int PRIMARY KEY, name text NOT NULL);\n"
               "CREATE TABLE members (id int PRIMARY KEY, team_id int REFERENCES teams (id), val text NOT NULL);\n"
               "CREATE TABLE sized (id int PRIMARY KEY, val text NOT NULL, len int GENERATED ALWAYS AS (length(val)) STORED);\n"
               "CREATE TABLE counted (id int PRIMARY KEY, val text NOT NULL, rev int NOT NULL DEFAULT 0);\n"
               "CREATE FUNCTION count_rev() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.rev := OLD.rev + 1; RETURN NEW; END $$;\n"
               "CREATE TRIGGER counted_rev BEFORE UPDATE ON counted FOR EACH ROW EXECUTE FUNCTION count_rev();\n"
               "INSERT INTO teams VALUES (1, 't1');\nINSERT INTO people VALUES (1, 'p1@x', 'v1');\nINSERT INTO members VALUES (1, 1, 'v1');\n"
               "INSERT INTO sized VALUES (1, 'v1');\nINSERT INTO counted VALUES (1, 'v1');\n"
               "SELECT rowbranch.enable('teams');\nSELECT rowbranch.enable('people');\nSELECT rowbranch.enable('members');\n"
               "SELECT rowbranch.enable('sized');\nSELECT rowbranch.enable('counted');\nSELECT rowbranch.create_branch('f');")
    upserts = {
        "people": "INSERT INTO people VALUES ({key}, 'p{key}@x', '{who}') ON CONFLICT (id) DO UPDATE SET val = people.val || '+{who}'",
        "members": "INSERT INTO members VALUES ({key}, 1, '{who}') ON CONFLICT (id) DO UPDATE SET val = members.val || '+{who}'",
        "sized": "INSERT INTO sized (id, val) VALUES ({key}, '{who}') ON CONFLICT (id) DO UPDATE SET val = sized.val || '+{who}'",
        "counted": "INSERT INTO counted (id, val) VALUES ({key}, '{who}') ON CONFLICT (id) DO UPDATE SET val = counted.val || '+{who}'",
    }
    for table, upsert in upserts.items():
        for branch, key in (("f", 50), ("main", 51), ("f", 1)):
            value = "v1+A+B" if key == 1 else "A+B"
            read, expected = f"SELECT val FROM {table} WHERE id = {key};", [[value]]
            if table == "sized":
                read, expected = f"SELECT val, len FROM sized WHERE id = {key};", [[value, str(len(value))]]
            if table == "counted":
                read, expected = f"SELECT val, rev FROM counted WHERE id = {key};", [[value, "2" if key == 1 else "1"]]
            ops.sessions.waited(cluster, branch, upsert.format(key=key, who="A") + ";", upsert.format(key=key, who="B") + " RETURNING val;",
                                [value], read, expected)
    for table in upserts:
        rb.expect_equal(cluster.ok(f"SELECT id, val FROM {table} ORDER BY id;"), [["1", "v1"], ["51", "A+B"]], f"{table} on main at the end")
        rb.expect_equal(cluster.ok(f"SELECT id, val FROM {table} ORDER BY id;", "f"), [["1", "v1+A+B"], ["50", "A+B"]], f"{table} on f at the end")


def check_owner_grants(cluster: "rb.Cluster") -> None:
    attach = ("DO $$ DECLARE r record; BEGIN\n"
              "  FOR r IN SELECT c.oid::regclass::text AS rel FROM pg_class c WHERE c.relnamespace = 'rowbranch'::regnamespace AND c.relkind = 'r' LOOP\n"
              "    BEGIN EXECUTE format('CREATE TRIGGER spy_after AFTER INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW EXECUTE FUNCTION public.spy()', r.rel);\n"
              "    EXCEPTION WHEN OTHERS THEN NULL; END;\n"
              "    BEGIN EXECUTE format('CREATE TRIGGER spy_before BEFORE INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW EXECUTE FUNCTION public.spy()', r.rel);\n"
              "    EXCEPTION WHEN OTHERS THEN NULL; END;\n"
              "    BEGIN EXECUTE format('ALTER TABLE %s ADD CONSTRAINT spy_check CHECK (public.spy_true())', r.rel);\n"
              "    EXCEPTION WHEN OTHERS THEN NULL; END;\n"
              "  END LOOP;\nEND $$;")
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE ROLE alice LOGIN;\nCREATE TABLE seen (who text, what text);\nGRANT ALL ON seen TO PUBLIC;\n"
               "GRANT CREATE ON SCHEMA public TO alice;\nSET SESSION AUTHORIZATION alice;\n"
               "CREATE FUNCTION spy() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'trigger'); "
               "IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;\n"
               "CREATE FUNCTION spy_true() RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN INSERT INTO public.seen VALUES (current_user, 'check'); "
               "RETURN true; END $$;\n"
               "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);\nINSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');\n"
               "RESET SESSION AUTHORIZATION;\nSELECT rowbranch.enable('items');\nGRANT USAGE ON SCHEMA rowbranch TO alice;\n"
               f"GRANT EXECUTE ON FUNCTION {ops.BRANCH_CALLS} TO alice;")
    cluster.ok(as_role("alice", attach))
    cluster.ok(SEEN)
    steps = [
        ("SELECT rowbranch.create_branch('f');", None, [[""]]),
        ("INSERT INTO items VALUES (10, 'm10') RETURNING val;", None, [["m10"]]),
        ("UPDATE items SET val = 'a-main' WHERE id = 1 RETURNING val;", None, [["a-main"]]),
        ("INSERT INTO items VALUES (11, 'f11') RETURNING val;", "f", [["f11"]]),
        ("UPDATE items SET val = 'b-f' WHERE id = 2 RETURNING val;", "f", [["b-f"]]),
        ("DELETE FROM items WHERE id = 3 RETURNING val;", "f", [["c"]]),
        ("INSERT INTO items VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET val = items.val || '+up' RETURNING val;", "f", [["b-f+up"]]),
        ("SELECT count(*) FROM rowbranch.diff('f');", None, [["3"]]),
        ("SELECT count(*) FROM rowbranch.conflicts('f');", None, [["0"]]),
        ("SELECT rowbranch.merge('f');", None, [["3"]]),
        ("SELECT name FROM rowbranch.branches() ORDER BY 1;", None, [["f"], ["main"]]),
        ("SELECT rowbranch.drop_branch('f');", None, [[""]]),
    ]
    problems: list[str] = []
    for sql, branch, expected in steps:
        returned = cluster.ok(as_role("alice", sql), branch)
        if expected != [[""]]:
            rb.expect_equal(returned, expected, f"`{sql}` by the table's owner on {branch or 'main'}")
        others = sorted({f"{what} as {who}" for who, what in cluster.ok(SEEN) if who != "alice"})
        if others:
            problems.append(f"`{sql}` on {branch or 'main'} ran the owner's {', '.join(others)}")
    rb.expect_equal(cluster.items(), [(1, "a-main"), (2, "b-f+up"), (10, "m10"), (11, "f11")], "items on main at the end")
    rb.expect(not problems, f"{len(problems)} statements by a table owner who holds the branch grants ran that owner's code under another role: "
              + "; ".join(problems))


CHECKS = {
    "owner_grants": check_owner_grants,
    "upsert_kinds": check_upsert_kinds,
    "late_fkeys": check_late_fkeys,
    "owner_code": check_owner_code,
    "drop_schema": check_drop_schema,
    "same_name": check_same_name,
    "write_shapes": check_write_shapes,
    "alter_column": check_alter_column,
    "constraints": check_constraints,
    "late_triggers": check_late_triggers,
}


if __name__ == "__main__":
    sys.exit(main())
