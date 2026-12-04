import importlib.util
import sys
import time
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


rb = load("rb")
gaps = load("rb_gaps")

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


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w30c.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    sys.stdout.reconfigure(line_buffering=True)
    cluster = rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[sys.argv[1]](cluster)
    except rb.JudgeFailure as failure:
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
        for end in ("COMMIT", "ROLLBACK"):
            number += 1
            branch = fresh(cluster, number, kind)
            plain = three(cluster, "main", f"twin{kind}", end)
            enabled = three(cluster, branch, f"items{kind}", end)
            what = f"{table}: three sessions on row 22 (two updates of the range behind one); first ends with {end}"
            different = [key for key in plain if plain[key] != enabled[key]]
            print(f"pair {number} ({what}): " + ("as the plain table" if not different else "DIFFERENT"))
            differences += [f"{what}: {key}: plain table {brief(plain[key])}, branch {brief(enabled[key])}" for key in different]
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


def wait_to_lock(cluster: "rb.Cluster", tag: str, waiter) -> bool:
    waiting = f"SELECT count(*) FROM pg_stat_activity WHERE application_name = '{tag}' AND wait_event_type = 'Lock';"
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline and waiter.poll() is None:
        if cluster.ok(waiting) != [["0"]]:
            time.sleep(0.5)
            return True
        time.sleep(0.05)
    return False


def raced(cluster: "rb.Cluster", branch: str, first: str, second: str, read: str, end: str) -> dict:
    sessions, tag = hold(cluster, branch, first, end)
    waiter = cluster.background(gaps.tagged(f"second-{tag}", f"\\set VERBOSITY sqlstate\n{second}"), branch)
    wait_to_lock(cluster, f"second-{tag}", waiter)
    ended = waiter.poll() is not None
    release(cluster, sessions, tag)
    output, errors = waiter.communicate(timeout=60)
    code = rb.ERROR_CODE.search(errors)
    return {ENDED: ended, PRINTED: [line for line in output.splitlines() if line], STATE: code.group(1) if code else None,
            AFTER: cluster.ok(read, branch)}


def three(cluster: "rb.Cluster", branch: str, table: str, end: str) -> dict:
    sessions, tag = hold(cluster, branch, RANGE_A.replace("{t}", table), end)
    late = f"\\set VERBOSITY sqlstate\n{RANGE_B.replace('{t}', table)}\n\\echo tag :ROW_COUNT\n"
    second = cluster.background(gaps.tagged(f"second-{tag}", late), branch)
    wait_to_lock(cluster, f"second-{tag}", second)
    third = cluster.background(gaps.tagged(f"third-{tag}", late), branch)
    wait_to_lock(cluster, f"third-{tag}", third)
    ended = [second.poll() is not None, third.poll() is not None]
    release(cluster, sessions, tag)
    printed = []
    for waiter in (second, third):
        output, errors = waiter.communicate(timeout=60)
        code = rb.ERROR_CODE.search(errors)
        printed.append([line for line in output.splitlines() if line] + ([code.group(1)] if code else []))
    return {"second and third ended before the first ended": ended, "second and third printed": printed,
            AFTER: cluster.ok(READ.replace("{t}", table), branch)}


CHECKS = {"inherited_rows_from_two_sessions": check_inherited_rows_from_two_sessions}


if __name__ == "__main__":
    sys.exit(main())
