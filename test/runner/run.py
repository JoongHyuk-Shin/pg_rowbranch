import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TEST = ROOT / "test"
TOP = {"run.sh", "suite", "sql", "specs", "expected", "t", "checks", "runner"}
SUFFIX = {"sql": ".sql", "specs": ".spec", "t": ".pl", "checks": ".sh"}
NAME = re.compile(r"[A-Za-z0-9_]+")
NUMBERED = re.compile(r".*_[0-9]+")
TAKEN_DATABASES = {"postgres", "template0", "template1"}
FORBIDDEN = re.compile(r"^\s*\\(set\s+ECHO\b|q\s*$|q\s|prompt\b)", re.IGNORECASE)
COPY_STDIN = re.compile(r"^\s*COPY\b.*\bFROM\s+STDIN\b.*;\s*$", re.IGNORECASE)
COPY_START = re.compile(r"^\s*COPY\b", re.IGNORECASE)
META_COPY = re.compile(r"^\s*\\copy\b.*\bfrom\s+stdin\b", re.IGNORECASE)
KEPT_SETTINGS = {"lc_messages=C", "lc_monetary=C", "lc_numeric=C", "lc_time=C", "bytea_output=hex", "timezone_abbreviations=Default"}
DESCRIBE = "coalesce(pg_describe_object('pg_catalog.{}'::regclass, oid, 0), oid::text)"
DESCRIBED = {"pg_enum": "format('label %L of enum type %s', enumlabel, enumtypid::regtype)",
             "pg_largeobject_metadata": DESCRIBE.format("pg_largeobject")}
PASSED, FAILED, MALFORMED, BROKEN = 0, 1, 2, 3
HOST_TOOLS = ("make", "perl", "prove")
HOST_PATH = "/usr/bin:/bin"
OUTSIDE_FORMS = ("sql", "specs", "t")
CRASHED = "terminating any other active server processes"


class Broken(Exception):
    pass


def main(argv: list[str]) -> int:
    problems = form_problems(argv[1] if argv[:1] == ["--show"] and len(argv) == 2 else "")
    if problems:
        for problem in problems:
            print(f"MALFORMED test/: {problem}")
        return MALFORMED
    names = all_names()
    if argv[:1] == ["--list"]:
        for name in sorted(names):
            print(name)
        return PASSED
    if argv[:1] == ["--forms"]:
        for form in ("sql", "specs", "t", "checks"):
            print(form)
        return PASSED
    pg, problem = install_root()
    if pg is None:
        print(f"BROKEN: {problem}")
        return BROKEN
    missing = missing_tools(pg)
    if missing:
        print(f"BROKEN: the install of PG_CONFIG ({pg}) lacks {', '.join(missing)}")
        return BROKEN
    os.environ["PG_CONFIG"] = str(pg / "bin" / "pg_config")
    absent = [tool for tool in HOST_TOOLS if shutil.which(tool, path=HOST_PATH) is None]
    if absent:
        print(f"BROKEN: {HOST_PATH} lacks {', '.join(absent)}")
        return BROKEN
    wanted = list(dict.fromkeys(argv or suite_names()))
    showing = argv[:1] == ["--show"] and len(argv) == 2
    if not showing and argv != ["--outside"]:
        unknown = [name for name in wanted if name not in names]
        for name in unknown:
            print(f"MALFORMED {name}: no test named {name}")
        if unknown:
            return MALFORMED
    runner = Runner(pg)
    try:
        if showing:
            code = runner.show(argv[1], names)
        elif argv == ["--outside"]:
            code = runner.outside(names)
        else:
            code = runner.run_all(wanted, names, not argv)
    finally:
        runner.close()
    return BROKEN if runner.stuck else code


def install_root() -> tuple[Path | None, str]:
    named = os.environ.get("PG_CONFIG") or "pg_config"
    found = shutil.which(named)
    if found is None:
        return None, f"PG_CONFIG ({named}) is not an executable pg_config; set PG_CONFIG to the pg_config of a PostgreSQL 18 install"
    asked = subprocess.run([found, "--bindir"], capture_output=True, text=True)
    pg = Path(asked.stdout.strip()).parent
    if asked.returncode != 0 or not (pg / "bin" / "postgres").exists():
        return None, f"PG_CONFIG ({found}) does not name the pg_config of a PostgreSQL 18 install"
    return pg, ""


def pg_config(pg: Path, flag: str) -> str:
    return subprocess.run([str(pg / "bin" / "pg_config"), flag], capture_output=True, text=True, check=True).stdout.strip()


def pgxs_test_dir(pg: Path) -> Path:
    return Path(pg_config(pg, "--pgxs")).parents[1] / "test"


def missing_tools(pg: Path) -> list[str]:
    if not os.access(pg / "bin" / "pg_config", os.X_OK):
        return [str(pg / "bin" / "pg_config")]
    test = pgxs_test_dir(pg)
    needed = [pg / "bin" / tool for tool in ("postgres", "pg_config", "initdb", "pg_ctl", "psql", "createdb", "pg_dump", "pg_restore",
                                              "pg_upgrade", "pgbench")]
    needed += [test / "regress" / "pg_regress", test / "isolation" / "pg_isolation_regress", test / "isolation" / "isolationtester"]
    return [str(path) for path in needed if not os.access(path, os.X_OK)]


def form_problems(shown: str) -> list[str]:
    problems = [f"{entry.name} is not one of {', '.join(sorted(TOP))}" for entry in TEST.iterdir() if entry.name not in TOP]
    for form in ("sql", "specs", "t"):
        folder = TEST / form
        for entry in folder.iterdir() if folder.is_dir() else []:
            if not entry.is_file() or entry.is_symlink() or entry.suffix != SUFFIX[form]:
                problems.append(f"{form}/{entry.name} is not a <name>{SUFFIX[form]} file")
    stems = {form: form_names(form) for form in SUFFIX}
    expected = TEST / "expected"
    for entry in expected.iterdir() if expected.is_dir() else []:
        if not entry.is_file() or entry.is_symlink() or entry.suffix != ".out":
            problems.append(f"expected/{entry.name} is not a <name>.out file")
        elif entry.stem not in stems["sql"] | stems["specs"]:
            problems.append(f"expected/{entry.name} has no sql/{entry.stem}.sql or specs/{entry.stem}.spec")
    for form in ("sql", "specs"):
        for name in stems[form]:
            if name != shown and not (expected / f"{name}.out").is_file():
                problems.append(f"{form}/{name}{SUFFIX[form]} has no expected/{name}.out")
    for form, found in stems.items():
        for name in found:
            if not NAME.fullmatch(name) or NUMBERED.fullmatch(name):
                problems.append(f"{form}/{name}{SUFFIX[form]}: a name is letters, digits and _ and does not end in _<digits>")
            if name in TAKEN_DATABASES or len(name) > 63:
                problems.append(f"{form}/{name}{SUFFIX[form]}: a name becomes the test's database, so it is not "
                                f"{', '.join(sorted(TAKEN_DATABASES))} and has at most 63 characters")
    seen: dict[str, str] = {}
    for form, found in stems.items():
        for name in found:
            if name in seen:
                problems.append(f"{name} is in both {seen[name]}/ and {form}/")
            seen[name] = form
    return problems


def form_names(form: str) -> set[str]:
    folder = TEST / form
    return {entry.stem for entry in folder.glob(f"*{SUFFIX[form]}") if entry.is_file()} if folder.is_dir() else set()


def all_names() -> dict[str, str]:
    return {name: form for form in SUFFIX for name in form_names(form)}


def suite_names() -> list[str]:
    return [line.strip() for line in (TEST / "suite").read_text().splitlines() if line.strip()]


def toy_folder() -> Path | None:
    impl = os.environ.get("RB_IMPL", "repo")
    return Path(impl[4:]) if impl.startswith("toy:") else None


def passed_line(output: str, name: str, form: str) -> bool:
    if form == "t":
        pattern = rf"^test/t/{re.escape(name)}\.pl \.+ ok\s*$"
    else:
        pattern = rf"^ok \d+\s+[-+]\s+{re.escape(name)}\s"
    return re.search(pattern, output, re.MULTILINE) is not None


def expected_problems(name: str) -> list[str]:
    return [] if utf8(TEST / "expected" / f"{name}.out") is not None else [f"expected/{name}.out is not UTF-8"]


def echo_problems(name: str) -> list[str]:
    source_text, printed_text = utf8(TEST / "sql" / f"{name}.sql"), utf8(TEST / "expected" / f"{name}.out")
    if source_text is None:
        return [f"sql/{name}.sql is not UTF-8"]
    if printed_text is None:
        return [f"expected/{name}.out is not UTF-8"]
    source = source_text.splitlines()
    problems = [f"line {number}: {line.strip()} is not allowed" for number, line in enumerate(source, 1) if FORBIDDEN.match(line)]
    needed: list[str] = []
    in_data = False
    for number, line in enumerate(source, 1):
        if in_data:
            in_data = line != "\\."
            continue
        if COPY_START.match(line) and not line.rstrip().endswith(";"):
            problems.append(f"line {number}: a COPY statement is written on one line ending in ;")
        if line.strip():
            needed.append(line)
        in_data = bool(COPY_STDIN.match(line) or META_COPY.match(line))
    printed = iter(printed_text.splitlines())
    for line in needed:
        if not any(candidate == line for candidate in printed):
            problems.append(f"expected/{name}.out lacks the echoed line {line!r} or has it out of order")
            break
    return problems


def utf8(path: Path) -> str | None:
    try:
        return path.read_bytes().decode("utf-8")
    except UnicodeDecodeError:
        return None


class Runner:
    def __init__(self, pg: Path) -> None:
        self.pg = pg
        self.pgxs_test = pgxs_test_dir(pg)
        self.run_dir = ROOT / "tmp" / "run" / f"{os.getpid()}-{os.urandom(4).hex()}"
        self.socket = Path(tempfile.mkdtemp(prefix="rb", dir="/tmp"))
        self.servers: list[Path] = []
        self.installed = False
        self.stuck = False

    def run_all(self, wanted: list[str], names: dict[str, str], stop_early: bool) -> int:
        outcomes: list[int] = []
        try:
            for name in wanted:
                try:
                    outcome = self.run_one(name, names[name])
                except Broken as broken:
                    print(f"BROKEN: {broken}")
                    outcomes.append(BROKEN)
                    break
                outcomes.append(outcome)
                if outcome != PASSED and stop_early:
                    break
        finally:
            self.close()
        for code in (BROKEN, MALFORMED, FAILED):
            if code in outcomes:
                return code
        return PASSED

    def run_one(self, name: str, form: str) -> int:
        self.check_not_shadowed()
        if form == "checks":
            return self.run_check(name)
        if form == "t":
            return self.run_tap(name)
        if form in ("sql", "specs"):
            problems = echo_problems(name) if form == "sql" else expected_problems(name)
            if problems:
                print(f"MALFORMED {name}: {'; '.join(problems)}")
                return MALFORMED
        failure = self.install()
        if failure:
            print(f"FAIL {name}\n{failure}")
            return FAILED
        data = self.start_server(name)
        if data is None:
            return FAILED
        results = Path(tempfile.mkdtemp(prefix="out", dir=self.run_dir))
        code = self.regress(name, form, results, TEST)
        died = not self.running(data)
        try:
            left = self.leftovers(name, data) if code in (PASSED, FAILED) and not died else []
        except Broken:
            if not self.crashed(name):
                raise
            left = []
        crashed = self.crashed(name)
        self.stop_server(data)
        if self.stuck:
            raise Broken(f"pg_ctl could not stop the server of {name}")
        if died:
            return self.failed(name, data, results, "the server died during the test")
        if crashed:
            return self.failed(name, data, results, "a server process crashed during the test")
        if code == 2:
            raise Broken(f"{'pg_regress' if form == 'sql' else 'pg_isolation_regress'} bailed out on {name}: {self.tail(results / 'regression.out')}")
        if form == "specs" and code != 0 and not self.parsed(results, name):
            print(f"MALFORMED {name}: isolationtester did not parse specs/{name}.spec\n{self.head(results / 'results' / f'{name}.out', 20)}")
            return MALFORMED
        if left:
            print(f"MALFORMED {name}: the test left behind\n" + "\n".join(f"  {item}" for item in left))
            return MALFORMED
        if code != 0:
            return self.failed(name, data, results, "")
        return PASSED

    def failed(self, name: str, data: Path, results: Path, why: str) -> int:
        print(f"FAIL {name}" + (f"\n{why}" if why else ""))
        print(self.head(results / "regression.diffs", 200))
        print(self.tail(data.parent / f"{name}.log"))
        keep = ROOT / "tmp" / "test-out" / name
        shutil.rmtree(keep, ignore_errors=True)
        shutil.copytree(results, keep)
        return FAILED

    def run_check(self, name: str) -> int:
        keep = self.run_dir / f"keep-{name}"
        keep.mkdir(parents=True, exist_ok=True)
        done = subprocess.run(["bash", str(TEST / "checks" / f"{name}.sh")], cwd=ROOT, env={**os.environ, "PG_ROWBRANCH_KEEP": str(keep)})
        if done.returncode != 0:
            out = ROOT / "tmp" / "test-out" / name
            shutil.rmtree(out, ignore_errors=True)
            shutil.copytree(keep, out)
        return self.verdict(name, done.returncode == 0)

    def verdict(self, name: str, passed: bool) -> int:
        if not passed:
            print(f"FAIL {name}")
        return PASSED if passed else FAILED

    def show(self, name: str, names: dict[str, str]) -> int:
        form = names.get(name)
        if form not in ("sql", "specs"):
            print(f"MALFORMED {name}: --show takes a sql or specs name")
            return MALFORMED
        try:
            failure = self.install()
            if failure:
                print(failure)
                return FAILED
            data = self.start_server(name)
            if data is None:
                return FAILED
            results = Path(tempfile.mkdtemp(prefix="out", dir=self.run_dir))
            empty = Path(tempfile.mkdtemp(prefix="exp", dir=self.run_dir))
            (empty / "expected").mkdir()
            (empty / "expected" / f"{name}.out").write_text("")
            if self.regress(name, form, results if form == "sql" else empty, empty if form == "sql" else TEST) == 2:
                raise Broken(f"{'pg_regress' if form == 'sql' else 'pg_isolation_regress'} bailed out on {name}")
            if form == "specs" and not self.parsed(empty, name):
                print(f"MALFORMED {name}: isolationtester did not parse specs/{name}.spec\n{self.head(empty / 'results' / f'{name}.out', 20)}")
                return MALFORMED
            left = self.leftovers(name, data)
            self.stop_server(data)
            out = (results if form == "sql" else empty) / "results" / f"{name}.out"
            print(out.read_text() if out.exists() else self.tail(data.parent / f"{name}.log"), end="")
            for item in left:
                print(f"LEFT {item}")
            return PASSED
        except Broken as broken:
            print(f"BROKEN: {broken}")
            return BROKEN
        finally:
            self.close()

    def install(self) -> str:
        if self.installed:
            return ""
        self.check_not_shadowed()
        self.run_dir.mkdir(parents=True, exist_ok=True)
        ext = self.run_dir / "ext"
        share = self.config("--sharedir")
        lib = self.config("--pkglibdir")
        toy = toy_folder()
        source = ROOT
        if toy is not None:
            source = self.run_dir / "toy"
            shutil.copytree(toy, source)
        built = subprocess.run(["make", "-s", "-j4", "install", f"DESTDIR={ext}", f"PG_CONFIG={self.pg / 'bin' / 'pg_config'}"],
                               cwd=source, capture_output=True, text=True, env=self.env())
        if built.returncode != 0:
            return f"make install failed:\n{built.stdout[-3000:]}{built.stderr[-3000:]}"
        (self.run_dir / "where.conf").write_text(f"extension_control_path = '$system:{ext}{share}'\n"
                                                 f"dynamic_library_path = '$libdir:{ext}{lib}'\n"
                                                 "autovacuum = off\n")
        self.installed = True
        return ""

    def check_not_shadowed(self) -> None:
        for found in [Path(self.config("--sharedir")) / "extension" / "pg_rowbranch.control", Path(self.config("--pkglibdir")) / "pg_rowbranch.so"]:
            if found.exists():
                raise Broken(f"{found} exists, so the extension under test would be shadowed")

    def config(self, flag: str) -> str:
        return pg_config(self.pg, flag)

    def env(self) -> dict[str, str]:
        kept = {key: os.environ[key] for key in ("PGOPTIONS",) if key in os.environ}
        return {"PATH": HOST_PATH, "LANG": "C.UTF-8", "HOME": os.environ.get("HOME", "/tmp"), "TMPDIR": "/tmp", **kept}

    def start_server(self, name: str) -> Path | None:
        data = self.run_dir / f"data-{name}"
        made = subprocess.run([str(self.pg / "bin" / "initdb"), "-D", str(data), "-E", "UTF8", "--no-locale", "-A", "trust", "--no-sync"],
                              capture_output=True, text=True, env=self.env())
        if made.returncode != 0:
            raise Broken(f"initdb failed: {made.stderr[-1500:]}")
        conf = (self.run_dir / "where.conf").read_text() + self.server_settings(toy_folder() is None)
        with open(data / "postgresql.conf", "a") as settings:
            settings.write(conf)
        started = subprocess.run([str(self.pg / "bin" / "pg_ctl"), "-D", str(data), "-l", str(self.run_dir / f"{name}.log"), "-w", "-t", "60", "start"],
                                 capture_output=True, text=True, env=self.env())
        self.servers.append(data)
        if started.returncode != 0:
            print(f"FAIL {name}\nthe server did not start\n{self.tail(self.run_dir / f'{name}.log')}")
            return None
        return data

    def server_settings(self, with_extension_settings: bool) -> str:
        conf = ""
        extra = ROOT / "rowbranch.conf"
        if with_extension_settings and extra.exists():
            conf += extra.read_text().rstrip("\n") + "\n"
        return conf + f"fsync = off\nlisten_addresses = ''\nunix_socket_directories = '{self.socket}'\n"

    def outside(self, names: dict[str, str]) -> int:
        suite = [name for name in suite_names() if names.get(name) in OUTSIDE_FORMS]
        copy = self.run_dir / "pg"
        try:
            self.run_dir.mkdir(parents=True, exist_ok=True)
            shutil.copytree(self.pg, copy, symlinks=True)
            env = {**self.env(), "PATH": f"{copy / 'bin'}:{HOST_PATH}", "PGHOST": str(self.socket)}
            make = ["make", f"PG_CONFIG={copy / 'bin' / 'pg_config'}"]
            installed = subprocess.run([*make, "install"], cwd=ROOT, capture_output=True, text=True, env=env)
            if installed.returncode != 0:
                print(f"FAIL --outside: make install failed\n{installed.stdout[-3000:]}{installed.stderr[-3000:]}")
                return FAILED
            data = self.run_dir / "data-outside"
            made = subprocess.run([str(copy / "bin" / "initdb"), "-D", str(data), "-E", "UTF8", "--no-locale", "-A", "trust", "--no-sync"],
                                  capture_output=True, text=True, env=env)
            if made.returncode != 0:
                raise Broken(f"initdb failed: {made.stderr[-1500:]}")
            with open(data / "postgresql.conf", "a") as settings:
                settings.write(self.server_settings(True))
            started = subprocess.run([str(copy / "bin" / "pg_ctl"), "-D", str(data), "-l", str(self.run_dir / "outside.log"), "-w", "-t", "60", "start"],
                                     capture_output=True, text=True, env=env)
            self.servers.append(data)
            if started.returncode != 0:
                print(f"FAIL --outside: the server did not start\n{self.tail(self.run_dir / 'outside.log')}")
                return FAILED
            done = subprocess.run([*make, "installcheck"], cwd=ROOT, capture_output=True, text=True, env=env)
            output = done.stdout + done.stderr
            missing = [name for name in suite if not passed_line(output, name, names[name])]
            if done.returncode == 0 and not missing:
                print(f"PASS --outside: {len(suite)} tests")
                return PASSED
            print(f"FAIL --outside: make exited {done.returncode}" + (f", no passing line for {', '.join(missing)}" if missing else ""))
            print(output[-6000:])
            return FAILED
        except Broken as broken:
            print(f"BROKEN: {broken}")
            return BROKEN
        finally:
            self.close()

    def regress(self, name: str, form: str, outputdir: Path, expecteddir: Path) -> int:
        common = [f"--host={self.socket}", f"--dbname={name}", "--inputdir=test", f"--outputdir={outputdir}",
                  f"--bindir={self.pg / 'bin'}", "--encoding=UTF8", "--no-locale"]
        if form == "sql":
            argv = [str(self.pgxs_test / "regress" / "pg_regress"), *common, f"--expecteddir={expecteddir}", name]
        else:
            argv = [str(self.pgxs_test / "isolation" / "pg_isolation_regress"), *common, name]
        done = subprocess.run(argv, cwd=ROOT, capture_output=True, text=True, env=self.env())
        (outputdir / "regression.out").write_text(done.stdout + done.stderr)
        return done.returncode

    def psql(self, database: str, sql: str) -> list[str]:
        done = subprocess.run([str(self.pg / "bin" / "psql"), "-X", "-q", "-A", "-t", "-0", "-v", "ON_ERROR_STOP=1", "-h", str(self.socket),
                               "-d", database, "-c", sql], capture_output=True, text=True, env=self.env())
        if done.returncode != 0:
            raise Broken(f"the leftover query failed in {database}: {done.stderr[-800:]}")
        return [record for record in done.stdout.split("\0") if record]

    def leftovers(self, name: str, data: Path) -> list[str]:
        catalogs = self.psql("postgres", "SELECT c.relname || ' ' || CASE WHEN c.relisshared THEN 't' ELSE 'f' END FROM pg_class c JOIN pg_attribute a ON a.attrelid = c.oid "
                                         "WHERE c.relnamespace = 'pg_catalog'::regnamespace AND c.relkind = 'r' AND a.attname = 'oid' ORDER BY 1")
        databases = self.psql("postgres", "SELECT datname FROM pg_database WHERE datallowconn ORDER BY 1")
        temp = "(SELECT oid FROM pg_namespace WHERE nspname ~ '^pg_(toast_)?temp_[0-9]+$')"
        found: list[str] = []
        for database in databases:
            labels: list[str] = []
            parts: list[str] = []
            for entry in catalogs:
                catalog, shared = entry.split(" ")
                if shared == "t" and database != "postgres":
                    continue
                condition = f"oid >= 16384"
                if catalog == "pg_database":
                    condition += f" AND datname <> {quote(name)}"
                if catalog == "pg_namespace":
                    condition += f" AND oid NOT IN {temp}"
                parts.append(f"SELECT {len(labels)} AS k, oid AS o, {DESCRIBED.get(catalog, DESCRIBE.format(catalog))} "
                             f"FROM pg_catalog.{catalog} WHERE {condition}")
                labels.append(catalog if shared == "t" else f"{catalog} in database {database}")
            for row in self.psql(database, "SELECT k, d FROM (" + " UNION ALL ".join(parts) + ") x(k, o, d) ORDER BY k, o"):
                index, description = row.split("|", 1)
                found.append(f"{description} ({labels[int(index)]})")
        settings = self.psql("postgres", f"SELECT coalesce(d.datname, '-') || ' ' || s.setrole || ' ' || array_to_string(s.setconfig, ' ') "
                                         f"FROM pg_db_role_setting s LEFT JOIN pg_database d ON d.oid = s.setdatabase ORDER BY 1")
        for row in settings:
            database, role, *values = row.split(" ")
            extra = [value for value in values if value not in KEPT_SETTINGS] if (database, role) == (name, "0") else values
            if extra:
                found.append(f"setting {' '.join(extra)} for database {database} and role {role} (pg_db_role_setting)")
        auto = [line for line in (data / "postgresql.auto.conf").read_text().splitlines() if line.strip() and not line.lstrip().startswith("#")]
        found += [f"{line} (postgresql.auto.conf)" for line in auto]
        found += [f"prepared transaction {gid}" for gid in self.psql("postgres", "SELECT gid FROM pg_prepared_xacts ORDER BY 1")]
        found += [f"replication slot {slot}" for slot in self.psql("postgres", "SELECT slot_name FROM pg_replication_slots ORDER BY 1")]
        found += [f"replication origin {origin}" for origin in self.psql("postgres", "SELECT roname FROM pg_replication_origin ORDER BY 1")]
        return found

    def parsed(self, results: Path, name: str) -> bool:
        out = results / "results" / f"{name}.out"
        return out.exists() and out.read_text(errors="replace").startswith("Parsed test spec with ")

    def stop_server(self, data: Path) -> None:
        stopped = subprocess.run([str(self.pg / "bin" / "pg_ctl"), "-D", str(data), "-m", "immediate", "-w", "stop"],
                                 capture_output=True, text=True, env=self.env())
        if stopped.returncode != 0 and self.running(data):
            print(f"BROKEN: pg_ctl could not stop the server in {data}, so {self.run_dir} is kept: {stopped.stderr[-500:]}")
            self.stuck = True
        if data in self.servers:
            self.servers.remove(data)

    def crashed(self, name: str) -> bool:
        log = self.run_dir / f"{name}.log"
        return log.exists() and CRASHED in log.read_text(errors="replace")

    def running(self, data: Path) -> bool:
        return subprocess.run([str(self.pg / "bin" / "pg_ctl"), "-D", str(data), "status"], capture_output=True, env=self.env()).returncode == 0

    def run_tap(self, name: str) -> int:
        script = TEST / "t" / f"{name}.pl"
        if subprocess.run(["perl", "-MIPC::Run", "-e", "1"], capture_output=True).returncode != 0:
            raise Broken("the Perl module IPC::Run is missing")
        if subprocess.run(["perl", "-I", str(self.pgxs_test / "perl"), "-MPostgreSQL::Test::Cluster", "-c", "-e", "1"], capture_output=True).returncode != 0:
            raise Broken(f"the Perl module PostgreSQL::Test::Cluster is missing under {self.pgxs_test / 'perl'}")
        checked = subprocess.run(["perl", "-I", str(self.pgxs_test / "perl"), "-c", str(script)], capture_output=True, text=True)
        if checked.returncode != 0:
            print(f"MALFORMED {name}: perl -c failed\n{checked.stderr[-1500:]}")
            return MALFORMED
        failure = self.install()
        if failure:
            print(f"FAIL {name}\n{failure}")
            return FAILED
        work = self.run_dir / f"tap-{name}"
        (work / "data").mkdir(parents=True)
        (work / "log").mkdir()
        env ={**self.env(), "PATH": f"{self.pg / 'bin'}:{HOST_PATH}", "PG_REGRESS": str(self.pgxs_test / "regress" / "pg_regress"),
               "TEMP_CONFIG": str(self.run_dir / "where.conf"), "TESTDATADIR": str(work / "data"), "TESTLOGDIR": str(work / "log")}
        done = subprocess.run(["prove", "-I", str(self.pgxs_test / "perl"), str(script)], cwd=ROOT, capture_output=True, text=True, env=env)
        if done.returncode != 0:
            print(f"FAIL {name}\n{done.stdout[-6000:]}{done.stderr[-3000:]}")
            keep = ROOT / "tmp" / "test-out" / name
            shutil.rmtree(keep, ignore_errors=True)
            if (work / "log").exists():
                shutil.copytree(work / "log", keep)
            return FAILED
        return PASSED

    def close(self) -> None:
        for data in list(self.servers):
            self.stop_server(data)
        if not self.stuck:
            shutil.rmtree(self.run_dir, ignore_errors=True)
        shutil.rmtree(self.socket, ignore_errors=True)

    def head(self, path: Path, lines: int) -> str:
        return "\n".join(path.read_text(errors="replace").splitlines()[:lines]) if path.exists() else ""

    def tail(self, path: Path) -> str:
        return path.read_text(errors="replace")[-2000:] if path.exists() else ""


def quote(text: str) -> str:
    return "'" + text.replace("'", "''") + "'"


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
