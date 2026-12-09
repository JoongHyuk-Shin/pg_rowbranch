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
    except CheckFailure as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


class CheckFailure(Exception):
    pass


def expect(condition: bool, message: str) -> None:
    if not condition:
        raise CheckFailure(message)


def is_timing_compared() -> bool:
    return os.environ.get("PG_ROWBRANCH_TIMING") == "1"


def expect_time(condition: bool, message: str) -> None:
    problems: list[str] = []
    if not condition:
        time_problem(problems, message)
    expect(not problems, message)


def time_problem(problems: list[str], message: str) -> None:
    if is_timing_compared():
        problems.append(message)
    else:
        print(f"over its time target, not compared because PG_ROWBRANCH_TIMING is not 1: {message}", flush=True)


def expect_equal(actual: object, expected: object, what: str) -> None:
    expect(actual == expected, f"{what}: expected {expected!r}, got {actual!r}")


def install_root() -> Path:
    found = shutil.which(os.environ.get("PG_CONFIG") or "pg_config")
    if found is None:
        return Path("/nonexistent")
    asked = subprocess.run([found, "--bindir"], capture_output=True, text=True)
    return Path(asked.stdout.strip()).parent if asked.returncode == 0 else Path("/nonexistent")


def expect_not_shadowed(share: str, lib: str) -> None:
    for found in (Path(share) / "extension" / "pg_rowbranch.control", Path(lib) / "pg_rowbranch.so"):
        expect(not found.exists(), f"{found} exists, so the extension under test would be shadowed")


class Result:
    def __init__(self, rows: list[list[str]], error: str | None, stderr: str) -> None:
        self.rows = rows
        self.error = error
        self.stderr = stderr


class Cluster:
    def __init__(self, with_extension: bool) -> None:
        self.with_extension = with_extension
        self.root = Path(tempfile.mkdtemp(prefix="rb-check-"))
        self.pg = install_root()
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
        expect((self.pg / "bin" / "postgres").exists(), "PG_CONFIG must name the pg_config of a PostgreSQL 18 install")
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
                if path.suffix in (".control", ".sql"):
                    shutil.copy(path, extension_dir / path.name)
            return
        expect(Path("Makefile").exists(), "no Makefile at the repository root, so there is no extension to install")
        expect_not_shadowed(share, self.tool("pg_config", "--pkglibdir").strip())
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
            raise CheckFailure(f"psql failed without an SQLSTATE: {done.stderr[-1500:]}{self.server_log()}")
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
        keep_logs(self.root)
        shutil.rmtree(self.root, ignore_errors=True)


def keep_logs(root: Path) -> None:
    keep = os.environ.get("PG_ROWBRANCH_KEEP")
    if not keep:
        return
    Path(keep).mkdir(parents=True, exist_ok=True)
    for log in root.glob("*.log"):
        shutil.copy2(log, Path(keep) / f"{root.name}-{log.name}")


def setup_items(cluster: Cluster, rows: list[tuple[int, str]]) -> None:
    values = ", ".join(f"({key}, '{value}')" for key, value in rows)
    cluster.ok(f"CREATE EXTENSION pg_rowbranch;\n{ITEMS}\n" + (f"INSERT INTO items VALUES {values};\n" if rows else "")
               + "SELECT rowbranch.enable('items');")


def diff_rows(cluster: Cluster, branch: str) -> list[tuple]:
    rows = cluster.ok(f"SELECT tbl::text, pk::text, op, coalesce(old_row::text, 'null'), coalesce(new_row::text, 'null') "
                      f"FROM rowbranch.diff('{branch}') ORDER BY pk::text;")
    return sorted((tbl, json.loads(pk)["id"], op, json.loads(old), json.loads(new)) for tbl, pk, op, old, new in rows)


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
    expect_time(branched <= 2 * plain, f"updating 20,000 rows on a branch took {branched:.1f} ms against {plain:.1f} ms on a plain table "
                                  f"(target: at most 2 times)")


def check_selftest(cluster: Cluster) -> None:
    expect_equal(cluster.ok("SELECT 1;"), [["1"]], "a query on the check cluster")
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
        raise CheckFailure("model merged a conflicting update")
    except model_module.BranchError as error:
        expect_equal(error.code, "RB409", "model conflict code")
    expect_equal(model.contents("main"), [(1, "y"), (2, "b")], "model main after a refused merge")
    model.update("f", 1, "y")
    expect_equal(model.merge("f"), 2, "model rows applied")
    expect_equal(model.contents("main"), [(1, "y"), (2, "b"), (3, "c")], "model main after the merge")
    expect_equal(model.contents("f"), model.contents("main"), "model branch reset after the merge")


CHECKS = {
    "model": check_model,
    "create_cost": check_create_cost,
    "write_cost": check_write_cost,
    "selftest": check_selftest,
}


if __name__ == "__main__":
    sys.exit(main())
