import importlib.util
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


w22g = load("rb_w22g")
w22d = load("rb_w22d")
w22f = load("rb_w22f")
PLAIN = w22d.PLAIN

TEMPORAL_PROBES = [
    w22f.Probe("enable_without_overlaps", r"create table \w+ \(.*without overlaps",
               "CREATE TABLE t (id int PRIMARY KEY, room int4range, during daterange, UNIQUE (room, during WITHOUT OVERLAPS));\n",
               None, w22f.ENABLE.format(table="t")),
    w22f.Probe("add_without_overlaps", r"alter table \w+ add .*without overlaps",
               "CREATE TABLE t (id int PRIMARY KEY, room int4range, during daterange);\n", "t",
               "ALTER TABLE t ADD CONSTRAINT t_room_during UNIQUE (room, during WITHOUT OVERLAPS);\n"),
]

LATE_KEY = ("CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during daterange, who text);\n" + w22g.TEMPORAL_ROWS)
ADD_KEY = "ALTER TABLE {t} ADD CONSTRAINT {t}_room_during UNIQUE (room, during WITHOUT OVERLAPS);\n"
HOLD_SECONDS = 4
ADDING = "SELECT count(*) FROM pg_stat_activity WHERE wait_event = 'PgSleep' AND pid <> pg_backend_pid();"

EXCLUSIONS = ("CREATE TABLE {t} (id int PRIMARY KEY, code int, slot int4range, span int4range, gone bool, pcode int, qty int, note text,\n"
              "  EXCLUDE USING btree (code WITH =),\n"
              "  EXCLUDE USING gist (slot WITH &&, span WITH &&),\n"
              "  EXCLUDE USING btree (pcode WITH =) WHERE (NOT gone));\n"
              "INSERT INTO {t} SELECT k, k + 1000, int4range(10 * k, 10 * k + 5), int4range(0, 100), k % 2 = 0, k + 2000, 5, 'n' "
              "FROM generate_series(1, 60) k;\n")
EXCLUSIONS_FIRST = "UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};"
EXCLUSIONS_READ = "SELECT id, code, slot, gone, qty, note FROM {t} WHERE id = {k};"
EXCLUSIONS_LATE = [
    "UPDATE {t} SET code = code + 500, note = note || 'B' WHERE id = {k} RETURNING id, code, qty, note;",
    "UPDATE {t} SET slot = int4range(lower(slot) + 1, upper(slot)), qty = qty * 3 WHERE id = {k} RETURNING id, slot, qty;",
    "UPDATE {t} SET gone = NOT gone, qty = qty * 3 WHERE id = {k} RETURNING id, gone, qty;",
]

DEFERRED = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int);\n"
            "INSERT INTO {t} SELECT k, 5 FROM generate_series(1, 100) k;\n"
            "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t} DEFERRABLE INITIALLY DEFERRED);\n"
            "INSERT INTO {t}_kids SELECT k, k FROM generate_series(1, 100) k;\n")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w22k.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    lib, check = CHECKS[name]
    w22d.sun2.PLAIN = PLAIN
    w22d.w21.PLAIN = PLAIN
    cluster = lib.Cluster(with_extension=True)
    try:
        cluster.open()
        check(cluster)
    except (w22g.rb.JudgeFailure, w22d.rb.JudgeFailure, w22f.rb.JudgeFailure) as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_enable_beside_new_key(cluster: "w22g.rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + "".join(LATE_KEY.format(t=table) for table in ("shop", "twin", "fork"))
               + ADD_KEY.format(t="twin") + ADD_KEY.format(t="fork"))
    adding = subprocess.Popen(["psql", "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-c",
                               f"BEGIN;\n{ADD_KEY.format(t='shop')}SELECT pg_sleep({HOLD_SECONDS});\nCOMMIT;"],
                              env=cluster.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    deadline = time.monotonic() + 30
    while cluster.ok(ADDING) != [["1"]]:
        w22g.rb.expect(time.monotonic() < deadline and adding.poll() is None,
                       "the session that adds the key WITHOUT OVERLAPS never reached its pg_sleep")
        time.sleep(0.1)
    enabled = None if PLAIN else cluster.run("SELECT rowbranch.enable('shop');")
    _, errors = adding.communicate(timeout=120)
    w22g.rb.expect(adding.returncode == 0, f"ALTER TABLE shop ADD CONSTRAINT ... WITHOUT OVERLAPS failed in its own session: {errors[-500:]}")
    took = enabled is not None and not enabled.error
    print(f"enable() beside the uncommitted ADD CONSTRAINT: {'not called' if enabled is None else 'error ' + str(enabled.error)}")
    differences: list[str] = []
    if took:
        cluster.ok("SELECT rowbranch.create_branch('f');")
    for branch, plain in ((None, "twin"), ("f", "fork")) if took else ((None, "twin"),):
        for statement in w22g.TEMPORAL_STATEMENTS:
            w22g.same_as_plain(cluster, differences, statement, plain, branch)
    print(f"{len(differences)} differences")
    w22g.rb.expect(not differences, f"{len(differences)} differences from a plain table after rowbranch.enable('shop') ran beside another "
                   "session's ALTER TABLE shop ADD CONSTRAINT shop_room_during UNIQUE (room, during WITHOUT OVERLAPS) (that session had run "
                   f"the ALTER TABLE and was uncommitted when enable() started, and committed {HOLD_SECONDS} s later; enable() answered "
                   f"{'error ' + str(enabled.error) if enabled is not None and enabled.error else 'without an error'}; twin and fork are "
                   "plain tables with the same key): " + "; ".join(differences))


def check_exclusion_column_late(cluster: "w22d.rb.Cluster") -> None:
    cluster.ok(EXCLUSIONS.format(t="shop") + EXCLUSIONS.format(t="twin"))
    w22d.w21.enable(cluster, ["shop"])
    cluster.ok("UPDATE shop SET qty = qty WHERE id > 40;", "f")
    differences: list[str] = []
    pairs = 0
    for branch, base, kind in w22d.w22.GROUPS:
        for number, late in enumerate(EXCLUSIONS_LATE, start=1):
            pairs += 1
            w22d.w22.pair(cluster, differences, branch, kind, str(base + number), EXCLUSIONS_FIRST, late, EXCLUSIONS_READ)
    print(f"{len(differences)} differences in {pairs} pairs")
    w22d.rb.expect(not differences, f"{len(differences)} differences from a plain table in {pairs} pairs of sessions on one row (shop is "
                   "enabled and has EXCLUDE USING btree (code WITH =), EXCLUDE USING gist (slot WITH &&, span WITH &&) and EXCLUDE USING "
                   "btree (pcode WITH =) WHERE (NOT gone); the second session's UPDATE changes a column of one of them, starts while the "
                   "first session's UPDATE of qty and note on the same row is uncommitted, and must act on what the first committed): "
                   + "; ".join(differences))


def deferred_scripts(base: int) -> list[str]:
    gone, kept, moved, late, now, then = (base + offset for offset in range(1, 7))
    return [
        f"BEGIN; DELETE FROM {{t}} WHERE id = {gone} RETURNING id; DELETE FROM {{t}}_kids WHERE id = {gone} RETURNING id; COMMIT;",
        f"BEGIN; DELETE FROM {{t}} WHERE id = {kept} RETURNING id; COMMIT;",
        f"BEGIN; UPDATE {{t}} SET id = {moved + 500} WHERE id = {moved} RETURNING id; "
        f"UPDATE {{t}}_kids SET pid = {moved + 500} WHERE id = {moved} RETURNING pid; COMMIT;",
        f"BEGIN; INSERT INTO {{t}}_kids VALUES ({late + 300}, {late + 300}) RETURNING id; "
        f"INSERT INTO {{t}} VALUES ({late + 300}, 5) RETURNING id; COMMIT;",
        f"BEGIN; SET CONSTRAINTS ALL IMMEDIATE; DELETE FROM {{t}} WHERE id = {now} RETURNING id; COMMIT;",
        f"BEGIN; DELETE FROM {{t}} WHERE id = {then} RETURNING id; SET CONSTRAINTS ALL IMMEDIATE; COMMIT;",
        "SELECT id FROM {t} ORDER BY id;",
        "SELECT id, pid FROM {t}_kids ORDER BY id;",
    ]


def check_deferred_plain_child(cluster: "w22g.rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + DEFERRED.format(t="shop") + DEFERRED.format(t="twin")
               + ("" if PLAIN else "SELECT rowbranch.enable('shop');\n"))
    differences: list[str] = []
    for statement in deferred_scripts(10):
        w22g.same_as_plain(cluster, differences, statement, "twin", None)
    alone = len(differences)
    cluster.ok("SELECT rowbranch.create_branch('f');")
    for statement in deferred_scripts(40):
        w22g.same_as_plain(cluster, differences, statement, "twin", None)
    print(f"{alone} differences while main is the only branch, {len(differences) - alone} with branch f beside it")
    w22g.rb.expect(not differences, f"{len(differences)} differences from plain tables in transactions on main (shop is enabled; the plain "
                   "table shop_kids has pid int REFERENCES shop DEFERRABLE INITIALLY DEFERRED and one row for each row of shop; twin and "
                   f"twin_kids are plain tables of the same definition; the first {alone} are from before branch f was made, the others "
                   "from statements on main with f beside it): " + "; ".join(differences))


def check_not_supported_temporal(cluster: "w22f.rb.Cluster") -> None:
    entries = w22f.readme_entries(Path("README.md").read_text(encoding="utf-8"))
    problems = []
    needed = 0
    for number, probe in enumerate(TEMPORAL_PROBES, 1):
        enabled = w22f.answer(cluster, f"temporal_{number}_enabled", probe.enabled_script())
        plain = w22f.answer(cluster, f"temporal_{number}_plain", probe.plain_script())
        print(f"{probe.name}: enabled {enabled[-1:]} plain {plain[-1:]}")
        if enabled == plain:
            continue
        needed += 1
        if not any(probe.pattern.search(w22f.flat(block)) and stated[-1:] == enabled[-1:] for block, stated in entries):
            problems.append(f"no entry for {probe.name}: the README's section `{w22f.SECTION}` has no sql block that matches "
                            f"/{probe.pattern.pattern}/ (lower case, white space folded) and whose stated answer ends with {enabled[-1:]}.\n"
                            f"  statement:\n{w22f.indent(probe.enabled_script())}\n"
                            f"  an enabled table answers:\n{w22f.indent(chr(10).join(enabled))}\n"
                            f"  a plain table answers:\n{w22f.indent(chr(10).join(plain))}")
    print(f"{len(entries)} entries with a block, {needed} of {len(TEMPORAL_PROBES)} probes answer differently from a plain table")
    w22f.rb.expect(not problems, f"{len(problems)} problem(s):\n" + "\n".join(problems))


CHECKS = {
    "not_supported_temporal": (w22f.rb, check_not_supported_temporal),
    "enable_beside_new_key": (w22g.rb, check_enable_beside_new_key),
    "exclusion_column_late": (w22d.rb, check_exclusion_column_late),
    "deferred_plain_child": (w22g.rb, check_deferred_plain_child),
}


if __name__ == "__main__":
    sys.exit(main())
