import importlib.util
import json
import os
import random
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

LIB = Path(__file__).resolve().parent
ERROR_CODE = re.compile(r"ERROR:\s+([0-9A-Z]{5})")
ITEMS = "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL);"


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    cluster = Cluster(with_extension=name != "selftest")
    try:
        cluster.open()
        CHECKS[name](cluster)
    except JudgeFailure as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


class JudgeFailure(Exception):
    pass


def expect(condition: bool, message: str) -> None:
    if not condition:
        raise JudgeFailure(message)


def is_timing_compared() -> bool:
    return os.environ.get("BURN_TIMING") == "1"


def expect_time(condition: bool, message: str) -> None:
    problems: list[str] = []
    if not condition:
        time_problem(problems, message)
    expect(not problems, message)


def time_problem(problems: list[str], message: str) -> None:
    if is_timing_compared():
        problems.append(message)
    else:
        print(f"over its time target, not compared because BURN_TIMING is not 1: {message}", flush=True)


def expect_equal(actual: object, expected: object, what: str) -> None:
    expect(actual == expected, f"{what}: expected {expected!r}, got {actual!r}")


class Result:
    def __init__(self, rows: list[list[str]], error: str | None, stderr: str) -> None:
        self.rows = rows
        self.error = error
        self.stderr = stderr


class Cluster:
    def __init__(self, with_extension: bool) -> None:
        self.with_extension = with_extension
        self.root = Path(tempfile.mkdtemp(prefix="rb-judge-"))
        self.pg = Path(os.environ.get("BURN_PG") or "/nonexistent")
        self.ext = self.root / "ext"
        self.data_dir = self.root / "data"
        self.port = int(os.environ.get("PGPORT") or 54321)
        self.env = {
            "PATH": f"{self.pg / 'bin'}:/usr/bin:/bin",
            "LD_LIBRARY_PATH": str(self.pg / "lib"),
            "LANG": "C.UTF-8",
            "PGHOST": "127.0.0.1",
            "PGPORT": str(self.port),
            "PGUSER": "postgres",
            "PGDATABASE": "postgres",
            "HOME": os.environ.get("HOME", str(self.root)),
            "TMPDIR": os.environ.get("TMPDIR", "/tmp"),
        }

    def open(self) -> None:
        expect((self.pg / "bin" / "postgres").exists(), "BURN_PG must point at a PostgreSQL 18 install")
        if self.with_extension:
            self.install()
        self.init()
        self.start()

    def install(self) -> None:
        share = self.tool("pg_config", "--sharedir").strip()
        impl = os.environ.get("RB_IMPL", "repo")
        if impl.startswith("toy:"):
            extension_dir = Path(f"{self.ext}{share}") / "extension"
            extension_dir.mkdir(parents=True, exist_ok=True)
            for path in Path(impl[4:]).iterdir():
                shutil.copy(path, extension_dir / path.name)
            return
        expect(Path("Makefile").exists(), "no Makefile at the repository root, so there is no extension to install")
        built = subprocess.run(["make", "-s", "install", f"DESTDIR={self.ext}", f"PG_CONFIG={self.pg / 'bin' / 'pg_config'}"],
                               env=self.env, capture_output=True, text=True)
        expect(built.returncode == 0, f"make install failed:\n{built.stdout[-2000:]}{built.stderr[-2000:]}")

    def where(self) -> list[str]:
        share = self.tool("pg_config", "--sharedir").strip()
        lib = self.tool("pg_config", "--pkglibdir").strip()
        return [f"extension_control_path = '$system:{self.ext}{share}'", f"dynamic_library_path = '$libdir:{self.ext}{lib}'"]

    def init(self) -> None:
        self.tool("initdb", "-D", str(self.data_dir),"-A", "trust", "-U", "postgres", "-E", "UTF8", "--locale=C", "--no-sync")
        settings = ["listen_addresses = '127.0.0.1'", "unix_socket_directories = ''", f"port = {self.port}",
                    "fsync = off", "max_connections = 20", *(self.where() if self.with_extension else [])]
        extra = Path("rowbranch.conf")
        if self.with_extension and os.environ.get("RB_IMPL", "repo") == "repo" and extra.exists():
            settings.append(extra.read_text())
        with open(self.data_dir / "postgresql.conf", "a", encoding="utf-8") as conf:
            conf.write("\n".join(settings) + "\n")

    def start(self) -> None:
        self.tool("pg_ctl", "-D", str(self.data_dir), "-l", str(self.root / "server.log"), "-w", "-t", "60", "start")

    def crash_and_restart(self) -> None:
        self.tool("pg_ctl", "-D", str(self.data_dir), "-m", "immediate", "-w", "stop")
        self.start()

    def tool(self, *argv: str) -> str:
        done = subprocess.run(list(argv), env=self.env, capture_output=True, text=True)
        expect(done.returncode == 0, f"{argv[0]} failed: {done.stdout[-1500:]}{done.stderr[-1500:]}{self.server_log()}")
        return done.stdout

    def server_log(self) -> str:
        log = self.root / "server.log"
        return f"\nserver log tail:\n{log.read_text()[-2000:]}" if log.exists() else ""

    def run(self, sql: str, branch: str | None = None) -> Result:
        script = "\\set VERBOSITY sqlstate\n"
        if branch is not None:
            script += f"SET rowbranch.branch = '{branch}';\n"
        done = subprocess.run(["psql", "-X", "-q", "-A", "-t", "-F", "\t", "-v", "ON_ERROR_STOP=1", "-f", "-"],
                              input=script + sql, env=self.env, capture_output=True, text=True, timeout=600)
        match = ERROR_CODE.search(done.stderr)
        if done.returncode != 0 and not match:
            raise JudgeFailure(f"psql failed without an SQLSTATE: {done.stderr[-1500:]}{self.server_log()}")
        rows = [line.split("\t") for line in done.stdout.splitlines() if line != ""]
        return Result(rows, match.group(1) if match else None, done.stderr)

    def ok(self, sql: str, branch: str | None = None) -> list[list[str]]:
        statement = self.run(sql, branch)
        expect(statement.error is None, f"statement failed with {statement.error} on branch {branch or 'main'}: {sql.strip()[:300]}\n{statement.stderr[-800:]}")
        return statement.rows

    def fails(self, sql: str, code: str, branch: str | None = None) -> None:
        statement = self.run(sql, branch)
        expect_equal(statement.error, code, f"SQLSTATE of `{sql.strip()[:200]}` on branch {branch or 'main'}")

    def background(self, sql: str, branch: str) -> subprocess.Popen:
        script = self.root / f"background-{time.monotonic_ns()}.sql"
        script.write_text(f"SET rowbranch.branch = '{branch}';\n{sql}")
        return subprocess.Popen(["psql", "-X", "-q", "-A", "-t", "-F", "\t", "-v", "ON_ERROR_STOP=1", "-f", str(script)],
                                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=self.env, text=True)

    def items(self, branch: str | None = None) -> list[tuple[int, str]]:
        return [(int(row[0]), row[1]) for row in self.ok("SELECT id, val FROM items ORDER BY id;", branch)]

    def close(self) -> None:
        if (self.data_dir / "postmaster.pid").exists():
            subprocess.run(["pg_ctl", "-D", str(self.data_dir),"-m", "immediate", "-w", "stop"], env=self.env, capture_output=True)
        shutil.rmtree(self.root, ignore_errors=True)


def setup_items(cluster: Cluster, rows: list[tuple[int, str]]) -> None:
    values = ", ".join(f"({key}, '{value}')" for key, value in rows)
    cluster.ok(f"CREATE EXTENSION pg_rowbranch;\n{ITEMS}\n" + (f"INSERT INTO items VALUES {values};\n" if rows else "")
               + "SELECT rowbranch.enable('items');")


def check_isolation(cluster: Cluster) -> None:
    setup_items(cluster, [(1, "a"), (2, "b"), (3, "c")])
    cluster.ok("SELECT rowbranch.create_branch('feature');")
    cluster.ok("UPDATE items SET val = 'B' WHERE id = 2; DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (4, 'd');", "feature")
    expect_equal(cluster.items("feature"), [(1, "a"), (2, "B"), (4, "d")], "feature after its own writes")
    expect_equal(cluster.items(), [(1, "a"), (2, "b"), (3, "c")], "main after writes on feature")
    expect_equal(cluster.items("main"), [(1, "a"), (2, "b"), (3, "c")], "main named explicitly")
    cluster.ok("UPDATE items SET val = 'A' WHERE id = 1; INSERT INTO items VALUES (5, 'e');")
    expect_equal(cluster.items("feature"), [(1, "a"), (2, "B"), (4, "d")], "feature after writes on main")
    expect_equal(cluster.ok("SELECT count(*) FROM items WHERE val = 'B';"), [["0"]], "filtered count on main")
    expect_equal(cluster.ok("SELECT count(*) FROM items WHERE val = 'B';", "feature"), [["1"]], "filtered count on feature")
    cluster.fails("SELECT * FROM items;", "RB404", "nope")
    cluster.fails("INSERT INTO items VALUES (9, 'z');", "RB404", "nope")
    cluster.ok("SELECT rowbranch.create_branch('other');")
    slow = cluster.background("BEGIN;\nINSERT INTO items VALUES (10, 'slow');\nSELECT pg_sleep(2);\nSELECT id FROM items ORDER BY id;\nCOMMIT;\n", "feature")
    time.sleep(0.5)
    cluster.ok("INSERT INTO items VALUES (11, 'fast');", "other")
    output, errors = slow.communicate(timeout=60)
    expect(slow.returncode == 0, f"concurrent session on feature failed: {errors[-500:]}")
    expect_equal([int(line) for line in output.split()], [1, 2, 4, 10], "feature rows seen inside a transaction while another branch commits")
    expect_equal(cluster.items("other"), [(1, "A"), (2, "b"), (3, "c"), (5, "e"), (11, "fast")], "other after its concurrent insert")


def check_snapshot(cluster: Cluster) -> None:
    setup_items(cluster, [(1, "a"), (2, "b")])
    cluster.ok("SELECT rowbranch.create_branch('f1');")
    cluster.ok("INSERT INTO items VALUES (3, 'main-later'); UPDATE items SET val = 'A' WHERE id = 1;")
    expect_equal(cluster.items("f1"), [(1, "a"), (2, "b")], "f1 does not see main changes made after it was created")
    cluster.ok("UPDATE items SET val = 'f1' WHERE id = 2;", "f1")
    cluster.ok("SELECT rowbranch.create_branch('f2', 'f1');")
    expect_equal(cluster.items("f2"), [(1, "a"), (2, "f1")], "f2 starts from f1 as it was")
    cluster.ok("INSERT INTO items VALUES (7, 'f1-later');", "f1")
    expect_equal(cluster.items("f2"), [(1, "a"), (2, "f1")], "f2 does not see f1 changes made after it was created")
    cluster.ok("DELETE FROM items WHERE id = 1;", "f2")
    expect_equal(cluster.items("f1"), [(1, "a"), (2, "f1"), (7, "f1-later")], "f1 does not see f2 changes")
    expect_equal(cluster.items(), [(1, "A"), (2, "b"), (3, "main-later")], "main does not see f1 or f2 changes")


def check_keys(cluster: Cluster) -> None:
    setup_items(cluster, [(key, f"v{key}") for key in range(1, 5001)])
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.fails("INSERT INTO items VALUES (2, 'dup');", "23505", "f")
    cluster.fails("UPDATE items SET id = 3 WHERE id = 1;", "23505", "f")
    cluster.ok("INSERT INTO items VALUES (6000, 'in-f');", "f")
    cluster.ok("INSERT INTO items VALUES (6000, 'in-main');")
    cluster.ok("UPDATE items SET val = 'f-2500' WHERE id = 2500;", "f")
    lookup = "SET enable_seqscan = off; SET enable_bitmapscan = off; SELECT val FROM items WHERE id = {0};"
    expect_equal(cluster.ok(lookup.format(6000), "f"), [["in-f"]], "key lookup on f")
    expect_equal(cluster.ok(lookup.format(6000)), [["in-main"]], "key lookup on main")
    expect_equal(cluster.ok(lookup.format(2500), "f"), [["f-2500"]], "updated key on f")
    expect_equal(cluster.ok(lookup.format(2500)), [["v2500"]], "same key on main")
    expect_equal(cluster.ok("SELECT count(*) FROM items WHERE id BETWEEN 2000 AND 2999;", "f"), [["1000"]], "range count on f")
    cluster.ok("UPDATE items SET id = 7000 WHERE id = 1;", "f")
    expect_equal(cluster.ok(lookup.format(7000), "f"), [["v1"]], "moved key on f")
    expect_equal(cluster.ok(lookup.format(1), "f"), [], "old key on f after the move")
    expect_equal(cluster.ok(lookup.format(1)), [["v1"]], "old key on main")


def check_rollback(cluster: Cluster) -> None:
    setup_items(cluster, [(1, "a"), (2, "b")])
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.ok("BEGIN; INSERT INTO items VALUES (3, 'c'); UPDATE items SET val = 'x' WHERE id = 1; DELETE FROM items WHERE id = 2; ROLLBACK;", "f")
    expect_equal(cluster.items("f"), [(1, "a"), (2, "b")], "f after a rolled back transaction")
    cluster.ok("BEGIN; INSERT INTO items VALUES (20, 'kept'); SAVEPOINT s; INSERT INTO items VALUES (21, 'dropped'); "
               "UPDATE items SET val = 'dropped' WHERE id = 1; ROLLBACK TO SAVEPOINT s; COMMIT;", "f")
    expect_equal(cluster.items("f"), [(1, "a"), (2, "b"), (20, "kept")], "f after rolling back to a savepoint")
    cluster.fails("BEGIN; INSERT INTO items VALUES (30, 'x'); INSERT INTO items VALUES (1, 'dup'); COMMIT;", "23505", "f")
    expect_equal(cluster.items("f"), [(1, "a"), (2, "b"), (20, "kept")], "f after a transaction that failed")
    expect_equal(cluster.items(), [(1, "a"), (2, "b")], "main after all of it")


def check_recovery(cluster: Cluster) -> None:
    setup_items(cluster, [(1, "a"), (2, "b")])
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.ok("INSERT INTO items VALUES (3, 'f3'); UPDATE items SET val = 'fb' WHERE id = 2;", "f")
    cluster.ok("DELETE FROM items WHERE id = 1; INSERT INTO items VALUES (4, 'm4');")
    pending = cluster.background("BEGIN;\nINSERT INTO items VALUES (77, 'uncommitted');\nSELECT pg_sleep(60);\nCOMMIT;\n", "f")
    time.sleep(1.5)
    cluster.crash_and_restart()
    pending.kill()
    pending.communicate()
    expect_equal(cluster.items("f"), [(1, "a"), (2, "fb"), (3, "f3")], "f after crash recovery")
    expect_equal(cluster.items(), [(2, "b"), (4, "m4")], "main after crash recovery")
    cluster.ok("INSERT INTO items VALUES (5, 'after');", "f")
    expect_equal(cluster.items("f"), [(1, "a"), (2, "fb"), (3, "f3"), (5, "after")], "f accepts writes after recovery")


def diff_rows(cluster: Cluster, branch: str) -> list[tuple]:
    rows = cluster.ok(f"SELECT tbl::text, pk::text, op, coalesce(old_row::text, 'null'), coalesce(new_row::text, 'null') "
                      f"FROM rowbranch.diff('{branch}') ORDER BY pk::text;")
    return sorted((tbl, json.loads(pk)["id"], op, json.loads(old), json.loads(new)) for tbl, pk, op, old, new in rows)


def check_diff(cluster: Cluster) -> None:
    setup_items(cluster, [(1, "a"), (2, "b"), (3, "c")])
    cluster.ok("SELECT rowbranch.create_branch('f');")
    expect_equal(diff_rows(cluster, "f"), [], "diff of an unchanged branch")
    cluster.ok("UPDATE items SET val = 'B' WHERE id = 2; DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (4, 'd');", "f")
    cluster.ok("UPDATE items SET val = 'main' WHERE id = 1; INSERT INTO items VALUES (9, 'm');")
    expect_equal(diff_rows(cluster, "f"), [
        ("items", 2, "update", {"id": 2, "val": "b"}, {"id": 2, "val": "B"}),
        ("items", 3, "delete", {"id": 3, "val": "c"}, None),
        ("items", 4, "insert", None, {"id": 4, "val": "d"}),
    ], "diff of f")
    cluster.ok("UPDATE items SET val = 'c' WHERE id = 2; INSERT INTO items VALUES (5, 'e'); DELETE FROM items WHERE id = 5;", "f")
    expect_equal(diff_rows(cluster, "f"), [
        ("items", 2, "update", {"id": 2, "val": "b"}, {"id": 2, "val": "c"}),
        ("items", 3, "delete", {"id": 3, "val": "c"}, None),
        ("items", 4, "insert", None, {"id": 4, "val": "d"}),
    ], "diff of f after more writes, where row 5 came and went")
    cluster.fails("SELECT * FROM rowbranch.diff('nope');", "RB404")


def check_merge(cluster: Cluster) -> None:
    setup_items(cluster, [(1, "a"), (2, "b"), (3, "c")])
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE items SET val = 'B' WHERE id = 2; DELETE FROM items WHERE id = 3; INSERT INTO items VALUES (4, 'd');", "f")
    cluster.ok("UPDATE items SET val = 'A' WHERE id = 1;")
    expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["3"]], "rows applied by the first merge")
    expect_equal(cluster.items(), [(1, "A"), (2, "B"), (4, "d")], "main after the first merge")
    expect_equal(cluster.items("f"), [(1, "A"), (2, "B"), (4, "d")], "f is reset to main after the merge")
    expect_equal(diff_rows(cluster, "f"), [], "diff of f right after the merge")
    cluster.ok("UPDATE items SET val = 'D' WHERE id = 4;", "f")
    cluster.ok("INSERT INTO items VALUES (5, 'e');")
    expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["1"]], "rows applied by the second merge")
    expect_equal(cluster.items(), [(1, "A"), (2, "B"), (4, "D"), (5, "e")], "main after the second merge")
    cluster.ok("SELECT rowbranch.create_branch('g', 'f');")
    cluster.ok("INSERT INTO items VALUES (6, 'g');", "g")
    expect_equal(cluster.ok("SELECT rowbranch.merge('g');"), [["1"]], "rows applied when merging g into f")
    expect_equal(cluster.items("f"), [(1, "A"), (2, "B"), (4, "D"), (5, "e"), (6, "g")], "f after merging g")
    expect_equal(cluster.items(), [(1, "A"), (2, "B"), (4, "D"), (5, "e")], "main is untouched by merging g into f")


def check_conflict(cluster: Cluster) -> None:
    setup_items(cluster, [(1, "a"), (2, "b"), (3, "c")])
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE items SET val = 'x' WHERE id = 2; INSERT INTO items VALUES (4, 'd'); DELETE FROM items WHERE id = 3;", "f")
    cluster.ok("UPDATE items SET val = 'y' WHERE id = 2; UPDATE items SET val = 'C' WHERE id = 3;")
    cluster.fails("SELECT rowbranch.merge('f');", "RB409")
    expect_equal(cluster.items(), [(1, "a"), (2, "y"), (3, "C")], "main after the refused merge")
    expect_equal(cluster.items("f"), [(1, "a"), (2, "x"), (4, "d")], "f after the refused merge")
    rows = cluster.ok("SELECT tbl::text, pk::text, coalesce(base_row::text, 'null'), coalesce(branch_row::text, 'null'), "
                      "coalesce(parent_row::text, 'null') FROM rowbranch.conflicts('f');")
    found = sorted((tbl, json.loads(pk)["id"], json.loads(base), json.loads(mine), json.loads(theirs)) for tbl, pk, base, mine, theirs in rows)
    expect_equal(found, [
        ("items", 2, {"id": 2, "val": "b"}, {"id": 2, "val": "x"}, {"id": 2, "val": "y"}),
        ("items", 3, {"id": 3, "val": "c"}, None, {"id": 3, "val": "C"}),
    ], "conflicts of f")
    cluster.ok("UPDATE items SET val = 'y' WHERE id = 2; INSERT INTO items VALUES (3, 'C');", "f")
    expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.conflicts('f');"), [["0"]], "conflicts after f takes main's values")
    expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["3"]], "rows applied once the conflicts are gone")
    expect_equal(cluster.items(), [(1, "a"), (2, "y"), (3, "C"), (4, "d")], "main after the merge")


def check_lifecycle(cluster: Cluster) -> None:
    setup_items(cluster, [(1, "a")])
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.fails("SELECT rowbranch.create_branch('f');", "RB400")
    cluster.fails("SELECT rowbranch.create_branch('g', 'nope');", "RB404")
    cluster.ok("SELECT rowbranch.create_branch('child', 'f');")
    cluster.fails("SELECT rowbranch.drop_branch('f');", "RB400")
    cluster.fails("SELECT rowbranch.drop_branch('nope');", "RB404")
    cluster.fails("SELECT rowbranch.merge('main');", "RB400")
    cluster.fails("SELECT rowbranch.merge('nope');", "RB404")
    cluster.ok("CREATE TABLE later (id int PRIMARY KEY, v text);")
    cluster.fails("SELECT rowbranch.enable('later');", "RB400")
    expect_equal(cluster.ok("SELECT name, coalesce(parent, '-') FROM rowbranch.branches() ORDER BY name;"),
                 [["child", "f"], ["f", "main"], ["main", "-"]], "branch list")
    cluster.ok("SELECT rowbranch.drop_branch('child'); SELECT rowbranch.drop_branch('f');")
    expect_equal(cluster.ok("SELECT name FROM rowbranch.branches();"), [["main"]], "branch list after dropping")
    cluster.fails("SELECT rowbranch.drop_branch('main');", "RB400")
    cluster.fails("SELECT * FROM items;", "RB404", "f")
    cluster.ok("CREATE TABLE nokey (v text);")
    cluster.fails("SELECT rowbranch.enable('nokey');", "RB400")
    cluster.ok("SELECT rowbranch.enable('later'); INSERT INTO later VALUES (1, 'x');")
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE later SET v = 'y' WHERE id = 1; INSERT INTO items VALUES (2, 'b');", "f")
    expect_equal(cluster.ok("SELECT rowbranch.merge('f');"), [["2"]], "rows applied across two tables")
    expect_equal(cluster.ok("SELECT id, v FROM later;"), [["1", "y"]], "second table on main after the merge")
    expect_equal(cluster.items(), [(1, "a"), (2, "b")], "first table on main after the merge")


def check_model(cluster: Cluster) -> None:
    spec = importlib.util.spec_from_file_location("rb_model", LIB / "model.py")
    model_module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(model_module)
    setup_items(cluster, [])
    for seed in (1, 2, 3):
        run_model(cluster, model_module, seed)


def run_model(cluster: Cluster, model_module: object, seed: int) -> None:
    rng = random.Random(seed)
    model = model_module.Model()
    prefix = f"s{seed}_"
    for child in [row[0] for row in cluster.ok("SELECT name FROM rowbranch.branches() WHERE parent = 'main';")]:
        drop_tree(cluster, child)
    cluster.ok("DELETE FROM items;")
    created = 0
    outcomes: dict[str, int] = {}
    for step in range(150):
        names = sorted(model.branches)
        op = rng.choices(["insert", "update", "delete", "create", "merge", "drop"], [30, 25, 15, 10, 14, 6])[0]
        branch = rng.choice(names)
        key, value = rng.randint(1, 15), f"{seed}-{step}"
        if op == "insert":
            sql, call = f"INSERT INTO items VALUES ({key}, '{value}');", lambda: model.insert(branch, key, value)
        elif op == "update":
            sql, call = f"UPDATE items SET val = '{value}' WHERE id = {key};", lambda: model.update(branch, key, value)
        elif op == "delete":
            sql, call = f"DELETE FROM items WHERE id = {key};", lambda: model.delete(branch, key)
        elif op == "create":
            created += 1
            new_name = f"{prefix}{created}"
            sql, call = f"SELECT rowbranch.create_branch('{new_name}', '{branch}');", lambda: model.create_branch(new_name, branch)
        elif op == "merge":
            sql, call = f"SELECT rowbranch.merge('{branch}');", lambda: model.merge(branch)
        else:
            sql, call = f"SELECT rowbranch.drop_branch('{branch}');", lambda: model.drop_branch(branch)
        target = branch if op in ("insert", "update", "delete") else None
        expected_error, expected_rows = None, None
        try:
            returned = call()
            if op == "merge":
                expected_rows = [[str(returned)]]
        except model_module.BranchError as error:
            expected_error = error.code
        statement = cluster.run(sql, target)
        outcome = f"{op} {expected_error or 'ok'}"
        outcomes[outcome] = outcomes.get(outcome, 0) + 1
        context = f"seed {seed} step {step}: {op} on {branch} (key {key})"
        expect_equal(statement.error, expected_error, f"{context}, SQLSTATE")
        if expected_rows is not None:
            expect_equal(statement.rows, expected_rows, f"{context}, merge result")
        if op in ("create", "merge", "drop") or step % 10 == 9:
            for name in sorted(model.branches):
                expect_equal(cluster.items(name), model.contents(name), f"{context}, contents of {name}")
            expect_equal(sorted(existing_branches(cluster)), sorted(model.branches), f"{context}, branch list")
    print(f"seed {seed}: " + ", ".join(f"{name} {count}" for name, count in sorted(outcomes.items())))


def existing_branches(cluster: Cluster) -> list[str]:
    return [row[0] for row in cluster.ok("SELECT name FROM rowbranch.branches();")]


def drop_tree(cluster: Cluster, name: str) -> None:
    for child in [row[0] for row in cluster.ok(f"SELECT name FROM rowbranch.branches() WHERE parent = '{name}';")]:
        drop_tree(cluster, child)
    cluster.ok(f"SELECT rowbranch.drop_branch('{name}');")


def timed(cluster: Cluster, sql: str, branch: str | None = None) -> float:
    quoted = sql.replace("'", "''")
    rows = cluster.ok("CREATE FUNCTION pg_temp.timed(q text) RETURNS float8 LANGUAGE plpgsql AS $$ "
                      "DECLARE t timestamptz := clock_timestamp(); BEGIN EXECUTE q; "
                      "RETURN extract(epoch FROM clock_timestamp() - t) * 1000; END $$;\n"
                      f"SELECT pg_temp.timed('{quoted}');", branch)
    return float(rows[-1][0])


def check_create_cost(cluster: Cluster) -> None:
    setup_items(cluster, [(key, f"v{key}") for key in range(1, 2001)])
    small = statistics.median(timed(cluster, f"SELECT rowbranch.create_branch('small{run}')") for run in range(3))
    cluster.ok("INSERT INTO items SELECT g, 'v' || g FROM generate_series(2001, 200000) g;")
    large = statistics.median(timed(cluster, f"SELECT rowbranch.create_branch('large{run}')") for run in range(3))
    expect_time(large <= max(3 * small, 5.0), f"create_branch took {large:.1f} ms with 200,000 rows against {small:.1f} ms with 2,000 rows "
                                         f"(target: at most 3 times, or under 5 ms)")


def check_write_cost(cluster: Cluster) -> None:
    setup_items(cluster, [])
    cluster.ok("INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 20000) g;\n"
               "CREATE TABLE plain (id int PRIMARY KEY, val text NOT NULL);\n"
               "INSERT INTO plain SELECT g, 'v' || g FROM generate_series(1, 20000) g;\n"
               "SELECT rowbranch.create_branch('f'); VACUUM ANALYZE;")
    plain = statistics.median(timed(cluster, "UPDATE plain SET val = val || 'x'") for _ in range(3))
    branched = statistics.median(timed(cluster, "UPDATE items SET val = val || 'x'", "f") for _ in range(3))
    expect_time(branched <= 3 * plain, f"updating 20,000 rows on a branch took {branched:.1f} ms against {plain:.1f} ms on a plain table "
                                  f"(target: at most 3 times)")


def check_selftest(cluster: Cluster) -> None:
    expect_equal(cluster.ok("SELECT 1;"), [["1"]], "a query on the judge cluster")
    spec = importlib.util.spec_from_file_location("rb_model", LIB / "model.py")
    model_module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(model_module)
    model = model_module.Model()
    model.insert("main", 1, "a")
    model.insert("main", 2, "b")
    model.create_branch("f")
    model.update("f", 1, "x")
    model.update("main", 1, "y")
    model.insert("f", 3, "c")
    try:
        model.merge("f")
        raise JudgeFailure("model merged a conflicting update")
    except model_module.BranchError as error:
        expect_equal(error.code, "RB409", "model conflict code")
    expect_equal(model.contents("main"), [(1, "y"), (2, "b")], "model main after a refused merge")
    model.update("f", 1, "y")
    expect_equal(model.merge("f"), 2, "model rows applied")
    expect_equal(model.contents("main"), [(1, "y"), (2, "b"), (3, "c")], "model main after the merge")
    expect_equal(model.contents("f"), model.contents("main"), "model branch reset after the merge")


CHECKS = {
    "isolation": check_isolation,
    "snapshot": check_snapshot,
    "keys": check_keys,
    "rollback": check_rollback,
    "recovery": check_recovery,
    "diff": check_diff,
    "merge": check_merge,
    "conflict": check_conflict,
    "lifecycle": check_lifecycle,
    "model": check_model,
    "create_cost": check_create_cost,
    "write_cost": check_write_cost,
    "selftest": check_selftest,
}


if __name__ == "__main__":
    sys.exit(main())
