import importlib.util
import sys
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

MAY_NOT_DROP = {
    "reader": "it has SELECT on two columns of each table and no DELETE",
    "noread": "it has no privilege on either table",
    "nowrite": "it has SELECT on each table and no INSERT, UPDATE or DELETE",
    "inserter": "it has SELECT and INSERT on each table and no UPDATE or DELETE",
    "policed": "the policy on led lets it read and delete only rows with holder = 'app', and branch f holds rows of led with holder = 'other'",
}
MERGE_REFUSALS = {
    "g": ("23505", "SEC-T-DUP", "g and main each inserted a row with code 'SEC-T-DUP' (UNIQUE (code))"),
    "h": ("23P01", "770077", "h and main each inserted a row with slot 770077 (EXCLUDE USING btree (slot WITH =))"),
}
BRANCH_NAMES = "SELECT name FROM rowbranch.branches() ORDER BY name;"
TAGS = ("CREATE TABLE tags (id int PRIMARY KEY, code text UNIQUE, slot int, EXCLUDE USING btree (slot WITH =));\n"
        "INSERT INTO tags VALUES (1, 'SEC-T-1', 1);\n"
        "SELECT rowbranch.enable('tags');\n")

CASCADE_TABLES = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int, note text);\n"
                  "INSERT INTO {t} SELECT k, 5, 'n' FROM generate_series(1, 60) k;\n"
                  "CREATE TABLE {t}_owners (id int PRIMARY KEY);\n"
                  "INSERT INTO {t}_owners SELECT k FROM generate_series(1, 60) k;\n"
                  "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t}, own int REFERENCES {t}_owners ON DELETE CASCADE);\n"
                  "INSERT INTO {t}_kids SELECT k, k, k FROM generate_series(1, 60) k;\n")
CASCADE_PAIRS = [
    ("DELETE FROM {t}_owners WHERE id = {k};", "DELETE FROM {t} WHERE id = {k} RETURNING id;"),
    ("DELETE FROM {t}_owners WHERE id = {k};", "UPDATE {t} SET id = id + 1000 WHERE id = {k} RETURNING id;"),
]

PERIOD_TABLES = ("CREATE TABLE {t}_rooms (id int4range, during daterange, PRIMARY KEY (id, during WITHOUT OVERLAPS));\n"
                 "INSERT INTO {t}_rooms VALUES ('[1,2)', '[2026-01-01,2026-02-01)'), ('[1,2)', '[2026-02-01,2026-03-01)'), "
                 "('[2,3)', '[2026-01-01,2026-03-01)');\n"
                 "CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during daterange, "
                 "CONSTRAINT {t}_room_fk FOREIGN KEY (room, PERIOD during) REFERENCES {t}_rooms (id, PERIOD during));\n"
                 "INSERT INTO {t} VALUES (1, '[1,2)', '[2026-01-10,2026-02-10)'), (2, '[2,3)', '[2026-01-05,2026-01-06)');\n")
PERIOD_STATEMENTS = [
    "INSERT INTO {t} VALUES (3, '[1,2)', '[2026-02-15,2026-03-15)');",
    "INSERT INTO {t} VALUES (4, '[1,2)', '[2026-01-20,2026-02-20)') RETURNING id;",
    "INSERT INTO {t} VALUES (5, '[3,4)', '[2026-01-20,2026-02-20)');",
    "UPDATE {t} SET during = '[2026-01-10,2026-04-10)' WHERE id = 1;",
    "UPDATE {t} SET during = '[2026-02-10,2026-02-20)' WHERE id = 1 RETURNING id;",
    "UPDATE {t} SET room = '[4,5)' WHERE id = 2;",
    "DELETE FROM {t}_rooms WHERE id = '[1,2)' AND during = '[2026-02-01,2026-03-01)';",
    "UPDATE {t}_rooms SET during = '[2026-02-01,2026-02-12)' WHERE id = '[1,2)' AND during = '[2026-02-01,2026-03-01)';",
    "SELECT id, room, during FROM {t} ORDER BY id;",
    "SELECT id, during FROM {t}_rooms ORDER BY id, during;",
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w22i.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    lib, check = CHECKS[name]
    w22d.sun2.PLAIN = w22d.PLAIN
    w22d.w21.PLAIN = w22d.PLAIN
    cluster = lib.Cluster(with_extension=True)
    try:
        cluster.open()
        check(cluster)
    except (w22g.rb.JudgeFailure, w22d.rb.JudgeFailure) as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_drop_branch_by_role(cluster: "w22g.rb.Cluster") -> None:
    first_branch = "SELECT rowbranch.create_branch('f', 'main');"
    setup = w22g.setup_sql()
    w22g.rb.expect(first_branch in setup, "the setup of rb_w22g.py no longer makes branch f the way this check expects")
    cluster.ok(setup.replace(first_branch, TAGS + first_branch) + more_setup_sql())
    cluster.ok(w22g.branch_changes_sql(), "f")
    problems: list[str] = []
    problems += merge_details(cluster)
    problems += refused_drops(cluster)
    problems += drop_by_full_role(cluster)
    print(f"{len(problems)} problem(s)")
    w22g.rb.expect(not problems, f"{len(problems)} problem(s) with rowbranch.drop_branch and with the errors of rowbranch.merge for a role "
                   "that is not a superuser:\n" + "\n".join(f"- {problem}" for problem in problems))


def more_setup_sql() -> str:
    everyone = ", ".join(w22g.ROLES)
    return "\n".join([
        f"GRANT EXECUTE ON FUNCTION rowbranch.drop_branch(text), rowbranch.create_branch(text, text), rowbranch.branches() TO {everyone};",
        "GRANT SELECT, INSERT, UPDATE, DELETE ON tags TO policed, full_role;",
        "CREATE ROLE blind;",
        "GRANT USAGE ON SCHEMA rowbranch TO blind;",
        "GRANT EXECUTE ON FUNCTION rowbranch.merge(text) TO blind;",
        "GRANT SELECT (id), INSERT, UPDATE, DELETE ON tags TO blind;",
        "SELECT rowbranch.create_branch('g', 'main');",
        "SELECT rowbranch.create_branch('h', 'main');",
        "SET rowbranch.branch = 'g';",
        "INSERT INTO tags VALUES (2, 'SEC-T-DUP', 2);",
        "SET rowbranch.branch = 'h';",
        "INSERT INTO tags VALUES (4, 'SEC-T-4', 770077);",
        "SET rowbranch.branch = 'main';",
        "INSERT INTO tags VALUES (3, 'SEC-T-DUP', 3), (5, 'SEC-T-5', 770077);",
    ]) + "\n"


def merge_details(cluster: "w22g.rb.Cluster") -> list[str]:
    problems = []
    for branch, (code, marker, what) in MERGE_REFUSALS.items():
        merge = f"SELECT rowbranch.merge('{branch}');"
        owner = cluster.run(f"BEGIN;\n{merge}\nROLLBACK;\n")
        w22g.rb.expect(owner.error == code, f"rowbranch.merge('{branch}') by the superuser, where {what}: {owner.error or owner.rows}, expected {code}")
        owner_text = w22d.w21.said(cluster, "postgres", merge)[2]
        blind = cluster.run(f"BEGIN;\nSET ROLE blind;\n{merge}\nROLLBACK;\n")
        blind_text = w22d.w21.said(cluster, "postgres", f"SET ROLE blind; {merge}")[2]
        print(f"merge('{branch}') by blind: {blind.error}; its error text names {marker}: {marker in blind_text} "
              f"(the superuser's: {marker in owner_text})")
        if blind.error != code:
            problems.append(f"rowbranch.merge('{branch}') by blind, which has INSERT, UPDATE and DELETE on tags and SELECT on its column id "
                            f"only, where {what}: {blind.error or 'no error, result ' + str(blind.rows)}, expected {code} as for the superuser")
        if marker in blind_text:
            problems.append(f"the error of rowbranch.merge('{branch}') shows blind, which may read only the column id of tags, the value "
                            f"{marker} of another column (an INSERT of the same row into a plain table by a role with these grants "
                            f"raises {code} without the key values): {' | '.join(blind_text.splitlines())[:400]}")
    return problems


def refused_drops(cluster: "w22g.rb.Cluster") -> list[str]:
    problems = []
    before = w22g.stored_rows(cluster)
    for role, reason in MAY_NOT_DROP.items():
        found = cluster.run(f"BEGIN;\nSET ROLE {role};\nSELECT rowbranch.drop_branch('f');\nROLLBACK;\n")
        print(f"drop_branch by {role}: error {found.error}")
        if found.error != "42501":
            problems.append(f"rowbranch.drop_branch('f') by {role}: {found.error or 'no error'}, expected 42501 ({reason}; the branch "
                            "holds rows of acct and led that its own DELETE statements on f are refused for or do not reach)")
    after = w22g.stored_rows(cluster)
    names = cluster.ok(BRANCH_NAMES)
    w22g.rb.expect(before == after and ["f"] in names, "the rows of main or f changed, or f is gone, although every drop_branch ran in a "
                   f"transaction that was rolled back: {before} then {after}, branches {names}")
    return problems


def drop_by_full_role(cluster: "w22g.rb.Cluster") -> list[str]:
    wanted = [cluster.ok(w22g.ROWS.format(table=table)) for table in w22g.TABLES]
    dropped = cluster.run("SET ROLE full_role;\nSELECT rowbranch.drop_branch('f');\n")
    print(f"drop_branch by full_role: error {dropped.error}")
    if dropped.error is not None:
        return [f"rowbranch.drop_branch('f') by full_role, which has SELECT, INSERT, UPDATE and DELETE on every enabled table and a policy "
                f"that lets it read and write every row of led: {dropped.error}, expected the branch to be dropped"]
    found = [cluster.ok(w22g.ROWS.format(table=table)) for table in w22g.TABLES]
    names = cluster.ok(BRANCH_NAMES)
    if found != wanted or ["f"] in names:
        return [f"after rowbranch.drop_branch('f') by full_role the branches are {names} and main has {found}, expected no f and {wanted}"]
    return []


def check_cascaded_child_waits(cluster: "w22d.rb.Cluster") -> None:
    cluster.ok(CASCADE_TABLES.format(t="shop") + CASCADE_TABLES.format(t="twin"))
    w22d.w21.enable(cluster, ["shop", "shop_owners", "shop_kids"])
    cluster.ok("UPDATE shop SET qty = qty WHERE id > 40;", "f")
    differences: list[str] = []
    pairs = 0
    for branch, base, kind in w22d.GROUPS:
        for number, (first, late) in enumerate(CASCADE_PAIRS, start=1):
            pairs += 1
            w22d.w22.pair(cluster, differences, branch, kind, str(base + 2 * number), first, late, w22d.w22b.KIDS_READ)
    print(f"{len(differences)} differences in {pairs} pairs")
    w22d.rb.expect(not differences, f"{len(differences)} differences from plain tables in {pairs} pairs of sessions (shop, shop_owners and "
                   "shop_kids are enabled; a row of shop_kids references the row of shop and the row of shop_owners with its number, the "
                   "second with ON DELETE CASCADE; the first session's DELETE of the row of shop_owners, which removes the row of "
                   "shop_kids, is uncommitted when the second starts its DELETE or key UPDATE of the row of shop, both on the same "
                   "branch): " + "; ".join(differences))


def check_period_keys(cluster: "w22g.rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + "".join(PERIOD_TABLES.format(t=table) for table in ("shop", "twin", "fork")))
    enabled = cluster.run("SELECT rowbranch.enable('shop');")
    print(f"enable(): error {enabled.error}")
    differences: list[str] = []
    if not enabled.error:
        cluster.ok("SELECT rowbranch.create_branch('f');")
    for branch, plain in ((None, "twin"),) if enabled.error else ((None, "twin"), ("f", "fork")):
        for statement in PERIOD_STATEMENTS:
            w22g.same_as_plain(cluster, differences, statement, plain, branch)
    print(f"{len(differences)} differences")
    w22g.rb.expect(not differences, f"{len(differences)} differences from a plain table for a table with a foreign key that has a PERIOD "
                   "(shop went through rowbranch.enable() and references the plain table shop_rooms, whose primary key is WITHOUT "
                   "OVERLAPS; twin and fork are plain tables of the same definition with their own twin_rooms and fork_rooms): "
                   + "; ".join(differences))


CHECKS = {
    "drop_branch_by_role": (w22g.rb, check_drop_branch_by_role),
    "cascaded_child_waits": (w22d.rb, check_cascaded_child_waits),
    "period_keys": (w22g.rb, check_period_keys),
}


if __name__ == "__main__":
    sys.exit(main())
