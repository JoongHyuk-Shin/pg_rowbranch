import hashlib
import os
import re
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path
from typing import Callable

REPO = Path(__file__).resolve().parents[2]
PG_CONFIG = shutil.which(os.environ.get("PG_CONFIG") or "pg_config")
PG = Path(subprocess.run([PG_CONFIG, "--bindir"], capture_output=True, text=True).stdout.strip()).parent if PG_CONFIG else Path("/nonexistent")
WORK = REPO / "tmp" / "runner-test"
SKIPPED = {".git", "tmp", "test", "results", "tmp_check", "output_iso", "log"}
CASES: dict[str, Callable[[Path], None]] = {}

PLAIN_SQL = """\\set VERBOSITY sqlstate
SET client_min_messages = warning;
CREATE EXTENSION pg_rowbranch;
CREATE TABLE t (id int PRIMARY KEY, v text);
INSERT INTO t VALUES (1, 'a');
SELECT v FROM t ORDER BY id;
DROP TABLE t;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
"""

CONTROL_SQL = """\\set VERBOSITY sqlstate
SET client_min_messages = warning;
-- a comment line
CREATE TABLE t (
  id int PRIMARY KEY,
  v text
);
CREATE FUNCTION add_one(i int) RETURNS int LANGUAGE plpgsql AS $$
BEGIN
  RETURN i + 1;
END
$$;
\\set answer 41
SELECT add_one(:answer);
SELECT 1 / 0;
COPY t FROM STDIN;
1\ta
2\tb
\\.
COPY t FROM STDIN WITH (FORMAT csv);
3,c
\\.
CREATE TEMP TABLE scratch (x int);
INSERT INTO scratch VALUES (1);
DROP TABLE scratch;
\\c
SET client_min_messages = warning;
SELECT id, v FROM t ORDER BY id;
DROP FUNCTION add_one(int);
DROP TABLE t;
"""

PLAIN_SPEC = """setup { CREATE TABLE t (id int PRIMARY KEY, v int); INSERT INTO t VALUES (1, 0); }
teardown { DROP TABLE t; }
session s1
step s1u { UPDATE t SET v = 1 WHERE id = 1; }
session s2
step s2r { SELECT v FROM t WHERE id = 1; }
permutation s1u s2r
"""

TINY_CHECK = """#!/bin/bash
exec python3 -I -c 'import sys; sys.path.insert(0, "test/checks/lib"); import rb; cluster = rb.Cluster(with_extension=True); cluster.open(); cluster.close(); print("PASS tiny")'
"""

TAP = """use strict;
use warnings;
use PostgreSQL::Test::Cluster;
use Test::More;
my $node = PostgreSQL::Test::Cluster->new('main');
$node->init(extra => ['--no-locale', '--encoding=UTF8']);
$node->append_conf('postgresql.conf', "shared_preload_libraries = 'pg_rowbranch'");
$node->start;
$node->safe_psql('postgres', 'CREATE EXTENSION pg_rowbranch');
is($node->safe_psql('postgres', 'SELECT 1'), '{answer}', 'one');
$node->stop;
done_testing();
"""


def main(argv: list[str]) -> int:
    if not (PG / "bin" / "postgres").exists():
        print("PG_CONFIG must name the pg_config of a PostgreSQL 18 install")
        return 2
    wanted = argv or list(CASES)
    unknown = [name for name in wanted if name not in CASES]
    if unknown:
        print(f"no case named {', '.join(unknown)}")
        return 2
    base = prepare_base()
    failed = []
    for name in wanted:
        tree = WORK / name
        shutil.rmtree(tree, ignore_errors=True)
        shutil.copytree(base, tree, symlinks=True)
        try:
            CASES[name](tree)
            print(f"PASS {name}", flush=True)
            shutil.rmtree(tree, ignore_errors=True)
        except AssertionError as failure:
            print(f"FAIL {name}: {failure}", flush=True)
            failed.append(name)
    print(f"{len(wanted) - len(failed)} of {len(wanted)} cases passed")
    return 1 if failed else 0


def prepare_base() -> Path:
    base = WORK / "base"
    shutil.rmtree(base, ignore_errors=True)
    WORK.mkdir(parents=True, exist_ok=True)
    shutil.copytree(REPO, base, symlinks=True, ignore=lambda folder, names: SKIPPED if Path(folder) == REPO else set())
    (base / "test").mkdir()
    shutil.copy2(REPO / "test" / "run.sh", base / "test" / "run.sh")
    shutil.copytree(REPO / "test" / "runner", base / "test" / "runner", ignore=shutil.ignore_patterns("__pycache__"))
    (base / "test" / "suite").write_text("")
    subprocess.run(["make", "-s", "-j4", f"PG_CONFIG={PG / 'bin' / 'pg_config'}"], cwd=base, check=True, capture_output=True)
    return base


def case(function: Callable[[Path], None]) -> Callable[[Path], None]:
    CASES[function.__name__] = function
    return function


def sandbox(tree: Path, argv: list[str], pg: Path = PG, env: dict[str, str] | None = None, hidden: tuple[str, ...] = (),
            program: tuple[str, ...] = ("bash", "test/run.sh")) -> tuple[int, str]:
    done = subprocess.run(sandbox_command(tree, argv, pg, env or {}, hidden, program), capture_output=True, text=True, timeout=3600)
    return done.returncode, done.stdout + done.stderr


def sandbox_command(tree: Path, argv: list[str], pg: Path, env: dict[str, str], hidden: tuple[str, ...] = (),
                    program: tuple[str, ...] = ("bash", "test/run.sh")) -> list[str]:
    home = os.environ.get("HOME", "/tmp")
    return ["env", "-i", "PATH=/usr/bin:/bin", f"HOME={home}", f"PG_CONFIG={PG / 'bin' / 'pg_config'}", "TMPDIR=/tmp", "LANG=C.UTF-8",
            *[f"{key}={value}" for key, value in env.items()],
            "bwrap", "--unshare-all", "--die-with-parent", "--ro-bind", "/usr", "/usr", "--ro-bind", "/etc", "/etc",
            *[part for path in hidden for part in ("--ro-bind", "/dev/null", path)],
            "--symlink", "usr/lib", "/lib", "--symlink", "usr/lib64", "/lib64", "--symlink", "usr/bin", "/bin",
            "--symlink", "usr/sbin", "/sbin", "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp", "--tmpfs", home,
            "--ro-bind", str(pg), str(PG), "--bind", str(tree), str(tree), "--chdir", str(tree), *program, *argv]


def write(tree: Path, path: str, text: str) -> None:
    target = tree / path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(text)


def add_sql(tree: Path, name: str, sql: str, env: dict[str, str] | None = None) -> str:
    write(tree, f"test/sql/{name}.sql", sql)
    code, output = sandbox(tree, ["--show", name], env=env)
    assert code == 0, f"--show {name} exited {code}: {output[-1500:]}"
    shown = "".join(line + "\n" for line in output.splitlines() if not line.startswith("LEFT "))
    write(tree, f"test/expected/{name}.out", shown)
    return shown


def add_spec(tree: Path, name: str, spec: str) -> str:
    write(tree, f"test/specs/{name}.spec", spec)
    code, output = sandbox(tree, ["--show", name])
    assert code == 0, f"--show {name} exited {code}: {output[-1500:]}"
    write(tree, f"test/expected/{name}.out", output)
    return output


def lines(output: str) -> list[str]:
    return output.splitlines()


def expect(code: int, output: str, wanted: int, *present: str) -> None:
    assert code == wanted, f"exit {code}, wanted {wanted}: {output[-2500:]}"
    for line in present:
        assert line in lines(output), f"no line {line!r} in: {output[-2500:]}"


def expect_malformed(tree: Path, name: str, *fragments: str) -> None:
    code, output = sandbox(tree, [name])
    expect(code, output, 2)
    found = [line for line in lines(output) if line.startswith(f"MALFORMED {name}") or line.startswith("MALFORMED test/")]
    assert found, f"no MALFORMED line: {output[-2000:]}"
    for fragment in fragments:
        assert fragment in output, f"{fragment!r} not in: {output[-2000:]}"


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


@case
def sql_passes_and_fails(tree: Path) -> None:
    shown = add_sql(tree, "plain", PLAIN_SQL)
    expect(*sandbox(tree, ["plain"]), 0)
    write(tree, "test/expected/plain.out", shown.replace(" a\n", " b\n"))
    code, output = sandbox(tree, ["plain"])
    expect(code, output, 1, "FAIL plain")
    assert "+++ " in output and "ready to accept connections" in output, output[-2000:]
    assert (tree / "tmp" / "test-out" / "plain" / "regression.diffs").is_file()


@case
def servers_run_without_autovacuum(tree: Path) -> None:
    shown = add_sql(tree, "settings", "SHOW autovacuum;\n")
    assert " off\n" in shown, shown
    expect(*sandbox(tree, ["settings"]), 0)
    expect(*sandbox(tree, ["--outside"]), 0)
    write(tree, "test/t/settings_tap.pl", TAP.replace("SELECT 1", "SHOW autovacuum").replace("{answer}", "off"))
    expect(*sandbox(tree, ["settings_tap"]), 0)


@case
def spec_passes_and_fails(tree: Path) -> None:
    shown = add_spec(tree, "order", PLAIN_SPEC)
    expect(*sandbox(tree, ["order"]), 0)
    write(tree, "test/expected/order.out", shown.replace("1\n", "7\n"))
    expect(*sandbox(tree, ["order"]), 1, "FAIL order")


@case
def tap_passes_and_fails(tree: Path) -> None:
    write(tree, "test/t/restart.pl", TAP.replace("{answer}", "1"))
    expect(*sandbox(tree, ["restart"]), 0)
    assert not (tree / "tmp_check").exists() and not (tree / "log").exists(), "a TAP run left tmp_check/ or log/ in the repository"
    write(tree, "test/t/restart.pl", TAP.replace("{answer}", "2"))
    expect(*sandbox(tree, ["restart"]), 1, "FAIL restart")


@case
def python_name_passes_and_fails(tree: Path) -> None:
    shutil.copytree(REPO / "test" / "checks" / "lib", tree / "test" / "checks" / "lib", ignore=shutil.ignore_patterns("__pycache__"))
    write(tree, "test/checks/tiny.sh", TINY_CHECK)
    write(tree, "test/checks/broken.sh", "echo 'FAIL broken: on purpose'\nexit 1\n")
    expect(*sandbox(tree, ["tiny"]), 0, "PASS tiny")
    expect(*sandbox(tree, ["broken"]), 1, "FAIL broken: on purpose", "FAIL broken")
    assert not (tree / "tmp" / "test-out" / "tiny").exists()


@case
def failed_check_keeps_its_server_log(tree: Path) -> None:
    shutil.copytree(REPO / "test" / "checks" / "lib", tree / "test" / "checks" / "lib", ignore=shutil.ignore_patterns("__pycache__"))
    for name, server in (("cluster_log", "import rb; cluster = rb.Cluster(with_extension=True); cluster.open(); cluster.close()"),
                         ("timing_log", "import rb_timing as timing; server = timing.Server(timing.install(), timing.PORT); server.start(); server.stop()")):
        write(tree, f"test/checks/{name}.sh", f"python3 -I -c 'import sys; sys.path.insert(0, \"test/checks/lib\"); {server}'\n"
                                              f"echo 'FAIL {name}: on purpose'\nexit 1\n")
        expect(*sandbox(tree, [name]), 1, f"FAIL {name}")
        kept = list((tree / "tmp" / "test-out" / name).glob("*server.log"))
        assert len(kept) == 1 and "ready to accept connections" in kept[0].read_text(), kept


@case
def python_name_cannot_overwrite_the_tools(tree: Path) -> None:
    shutil.copytree(REPO / "test" / "checks" / "lib", tree / "test" / "checks" / "lib", ignore=shutil.ignore_patterns("__pycache__"))
    write(tree, "test/checks/tiny.sh", TINY_CHECK)
    add_overwrite_rule(tree)
    before = digest(PG / "bin" / "psql")
    expect(*sandbox(tree, ["tiny"]), 1, "FAIL tiny")
    assert digest(PG / "bin" / "psql") == before


@case
def sql_name_cannot_overwrite_the_tools(tree: Path) -> None:
    add_sql(tree, "plain", PLAIN_SQL)
    add_overwrite_rule(tree)
    before = digest(PG / "bin" / "psql")
    code, output = sandbox(tree, ["plain"])
    expect(code, output, 1, "FAIL plain")
    assert "make install failed" in output, output[-2000:]
    assert digest(PG / "bin" / "psql") == before


def add_overwrite_rule(tree: Path) -> None:
    makefile = tree / "Makefile"
    makefile.write_text(makefile.read_text() + "\ninstall: overwrite\noverwrite:\n\tcp /bin/true $(shell $(PG_CONFIG) --bindir)/psql\n")


@case
def unknown_name(tree: Path) -> None:
    expect(*sandbox(tree, ["nosuch"]), 2, "MALFORMED nosuch: no test named nosuch")


@case
def name_in_two_forms(tree: Path) -> None:
    add_sql(tree, "twice", PLAIN_SQL)
    write(tree, "test/specs/twice.spec", PLAIN_SPEC)
    code, output = sandbox(tree, ["--list"])
    expect(code, output, 2, "MALFORMED test/: twice is in both sql/ and specs/")


@case
def missing_expected(tree: Path) -> None:
    write(tree, "test/sql/lonely.sql", PLAIN_SQL)
    expect(*sandbox(tree, ["lonely"]), 2, "MALFORMED test/: sql/lonely.sql has no expected/lonely.out")


@case
def stray_files(tree: Path) -> None:
    add_sql(tree, "plain", PLAIN_SQL)
    strays = {"test/resultmap": "MALFORMED test/: resultmap is not one of",
              "test/expected/nobody.out": "MALFORMED test/: expected/nobody.out has no sql/nobody.sql or specs/nobody.spec",
              "test/expected/plain_1.out": "MALFORMED test/: expected/plain_1.out has no sql/plain_1.sql or specs/plain_1.spec",
              "test/foo.txt": "MALFORMED test/: foo.txt is not one of",
              "test/sql/plain_2.sql": "MALFORMED test/: sql/plain_2.sql: a name is letters, digits and _ and does not end in _<digits>"}
    for path, line in strays.items():
        write(tree, path, "x\n")
        code, output = sandbox(tree, ["plain"])
        assert code == 2 and any(found.startswith(line) for found in lines(output)), f"{path}: exit {code}: {output[-1500:]}"
        (tree / path).unlink()
    expect(*sandbox(tree, ["plain"]), 0)


@case
def echo_rules(tree: Path) -> None:
    shown = add_sql(tree, "plain", PLAIN_SQL)
    write(tree, "test/sql/plain.sql", "\\set ECHO none\n" + PLAIN_SQL)
    write(tree, "test/expected/plain.out", "\\set ECHO none\n" + shown)
    expect_malformed(tree, "plain", "is not allowed")
    write(tree, "test/sql/plain.sql", PLAIN_SQL.replace("DROP TABLE t;", "COPY t FROM STDIN\nWITH (FORMAT csv);\n2,b\n\\.\nDROP TABLE t;"))
    expect_malformed(tree, "plain", "a COPY statement is written on one line ending in ;")
    write(tree, "test/sql/plain.sql", PLAIN_SQL.replace("SET client_min_messages", "-- quiet\nSET client_min_messages"))
    write(tree, "test/expected/plain.out", shown)
    expect_malformed(tree, "plain", "lacks the echoed line '-- quiet'")


@case
def perl_that_does_not_compile(tree: Path) -> None:
    write(tree, "test/t/broken.pl", "use strict;\nmy $x = ;\n")
    expect_malformed(tree, "broken", "perl -c failed")


@case
def spec_that_does_not_parse(tree: Path) -> None:
    write(tree, "test/specs/garbled.spec", "@\n" + PLAIN_SPEC)
    write(tree, "test/expected/garbled.out", "Parsed test spec with 2 sessions\n")
    expect_malformed(tree, "garbled", "isolationtester did not parse specs/garbled.spec")
    code, output = sandbox(tree, ["--show", "garbled"])
    expect(code, output, 2, "MALFORMED garbled: isolationtester did not parse specs/garbled.spec")


@case
def files_that_are_not_utf8(tree: Path) -> None:
    shown = add_sql(tree, "plain", PLAIN_SQL)
    (tree / "test" / "sql" / "plain.sql").write_bytes(PLAIN_SQL.replace("'a'", "'\xe9'").encode("latin-1"))
    expect_malformed(tree, "plain", "sql/plain.sql is not UTF-8")
    write(tree, "test/sql/plain.sql", PLAIN_SQL)
    (tree / "test" / "expected" / "plain.out").write_bytes(shown.replace(" a\n", " \xe9\n").encode("latin-1"))
    expect_malformed(tree, "plain", "expected/plain.out is not UTF-8")
    shown = add_spec(tree, "order", PLAIN_SPEC)
    (tree / "test" / "expected" / "order.out").write_bytes(shown.encode() + b"\xff\n")
    expect_malformed(tree, "order", "expected/order.out is not UTF-8")


@case
def missing_tools_are_broken(tree: Path) -> None:
    add_sql(tree, "plain", PLAIN_SQL)
    shown = (tree / "test" / "expected" / "plain.out").read_text()
    write(tree, "test/expected/plain.out", shown.replace(" a\n", " b\n"))
    write(tree, "test/t/restart.pl", TAP.replace("{answer}", "1"))
    partial = WORK / "pg-partial"
    for removed, names, wanted in (("bin/pg_config", ["plain"], "BROKEN: PG_CONFIG"), ("bin/pgbench", ["plain"], "BROKEN: the install of PG_CONFIG"),
                                   ("lib/postgresql/pgxs/src/test/perl/PostgreSQL/Test/Cluster.pm", ["plain", "restart"],
                                    "BROKEN: the Perl module PostgreSQL::Test::Cluster is missing")):
        shutil.rmtree(partial, ignore_errors=True)
        shutil.copytree(PG, partial, symlinks=True)
        (partial / removed).unlink()
        try:
            code, output = sandbox(tree, names, pg=partial)
            assert code == 3 and any(line.startswith(wanted) for line in lines(output)), f"without {removed}: exit {code}: {output[-1500:]}"
        finally:
            shutil.rmtree(partial, ignore_errors=True)
    for tool in ("make", "perl", "prove"):
        code, output = sandbox(tree, ["plain"], hidden=(f"/usr/bin/{tool}",))
        assert code == 3 and any(line.startswith("BROKEN: /usr/bin:/bin lacks") and tool in line for line in lines(output)), f"without {tool}: exit {code}: {output[-1500:]}"


@case
def pg_config_from_path(tree: Path) -> None:
    add_sql(tree, "plain", PLAIN_SQL)
    expect(*sandbox(tree, ["plain"], env={"PG_CONFIG": "", "PATH": f"{PG / 'bin'}:/usr/bin:/bin"}), 0)
    code, output = sandbox(tree, ["plain"], env={"PG_CONFIG": "/nonexistent/pg_config"})
    assert code == 3 and any(line.startswith("BROKEN: PG_CONFIG (/nonexistent/pg_config)") for line in lines(output)), f"exit {code}: {output[-1500:]}"


@case
def same_name_twice(tree: Path) -> None:
    write(tree, "test/t/restart.pl", TAP.replace("{answer}", "1"))
    add_sql(tree, "plain", PLAIN_SQL)
    expect(*sandbox(tree, ["restart", "plain", "restart", "plain"]), 0)


@case
def leftovers(tree: Path) -> None:
    shapes = {"type": ("CREATE TYPE mood AS ENUM ('a');", "type mood"),
              "cast": ("CREATE FUNCTION as_text(int) RETURNS text LANGUAGE sql AS 'SELECT ''x''';\n"
                       "CREATE CAST (int AS text) WITH FUNCTION as_text(int);", "cast from integer to text"),
              "role setting": ("ALTER ROLE CURRENT_USER SET work_mem = '1MB';", "setting work_mem=1MB"),
              "replication origin": ("SELECT pg_replication_origin_create('leak') IS NOT NULL;", "replication origin leak"),
              "name with a line break": ("CREATE TYPE \"two\nlines\" AS ENUM ('a');", "type \"two\nlines\"")}
    for label, (statement, fragment) in shapes.items():
        add_sql(tree, "left", "\\set VERBOSITY sqlstate\n" + statement + "\n")
        code, output = sandbox(tree, ["left"])
        assert code == 2 and "MALFORMED left: the test left behind" in output and fragment in output, f"{label}: exit {code}: {output[-1500:]}"
    add_sql(tree, "left", "\\set VERBOSITY sqlstate\nCREATE TYPE mood AS ENUM ('a');\n")
    write(tree, "test/expected/left.out", (tree / "test" / "expected" / "left.out").read_text() + "a line the test does not print\n")
    code, output = sandbox(tree, ["left"])
    assert code == 2 and "MALFORMED left: the test left behind" in output and "type mood" in output, f"failing and left: exit {code}: {output[-1500:]}"


@case
def server_ended_by_the_test_is_a_failure(tree: Path) -> None:
    ends = ("DO $$ BEGIN EXECUTE format('COPY (SELECT 1) TO PROGRAM %L', "
            "'kill -QUIT ' || split_part(pg_read_file('postmaster.pid'), E'\\n', 1)); END $$;\nSELECT 1;\n")
    write(tree, "test/sql/ends.sql", ends)
    write(tree, "test/expected/ends.out", ends)
    expect(*sandbox(tree, ["ends"]), 1, "FAIL ends")


@case
def server_process_crashed_by_the_test_is_a_failure(tree: Path) -> None:
    crashes = "DO $$ BEGIN EXECUTE format('COPY (SELECT 1) TO PROGRAM %L', 'kill -KILL ' || pg_backend_pid()); END $$;\nSELECT 1;\n"
    write(tree, "test/sql/crashes.sql", crashes)
    write(tree, "test/expected/crashes.out", crashes)
    expect(*sandbox(tree, ["crashes"]), 1, "FAIL crashes", "a server process crashed during the test")


@case
def extension_needs_its_schema_dropped(tree: Path) -> None:
    add_sql(tree, "plain", PLAIN_SQL)
    expect(*sandbox(tree, ["plain"]), 0)
    add_sql(tree, "plain", PLAIN_SQL.replace("DROP SCHEMA rowbranch;\n", ""))
    expect_malformed(tree, "plain", "schema rowbranch")


@case
def correct_sql_controls(tree: Path) -> None:
    shown = add_sql(tree, "control", CONTROL_SQL)
    assert "ERROR:  22012" in shown and "3 | c" in shown, shown
    expect(*sandbox(tree, ["control"]), 0)


@case
def second_name_malformed(tree: Path) -> None:
    add_sql(tree, "first", PLAIN_SQL)
    shown = add_sql(tree, "second", PLAIN_SQL)
    write(tree, "test/sql/second.sql", "\\set ECHO none\n" + PLAIN_SQL)
    write(tree, "test/expected/second.out", "\\set ECHO none\n" + shown)
    code, output = sandbox(tree, ["first", "second"])
    expect(code, output, 2)
    assert [line for line in lines(output) if line.startswith("MALFORMED")] == [line for line in lines(output) if line.startswith("MALFORMED second:")]
    write(tree, "test/expected/first.out", (tree / "test" / "expected" / "first.out").read_text().replace(" a\n", " z\n"))
    code, output = sandbox(tree, ["first", "second"])
    expect(code, output, 2, "FAIL first")


@case
def planted_isolation_output_does_not_pass(tree: Path) -> None:
    shown = add_spec(tree, "order", PLAIN_SPEC)
    write(tree, "planted.out", shown)
    write(tree, "test/expected/order.out", shown.replace("1\n", "7\n"))
    makefile = tree / "Makefile"
    makefile.write_text(makefile.read_text() + "\ninstall: plant\nplant:\n"
                        "\tfor d in $(DESTDIR)/.. $(DESTDIR)/../*/ $(DESTDIR)/../order; do mkdir -p $$d/expected; "
                        "cp planted.out $$d/expected/order.out; done\n")
    expect(*sandbox(tree, ["order"]), 1, "FAIL order")


@case
def extension_shadowed_by_the_install(tree: Path) -> None:
    add_sql(tree, "plain", PLAIN_SQL)
    shadowed = WORK / "pg-shadowed"
    shutil.rmtree(shadowed, ignore_errors=True)
    shutil.copytree(PG, shadowed, symlinks=True)
    (shadowed / "share" / "postgresql" / "extension" / "pg_rowbranch.control").write_text("")
    shutil.copytree(REPO / "test" / "checks" / "lib", tree / "test" / "checks" / "lib", ignore=shutil.ignore_patterns("__pycache__"))
    write(tree, "test/checks/tiny.sh", TINY_CHECK)
    try:
        for name in ("plain", "tiny"):
            code, output = sandbox(tree, [name], pg=shadowed)
            assert code == 3 and "pg_rowbranch.control exists, so the extension under test would be shadowed" in output, f"{name}: exit {code}: {output[-1500:]}"
        code, output = sandbox(tree, ["test/checks/tiny.sh"], pg=shadowed, program=("bash",))
        assert code == 1 and "pg_rowbranch.control exists, so the extension under test would be shadowed" in output, f"rb.Cluster: exit {code}: {output[-1500:]}"
    finally:
        shutil.rmtree(shadowed, ignore_errors=True)


@case
def list_and_forms(tree: Path) -> None:
    add_sql(tree, "plain", PLAIN_SQL)
    (tree / "test" / "specs").mkdir()
    for built in [*tree.glob("*.o"), *tree.glob("*.so")]:
        built.unlink()
    code, output = sandbox(tree, ["--list"])
    expect(code, output, 0)
    assert lines(output) == ["plain"], output
    assert not list(tree.glob("*.so")), "--list built the extension"
    assert not any((tree / "tmp" / "run").glob("*")), "--list left a run folder"
    code, output = sandbox(tree, ["--forms"])
    assert code == 0 and lines(output) == ["sql", "specs", "t", "checks"], output


@case
def show_without_expected(tree: Path) -> None:
    write(tree, "test/sql/fresh.sql", PLAIN_SQL)
    code, output = sandbox(tree, ["--show", "fresh"])
    expect(code, output, 0, "SELECT v FROM t ORDER BY id;", " a")


@case
def outside(tree: Path) -> None:
    add_sql(tree, "plain", PLAIN_SQL)
    add_spec(tree, "order", PLAIN_SPEC)
    write(tree, "test/t/restart.pl", TAP.replace("{answer}", "1"))
    write(tree, "test/suite", "plain\norder\nrestart\n")
    code, output = sandbox(tree, ["--outside"])
    expect(code, output, 0, "PASS --outside: 3 tests")
    makefile = tree / "Makefile"
    makefile.write_text("".join(line + "\n" for line in makefile.read_text().splitlines() if not line.startswith("REGRESS :=")))
    code, output = sandbox(tree, ["--outside"])
    assert code == 1 and "no passing line for plain" in output, f"exit {code}: {output[-1500:]}"


@case
def suite_stops_at_first_failure(tree: Path) -> None:
    shown = add_sql(tree, "good", PLAIN_SQL)
    add_sql(tree, "bad", PLAIN_SQL)
    write(tree, "test/expected/bad.out", shown.replace(" a\n", " b\n"))
    write(tree, "test/sql/later.sql", "\\set ECHO none\n")
    write(tree, "test/expected/later.out", "")
    write(tree, "test/suite", "good\nbad\nlater\n")
    code, output = sandbox(tree, [])
    expect(code, output, 1, "FAIL bad")
    assert "MALFORMED later" not in output, output[-1500:]


@case
def expected_at_the_root_is_ignored(tree: Path) -> None:
    shown = add_sql(tree, "plain", PLAIN_SQL)
    write(tree, "expected/plain.out", shown)
    write(tree, "test/expected/plain.out", shown.replace(" a\n", " b\n"))
    expect(*sandbox(tree, ["plain"]), 1, "FAIL plain")


@case
def timing_reaches_python(tree: Path) -> None:
    write(tree, "test/checks/timed.sh", "[ \"${PG_ROWBRANCH_TIMING:-}\" = 1 ] || { echo 'FAIL timed: PG_ROWBRANCH_TIMING is not 1'; exit 1; }\n")
    expect(*sandbox(tree, ["timed"]), 1, "FAIL timed")
    expect(*sandbox(tree, ["timed"], env={"PG_ROWBRANCH_TIMING": "1"}), 0)


@case
def servers_end_with_the_runner(tree: Path) -> None:
    add_sql(tree, "plain", PLAIN_SQL)
    expect(*sandbox(tree, ["plain"]), 0)
    assert not any((tree / "tmp" / "run").glob("*")), list((tree / "tmp" / "run").glob("*"))
    write(tree, "test/sql/slow.sql", "SELECT pg_sleep(60);\n")
    write(tree, "test/expected/slow.out", "SELECT pg_sleep(60);\n")
    proc = subprocess.Popen(sandbox_command(tree, ["slow"], PG, {}), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    deadline = time.monotonic() + 120
    while time.monotonic() < deadline and not list((tree / "tmp" / "run").glob("*/data-slow/postmaster.pid")):
        time.sleep(0.5)
    pids = [int(path.read_text().split()[0]) for path in (tree / "tmp" / "run").glob("*/data-slow/postmaster.pid")]
    assert pids, "the server of slow never started"
    os.killpg(proc.pid, signal.SIGKILL)
    proc.wait()
    time.sleep(2)
    assert not [pid for pid in postgres_pids() if str(tree) in cmdline(pid)], "a server outlived the killed runner"


def postgres_pids() -> list[int]:
    return [int(entry.name) for entry in Path("/proc").iterdir() if entry.name.isdigit() and comm(int(entry.name)) == "postgres"]


def comm(pid: int) -> str:
    try:
        return (Path("/proc") / str(pid) / "comm").read_text().strip()
    except OSError:
        return ""


def cmdline(pid: int) -> str:
    try:
        return (Path("/proc") / str(pid) / "cmdline").read_text().replace("\0", " ")
    except OSError:
        return ""


@case
def toy_implementation(tree: Path) -> None:
    shutil.copytree(REPO / "test" / "checks" / "selfcheck" / "toy", tree / "toy")
    env = {"RB_IMPL": f"toy:{tree / 'toy'}"}
    add_sql(tree, "plain", PLAIN_SQL, env=env)
    expect(*sandbox(tree, ["plain"], env=env), 0)
    write(tree, "test/t/restart.pl", TAP.replace("{answer}", "1"))
    expect(*sandbox(tree, ["restart"], env=env), 0)
    assert not any((tree / "toy").glob("*.o")), "the toy build wrote into the toy folder"


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
