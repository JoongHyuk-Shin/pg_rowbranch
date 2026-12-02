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


w22d = load("rb_w22d")
w22f = load("rb_w22f")
w22b = w22d.w22b
w22 = w22d.w22
w21 = w22d.w21
rb = w22d.rb

OLD_CALL = os.environ.get("RB_OLD_CALL") == "1"

WALK = "## Walkthrough"
WALK_NEEDS = [
    (("enable",), 1, "one call of rowbranch.enable that goes through"),
    (("create_branch",), 2, "two calls of rowbranch.create_branch that go through (several branches at once)"),
    (("diff",), 1, "one call of rowbranch.diff that goes through (a branch compared with its source)"),
    (("merge", "merge_from"), 1, "one call of rowbranch.merge or rowbranch.merge_from that goes through"),
    (("conflicts", "conflicts_from"), 1, "one call of rowbranch.conflicts or rowbranch.conflicts_from that goes through "
                                         "(the refused merge reported row by row)"),
    (("drop_branch",), 1, "one call of rowbranch.drop_branch that goes through"),
]
WALK_CALLS = "SELECT funcname, sum(calls)::bigint FROM pg_stat_user_functions WHERE schemaname = 'rowbranch' GROUP BY funcname ORDER BY 1;"
WALK_OTHERS = "SELECT count(*) FROM pg_stat_activity WHERE datname = 'walk' AND pid <> pg_backend_pid();"

DEFERRED_KIDS = w22b.KIDS.replace("REFERENCES {t})", "REFERENCES {t} DEFERRABLE INITIALLY DEFERRED)")

EXCLUDED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, qty int, note text, EXCLUDE USING btree (code WITH =));\n"
            "INSERT INTO {t} SELECT k, k + 1000, 5, 'n' FROM generate_series(1, 60) k;\n"
            "CREATE TABLE {t}_kids (id int PRIMARY KEY, pcode int REFERENCES {t} (code));\n"
            "INSERT INTO {t}_kids VALUES (1, 1059);\n")
EXCLUDED_LATE = [
    "UPDATE {t} SET code = code, qty = qty * 3 WHERE id = {k} RETURNING qty;",
    "UPDATE {t} SET code = code, qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note;",
    "UPDATE {t} SET code = code, note = note || 'B' WHERE id = {k} AND qty = 5 RETURNING id;",
    "UPDATE {t} SET (code, note) = (code, note || 'B') WHERE id = {k} RETURNING note;",
    "UPDATE {t} SET code = {k} + 1000, qty = qty * 3 WHERE id = {k} AND note = 'nA' RETURNING qty;",
]

MERGED = ("CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, slot int4range, note text, EXCLUDE USING gist (slot WITH &&));\n"
          "CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop, note text);\n"
          "INSERT INTO shop SELECT k, k, int4range(k * 10, k * 10 + 5), 'n' FROM generate_series(1, 8) k;\n"
          "INSERT INTO shop_kids SELECT k, k, 'n' FROM generate_series(1, 4) k;\n"
          "CREATE EXTENSION pg_rowbranch;\nSELECT rowbranch.enable('shop');\nSELECT rowbranch.enable('shop_kids');\n"
          "SELECT rowbranch.create_branch('f');\n")
MERGED_ROWS = "SELECT 'shop', id, code, slot, note FROM shop ORDER BY id; SELECT 'shop_kids', id, pid, note FROM shop_kids ORDER BY id;"
MERGED_CASES = [
    ("the same value of a unique column inserted on both sides", "23505",
     "INSERT INTO shop VALUES (20, 100, int4range(200, 205), 'f');", "INSERT INTO shop VALUES (21, 100, int4range(210, 215), 'm');"),
    ("overlapping ranges under an exclusion constraint inserted on both sides", "23P01",
     "INSERT INTO shop VALUES (22, 122, int4range(300, 310), 'f');", "INSERT INTO shop VALUES (23, 123, int4range(305, 315), 'm');"),
    ("a referenced row deleted on f and a row that references it inserted on main", "23503",
     "DELETE FROM shop WHERE id = 5;", "INSERT INTO shop_kids VALUES (50, 5, 'm');"),
    ("a row that references shop 6 inserted on f and shop 6 deleted on main", "23503",
     "INSERT INTO shop_kids VALUES (60, 6, 'f');", "DELETE FROM shop WHERE id = 6;"),
    ("changes of different rows that break no constraint", None,
     "UPDATE shop SET note = 'f' WHERE id = 1; INSERT INTO shop_kids VALUES (70, 7, 'f');", "UPDATE shop SET note = 'm' WHERE id = 2;"),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w22h.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    cluster = rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[name](cluster)
    except (rb.JudgeFailure, w22f.rb.JudgeFailure) as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_readme_walkthrough(cluster: "rb.Cluster") -> None:
    steps = walkthrough_steps(Path("README.md").read_text(encoding="utf-8"))
    cluster.ok("CREATE DATABASE walk;")
    env = dict(cluster.env, PGDATABASE="walk", PGOPTIONS="-c track_functions=all")
    created = subprocess.run(w22f.PSQL + ["-c", "CREATE EXTENSION pg_rowbranch;"], env=env, capture_output=True, text=True, timeout=120)
    rb.expect(created.returncode == 0, f"CREATE EXTENSION failed in a new database: {created.stderr[-800:]}")
    problems: list[str] = []
    answers: list[str] = []
    for number, (block, stated) in enumerate(steps, 1):
        done = subprocess.run(w22f.PSQL, input=block, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=300)
        found = w22f.kept_lines(done.stdout)
        answers += found
        if found != stated:
            problems.append(f"block {number} of the section does not answer as the README says, run after the blocks before it in the "
                            f"same database.\n  block:\n{w22f.indent(block)}\n  the README says:\n{w22f.indent(chr(10).join(stated))}\n"
                            f"  the server answers:\n{w22f.indent(chr(10).join(found))}")
    calls = calls_made(cluster)
    print(f"{len(steps)} blocks; calls of functions in schema rowbranch that went through: {calls}")
    for names, least, what in WALK_NEEDS:
        if sum(calls.get(name, 0) for name in names) < least:
            problems.append(f"the blocks of the section do not make {what}")
    if not any(line.startswith("ERROR:") and line.split()[-1] == "RB409" for line in answers):
        problems.append("no block of the section shows a merge that is refused: no answer has a line `ERROR:  RB409`")
    rb.expect(not problems, f"{len(problems)} problem(s) with the README's section `{WALK}`:\n" + "\n".join(problems))


def walkthrough_steps(readme: str) -> list[tuple[str, list[str]]]:
    w22f.SECTION = WALK
    blocks = w22f.fenced_blocks(w22f.section_lines(readme))
    steps = []
    for position, (language, text) in enumerate(blocks):
        if language != "sql":
            continue
        following = blocks[position + 1] if position + 1 < len(blocks) else None
        rb.expect(following is not None and following[0] in ("", "text"),
                  f"a sql block of the README's section `{WALK}` is not followed by a block with its answer:\n{w22f.indent(text)}")
        steps.append((text, w22f.kept_lines(following[1])))
    rb.expect(bool(steps), f"the README's section `{WALK}` has no sql block")
    return steps


def calls_made(cluster: "rb.Cluster") -> dict[str, int]:
    cluster.env["PGDATABASE"] = "walk"
    for _ in range(40):
        if cluster.ok(WALK_OTHERS) == [["0"]]:
            break
        time.sleep(0.25)
    time.sleep(0.5)
    return {name: int(count) for name, count in cluster.ok(WALK_CALLS)}


def check_deferred_child_waits(cluster: "rb.Cluster") -> None:
    cluster.ok(DEFERRED_KIDS.format(t="shop") + DEFERRED_KIDS.format(t="twin"))
    w21.enable(cluster, ["shop", "shop_kids"])
    cluster.ok("UPDATE shop SET qty = qty WHERE id > 40;", "f")
    differences: list[str] = []
    pairs = 0
    for branch, base, kind in w22d.GROUPS:
        for number, (first, late) in enumerate(w22b.KIDS_PAIRS[:3], start=1):
            pairs += 1
            w22.pair(cluster, differences, branch, kind, str(base + 2 * number), first, late, w22b.KIDS_READ)
    print(f"{len(differences)} differences in {pairs} pairs")
    rb.expect(not differences, f"{len(differences)} differences from plain tables in {pairs} pairs of sessions (shop and shop_kids are both "
              "enabled; shop_kids.pid references shop.id DEFERRABLE INITIALLY DEFERRED and has one row for each row of shop; the first "
              "session's write of shop_kids is uncommitted when the second runs its DELETE or key UPDATE of the referenced row as one "
              "statement of its own, whose check comes at its commit; both on the same branch): " + "; ".join(differences))


def check_code_set_excluded(cluster: "rb.Cluster") -> None:
    cluster.ok(EXCLUDED.format(t="shop") + EXCLUDED.format(t="twin"))
    w21.enable(cluster, ["shop", "shop_kids"])
    cluster.ok("UPDATE shop SET qty = qty WHERE id > 40;", "f")
    differences: list[str] = []
    pairs = 0
    for branch, base, kind in w22.GROUPS:
        for number, late in enumerate(EXCLUDED_LATE, start=1):
            pairs += 1
            w22.pair(cluster, differences, branch, kind, str(base + number), w22.KEYED_FIRST, late, w22.KEYED_READ)
    print(f"{len(differences)} differences in {pairs} pairs")
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {pairs} pairs of sessions on one row (shop and shop_kids "
              "are enabled; shop.code is UNIQUE, referenced by shop_kids.pcode, and also under EXCLUDE USING btree (code WITH =); the second "
              "session's UPDATE names code in its SET list without changing it, starts while the first is uncommitted, and must act on "
              "what the first committed): " + "; ".join(differences))


def check_merge_from_constraints(cluster: "rb.Cluster") -> None:
    problems: list[str] = []
    directions = [("main", "f")] if OLD_CALL else [("main", "f"), ("f", "main")]
    number = 0
    for what, wanted, on_f, on_main in MERGED_CASES:
        for session, other in directions:
            number += 1
            cluster.env["PGDATABASE"] = "postgres"
            cluster.ok(f"CREATE DATABASE merged{number};")
            cluster.env["PGDATABASE"] = f"merged{number}"
            cluster.ok(MERGED)
            cluster.ok(on_f, "f")
            cluster.ok(on_main, "main")
            problems += merged_case(cluster, what, wanted, session, other)
    print(f"{len(problems)} problem(s) in {number} merges")
    rb.expect(not problems, f"{len(problems)} problem(s) in {number} merges whose result would break a constraint or breaks none (shop has a "
              "primary key, a unique column code and an exclusion constraint on slot; shop_kids.pid references shop.id; both enabled; f is "
              "a branch of main):\n" + "\n".join(f"- {problem}" for problem in problems))


def merged_case(cluster: "rb.Cluster", what: str, wanted: str | None, session: str, other: str) -> list[str]:
    call = f"SELECT rowbranch.merge('{other}');" if OLD_CALL else f"SELECT rowbranch.merge_from('{other}');"
    where = f"{what}; a session on {session} runs `{call}`"
    before = {branch: cluster.ok(MERGED_ROWS, branch) for branch in ("main", "f")}
    merged = cluster.run(call, session)
    after = {branch: cluster.ok(MERGED_ROWS, branch) for branch in ("main", "f")}
    print(f"{where}: error {merged.error}, result {merged.rows}")
    if merged.error != wanted:
        return [f"{where}: SQLSTATE {merged.error}, expected {wanted or 'no error'}"]
    if wanted is not None:
        return [f"{where}: refused with {wanted}, but the rows of {branch} changed" for branch in ("main", "f") if after[branch] != before[branch]]
    found: list[str] = []
    union = sorted(set(map(tuple, before["main"])) | set(map(tuple, before["f"])))
    changed = [row for row in union if not (row[0] == "shop" and row[1] in ("1", "2") and row[4] == "n")]
    if sorted(map(tuple, after[session])) != changed:
        found.append(f"{where}: {session} then holds {after[session]!r}, expected the rows of both sides' changes, {changed!r}")
    if not OLD_CALL and after[other] != before[other]:
        found.append(f"{where}: the rows of {other}, the branch merged from, changed")
    return found


CHECKS = {
    "readme_walkthrough": check_readme_walkthrough,
    "deferred_child_waits": check_deferred_child_waits,
    "merge_from_constraints": check_merge_from_constraints,
    "code_set_excluded": check_code_set_excluded,
}


if __name__ == "__main__":
    sys.exit(main())
