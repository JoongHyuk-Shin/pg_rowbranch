import importlib.util
import os
import subprocess
import sys
import time
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


w22k = load("rb_w22k")
w22g = w22k.w22g
PLAIN = w22k.PLAIN
SLEEPING = "SELECT count(*) FROM pg_stat_activity WHERE wait_event = 'PgSleep' AND pid <> pg_backend_pid();"
SNAPSHOT_SECONDS = 5
HOLD_SECONDS = 8
CALL_HOLD_SECONDS = 4
ENABLE = "SELECT rowbranch.enable('shop');\n"
DISABLE = "SELECT rowbranch.disable('shop');\n"
NEW_ROW = "INSERT INTO {t} (id, room, during, who) VALUES ({id}, '[5,6)', '[2026-03-01,2026-04-01)', '{who}');"
ALTERS = {
    "unique": ("ALTER TABLE {t} ADD CONSTRAINT {t}_who UNIQUE (who);",
               [NEW_ROW.replace("{id}", "8").replace("{who}", "a"), NEW_ROW.replace("{id}", "9").replace("{who}", "n"),
                "SELECT id, who FROM {t} ORDER BY id;"]),
    "column": ("ALTER TABLE {t} ADD COLUMN extra int;",
               ["UPDATE {t} SET extra = id * 2;", NEW_ROW.replace("{id}", "8").replace("{who}", "n"),
                "SELECT id, who, extra FROM {t} ORDER BY id;"]),
    "temporal": (w22k.ADD_KEY.strip(),
                 [w22g.TEMPORAL_STATEMENTS[0], w22g.TEMPORAL_STATEMENTS[1], w22g.TEMPORAL_STATEMENTS[-1]]),
    "check": ("ALTER TABLE {t} ADD CONSTRAINT {t}_who_check CHECK (who <> 'q');",
              [NEW_ROW.replace("{id}", "8").replace("{who}", "q"), NEW_ROW.replace("{id}", "9").replace("{who}", "n"),
               "SELECT id, who FROM {t} ORDER BY id;"]),
    "default": ("ALTER TABLE {t} ALTER COLUMN who SET DEFAULT 'z';",
                ["INSERT INTO {t} (id, room, during) VALUES (8, '[5,6)', '[2026-03-01,2026-04-01)');",
                 "SELECT id, who FROM {t} ORDER BY id;"]),
    "not_null": ("ALTER TABLE {t} ALTER COLUMN who SET NOT NULL;",
                 ["INSERT INTO {t} (id, room, during) VALUES (8, '[5,6)', '[2026-03-01,2026-04-01)');",
                  "SELECT id, who FROM {t} ORDER BY id;"]),
    "index": ("CREATE UNIQUE INDEX {t}_who_idx ON {t} (who);",
              [NEW_ROW.replace("{id}", "8").replace("{who}", "a"), NEW_ROW.replace("{id}", "9").replace("{who}", "n"),
               "SELECT id, who FROM {t} ORDER BY id;"]),
}
NO_RACE = os.environ.get("RB_NO_RACE") == "1"


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w22n.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    cluster = w22g.rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[name](cluster)
    except w22g.rb.JudgeFailure as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_enable_old_snapshot(cluster: "w22g.rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + "".join(w22k.LATE_KEY.format(t=table) for table in ("shop", "twin", "fork", "calm"))
               + w22k.ADD_KEY.format(t="twin") + w22k.ADD_KEY.format(t="fork"))
    if not PLAIN:
        calm = cluster.run("BEGIN ISOLATION LEVEL REPEATABLE READ;\nSELECT 1;\nSELECT rowbranch.enable('calm');\nCOMMIT;\n"
                           "INSERT INTO calm VALUES (3, '[1,2)', '[2026-05-01,2026-06-01)', 'c');\nSELECT count(*) FROM calm;")
        w22g.rb.expect(not calm.error and calm.rows[-1:] == [["3"]],
                       "rowbranch.enable('calm') in a REPEATABLE READ transaction beside no other session, then an INSERT and a count of "
                       f"the three rows, answered {calm.error or calm.rows!r}; that works on main today and must go on working")
    enabling = session(cluster, f"BEGIN ISOLATION LEVEL REPEATABLE READ;\nSELECT 1;\nSELECT pg_sleep({SNAPSHOT_SECONDS});\n"
                       + ("" if PLAIN else ENABLE) + "COMMIT;")
    wait_for_sleepers(cluster, 1, [enabling], "the REPEATABLE READ session never reached its pg_sleep")
    adding = session(cluster, f"BEGIN;\n{w22k.ADD_KEY.format(t='shop')}SELECT pg_sleep({HOLD_SECONDS});\nCOMMIT;")
    wait_for_sleepers(cluster, 2, [enabling, adding], "the session that adds the key WITHOUT OVERLAPS did not reach its pg_sleep while "
                      "the REPEATABLE READ session was still in its own")
    _, add_errors = adding.communicate(timeout=120)
    _, enable_errors = enabling.communicate(timeout=120)
    w22g.rb.expect(adding.returncode == 0, f"ALTER TABLE shop ADD CONSTRAINT ... WITHOUT OVERLAPS failed in its own session: {add_errors[-500:]}")
    answer = "not called" if PLAIN else ("without an error" if enabling.returncode == 0 else "error " + " ".join(enable_errors.split())[-60:])
    took = not PLAIN and enabling.returncode == 0
    print(f"enable() in the REPEATABLE READ transaction: {answer}")
    differences: list[str] = []
    if took:
        cluster.ok("SELECT rowbranch.create_branch('f');")
    for branch, plain in ((None, "twin"), ("f", "fork")) if took else ((None, "twin"),):
        for statement in w22g.TEMPORAL_STATEMENTS:
            w22g.same_as_plain(cluster, differences, statement, plain, branch)
    print(f"{len(differences)} differences")
    w22g.rb.expect(not differences, f"{len(differences)} differences from a plain table after rowbranch.enable('shop') ran in a REPEATABLE "
                   "READ transaction whose snapshot is older than another session's ALTER TABLE shop ADD CONSTRAINT shop_room_during UNIQUE "
                   "(room, during WITHOUT OVERLAPS) (the transaction ran SELECT 1 first; the other session then ran the ALTER TABLE and "
                   f"committed {HOLD_SECONDS} s later; enable() started in between and answered {answer}; twin and fork are plain tables "
                   "with the same key): " + "; ".join(differences))


def check_alter_beside_disable(cluster: "w22g.rb.Cluster") -> None:
    differences = alter_beside(cluster, "disable", DISABLE, ENABLE, list(ALTERS))
    w22g.rb.expect(not differences, f"{len(differences)} differences from a plain table for a statement that changes shop's definition and "
                   + (f"started while another session's rowbranch.disable('shop') was uncommitted (that session committed {CALL_HOLD_SECONDS} "
                      "s later, so shop was a plain table again when the statement went on" if not NO_RACE else
                      "started after rowbranch.disable('shop') had committed (RB_NO_RACE=1")
                   + "; twin is a plain table of the same definition): " + "; ".join(differences))


def check_alter_beside_enable(cluster: "w22g.rb.Cluster") -> None:
    differences = alter_beside(cluster, "enable", ENABLE, "", [case for case in ALTERS if case != "temporal"])
    w22g.rb.expect(not differences, f"{len(differences)} differences from a plain table for a statement that changes shop's definition and "
                   + (f"started while another session's rowbranch.enable('shop') was uncommitted (that session committed {CALL_HOLD_SECONDS} "
                      "s later, so shop was an enabled table when the statement went on" if not NO_RACE else
                      "started after rowbranch.enable('shop') had committed (RB_NO_RACE=1")
                   + "; twin is a plain table of the same definition): " + "; ".join(differences))


def alter_beside(cluster: "w22g.rb.Cluster", name: str, call: str, before: str, cases: list[str]) -> list[str]:
    differences: list[str] = []
    for case in cases:
        alter, after = ALTERS[case]
        cluster.env["PGDATABASE"] = "postgres"
        cluster.ok(f"CREATE DATABASE {name}_{case};")
        cluster.env["PGDATABASE"] = f"{name}_{case}"
        cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + "".join(w22k.LATE_KEY.format(t=table) for table in ("shop", "twin"))
                   + ("" if PLAIN else before))
        found: list[str] = []
        calling = session(cluster, "BEGIN;\n" + ("" if PLAIN else call)
                          + ("" if NO_RACE else f"SELECT pg_sleep({CALL_HOLD_SECONDS});\n") + "COMMIT;")
        if NO_RACE:
            calling.wait(timeout=120)
        else:
            wait_for_sleepers(cluster, 1, [calling], f"the session that calls {name}() never reached its pg_sleep")
        w22g.same_as_plain(cluster, found, alter, "twin", None)
        _, errors = calling.communicate(timeout=120)
        w22g.rb.expect(calling.returncode == 0, f"rowbranch.{name}('shop') failed in its own session: {errors[-500:]}")
        for statement in after:
            w22g.same_as_plain(cluster, found, statement, "twin", None)
        print(f"{case}: {len(found)} differences")
        differences += found
    return differences


def session(cluster: "w22g.rb.Cluster", script: str) -> subprocess.Popen:
    return subprocess.Popen(["psql", "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=sqlstate", "-c", script],
                            env=cluster.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)


def wait_for_sleepers(cluster: "w22g.rb.Cluster", wanted: int, sessions: list[subprocess.Popen], problem: str) -> None:
    deadline = time.monotonic() + 30
    while cluster.ok(SLEEPING) != [[str(wanted)]]:
        w22g.rb.expect(time.monotonic() < deadline and all(one.poll() is None for one in sessions), problem)
        time.sleep(0.1)


CHECKS = {
    "enable_old_snapshot": check_enable_old_snapshot,
    "alter_beside_disable": check_alter_beside_disable,
    "alter_beside_enable": check_alter_beside_enable,
}


if __name__ == "__main__":
    sys.exit(main())
