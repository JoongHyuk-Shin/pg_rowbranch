import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb

TREE = Path(".").resolve()
ROOT = Path(tempfile.mkdtemp(prefix="rb-timing-"))
EXT = ROOT / "ext"
PORT = int(os.environ.get("PGPORT") or 54321)
ROUNDS = 24
SAMPLE_SECONDS = 1200
GATE_CPUS = 7.0
QUIET_CPUS = 2.0
SAME_WORK = 0.005
LIMIT = 2.0
RESOLUTION = 0.15
HISTORY_RESOLUTION = 0.2
TOP_SPEED_MS = 23.9
MAX_DEPTH = 6
HZ = os.sysconf("SC_CLK_TCK")
TIME_LINE = re.compile(r"^Time: ([0-9.]+) ms")
TABLE = "(id int PRIMARY KEY, val text NOT NULL)"
FILL = "SELECT g, 'v' || g FROM generate_series(1, 20000) g"
UPDATE = "UPDATE {t} SET val = val || 'x'"
CALIBRATION = "SELECT count(*) FROM generate_series(1, 100000) g WHERE md5(g::text) < '8'"
CALIBRATIONS = ("c1", "c2")
CHAIN = ("f", "g", "k") + tuple(f"l{depth}" for depth in range(4, MAX_DEPTH + 2))
F_KEYS = ("b1", "b2", "b3")
MODES = {
    "depth": "the first update of 20,000 rows on a branch at every depth that create_branch accepts",
    "histories": "the updates of 20,000 rows on branch f of main before and after branch g forks from it, and on main with f and g",
}
ENV = {
    "PATH": "/usr/bin:/bin",
    "LANG": "C.UTF-8",
    "PGHOST": "127.0.0.1",
    "PGUSER": "postgres",
    "HOME": os.environ.get("HOME", str(ROOT)),
    "TMPDIR": os.environ.get("TMPDIR", "/tmp"),
}


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in MODES:
        print(f"usage: rb_timing.py <{'|'.join(MODES)}>", file=sys.stderr)
        return 2
    mode = sys.argv[1]
    sys.stdout.reconfigure(line_buffering=True)
    started = time.monotonic()
    print(f"write limit, {MODES[mode]}: each at most {LIMIT} times the update of its plain twin timed next to it; "
          f"median over {ROUNDS} rounds with at most {GATE_CPUS} CPUs of other work, as timed and at top speed")
    server = Server(install(), PORT)
    try:
        server.start()
        server.template()
        accepted, refusal = server.accepted_depth()
        plan = Plan(min(accepted, MAX_DEPTH) if mode == "depth" else min(accepted, 2), mode)
        problems = depth_problems(accepted, refusal, mode)
        for line in problems:
            print(f"FAIL: {line}")
        if accepted < 2:
            return 1
        result = read_limit(server, plan, started)
        print(result["text"])
        if result["values"]:
            show(result["values"], plan)
        if result["verdict"] == "over":
            problems.append("an update of 20,000 rows on a branch is over the limit")
            print("FAIL: " + problems[-1])
        elif result["verdict"] == "load":
            problems.append("LOAD")
    finally:
        server.stop()
        shutil.rmtree(ROOT, ignore_errors=True)
    if not problems:
        print(f"PASS write limit, {mode}")
    return 1 if problems else 0


def read_limit(server: "Server", plan: "Plan", started: float) -> dict:
    if os.environ.get("PG_ROWBRANCH_TIMING") != "1":
        server.round(0, plan)
        return {"verdict": "not compared", "values": None, "sides": {},
                "text": "one round of the timed statements ran without an error; the limit is compared only when PG_ROWBRANCH_TIMING is 1"}
    rounds = sample(server, plan, started + SAMPLE_SECONDS)
    print(f"sampling took {time.monotonic() - started:.0f} s (monotonic) with the build")
    return protocol(rounds, plan)


def depth_problems(accepted: int, refusal: str, mode: str) -> list[str]:
    read = ", ".join(CHAIN[:min(accepted, MAX_DEPTH)])
    if accepted < 2:
        return [f"create_branch made a chain of {accepted} branch(es) below main and then answered {refusal}; the sequence of the write limit "
                "needs branch f of main and branch g of f"]
    if accepted > MAX_DEPTH:
        line = (f"create_branch accepted a chain of {accepted} branches below main ({', '.join(CHAIN[:accepted])}); the depth check reads "
                f"the first update of each branch down to {MAX_DEPTH} levels below main ({read}), so the tree accepts a chain whose "
                "first update nobody read")
        if mode == "depth":
            return [line]
        print(f"depth (not compared in this mode): {line}")
        return []
    print(f"depth: create_branch made the chain {read} and refused a branch of {CHAIN[accepted - 1]} with {refusal}")
    return []


class Plan:
    def __init__(self, depth: int, mode: str) -> None:
        self.depth = depth
        self.writes = {"p1": ("plain", None), "b1": ("items", "f"), "p2": ("plain", None), "b2": ("items", "f"),
                       "p3": ("plain", None), "b3": ("items", "f"), "q1": ("plain_g", None), "g1": ("items", "g"),
                       "p4": ("plain", None), "b4": ("items", "f"), "r1": ("plain_m", None), "m1": ("items", None)}
        self.pairs = [("b1", "p1"), ("b2", "p2"), ("b3", "p3"), ("g1", "q1"), ("b4", "p4"), ("m1", "r1")]
        self.twins = ["plain", "plain_g", "plain_m"]
        self.steps: list = [("p1", "b1"), ("p2", "b2"), ("p3", "b3"), "g", ("q1", "g1"), ("p4", "b4"), ("r1", "m1")]
        self.aged = "".join(f"{UPDATE.format(t='plain_g')};\n" for _ in range(3))
        self.names = {"b1": "branch f of main, first update", "b2": "f, second update", "b3": "f, third update",
                      "g1": "branch g of f, first update", "b4": "f, fourth update, after g forked from f",
                      "m1": "main, first update, with branches f and g"}
        for level in range(3, depth + 1):
            branch = CHAIN[level - 1]
            twin = f"plain_{branch}"
            top, bottom = ("k1", "k0") if level == 3 else (f"x{level}", f"y{level}")
            self.writes[bottom] = (twin, None)
            self.writes[top] = ("items", branch)
            self.pairs.append((top, bottom))
            self.twins.append(twin)
            self.steps += [branch, (bottom, top)]
            self.aged += "".join(f"{UPDATE.format(t=twin)};\n" for _ in range(level + 1))
            self.names[top] = f"branch {branch} of {CHAIN[level - 2]}, first update ({level} levels below main)"
        self.keys = tuple(top for top, _ in self.pairs)
        firsts = ("b1", "g1") + tuple(top for top, _ in self.pairs[6:])
        self.decides = firsts if mode == "depth" else ("b1", "b2", "b3", "b4", "m1")

    def allowed(self, key: str) -> float:
        return RESOLUTION if key in F_KEYS else HISTORY_RESOLUTION

    def script(self, number: int) -> str:
        script = "SELECT rowbranch.create_branch('f');\nVACUUM ANALYZE;\n" + self.aged + "\\timing on\n" + timed("c1", CALIBRATION, None)
        for step in self.steps:
            if isinstance(step, str):
                source = CHAIN[CHAIN.index(step) - 1]
                script += f"RESET rowbranch.branch;\nSELECT rowbranch.create_branch('{step}', '{source}');\n"
                continue
            for name in (step if number % 2 == 0 else step[::-1]):
                table, branch = self.writes[name]
                script += timed(name, UPDATE.format(t=table), branch)
        return script + timed("c2", CALIBRATION, None) + "\\timing off\n"

    def parse(self, lines: list[str]) -> dict:
        found: dict = {}
        current = None
        marks: dict = {}
        for line in lines:
            fields = line.split("\t")
            if line.startswith("@@ "):
                current = line[3:]
                continue
            timing = TIME_LINE.match(line)
            if timing:
                if current is not None:
                    found[current] = float(timing.group(1))
                    current = None
                continue
            if fields[0].startswith(("S0 ", "S1 ")):
                marks[fields[0]] = (int(fields[1]), float(fields[2]))
        for key, (cpu, lsn) in marks.items():
            if key.startswith("S1 "):
                name = key[3:]
                before = marks[f"S0 {name}"]
                found[f"{name}_cpu"] = (cpu - before[0]) / 1e6
                found[f"{name}_wal"] = lsn - before[1]
        missing = sorted((set(self.writes) | set(CALIBRATIONS)) - set(found))
        if missing:
            sys.exit(f"a round printed no timing for {missing}")
        return found


def install() -> Path:
    pg_config = shutil.which(os.environ.get("PG_CONFIG") or "pg_config")
    if pg_config is None:
        sys.exit("PG_CONFIG must name the pg_config of a PostgreSQL 18 install")
    pg = Path(subprocess.run([pg_config, "--bindir"], capture_output=True, text=True, check=True).stdout.strip()).parent
    env = {**ENV, "PATH": f"{pg / 'bin'}:/usr/bin:/bin"}
    for found in (Path(tool(env, "pg_config", "--sharedir").strip()) / "extension" / "pg_rowbranch.control",
                  Path(tool(env, "pg_config", "--pkglibdir").strip()) / "pg_rowbranch.so"):
        if found.exists():
            sys.exit(f"{found} exists, so the extension under test would be shadowed")
    built = subprocess.run(["make", "-s", "-C", str(TREE), "install", f"DESTDIR={EXT}", f"PG_CONFIG={pg / 'bin' / 'pg_config'}"],
                           env=env, capture_output=True, text=True)
    if built.returncode != 0:
        sys.exit(f"make install failed:\n{built.stdout[-2000:]}{built.stderr[-2000:]}")
    return pg


def where(env: dict[str, str]) -> list[str]:
    share = tool(env, "pg_config", "--sharedir").strip()
    lib = tool(env, "pg_config", "--pkglibdir").strip()
    return [f"extension_control_path = '$system:{EXT}{share}'", f"dynamic_library_path = '$libdir:{EXT}{lib}'"]


def sample(server, plan: Plan, deadline: float) -> list[dict]:
    rounds: list[dict] = []
    gate_open = False
    while len(counted(rounds)) < ROUNDS and time.monotonic() < deadline:
        if not gate_open and wait_for_gate(deadline) is None:
            break
        found = server.round(len(rounds), plan)
        gate_open = found["other_cpus"] <= GATE_CPUS
        rounds.append(found)
        print(f"round {len(rounds)}: other {found['other_cpus']:.2f} CPUs, calibrations {found['c1']:.1f} and {found['c2']:.1f} ms, "
              f"first plain update {found['p1']:.1f} ms, {len(counted(rounds))} counted")
    return rounds


def wait_for_gate(deadline: float) -> float | None:
    busy0, wall0 = machine()
    while time.monotonic() < deadline:
        time.sleep(0.5)
        busy1, wall1 = machine()
        busy = (busy1 - busy0) / HZ / (wall1 - wall0)
        if busy <= GATE_CPUS:
            return busy
        busy0, wall0 = busy1, wall1
    return None


def children_seconds() -> float:
    usage = os.times()
    return usage.children_user + usage.children_system


def machine() -> tuple[int, float]:
    fields = [int(value) for value in Path("/proc/stat").read_text().split("\n", 1)[0].split()[1:]]
    return sum(fields) - fields[3] - fields[4], time.monotonic()


class Server:
    def __init__(self, pg: Path, port: int) -> None:
        self.data_dir = ROOT / "data"
        self.env = {**ENV, "PATH": f"{pg / 'bin'}:/usr/bin:/bin", "LD_LIBRARY_PATH": str(pg / "lib"), "PGPORT": str(port),
                    "PGDATABASE": "postgres"}
        self.port = port

    def start(self) -> None:
        tool(self.env, "initdb", "-D", str(self.data_dir), "-A", "trust", "-U", "postgres", "-E", "UTF8", "--locale=C", "--no-sync")
        settings = ["listen_addresses = '127.0.0.1'", "unix_socket_directories = ''", f"port = {self.port}",
                    "fsync = off", "max_connections = 20", "autovacuum = off", *where(self.env), (TREE / "rowbranch.conf").read_text()]
        with open(self.data_dir / "postgresql.conf", "a", encoding="utf-8") as conf:
            conf.write("\n".join(settings) + "\n")
        tool(self.env, "pg_ctl", "-D", str(self.data_dir), "-l", str(ROOT / "server.log"), "-w", "-t", "60", "start")
        if self.psql("SHOW autovacuum;") != ["off"]:
            sys.exit("autovacuum is not off")

    def stop(self) -> None:
        if (self.data_dir / "postmaster.pid").exists():
            subprocess.run(["pg_ctl", "-D", str(self.data_dir), "-m", "fast", "-w", "stop"], env=self.env, capture_output=True)
        rb.keep_logs(ROOT)

    def psql(self, sql: str, db: str = "postgres") -> list[str]:
        done = self.attempt(sql, db)
        if done.returncode != 0:
            log = ROOT / "server.log"
            sys.exit(f"psql failed on {db}: {done.stderr[-1500:]}\n{log.read_text()[-1500:] if log.exists() else ''}")
        return done.stdout.splitlines()

    def attempt(self, sql: str, db: str) -> subprocess.CompletedProcess:
        return subprocess.run(["psql", "-X", "-q", "-A", "-t", "-F", "\t", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=sqlstate",
                               "-d", db, "-f", "-"], input=sql, env=self.env, capture_output=True, text=True, timeout=900)

    def template(self) -> None:
        self.psql("CREATE DATABASE wt;")
        twins = "".join(f"CREATE TABLE {name} {TABLE};\nINSERT INTO {name} {FILL};\n" for name in Plan(MAX_DEPTH, "depth").twins)
        self.psql(f"CREATE EXTENSION pg_rowbranch;\nCREATE TABLE items {TABLE};\nSELECT rowbranch.enable('items');\nINSERT INTO items {FILL};\n"
                  + twins + "VACUUM ANALYZE;\n", "wt")

    def accepted_depth(self) -> tuple[int, str]:
        self.psql("CREATE DATABASE depth TEMPLATE wt;")
        accepted, refusal = 0, ""
        for level, branch in enumerate(CHAIN, start=1):
            source = f", '{CHAIN[level - 2]}'" if level > 1 else ""
            done = self.attempt(f"SELECT rowbranch.create_branch('{branch}'{source});\n"
                                f"SET rowbranch.branch = '{branch}';\nUPDATE items SET val = val || 'x' WHERE id = 1;\n", "depth")
            if done.returncode != 0:
                refusal = " ".join(done.stderr.split())[-200:]
                break
            accepted = level
        self.psql("DROP DATABASE depth;")
        return accepted, refusal

    def round(self, number: int, plan: Plan) -> dict:
        db = f"r{number}_{time.monotonic_ns()}"
        self.psql(f"CREATE DATABASE {db} TEMPLATE wt;")
        own0, child0 = self.cluster_ticks(), children_seconds()
        busy0, wall0 = machine()
        lines = self.psql(plan.script(number), db)
        busy1, wall1 = machine()
        own1, child1 = self.cluster_ticks(), children_seconds()
        self.psql(f"DROP DATABASE {db};")
        found = plan.parse(lines)
        seconds = wall1 - wall0
        found["own_cpus"] = ((own1 - own0) / HZ + child1 - child0) / seconds
        found["other_cpus"] = (busy1 - busy0) / HZ / seconds - found["own_cpus"]
        return found

    def cluster_ticks(self) -> int:
        postmaster = (self.data_dir / "postmaster.pid").read_text().split("\n", 1)[0].strip()
        total = 0
        for entry in Path("/proc").iterdir():
            if not entry.name.isdigit():
                continue
            try:
                fields = (entry / "stat").read_text().rsplit(")", 1)[1].split()
            except (FileNotFoundError, ProcessLookupError):
                continue
            if entry.name == postmaster:
                total += int(fields[11]) + int(fields[12]) + int(fields[13]) + int(fields[14])
            elif fields[1] == postmaster:
                total += int(fields[11]) + int(fields[12])
        return total


def tool(env: dict[str, str], *argv: str) -> str:
    done = subprocess.run(list(argv), env=env, capture_output=True, text=True)
    if done.returncode != 0:
        sys.exit(f"{argv[0]} failed: {done.stdout[-1500:]}{done.stderr[-1500:]}")
    return done.stdout


def stamp(tag: str) -> str:
    return f"SELECT '{tag}', split_part(pg_read_file('/proc/self/schedstat'), ' ', 1), pg_current_wal_insert_lsn() - '0/0'::pg_lsn;\n"


def timed(name: str, sql: str, branch: str | None) -> str:
    return ((f"SET rowbranch.branch = '{branch}';\n" if branch else "RESET rowbranch.branch;\n") + stamp(f"S0 {name}")
            + f"\\echo @@ {name}\n{sql};\n" + stamp(f"S1 {name}"))


def counted(rounds: list[dict]) -> list[dict]:
    return [found for found in rounds if found["other_cpus"] <= GATE_CPUS]


def top_speed(rounds: list[dict]) -> float:
    return min(TOP_SPEED_MS, min(found[name] for found in rounds for name in CALIBRATIONS))


def work_reference(rounds: list[dict], plan: Plan) -> dict[str, float]:
    return {key: statistics.median(found[f"{key}_wal"] for found in rounds) for key in plan.writes}


def same_work(found: dict, key: str, reference: dict[str, float]) -> bool:
    return abs(found[f"{key}_wal"] - reference[key]) <= SAME_WORK * reference[key]


def at_top_speed(found: dict, name: str, slow: float) -> float:
    waited = max(found[name] - found[f"{name}_cpu"], 0.0)
    return (found[name] - waited) / slow + waited


def ratios(found: dict, reference: dict[str, float], fastest: float, plan: Plan) -> dict[str, list[float]]:
    slow = max(1.0, (found["c1"] + found["c2"]) / 2 / fastest)
    out: dict[str, list[float]] = {"slow": [slow], "other": [found["other_cpus"]]}
    for top, bottom in plan.pairs:
        same = same_work(found, top, reference) and same_work(found, bottom, reference)
        out[f"raw {top}"] = [found[top] / found[bottom]] if same else []
        out[f"top {top}"] = [at_top_speed(found, top, slow) / at_top_speed(found, bottom, slow)] if same else []
        out[f"cpu {top}"] = [found[f"{top}_cpu"] / found[f"{bottom}_cpu"]]
        out[f"wal {top}"] = [found[f"{top}_wal"] / found[f"{bottom}_wal"]]
    return out


def readings(rounds: list[dict], reference: dict[str, float], fastest: float, plan: Plan) -> dict[str, float]:
    per = [ratios(found, reference, fastest, plan) for found in rounds]
    values = {}
    for key in per[0]:
        pooled = [value for one in per for value in one[key]]
        values[key] = statistics.median(pooled) if pooled else float("inf")
    for top in plan.keys:
        values[f"pairs {top}"] = sum(len(one[f"raw {top}"]) for one in per)
    values["most other"] = max(one["other"][0] for one in per)
    return values


def side(raw_ratio: float, top_ratio: float, quiet: bool, resolution: float) -> str:
    if (raw_ratio > LIMIT) != (top_ratio > LIMIT):
        return "undecided"
    if not quiet and min(abs(raw_ratio - LIMIT), abs(top_ratio - LIMIT)) <= resolution:
        return "undecided"
    return "over" if raw_ratio > LIMIT else "within"


def protocol(rounds: list[dict], plan: Plan) -> dict:
    accepted = counted(rounds)
    if len(accepted) < ROUNDS:
        others = [found["other_cpus"] for found in rounds]
        text = (f"LOAD: {len(accepted)} of {len(rounds)} rounds ran while the rest of the machine used at most {GATE_CPUS} CPUs"
                + (f" (other work per round {min(others):.2f} to {max(others):.2f} CPUs, median {statistics.median(others):.2f})" if others
                   else " (no half second before the time budget ran out had so little other work)")
                + f", {ROUNDS} are needed; the cost was not read")
        return {"verdict": "load", "values": None, "text": text, "sides": {}}
    fastest = top_speed(rounds)
    values = readings(accepted[:ROUNDS], work_reference(rounds, plan), fastest, plan)
    values["top speed"] = fastest
    least = min(values[f"pairs {key}"] for key in plan.decides)
    if least < ROUNDS // 2:
        text = f"LOAD: only {least} of {ROUNDS} pairs of updates did the same work; the cost was not read"
        return {"verdict": "load", "values": values, "text": text, "sides": {}}
    quiet = values["most other"] <= QUIET_CPUS
    sides = {key: side(values[f"raw {key}"], values[f"top {key}"], quiet, plan.allowed(key)) for key in plan.decides}
    shown = ", ".join(f"{key} {values[f'raw {key}']:.3f} as timed and {values[f'top {key}']:.3f} at top speed: {sides[key]}"
                      for key in plan.decides)
    if "over" in sides.values():
        return {"verdict": "over", "values": values, "sides": sides, "text": f"OVER the limit of {LIMIT}: {shown}"}
    if "undecided" in sides.values():
        return {"verdict": "load", "values": values, "sides": sides,
                "text": (f"LOAD: {shown} (limit {LIMIT}); the rounds had up to {values['most other']:.2f} CPUs of other work and ran the "
                         f"calibration at {values['slow']:.2f} times the top speed {fastest:.1f} ms (median); undecided means that the "
                         f"two ratios fall on different sides of the limit, or that with more than {QUIET_CPUS} CPUs of other work a ratio "
                         f"is within {RESOLUTION} of the limit ({HISTORY_RESOLUTION} for the updates after b3); the cost was not read")}
    return {"verdict": "within", "values": values, "sides": sides, "text": f"within the limit of {LIMIT}: {shown}"}


def show(values: dict, plan: Plan) -> None:
    for key in plan.keys:
        print(f"  {key} ({plan.names[key]}{'' if key in plan.decides else '; read, not compared in this mode'}): "
              f"{values[f'raw {key}']:.3f} as timed, {values[f'top {key}']:.3f} at top speed, backend CPU "
              f"time {values[f'cpu {key}']:.3f} times, WAL bytes {values[f'wal {key}']:.3f} times, {values[f'pairs {key}']} pairs")
    print(f"  top speed: {values['top speed']:.1f} ms (the lower of {TOP_SPEED_MS} ms and the run's fastest calibration); "
          f"most other work in a counted round {values['most other']:.2f} CPUs")


if __name__ == "__main__":
    sys.exit(main())
