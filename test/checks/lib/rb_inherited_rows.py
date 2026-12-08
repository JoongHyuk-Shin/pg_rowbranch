import queue
import shutil
import subprocess
import sys
import threading
import time
import typing
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_gaps as gaps


KINDS = {
    "": ("a table without a second key", "(id int PRIMARY KEY, val text NOT NULL)", ""),
    "_u": ("a table with a UNIQUE column", "(id int PRIMARY KEY, code int NOT NULL UNIQUE, val text NOT NULL)", "{k}, "),
}
ROWS = "SELECT g, {c}CASE WHEN g BETWEEN 21 AND 40 THEN 'f' || g ELSE 'v' || g END FROM generate_series(1, 60) g"
READ = "SELECT * FROM {t} ORDER BY id;"
RANGE_A = "UPDATE {t} SET val = val || 'A' WHERE id BETWEEN 15 AND 25;"
RANGE_B = "UPDATE {t} SET val = val || 'B' WHERE id BETWEEN 20 AND 30;"
WHOLE = "UPDATE {t} SET val = val || 'W';"
BY_KEY = "UPDATE {t} SET val = val || 'K' WHERE id = 22;"
UPSERT = "INSERT INTO {t} VALUES (22, {c22}'u') ON CONFLICT (id) DO UPDATE SET val = {t}.val || 'U';"
PLAIN_INSERT = "update, then plain insert of a key it wrote"
REPLACED_KEY = "delete and insert of one key, then update"
PAIRS = [
    ("update beside update", RANGE_A, RANGE_B),
    ("update beside the same update", RANGE_A, RANGE_A),
    ("update, then delete", RANGE_A, "DELETE FROM {t} WHERE id BETWEEN 20 AND 30;"),
    ("delete, then update", "DELETE FROM {t} WHERE id BETWEEN 15 AND 25;", RANGE_B),
    ("update, then upsert of a key it wrote", RANGE_A, UPSERT),
    ("upsert, then update", UPSERT, RANGE_B),
    (PLAIN_INSERT, RANGE_A, "INSERT INTO {t} VALUES (22, {c22}'n');"),
    ("plain insert of a new key, then update of the whole table", "INSERT INTO {t} VALUES (61, {c61}'n');", WHOLE),
    (REPLACED_KEY, "DELETE FROM {t} WHERE id = 22;\nINSERT INTO {t} VALUES (22, {c22}'n');", RANGE_B),
    ("update of the whole table, then update by key", WHOLE, BY_KEY),
    ("update by key, then update of the whole table", BY_KEY, WHOLE),
]
SECOND = {
    "read committed": "{sql}\n\\echo tag :ROW_COUNT\n",
    "repeatable read": "BEGIN ISOLATION LEVEL REPEATABLE READ;\n{sql}\n\\echo tag :ROW_COUNT\nCOMMIT;\n",
}
ENDED = "second ended before the first ended"
PRINTED = "second printed"
STATE = "second's SQLSTATE"
AFTER = "rows afterwards"
ORDER = "how the held schedule went"


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_inherited_rows.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    sys.stdout.reconfigure(line_buffering=True)
    cluster = rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[sys.argv[1]](cluster)
    except rb.CheckFailure as failure:
        print(f"FAIL: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {sys.argv[1]}")
    return 0


def check_inherited_rows_from_two_sessions(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + "".join(
        f"CREATE TABLE items{kind} {columns};\nINSERT INTO items{kind} SELECT g, {code.replace('{k}', 'g')}'v' || g FROM generate_series(1, 60) g;\n"
        f"SELECT rowbranch.enable('items{kind}');\n" for kind, (_, columns, code) in KINDS.items()) + "SELECT rowbranch.create_branch('f');")
    cluster.ok("".join(f"UPDATE items{kind} SET val = 'f' || id WHERE id BETWEEN 21 AND 40;\n" for kind in KINDS), "f")
    differences: list[str] = []
    number = 0
    for kind, (table, _, _) in KINDS.items():
        for name, first, second in PAIRS:
            for level, template in SECOND.items():
                for end in ("COMMIT", "ROLLBACK"):
                    number += 1
                    branch = fresh(cluster, number, kind)
                    late = template.replace("{sql}", second)
                    plain = raced(cluster, "main", on(first, "twin", kind), on(late, "twin", kind), on(READ, "twin", kind), end)
                    enabled = raced(cluster, branch, on(first, "items", kind), on(late, "items", kind), on(READ, "items", kind), end)
                    what = f"{table}: {name}; second under {level}; first ends with {end}"
                    skipped = left_open(name, level, end)
                    different = [key for key in plain if key not in skipped and plain[key] != enabled[key]]
                    print(f"pair {number} ({what}): " + ("as the plain table" if not different else "DIFFERENT")
                          + (f"; not compared: {', '.join(skipped)}" if skipped else ""))
                    differences += [f"{what}: {key}: plain table {brief(plain[key])}, branch {brief(enabled[key])}" for key in different]
        for schedule, (run, wanted) in SCHEDULES.items():
            for end, order in wanted.items():
                number += 1
                branch = fresh(cluster, number, kind)
                plain = three(cluster, "main", f"twin{kind}", end, run)
                enabled = three(cluster, branch, f"items{kind}", end, run)
                what = f"{table}: three sessions on row 22 (two updates of the range behind one), {schedule}; first ends with {end}"
                different = [key for key in plain if key != ORDER and plain[key] != enabled[key]]
                print(f"pair {number} ({what}): " + ("as the plain table" if not different else "DIFFERENT")
                      + f"; held schedule went: plain {', '.join(plain[ORDER])}, branch {', '.join(enabled[ORDER])}")
                differences += [f"{what}: {key}: plain table {brief(plain[key])}, branch {brief(enabled[key])}" for key in different]
                if enabled[ORDER] != order:
                    differences.append(f"{what}: the branch went {', '.join(enabled[ORDER])}, not {', '.join(order)}")
    for line in differences[:12]:
        print(f"  {line}")
    rb.expect(not differences, f"{len(differences)} answers of the later session, or rows afterwards, differ from the plain table's in "
              f"{number} pairs of sessions that write the same inherited rows of one branch; the first: {differences[0] if differences else ''}")


def on(sql: str, table: str, kind: str) -> str:
    code = KINDS[kind][2]
    return sql.replace("{t}", f"{table}{kind}").replace("{c22}", code.replace("{k}", "22")).replace("{c61}", code.replace("{k}", "61"))


def left_open(name: str, level: str, end: str) -> tuple[str, ...]:
    if name == PLAIN_INSERT:
        return (ENDED,)
    if name == REPLACED_KEY and level == "read committed" and end == "COMMIT":
        return (PRINTED, AFTER)
    return ()


def brief(value: object) -> str:
    text = str(value)
    return text if len(text) <= 300 else text[:300] + " ..."


def fresh(cluster: "rb.Cluster", number: int, kind: str) -> str:
    branch = f"c{number}"
    _, columns, code = KINDS[kind]
    cluster.ok(f"DROP TABLE IF EXISTS twin{kind};\nCREATE TABLE twin{kind} {columns};\n"
               f"INSERT INTO twin{kind} {ROWS.replace('{c}', code.replace('{k}', 'g'))};\nSELECT rowbranch.create_branch('{branch}', 'f');")
    return branch


def hold(cluster: "rb.Cluster", branch: str, sql: str, end: str) -> tuple[tuple, str]:
    tag = f"held-{time.monotonic_ns()}"
    gate = cluster.background(gaps.tagged(f"gate-{tag}", "SELECT pg_advisory_lock(1);\nSELECT pg_sleep(600);\n"), "main")
    gaps.must_wait_for(cluster, gaps.parked(f"gate-{tag}"), "the gate session")
    holder = cluster.background(gaps.tagged(tag, f"BEGIN;\n{sql}\nSELECT pg_advisory_lock(1);\n{end};\n"), branch)
    gaps.must_wait_for(cluster, f"application_name = '{tag}' AND wait_event_type = 'Lock' AND wait_event = 'advisory'",
                       f"the session on {branch} to hold `{sql}` uncommitted")
    return (gate, holder), tag


def release(cluster: "rb.Cluster", sessions: tuple, tag: str) -> None:
    gate, holder = sessions
    cluster.ok(f"SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = 'gate-{tag}';")
    gate.communicate(timeout=60)
    _, errors = holder.communicate(timeout=60)
    rb.expect(holder.returncode == 0, f"the session {tag} failed: {errors[-500:]}")


def settle(cluster: "rb.Cluster", waiter: subprocess.Popen, tag: str, blockers: list[str], stop: "Held | None" = None) -> str:
    names = ", ".join(f"'{name}'" for name in blockers)
    blocked = (f"SELECT split_part(b.application_name, '-', 1) FROM pg_stat_activity w, pg_stat_activity b WHERE w.application_name = '{tag}' "
               f"AND b.application_name IN ({names}) AND b.pid = ANY (pg_blocking_pids(w.pid)) ORDER BY 1;")
    deadline = time.monotonic() + 60
    while True:
        if waiter.poll() is not None:
            return "ended"
        if stop is not None and stop.is_at_stop():
            return "stopped"
        waiting_for = cluster.ok(blocked)
        if waiting_for:
            return "waited for " + " and ".join(row[0] for row in waiting_for)
        rb.expect(time.monotonic() < deadline, f"the session {tag} neither ended nor waited for one of {', '.join(blockers)} in 60 s")
        time.sleep(0.05)


def raced(cluster: "rb.Cluster", branch: str, first: str, second: str, read: str, end: str) -> dict:
    sessions, tag = hold(cluster, branch, first, end)
    waiter = cluster.background(gaps.tagged(f"second-{tag}", f"\\set VERBOSITY sqlstate\n{second}"), branch)
    settle(cluster, waiter, f"second-{tag}", [tag])
    ended = waiter.poll() is not None
    release(cluster, sessions, tag)
    output, errors = waiter.communicate(timeout=60)
    code = rb.ERROR_CODE.search(errors)
    return {ENDED: ended, PRINTED: [line for line in output.splitlines() if line], STATE: code.group(1) if code else None,
            AFTER: cluster.ok(read, branch)}


def three(cluster: "rb.Cluster", branch: str, table: str, end: str, schedule: "Schedule") -> dict:
    sessions, tag = hold(cluster, branch, RANGE_A.replace("{t}", table), end)
    late = f"\\set VERBOSITY sqlstate\n{RANGE_B.replace('{t}', table)}\n\\echo tag :ROW_COUNT\n"
    second = cluster.background(gaps.tagged(f"second-{tag}", late), branch)
    settle(cluster, second, f"second-{tag}", [tag])
    third = cluster.background(gaps.tagged(f"third-{tag}", late), branch)
    settle(cluster, third, f"third-{tag}", [tag, f"second-{tag}"])
    ended = [second.poll() is not None, third.poll() is not None]
    order = schedule(cluster, sessions, tag, second, third)
    printed = []
    for waiter in (second, third):
        output, errors = waiter.communicate(timeout=60)
        code = rb.ERROR_CODE.search(errors)
        printed.append([line for line in output.splitlines() if line] + ([code.group(1)] if code else []))
    return {"second and third ended before the first ended": ended, ORDER: order, "second and third printed": printed,
            AFTER: cluster.ok(READ.replace("{t}", table), branch)}


def third_after_second(cluster: "rb.Cluster", sessions: tuple, tag: str, second: subprocess.Popen, third: subprocess.Popen) -> list[str]:
    held = Held(cluster, f"third-{tag}", third)
    try:
        release(cluster, sessions, tag)
        return ["second " + settle(cluster, second, f"second-{tag}", [f"third-{tag}"])]
    finally:
        held.free()


def second_after_third(cluster: "rb.Cluster", sessions: tuple, tag: str, second: subprocess.Popen, third: subprocess.Popen) -> list[str]:
    held = Held(cluster, f"second-{tag}", second)
    try:
        release(cluster, sessions, tag)
        return ["third " + settle(cluster, third, f"third-{tag}", [f"second-{tag}"])]
    finally:
        held.free()


def third_stopped_at_insert(cluster: "rb.Cluster", sessions: tuple, tag: str, second: subprocess.Popen, third: subprocess.Popen) -> list[str]:
    held_second = Held(cluster, f"second-{tag}", second)
    try:
        held_third = Held(cluster, f"third-{tag}", third, SPECULATIVE_INSERT)
        try:
            release(cluster, sessions, tag)
            order = ["third " + settle(cluster, third, f"third-{tag}", [f"second-{tag}"], held_third)]
            held_second.free()
            order.append("second " + settle(cluster, second, f"second-{tag}", [f"third-{tag}"]))
            order.append("third " + settle(cluster, third, f"third-{tag}", [f"second-{tag}"], held_third))
            return order
        finally:
            held_third.free()
    finally:
        held_second.free()


class Held:
    def __init__(self, cluster: "rb.Cluster", tag: str, session: subprocess.Popen, stop_at: str | None = None) -> None:
        rb.expect(shutil.which("gdb") is not None, "gdb is needed to hold a session at a fixed point of a schedule")
        pids = cluster.ok(f"SELECT pid FROM pg_stat_activity WHERE application_name = '{tag}';")
        self.tag = tag
        self.gdb: subprocess.Popen | None = None
        if session.poll() is not None or not pids:
            return
        self.results: "queue.Queue[str]" = queue.Queue()
        self.stopped = threading.Event()
        self.reason = ""
        self.exited = threading.Event()
        self.gdb = subprocess.Popen(["gdb", "-q", "-nx", "--interpreter=mi3"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, text=True)
        threading.Thread(target=self.read, daemon=True).start()
        try:
            for command in ("-gdb-set mi-async on", "-gdb-set non-stop on", "-gdb-set confirm off",
                            "-interpreter-exec console \"handle all nostop noprint pass\""):
                self.ask(command)
            self.ask(f"-target-attach {pids[0][0]}")
            self.wait_for_stop()
            if stop_at is not None:
                self.ask(f"-break-insert {stop_at}")
                self.stopped.clear()
                self.ask("-exec-continue --all")
        except BaseException:
            try:
                self.free()
            finally:
                if self.gdb is not None:
                    self.gdb.kill()
                    self.gdb = None
            raise

    def read(self) -> None:
        for line in self.gdb.stdout:
            if line.startswith("^"):
                self.results.put(line.rstrip())
            elif line.startswith("=thread-group-exited") or line.startswith('*stopped,reason="exited'):
                self.exited.set()
            elif line.startswith("*stopped"):
                self.reason = line
                self.stopped.set()
        self.exited.set()

    def ask(self, command: str, strict: bool = True) -> str:
        self.gdb.stdin.write(command + "\n")
        self.gdb.stdin.flush()
        answer = self.results.get(timeout=60)
        rb.expect(not strict or not answer.startswith("^error"), f"gdb on the session {self.tag} refused `{command}`: {answer}")
        return answer

    def wait_for_stop(self) -> None:
        deadline = time.monotonic() + 60
        while not self.stopped.wait(0.05) and not self.exited.is_set():
            rb.expect(time.monotonic() < deadline, f"gdb did not stop the session {self.tag} in 60 s")

    def wait_for_exit(self) -> None:
        rb.expect(self.exited.wait(60), f"the session {self.tag} neither stopped nor exited in 60 s")

    def is_at_stop(self) -> bool:
        return self.gdb is not None and self.stopped.is_set() and 'reason="breakpoint-hit"' in self.reason

    def free(self) -> None:
        if self.gdb is None:
            return
        if not self.exited.is_set() and not self.stopped.is_set():
            if self.ask("-exec-interrupt --all", strict=False).startswith("^error"):
                self.wait_for_exit()
            else:
                self.wait_for_stop()
        if not self.exited.is_set() and self.ask("-target-detach", strict=False).startswith("^error"):
            self.wait_for_exit()
        self.gdb.stdin.write("-gdb-exit\n")
        self.gdb.stdin.flush()
        self.gdb.wait(timeout=60)
        self.gdb = None


SPECULATIVE_INSERT = "heapam_tuple_insert_speculative"
Schedule = typing.Callable[["rb.Cluster", tuple, str, subprocess.Popen, subprocess.Popen], list[str]]
SCHEDULES: dict[str, tuple[Schedule, dict[str, list[str]]]] = {
    "the third held until the second has ended":
        (third_after_second, {"COMMIT": ["second ended"], "ROLLBACK": ["second ended"]}),
    "the second held until the third has ended":
        (second_after_third, {"COMMIT": ["third ended"], "ROLLBACK": ["third ended"]}),
    "the second held until the third is about to insert its first new row version, then the third held there until the second has ended":
        (third_stopped_at_insert, {"COMMIT": ["third stopped", "second waited for third", "third stopped"]}),
}


CHECKS = {"inherited_rows_from_two_sessions": check_inherited_rows_from_two_sessions}


if __name__ == "__main__":
    sys.exit(main())
