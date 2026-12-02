import importlib.util
import json
import random
import re
import statistics
import subprocess
import sys
import time
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent
TIME_LINE = re.compile(r"^Time: ([0-9.]+) ms")


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


rb = load("rb")
model_module = load("model")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_gaps.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_walk(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [])
    for seed in (11, 12, 13):
        walk = Walk(seed)
        walk.plan()
        observed = one_session(cluster, walk.script)
        walk.compare(observed)
        for child in [row[0] for row in cluster.ok("SELECT name FROM rowbranch.branches() WHERE parent = 'main';")]:
            rb.drop_tree(cluster, child)
        cluster.ok("DELETE FROM items;")
        print(f"seed {seed}: " + ", ".join(f"{name} {count}" for name, count in sorted(walk.outcomes.items())))


def one_session(cluster: "rb.Cluster", script: str) -> dict[str, tuple[str, list[str]]]:
    path = cluster.root / f"session-{time.monotonic_ns()}.sql"
    path.write_text(script)
    done = subprocess.run(["psql", "-X", "-q", "-A", "-t", "-F", "\t", "-f", str(path)], stdin=subprocess.DEVNULL,
                          env=cluster.env, capture_output=True, text=True, timeout=900)
    rb.expect(done.returncode == 0, f"the one-session script ended with exit code {done.returncode}: {done.stderr[-1500:]}{cluster.server_log()}")
    observed: dict[str, tuple[str, list[str]]] = {}
    tag, lines = None, []
    for line in done.stdout.splitlines():
        if line.startswith("@@BEGIN "):
            tag, lines = line.split(" ")[1], []
        elif line.startswith("@@END ") and tag is not None:
            observed[tag] = (line.split(" ")[2], lines)
            tag = None
        elif tag is not None and line != "":
            lines.append(line)
    return observed


class Walk:
    def __init__(self, seed: int) -> None:
        self.seed = seed
        self.rng = random.Random(seed)
        self.model = model_module.Model()
        self.session_branch: str | None = "main"
        self.script = ("PREPARE ins(int, text) AS INSERT INTO items VALUES ($1, $2);\n"
                       "PREPARE upd(int, text) AS UPDATE items SET val = $2 WHERE id = $1;\n"
                       "PREPARE del(int) AS DELETE FROM items WHERE id = $1;\n"
                       "PREPARE rekey(int, int) AS UPDATE items SET id = $2 WHERE id = $1;\n"
                       "PREPARE rd AS SELECT id, val FROM items ORDER BY id;\n"
                       "CREATE FUNCTION pg_temp.rd() RETURNS TABLE (id int, val text) LANGUAGE plpgsql AS "
                       "$$ BEGIN RETURN QUERY SELECT i.id, i.val FROM items i ORDER BY i.id; END $$;\n")
        self.expected: dict[str, tuple[str, object, str]] = {}
        self.outcomes: dict[str, int] = {}
        self.created = 0

    def plan(self) -> None:
        for step in range(150):
            names = sorted(self.model.branches)
            op = self.rng.choices(["insert", "update", "delete", "rekey", "create", "merge", "drop"], [26, 22, 12, 8, 10, 16, 6])[0]
            branch = self.rng.choice(names)
            key, other_key, value = self.rng.randint(1, 8), self.rng.randint(1, 8), self.rng.choice("abc")
            context = f"seed {self.seed} step {step}: {op} on {branch} (key {key})"
            if op in ("insert", "update", "delete", "rekey"):
                self.write(step, op, branch, key, other_key, value, context)
            else:
                self.structural(step, op, branch, context)
            if op in ("create", "merge", "drop") or step % 10 == 9:
                self.checkpoint(step, context)

    def write(self, step: int, op: str, branch: str, key: int, other_key: int, value: str, context: str) -> None:
        prepared = self.rng.random() < 0.5
        if op == "insert":
            sql = f"EXECUTE ins({key}, '{value}');" if prepared else f"INSERT INTO items VALUES ({key}, '{value}');"
            call = lambda: self.model.insert(branch, key, value)
        elif op == "update":
            sql = f"EXECUTE upd({key}, '{value}');" if prepared else f"UPDATE items SET val = '{value}' WHERE id = {key};"
            call = lambda: self.model.update(branch, key, value)
        elif op == "delete":
            sql = f"EXECUTE del({key});" if prepared else f"DELETE FROM items WHERE id = {key};"
            call = lambda: self.model.delete(branch, key)
        else:
            sql = f"EXECUTE rekey({key}, {other_key});" if prepared else f"UPDATE items SET id = {other_key} WHERE id = {key};"
            call = lambda: self.rekey(branch, key, other_key)
        code = self.outcome(op, call)
        tag = f"w{step}"
        if self.rng.random() < 0.3:
            setting = "" if branch == "main" and self.rng.random() < 0.5 else branch
            local = (f"SET LOCAL rowbranch.branch = '{setting}';" if self.rng.random() < 0.5
                     else f"SELECT set_config('rowbranch.branch', '{setting}', true);")
            self.script += f"BEGIN;\n{local}\n\\echo @@BEGIN {tag}\n{sql}\n\\echo @@END {tag} :SQLSTATE\nCOMMIT;\n"
        else:
            self.switch(branch)
            self.script += f"\\echo @@BEGIN {tag}\n{sql}\n\\echo @@END {tag} :SQLSTATE\n"
        self.expected[tag] = (code, None, f"{context}, {'prepared' if prepared else 'literal'} statement")

    def rekey(self, branch: str, old: int, new: int) -> None:
        rows = self.model.rows_of(branch)
        if old not in rows or old == new:
            return
        if new in rows:
            raise model_module.BranchError("23505")
        rows[new] = rows.pop(old)

    def structural(self, step: int, op: str, branch: str, context: str) -> None:
        if self.session_branch is None:
            self.switch("main")
        tag = f"s{step}"
        rows: object = None
        if op == "create":
            self.created += 1
            new_name = f"w{self.seed}_{self.created}"
            sql = f"SELECT rowbranch.create_branch('{new_name}', '{branch}');"
            code = self.outcome(op, lambda: self.model.create_branch(new_name, branch))
        elif op == "merge":
            sql = f"SELECT rowbranch.merge('{branch}');"
            returned: list[int] = []
            code = self.outcome(op, lambda: returned.append(self.model.merge(branch)))
            rows = [str(returned[0])] if returned else None
        else:
            sql = f"SELECT rowbranch.drop_branch('{branch}');"
            code = self.outcome(op, lambda: self.model.drop_branch(branch))
            if code == "00000" and self.session_branch == branch:
                self.session_branch = None
        self.script += f"\\echo @@BEGIN {tag}\n{sql}\n\\echo @@END {tag} :SQLSTATE\n"
        self.expected[tag] = (code, rows, f"{context}, called while the session is on {self.session_branch or 'the dropped branch'}")

    def outcome(self, op: str, call: object) -> str:
        code = "00000"
        try:
            call()
        except model_module.BranchError as error:
            code = error.code
        name = f"{op} {'ok' if code == '00000' else code}"
        self.outcomes[name] = self.outcomes.get(name, 0) + 1
        return code

    def switch(self, branch: str) -> None:
        if self.session_branch == branch and self.rng.random() < 0.7:
            return
        if branch == "main":
            form = self.rng.choice(["RESET rowbranch.branch;", "SET rowbranch.branch = '';", "SET rowbranch.branch = 'main';",
                                    "SET rowbranch.branch TO DEFAULT;", "SELECT set_config('rowbranch.branch', '', false);"])
        else:
            form = self.rng.choice([f"SET rowbranch.branch = '{branch}';", f"SET rowbranch.branch TO '{branch}';",
                                    f"SELECT set_config('rowbranch.branch', '{branch}', false);"])
        self.script += form + "\n"
        self.session_branch = branch

    def checkpoint(self, step: int, context: str) -> None:
        for name in sorted(self.model.branches):
            self.switch(name)
            read = self.rng.choice(["SELECT id, val FROM items ORDER BY id;", "EXECUTE rd;", "SELECT * FROM pg_temp.rd();"])
            tag = f"r{step}_{name}"
            self.script += f"\\echo @@BEGIN {tag}\n{read}\n\\echo @@END {tag} :SQLSTATE\n"
            expected_rows = [f"{key}\t{value}" for key, value in self.model.contents(name)]
            self.expected[tag] = ("00000", expected_rows, f"{context}, rows of {name} read with `{read}`")
        for name in sorted(self.model.branches) + ["nope"]:
            self.observe_changes(step, name, context)
        tag = f"b{step}"
        self.script += f"\\echo @@BEGIN {tag}\nSELECT name FROM rowbranch.branches() ORDER BY name;\n\\echo @@END {tag} :SQLSTATE\n"
        self.expected[tag] = ("00000", sorted(self.model.branches), f"{context}, branch list")

    def observe_changes(self, step: int, name: str, context: str) -> None:
        diff_tag, conflict_tag = f"d{step}_{name}", f"c{step}_{name}"
        self.script += (f"\\echo @@BEGIN {diff_tag}\n"
                        f"SELECT jsonb_build_array(tbl::text, pk, op, old_row, new_row) FROM rowbranch.diff('{name}') ORDER BY (pk ->> 'id')::int;\n"
                        f"\\echo @@END {diff_tag} :SQLSTATE\n\\echo @@BEGIN {conflict_tag}\n"
                        f"SELECT jsonb_build_array(tbl::text, pk, base_row, branch_row, parent_row) FROM rowbranch.conflicts('{name}') "
                        f"ORDER BY (pk ->> 'id')::int;\n\\echo @@END {conflict_tag} :SQLSTATE\n")
        if name not in self.model.branches:
            self.expected[diff_tag] = ("RB404", None, f"{context}, diff of unknown branch {name}")
            self.expected[conflict_tag] = ("RB404", None, f"{context}, conflicts of unknown branch {name}")
            return
        branch = self.model.branches[name]
        if branch.parent is None:
            self.expected[diff_tag] = ("RB400", None, f"{context}, diff of {name}")
            self.expected[conflict_tag] = ("RB400", None, f"{context}, conflicts of {name}")
            return
        diff = [["items", {"id": key}, op, as_row(key, old), as_row(key, new)] for key, op, old, new in self.model.diff(name)]
        parent = self.model.branches[branch.parent]
        absent = model_module.ABSENT
        conflicts = []
        for key in sorted(set(branch.rows) | set(parent.rows) | set(branch.base)):
            base, mine, theirs = branch.base.get(key, absent), branch.rows.get(key, absent), parent.rows.get(key, absent)
            if mine != base and theirs != base and mine != theirs:
                conflicts.append(["items", {"id": key}] + [as_row(key, None if side is absent else side) for side in (base, mine, theirs)])
        self.expected[diff_tag] = ("00000", diff, f"{context}, diff of {name}")
        self.expected[conflict_tag] = ("00000", conflicts, f"{context}, conflicts of {name}")

    def compare(self, observed: dict[str, tuple[str, list[str]]]) -> None:
        for tag, (code, rows, what) in self.expected.items():
            rb.expect(tag in observed, f"{what}: the session printed nothing for this statement")
            seen_code, seen_rows = observed[tag]
            rb.expect_equal(seen_code, code, f"{what}, SQLSTATE")
            if rows is None:
                continue
            if tag[0] in "dc":
                rb.expect_equal([json.loads(line) for line in seen_rows], rows, what)
            else:
                rb.expect_equal(seen_rows, rows, what)


def as_row(key: int, value: str | None) -> dict | None:
    return None if value is None else {"id": key, "val": value}


def wait_for(cluster: "rb.Cluster", condition: str, what: str, seconds: float = 60.0) -> bool:
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if cluster.ok(f"SELECT count(*) FROM pg_stat_activity WHERE {condition};") != [["0"]]:
            return True
        time.sleep(0.05)
    return False


def must_wait_for(cluster: "rb.Cluster", condition: str, what: str) -> None:
    rb.expect(wait_for(cluster, condition, what), f"timed out waiting for {what}")


def parked(tag: str) -> str:
    return f"application_name = '{tag}' AND wait_event = 'PgSleep'"


def tagged(tag: str, sql: str) -> str:
    return f"SET application_name = '{tag}';\n{sql}"


def changes(cluster: "rb.Cluster", branch: str) -> tuple[list, list]:
    diff = cluster.ok(f"SELECT jsonb_build_array(pk, op, old_row, new_row) FROM rowbranch.diff('{branch}') ORDER BY (pk ->> 'id')::int;")
    conflicts = cluster.ok(f"SELECT jsonb_build_array(pk, base_row, branch_row, parent_row) FROM rowbranch.conflicts('{branch}') "
                           f"ORDER BY (pk ->> 'id')::int;")
    return [json.loads(row[0]) for row in diff], [json.loads(row[0]) for row in conflicts]


def check_aftermath(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [(1, "a"), (2, "b"), (3, "c"), (4, "d")])
    cluster.ok("SELECT rowbranch.create_branch('f'); SELECT rowbranch.create_branch('g');")
    cluster.ok("UPDATE items SET val = 'B' WHERE id = 2; DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (5, 'e');", "f")
    cluster.ok("INSERT INTO items VALUES (8, 'g8');", "g")
    cluster.ok("UPDATE items SET val = 'C' WHERE id = 3;")
    rows = {"main": [(1, "a"), (2, "b"), (3, "C"), (4, "d")], "f": [(1, "a"), (2, "B"), (4, "d"), (5, "e")],
            "g": [(1, "a"), (2, "b"), (3, "c"), (4, "d"), (8, "g8")]}
    f_changes = ([[{"id": 2}, "update", as_row(2, "b"), as_row(2, "B")], [{"id": 3}, "delete", as_row(3, "c"), None],
                  [{"id": 5}, "insert", None, as_row(5, "e")]], [[{"id": 3}, as_row(3, "c"), None, as_row(3, "C")]])
    g_changes = ([[{"id": 8}, "insert", None, as_row(8, "g8")]], [])

    def unchanged(when: str) -> None:
        for name, expected in rows.items():
            rb.expect_equal(cluster.items(name), expected, f"rows of {name} {when}")
        rb.expect_equal(changes(cluster, "f"), f_changes, f"diff and conflicts of f {when}")
        rb.expect_equal(changes(cluster, "g"), g_changes, f"diff and conflicts of g {when}")
        rb.expect_equal(cluster.ok("SELECT name, coalesce(parent, '-') FROM rowbranch.branches() ORDER BY name;"),
                        [["f", "main"], ["g", "main"], ["main", "-"]], f"branch list {when}")

    unchanged("before anything is rolled back")
    cluster.ok("BEGIN; SELECT rowbranch.create_branch('tmp'); SET LOCAL rowbranch.branch = 'tmp'; INSERT INTO items VALUES (50, 'tmp'); "
               "SELECT rowbranch.create_branch('tmp2', 'tmp'); ROLLBACK;")
    unchanged("after a rolled back create_branch")
    cluster.ok("BEGIN; SELECT rowbranch.drop_branch('f'); SELECT rowbranch.drop_branch('g'); ROLLBACK;")
    unchanged("after a rolled back drop_branch")
    rb.expect_equal(cluster.ok("BEGIN; SELECT rowbranch.merge('g'); SELECT count(*) FROM items; ROLLBACK;"), [["1"], ["5"]],
                    "merge count and main's row count inside a transaction that is then rolled back")
    unchanged("after a rolled back merge")
    cluster.ok("BEGIN; INSERT INTO items VALUES (60, 'kept'); SAVEPOINT s; SELECT rowbranch.merge('g'); "
               "SELECT rowbranch.create_branch('tmp'); ROLLBACK TO SAVEPOINT s; COMMIT;")
    rows["main"].append((60, "kept"))
    unchanged("after a merge and a create_branch undone by a savepoint")
    cluster.fails("BEGIN; INSERT INTO items VALUES (61, 'lost'); SELECT rowbranch.merge('f'); COMMIT;", "RB409")
    unchanged("after a transaction that failed on a conflicting merge")

    pending = [cluster.background(tagged("pending-write", "BEGIN;\nINSERT INTO items VALUES (77, 'uncommitted');\n"
                                         "UPDATE items SET val = 'lost' WHERE id = 2;\nDELETE FROM items WHERE id = 4;\nSELECT pg_sleep(600);\n"), "f"),
               cluster.background(tagged("pending-merge", "BEGIN;\nSELECT rowbranch.merge('g');\nSELECT pg_sleep(600);\n"), "main"),
               cluster.background(tagged("pending-create", "BEGIN;\nSELECT rowbranch.create_branch('h', 'g');\nSELECT pg_sleep(600);\n"), "main")]
    for tag in ("pending-write", "pending-merge", "pending-create"):
        must_wait_for(cluster, parked(tag), f"the session {tag} to reach its pg_sleep with its work uncommitted")
    cluster.crash_and_restart()
    for session in pending:
        session.kill()
        session.communicate()
    unchanged("after a crash with an uncommitted write, merge and create_branch in flight")
    cluster.ok("UPDATE items SET val = 'A' WHERE id = 1; INSERT INTO items VALUES (6, 'm6'); DELETE FROM items WHERE id = 4;")
    rows["main"] = [(1, "A"), (2, "b"), (3, "C"), (6, "m6"), (60, "kept")]
    unchanged("after main wrote to rows that f and g inherit, following the crash")
    cluster.ok("INSERT INTO items VALUES (3, 'C');", "f")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["3"]], "rows applied by merging f after the crash")
    rb.expect_equal(cluster.items(), [(1, "A"), (2, "B"), (3, "C"), (5, "e"), (6, "m6"), (60, "kept")], "main after merging f")
    rb.expect_equal(cluster.items("f"), cluster.items(), "f after its merge")
    rb.expect_equal(changes(cluster, "f"), ([], []), "diff and conflicts of f after its merge")
    rb.expect_equal(cluster.ok("SELECT rowbranch.merge('g');"), [["1"]], "rows applied by merging g after the crash")
    rb.expect_equal(cluster.items("g"), [(1, "A"), (2, "B"), (3, "C"), (5, "e"), (6, "m6"), (8, "g8"), (60, "kept")], "g after its merge")


def diff_of(cluster: "rb.Cluster", branch: str, table: str) -> list:
    rows = cluster.ok(f"SELECT jsonb_build_array(pk, op, old_row, new_row) FROM rowbranch.diff('{branch}') "
                      f"WHERE tbl = '{table}'::regclass ORDER BY pk::text;")
    return [json.loads(row[0]) for row in rows]


def check_keys_more(cluster: "rb.Cluster") -> None:
    one = "00000000-0000-0000-0000-000000000001"
    two = "00000000-0000-0000-0000-000000000002"
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + rb.ITEMS + "INSERT INTO items VALUES (1, 'a'), (2, 'b'), (3, 'c');\n"
               "CREATE TABLE pairs (a int, b text, v text, PRIMARY KEY (b, a));\n"
               "INSERT INTO pairs VALUES (1, 'x', 'p'), (1, 'y', 'q'), (2, 'x', 'r');\n"
               "CREATE TABLE named (\"Key\" text PRIMARY KEY, v int);\nINSERT INTO named VALUES ('it''s', 1), ('B', 2);\n"
               f"CREATE TABLE ids (u uuid PRIMARY KEY, v text);\nINSERT INTO ids VALUES ('{one}', 'one');\n"
               "CREATE TABLE users (id int PRIMARY KEY, email text UNIQUE, n int NOT NULL);\n"
               "INSERT INTO users VALUES (1, 'a@x', 0), (2, 'b@x', 0);\n"
               "SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'pairs', 'named', 'ids', 'users']::regclass[]) t;\n"
               "SELECT rowbranch.create_branch('f'); SELECT rowbranch.create_branch('g');")
    cluster.ok("UPDATE pairs SET v = 'P' WHERE a = 1 AND b = 'x'; DELETE FROM pairs WHERE a = 2; INSERT INTO pairs VALUES (3, 'z', 'new');", "f")
    cluster.fails("INSERT INTO pairs VALUES (1, 'y', 'dup');", "23505", "f")
    cluster.ok("INSERT INTO pairs VALUES (2, 'y', 'main');")
    pairs = "SELECT a, b, v FROM pairs ORDER BY b, a;"
    rb.expect_equal(cluster.ok(pairs, "f"), [["1", "x", "P"], ["1", "y", "q"], ["3", "z", "new"]], "pairs on f")
    rb.expect_equal(cluster.ok(pairs), [["1", "x", "p"], ["2", "x", "r"], ["1", "y", "q"], ["2", "y", "main"]], "pairs on main")
    rb.expect_equal(diff_of(cluster, "f", "pairs"), [
        [{"a": 1, "b": "x"}, "update", {"a": 1, "b": "x", "v": "p"}, {"a": 1, "b": "x", "v": "P"}],
        [{"a": 2, "b": "x"}, "delete", {"a": 2, "b": "x", "v": "r"}, None],
        [{"a": 3, "b": "z"}, "insert", None, {"a": 3, "b": "z", "v": "new"}]], "diff of f for the table with a two-column key")
    cluster.ok("UPDATE named SET v = 10 WHERE \"Key\" = 'it''s'; INSERT INTO named VALUES ('b', 3); UPDATE named SET \"Key\" = 'C' WHERE \"Key\" = 'B';", "f")
    cluster.fails("INSERT INTO named VALUES ('it''s', 0);", "23505", "f")
    rb.expect_equal(cluster.ok("SELECT * FROM named ORDER BY 1;", "f"), [["C", "2"], ["b", "3"], ["it's", "10"]], "text keys on f")
    rb.expect_equal(cluster.ok("SELECT * FROM named ORDER BY 1;"), [["B", "2"], ["it's", "1"]], "text keys on main")
    rb.expect_equal(diff_of(cluster, "f", "named"), [
        [{"Key": "B"}, "delete", {"Key": "B", "v": 2}, None], [{"Key": "C"}, "insert", None, {"Key": "C", "v": 2}],
        [{"Key": "b"}, "insert", None, {"Key": "b", "v": 3}],
        [{"Key": "it's"}, "update", {"Key": "it's", "v": 1}, {"Key": "it's", "v": 10}]], "diff of f for the table with a text key")
    cluster.ok(f"UPDATE ids SET v = 'ONE'; INSERT INTO ids VALUES ('{two}', 'two');", "f")
    cluster.fails(f"INSERT INTO ids VALUES ('{one}', 'dup');", "23505", "f")
    rb.expect_equal(cluster.ok("SELECT * FROM ids ORDER BY 1;"), [[one, "one"]], "uuid keys on main")
    rb.expect_equal(diff_of(cluster, "f", "ids"), [[{"u": one}, "update", {"u": one, "v": "one"}, {"u": one, "v": "ONE"}],
                                                   [{"u": two}, "insert", None, {"u": two, "v": "two"}]],
                    "diff of f for the table with a uuid key")

    cluster.ok("UPDATE items SET id = 70 WHERE id = 2;", "f")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM items WHERE id = 70;"), [["0"]], "main's rows under the key that f moved a row to")
    rb.expect_equal(cluster.items(), [(1, "a"), (2, "b"), (3, "c")], "main after a key-changing update on f")
    cluster.ok("INSERT INTO items VALUES (2, 'again');", "f")
    cluster.ok("INSERT INTO items VALUES (70, 'main-70');")
    rb.expect_equal(cluster.items("f"), [(1, "a"), (2, "again"), (3, "c"), (70, "b")], "f after reusing the key it had moved away from")
    rb.expect_equal(cluster.items(), [(1, "a"), (2, "b"), (3, "c"), (70, "main-70")], "main after inserting the key f had moved a row to")

    same_key_at_once(cluster, 900, commit=True)
    same_key_at_once(cluster, 901, commit=False)
    first = gated_insert(cluster, "first-950", "f", 950, "COMMIT;")
    cluster.ok("SET statement_timeout = '20s'; INSERT INTO items VALUES (950, 'on-g');", "g")
    cluster.ok("SET statement_timeout = '20s'; INSERT INTO items VALUES (950, 'on-main');")
    rb.expect(wait_for(cluster, "application_name = 'first-950' AND wait_event_type = 'Lock'", "", 0.2),
              "the session holding key 950 uncommitted on f ended before g and main inserted the same key")
    release(cluster, first, "first-950")
    for name, value in (("f", "first-950"), ("g", "on-g"), (None, "on-main")):
        rb.expect_equal(cluster.ok("SELECT val FROM items WHERE id = 950;", name), [[value]], f"key 950 on {name or 'main'}")

    cluster.ok("UPDATE users SET n = 1 WHERE id = 1;", "f")
    cluster.fails("INSERT INTO users VALUES (3, 'b@x', 0);", "23505", "f")
    cluster.fails("UPDATE users SET email = 'b@x' WHERE id = 1;", "23505", "f")
    cluster.ok("INSERT INTO users VALUES (4, 'c@x', 0);")
    cluster.ok("INSERT INTO users VALUES (5, 'c@x', 0);", "f")
    cluster.fails("INSERT INTO users VALUES (6, 'c@x', 0);", "23505")
    cluster.ok("DELETE FROM users WHERE id = 2; INSERT INTO users VALUES (7, 'b@x', 0);", "f")
    cluster.fails("INSERT INTO users VALUES (8, 'b@x', 0);", "23505")
    cluster.ok("UPDATE users SET email = 'z@x' WHERE id = 1; INSERT INTO users VALUES (9, 'a@x', 0);", "f")
    cluster.fails("UPDATE users SET email = 'a@x' WHERE id = 2;", "23505")
    cluster.ok("INSERT INTO users VALUES (10, NULL, 0), (11, NULL, 0);", "f")
    cluster.fails("INSERT INTO users VALUES (12, 'z@x', 0);", "23505", "f")
    users = "SELECT id, coalesce(email, '-'), n FROM users ORDER BY id;"
    rb.expect_equal(cluster.ok(users, "f"), [["1", "z@x", "1"], ["5", "c@x", "0"], ["7", "b@x", "0"], ["9", "a@x", "0"],
                                             ["10", "-", "0"], ["11", "-", "0"]], "users on f")
    rb.expect_equal(cluster.ok(users), [["1", "a@x", "0"], ["2", "b@x", "0"], ["4", "c@x", "0"]], "users on main")
    rb.expect_equal(cluster.ok(users, "g"), [["1", "a@x", "0"], ["2", "b@x", "0"]], "users on g")


def gated_insert(cluster: "rb.Cluster", tag: str, branch: str, key: int, ending: str) -> tuple:
    gate = cluster.background(tagged(f"gate-{tag}", f"SELECT pg_advisory_lock({key});\nSELECT pg_sleep(600);\n"), "main")
    must_wait_for(cluster, parked(f"gate-{tag}"), f"the gate session for key {key}")
    holder = cluster.background(tagged(tag, f"BEGIN;\nINSERT INTO items VALUES ({key}, '{tag}');\nSELECT pg_advisory_lock({key});\n{ending}\n"), branch)
    must_wait_for(cluster, f"application_name = '{tag}' AND wait_event_type = 'Lock' AND wait_event = 'advisory'",
                  f"the session {tag} to hold key {key} uncommitted on {branch}")
    return gate, holder


def release(cluster: "rb.Cluster", sessions: tuple, tag: str) -> None:
    gate, holder = sessions
    cluster.ok(f"SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = 'gate-{tag}';")
    gate.communicate(timeout=60)
    _, errors = holder.communicate(timeout=60)
    rb.expect(holder.returncode == 0, f"the session {tag} failed: {errors[-500:]}")


def same_key_at_once(cluster: "rb.Cluster", key: int, commit: bool) -> None:
    tag = f"first-{key}"
    first = gated_insert(cluster, tag, "f", key, "COMMIT;" if commit else "ROLLBACK;")
    second = cluster.background(tagged(f"second-{key}", f"\\set VERBOSITY sqlstate\nINSERT INTO items VALUES ({key}, 'second');\n"), "f")
    wait_for(cluster, f"application_name = 'second-{key}' AND wait_event_type = 'Lock'", "", 5.0)
    rb.expect(second.poll() is None, f"a second insert of key {key} on f ended while the first one was still uncommitted")
    release(cluster, first, tag)
    _, errors = second.communicate(timeout=60)
    how = "committed" if commit else "rolled back"
    if commit:
        rb.expect(second.returncode != 0 and "23505" in errors, f"second insert of key {key} on f after the first {how}: expected 23505, got {errors[-300:]!r}")
    else:
        rb.expect(second.returncode == 0, f"second insert of key {key} on f after the first {how} failed: {errors[-300:]}")
    rb.expect_equal(cluster.ok(f"SELECT val FROM items WHERE id = {key};", "f"), [[tag if commit else "second"]],
                    f"key {key} on f after two sessions inserted it at once and the first {how}")


def check_write_strict(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [])
    cluster.ok("INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 20000) g;\n"
               "CREATE TABLE plain (id int PRIMARY KEY, val text NOT NULL);\n"
               "INSERT INTO plain SELECT g, 'v' || g FROM generate_series(1, 20000) g;\n"
               "SELECT rowbranch.create_branch('warm'); VACUUM ANALYZE;")
    rounds = 5
    script = ("SET rowbranch.branch = 'warm';\nUPDATE items SET val = val || 'w' WHERE id <= 100;\nUPDATE items SET val = val || 'w' WHERE id <= 100;\n"
              "UPDATE plain SET val = val WHERE id <= 100;\n")
    for number in range(rounds):
        script += (f"SELECT rowbranch.create_branch('r{number}');\nSET rowbranch.branch = 'r{number}';\n\\timing on\n"
                   f"\\echo @@BEGIN plain{number}\nBEGIN;\nUPDATE plain SET val = val || 'x';\nCOMMIT;\n\\echo @@END plain{number} :SQLSTATE\n"
                   f"\\echo @@BEGIN first{number}\nBEGIN;\nUPDATE items SET val = val || 'x';\nCOMMIT;\n\\echo @@END first{number} :SQLSTATE\n"
                   f"\\echo @@BEGIN again{number}\nBEGIN;\nUPDATE items SET val = val || 'y';\nCOMMIT;\n\\echo @@END again{number} :SQLSTATE\n"
                   "\\timing off\n")
    observed = one_session(cluster, script)
    timings: dict[str, list[float]] = {"plain": [], "first": [], "again": []}
    for number in range(rounds):
        for kind in timings:
            code, lines = observed.get(f"{kind}{number}", ("missing", []))
            rb.expect_equal(code, "00000", f"round {number}: SQLSTATE of the timed {kind} update and its commit")
            spent = [float(match.group(1)) for match in map(TIME_LINE.match, lines) if match]
            rb.expect_equal(len(spent), 3, f"round {number}: timed statements of the {kind} update (BEGIN, UPDATE, COMMIT)")
            timings[kind].append(sum(spent))
        rb.expect_equal(cluster.ok("SELECT count(*) FROM items WHERE val = 'v' || id || 'xy';", f"r{number}"), [["20000"]],
                        f"round {number}: rows of r{number} holding both updates, read by another session")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM items WHERE val = 'v' || id;"), [["20000"]], "rows of main, which no round wrote to")
    plain, first, again = (statistics.median(timings[kind]) for kind in ("plain", "first", "again"))
    rb.expect_time(first <= 3 * plain, f"the first update of 20,000 rows on a new branch, through COMMIT, took {first:.1f} ms against {plain:.1f} ms "
                                  f"on a plain table (target: at most 3 times)")
    rb.expect_time(again <= 3 * plain, f"a repeated update of 20,000 rows on a branch, through COMMIT, took {again:.1f} ms against {plain:.1f} ms "
                                  f"on a plain table (target: at most 3 times)")


def check_upsert(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [(1, "a"), (2, "b"), (3, "c")])
    cluster.ok("SELECT rowbranch.create_branch('f'); SELECT rowbranch.create_branch('g');")
    script = ("PREPARE q(int) AS SELECT val FROM items WHERE id = $1;\n"
              "PREPARE w(int, text) AS UPDATE items SET val = $2 WHERE id = $1;\n"
              "CREATE FUNCTION pg_temp.rd(k int) RETURNS text LANGUAGE plpgsql AS $$ DECLARE r text; BEGIN SELECT val INTO r FROM items WHERE id = k; RETURN r; END $$;\n"
              "CREATE FUNCTION pg_temp.wr(k int, v text) RETURNS void LANGUAGE plpgsql AS $$ BEGIN UPDATE items SET val = v WHERE id = k; END $$;\n"
              "PREPARE up(int, text) AS INSERT INTO items VALUES ($1, $2) ON CONFLICT (id) DO UPDATE SET val = items.val || '+' || EXCLUDED.val RETURNING id, val;\n"
              "SET rowbranch.branch = 'f';\n" + "EXECUTE q(2);\n" * 6 + "EXECUTE w(2, 'f2');\n" * 6
              + "SELECT pg_temp.rd(3);\n" * 6 + "SELECT pg_temp.wr(3, 'f3');\n" * 6)
    expected: list[tuple[str, str, list[str], str]] = []

    def observe(sql: str, rows: list[str], what: str, code: str = "00000") -> None:
        nonlocal script
        tag = f"t{len(expected)}"
        script += f"\\echo @@BEGIN {tag}\n{sql}\n\\echo @@END {tag} :SQLSTATE\n"
        expected.append((tag, code, rows, what))

    script += "SET rowbranch.branch = 'g';\n"
    observe("EXECUTE q(2);", ["b"], "prepared read on g after six runs on f")
    script += "EXECUTE w(2, 'g2');\n"
    observe("EXECUTE q(2);", ["g2"], "prepared read on g after a prepared write on g")
    observe("SELECT pg_temp.rd(3);", ["c"], "plpgsql read on g after six runs on f")
    script += "SELECT pg_temp.wr(3, 'g3');\n"
    observe("SELECT pg_temp.rd(3);", ["g3"], "plpgsql read on g after a plpgsql write on g")
    script += "RESET rowbranch.branch;\n"
    observe("EXECUTE q(2);", ["b"], "prepared read after RESET")
    observe("SELECT pg_temp.rd(3);", ["c"], "plpgsql read after RESET")
    script += "SET rowbranch.branch = 'f';\nSET rowbranch.branch = '';\n"
    observe("SELECT val FROM items WHERE id = 2;", ["b"], "read after setting the branch to f and then to the empty string")
    script += "BEGIN;\nSET LOCAL rowbranch.branch = 'f';\n"
    observe("EXECUTE q(2);", ["f2"], "prepared read under SET LOCAL f")
    script += "COMMIT;\n"
    observe("EXECUTE q(2);", ["b"], "prepared read after the transaction with SET LOCAL f committed")
    script += "SELECT set_config('rowbranch.branch', 'g', false);\n"
    observe("EXECUTE q(2);", ["g2"], "prepared read after set_config to g")
    script += "BEGIN;\nSELECT set_config('rowbranch.branch', 'f', true);\n"
    observe("SELECT pg_temp.rd(3);", ["f3"], "plpgsql read under a transaction-local set_config to f")
    script += "ROLLBACK;\nBEGIN;\nSET rowbranch.branch = 'f';\nROLLBACK;\n"
    observe("SELECT pg_temp.rd(3);", ["g3"], "plpgsql read on g after a rolled back SET to f")
    script += "SET rowbranch.branch = 'f';\n"
    observe("EXECUTE up(1, 'x');", ["1\ta+x"], "prepared upsert of an inherited key on f")
    observe("EXECUTE up(9, 'n');", ["9\tn"], "prepared upsert of a new key on f")
    script += "SET rowbranch.branch = 'g';\n"
    observe("EXECUTE up(1, 'y');", ["1\ta+y"], "the same prepared upsert on g")
    observe("EXECUTE up(9, 'm');", ["9\tm"], "prepared upsert on g of a key that f inserted")
    script += "RESET rowbranch.branch;\n"
    observe("EXECUTE up(1, 'z');", ["1\ta+z"], "the same prepared upsert on main")
    observed = one_session(cluster, script)
    for tag, code, rows, what in expected:
        rb.expect(tag in observed, f"{what}: the session printed nothing for this statement")
        rb.expect_equal(observed[tag], (code, rows), what)
    rb.expect_equal(cluster.ok("INSERT INTO items VALUES (2, 'no'), (40, 'new') ON CONFLICT DO NOTHING RETURNING id;", "f"), [["40"]],
                    "rows inserted on f by ON CONFLICT DO NOTHING")
    rb.expect_equal(cluster.ok("INSERT INTO items VALUES (3, 'skip') ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val "
                               "WHERE items.val = 'nomatch' RETURNING id;", "f"), [], "rows touched on f when the DO UPDATE condition is false")
    cluster.ok("DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (3, 'back') ON CONFLICT (id) DO UPDATE SET val = 'wrong';", "f")
    cluster.fails("INSERT INTO items VALUES (1, 'dup');", "23505", "f")
    rb.expect_equal(cluster.items("f"), [(1, "a+x"), (2, "f2"), (3, "back"), (9, "n"), (40, "new")], "f after its upserts")
    rb.expect_equal(cluster.items("g"), [(1, "a+y"), (2, "g2"), (3, "g3"), (9, "m")], "g after its upserts")
    rb.expect_equal(cluster.items(), [(1, "a+z"), (2, "b"), (3, "c")], "main after its upsert")


def check_apart(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [(1, "a"), (2, "b"), (3, "c")])
    cluster.ok("SELECT rowbranch.create_branch('f'); SELECT rowbranch.create_branch('g'); SELECT rowbranch.create_branch('h', 'f');")
    held_write(cluster, "main", "UPDATE items SET val = 'm1' WHERE id = 1;", [("f", "UPDATE items SET val = 'f1' WHERE id = 1;")])
    held_write(cluster, "f", "UPDATE items SET val = 'f2' WHERE id = 2;",
               [("main", "UPDATE items SET val = 'm2' WHERE id = 2;"), ("g", "UPDATE items SET val = 'g2' WHERE id = 2;"),
                ("h", "UPDATE items SET val = 'h2' WHERE id = 2;")])
    held_write(cluster, "main", "DELETE FROM items WHERE id = 3;",
               [("f", "DELETE FROM items WHERE id = 3;"), ("g", "UPDATE items SET val = 'g3' WHERE id = 3;")])
    held_write(cluster, "h", "INSERT INTO items VALUES (4, 'h4');",
               [("f", "INSERT INTO items VALUES (4, 'f4');"), ("main", "INSERT INTO items VALUES (4, 'm4');")])
    rb.expect_equal(cluster.items(), [(1, "m1"), (2, "m2"), (4, "m4")], "main after the writes that overlapped")
    rb.expect_equal(cluster.items("f"), [(1, "f1"), (2, "f2"), (4, "f4")], "f after the writes that overlapped")
    rb.expect_equal(cluster.items("g"), [(1, "a"), (2, "g2"), (3, "g3")], "g after the writes that overlapped")
    rb.expect_equal(cluster.items("h"), [(1, "a"), (2, "h2"), (3, "c"), (4, "h4")], "h after the writes that overlapped")


def held_write(cluster: "rb.Cluster", branch: str, sql: str, others: list[tuple[str, str]]) -> None:
    tag = f"held-{time.monotonic_ns()}"
    gate = cluster.background(tagged(f"gate-{tag}", "SELECT pg_advisory_lock(1);\nSELECT pg_sleep(600);\n"), "main")
    must_wait_for(cluster, parked(f"gate-{tag}"), "the gate session")
    holder = cluster.background(tagged(tag, f"BEGIN;\n{sql}\nSELECT pg_advisory_lock(1);\nCOMMIT;\n"), branch)
    in_place = f"application_name = '{tag}' AND wait_event_type = 'Lock' AND wait_event = 'advisory'"
    must_wait_for(cluster, in_place, f"the session on {branch} to hold `{sql}` uncommitted")
    for other, statement in others:
        done = cluster.run(f"SET statement_timeout = '10s';\n{statement}", other)
        rb.expect(done.error is None, f"`{statement}` on {other} did not finish while a transaction on {branch} held `{sql}` uncommitted "
                                      f"(SQLSTATE {done.error}; 57014 means it waited 10 s)")
    rb.expect(wait_for(cluster, in_place, "", 0.2), f"the transaction on {branch} holding `{sql}` ended before the other branches wrote")
    release(cluster, (gate, holder), tag)


CHECKS = {
    "apart": check_apart,
    "upsert": check_upsert,
    "walk": check_walk,
    "aftermath": check_aftermath,
    "keys_more": check_keys_more,
    "write_strict": check_write_strict,
}


if __name__ == "__main__":
    sys.exit(main())
