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


rb = load("rb")

TABLES = {"acct": "A", "led": "L"}
ROLES = ["reader", "noread", "nowrite", "inserter", "policed", "full_role"]
CALLS = "rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.merge(text)"
READS_ALL = ["nowrite", "inserter", "full_role"]
HIDDEN = {"reader": ["SEC-"], "noread": ["SEC-"], "policed": ["SEC-L-OTH"]}
MAY_NOT_MERGE = {
    "reader": "it has SELECT on two columns of each table and no INSERT, UPDATE or DELETE",
    "noread": "it has no privilege on either table",
    "nowrite": "it has SELECT on each table and no INSERT, UPDATE or DELETE",
    "inserter": "it has SELECT and INSERT on each table and no UPDATE or DELETE, and the branch updated and deleted rows",
    "policed": "the policy on led lets it read and write only rows with holder = 'app', and the branch changed rows of led with holder = 'other'",
}
DIFF = "SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('f') ORDER BY tbl::text, pk::text;"
CONFLICTS = "SELECT tbl, pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('f') ORDER BY tbl::text, pk::text;"
ROWS = "SELECT id, holder, secret FROM {table} ORDER BY id;"


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w22g.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    cluster = rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[name](cluster)
    except rb.JudgeFailure as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_branch_calls_by_role(cluster: "rb.Cluster") -> None:
    cluster.ok(setup_sql())
    cluster.ok(branch_changes_sql(), "f")
    problems: list[str] = []
    problems += reads_by_role(cluster, "diff", DIFF)
    problems += refused_merges(cluster)
    cluster.ok(main_changes_sql())
    problems += reads_by_role(cluster, "conflicts", CONFLICTS)
    cluster.ok(same_as_branch_sql())
    problems += merge_by_full_role(cluster)
    print(f"{len(problems)} problem(s)")
    rb.expect(not problems, f"{len(problems)} problem(s) with rowbranch.diff, rowbranch.conflicts and rowbranch.merge called by a role "
              "that is not a superuser:\n" + "\n".join(f"- {problem}" for problem in problems))


def setup_sql() -> str:
    statements = ["CREATE EXTENSION pg_rowbranch;"]
    for table, letter in TABLES.items():
        statements.append(f"CREATE TABLE {table} (id int PRIMARY KEY, holder text NOT NULL, secret text);")
        statements.append(f"INSERT INTO {table} SELECT k, CASE WHEN k % 2 = 0 THEN 'app' ELSE 'other' END, "
                          f"'SEC-{letter}-' || CASE WHEN k % 2 = 0 THEN 'APP' ELSE 'OTH' END || '-' || k FROM generate_series(1, 6) k;")
        statements.append(f"SELECT rowbranch.enable('{table}');")
    statements.append("SELECT rowbranch.create_branch('f', 'main');")
    everyone = ", ".join(ROLES)
    statements += [f"CREATE ROLE {role};" for role in ROLES]
    statements.append(f"GRANT USAGE ON SCHEMA rowbranch TO {everyone};")
    statements.append(f"GRANT EXECUTE ON FUNCTION {CALLS} TO {everyone};")
    statements.append("GRANT SELECT (id, holder) ON acct, led TO reader;")
    statements.append("GRANT SELECT ON acct, led TO nowrite;")
    statements.append("GRANT SELECT, INSERT ON acct, led TO inserter;")
    statements.append("GRANT SELECT, INSERT, UPDATE, DELETE ON acct, led TO policed, full_role;")
    statements.append("ALTER TABLE led ENABLE ROW LEVEL SECURITY;")
    statements.append("CREATE POLICY own ON led TO policed USING (holder = 'app') WITH CHECK (holder = 'app');")
    statements.append("CREATE POLICY every ON led TO reader, nowrite, inserter, full_role USING (true) WITH CHECK (true);")
    return "\n".join(statements) + "\n"


def branch_changes_sql() -> str:
    statements = []
    for table, letter in TABLES.items():
        statements.append(f"UPDATE {table} SET secret = 'SEC-{letter}-OTH-1f' WHERE id = 1;")
        statements.append(f"UPDATE {table} SET secret = 'SEC-{letter}-APP-2f' WHERE id = 2;")
        statements.append(f"DELETE FROM {table} WHERE id = 3;")
        statements.append(f"INSERT INTO {table} VALUES (7, 'other', 'SEC-{letter}-OTH-7f'), (8, 'app', 'SEC-{letter}-APP-8f');")
    return "\n".join(statements) + "\n"


def main_changes_sql() -> str:
    return "".join(f"UPDATE {table} SET secret = 'SEC-{letter}-OTH-1m' WHERE id = 1;\n"
                   f"UPDATE {table} SET secret = 'SEC-{letter}-APP-2m' WHERE id = 2;\n" for table, letter in TABLES.items())


def same_as_branch_sql() -> str:
    return "".join(f"UPDATE {table} SET secret = 'SEC-{letter}-OTH-1f' WHERE id = 1;\n"
                   f"UPDATE {table} SET secret = 'SEC-{letter}-APP-2f' WHERE id = 2;\n" for table, letter in TABLES.items())


def reads_by_role(cluster: "rb.Cluster", call: str, query: str) -> list[str]:
    problems = []
    reference = cluster.run(query)
    rb.expect(reference.error is None and len(reference.rows) > 0,
              f"rowbranch.{call}('f') by the superuser: error {reference.error}, {len(reference.rows)} rows")
    for role in ROLES:
        found = cluster.run(f"SET ROLE {role};\n{query}")
        text = "\n".join("\t".join(row) for row in found.rows)
        print(f"{call} by {role}: error {found.error}, {len(found.rows)} rows (the superuser gets {len(reference.rows)})")
        if role in READS_ALL and (found.error, found.rows) != (None, reference.rows):
            problems.append(f"rowbranch.{call}('f') by {role}, which may read every row and column of both tables: "
                            f"{found.error or str(len(found.rows)) + ' rows'}, where the superuser gets {len(reference.rows)} rows")
        shown = sorted({word.strip('",}') for word in text.split() if any(marker in word for marker in HIDDEN.get(role, []))})
        if shown:
            problems.append(f"rowbranch.{call}('f') shows {role} values that an ordinary SELECT keeps from it: {', '.join(shown)}")
    return problems


def refused_merges(cluster: "rb.Cluster") -> list[str]:
    problems = []
    before = stored_rows(cluster)
    for role, reason in MAY_NOT_MERGE.items():
        found = cluster.run(f"BEGIN;\nSET ROLE {role};\nSELECT rowbranch.merge('f');\nROLLBACK;\n")
        print(f"merge by {role}: error {found.error}, result {found.rows}")
        if found.error != "42501":
            problems.append(f"rowbranch.merge('f') by {role}: {found.error or 'no error, result ' + str(found.rows)}, expected 42501 "
                            f"({reason}; the same changes made by its own INSERT, UPDATE and DELETE on main are refused or change no row)")
    after = stored_rows(cluster)
    rb.expect(before == after, f"the rows of main or f changed although every merge ran in a transaction that was rolled back: {before} then {after}")
    return problems


def merge_by_full_role(cluster: "rb.Cluster") -> list[str]:
    wanted = {table: cluster.ok(ROWS.format(table=table), "f") for table in TABLES}
    merged = cluster.run("SET ROLE full_role;\nSELECT rowbranch.merge('f');\n")
    print(f"merge by full_role: error {merged.error}, result {merged.rows}")
    if merged.error is not None:
        return [f"rowbranch.merge('f') by full_role, which has SELECT, INSERT, UPDATE and DELETE on both tables and a policy that "
                f"lets it read and write every row of led: {merged.error}, expected the merge"]
    found = {table: cluster.ok(ROWS.format(table=table)) for table in TABLES}
    left = cluster.ok(DIFF)
    if found != wanted or left:
        return [f"after rowbranch.merge('f') by full_role main has {found}, expected the rows of f {wanted}; diff('f') has {len(left)} rows"]
    return []


def stored_rows(cluster: "rb.Cluster") -> list[list[list[str]]]:
    return [cluster.ok(ROWS.format(table=table), branch) for table in TABLES for branch in (None, "f")]


EXPRESSION = "a / b"
GEN_ROWS = "SELECT id, a, b FROM gen ORDER BY id;"
GEN_DIFF = "SELECT tbl, pk, op FROM rowbranch.diff('{branch}') ORDER BY pk::text;"
GEN_CONFLICTS = "SELECT tbl, pk FROM rowbranch.conflicts('{branch}') ORDER BY pk::text;"


def check_merge_with_failing_virtual(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               f"CREATE TABLE gen (id int PRIMARY KEY, a int, b int, g int GENERATED ALWAYS AS ({EXPRESSION}) VIRTUAL);\n"
               "INSERT INTO gen VALUES (1, 10, 2), (2, 20, 4), (3, 30, 5), (4, 40, 8), (5, 50, 5);\n"
               "SELECT rowbranch.enable('gen');\n")
    problems: list[str] = []
    problems += branch_makes_failing_rows(cluster)
    problems += base_has_failing_row(cluster)
    problems += conflict_on_failing_row(cluster)
    print(f"{len(problems)} problem(s)")
    rb.expect(not problems, f"{len(problems)} problem(s) with rowbranch.diff, rowbranch.conflicts and rowbranch.merge on rows whose virtual "
              f"generated column ({EXPRESSION}) cannot be computed, rows that INSERT and UPDATE store as on a plain table:\n"
              + "\n".join(f"- {problem}" for problem in problems))


def branch_makes_failing_rows(cluster: "rb.Cluster") -> list[str]:
    cluster.ok("SELECT rowbranch.create_branch('f');")
    cluster.ok("UPDATE gen SET b = 0 WHERE id = 1;\nINSERT INTO gen VALUES (6, 5, 0);\nDELETE FROM gen WHERE id = 4;\n"
               "UPDATE gen SET a = 51 WHERE id = 5;\n", "f")
    problems = []
    whole = cluster.ok("SELECT to_jsonb(gen) FROM gen WHERE id = 5;", "f")
    problems += differs(cluster, "diff('f'), where f set b = 0 in row 1, inserted row 6 with b = 0, deleted row 4 and updated row 5",
                        GEN_DIFF.format(branch="f"),
                        [["gen", '{"id": 1}', "update"], ["gen", '{"id": 4}', "delete"], ["gen", '{"id": 5}', "update"], ["gen", '{"id": 6}', "insert"]])
    problems += differs(cluster, "new_row of row 5 in diff('f'), a row whose column can be computed, against to_jsonb of the row on f",
                        "SELECT new_row FROM rowbranch.diff('f') WHERE pk = '{\"id\": 5}';", whole)
    wanted = cluster.ok(GEN_ROWS, "f")
    problems += differs(cluster, "merge('f')", "SELECT rowbranch.merge('f');", [["4"]])
    problems += differs(cluster, "the rows of main after merge('f'), against the rows of f before it", GEN_ROWS, wanted)
    return problems


def base_has_failing_row(cluster: "rb.Cluster") -> list[str]:
    cluster.ok("UPDATE gen SET b = 0 WHERE id = 2;")
    cluster.ok("SELECT rowbranch.create_branch('g');")
    cluster.ok("UPDATE gen SET a = 21 WHERE id = 2;\nUPDATE gen SET a = 31 WHERE id = 3;\n", "g")
    problems = []
    problems += differs(cluster, "diff('g'), where row 2 had b = 0 on main before g was made and g updated rows 2 and 3",
                        GEN_DIFF.format(branch="g"), [["gen", '{"id": 2}', "update"], ["gen", '{"id": 3}', "update"]])
    wanted = cluster.ok(GEN_ROWS, "g")
    problems += differs(cluster, "merge('g')", "SELECT rowbranch.merge('g');", [["2"]])
    problems += differs(cluster, "the rows of main after merge('g'), against the rows of g before it", GEN_ROWS, wanted)
    return problems


def conflict_on_failing_row(cluster: "rb.Cluster") -> list[str]:
    cluster.ok("SELECT rowbranch.create_branch('h');")
    cluster.ok("UPDATE gen SET a = 22 WHERE id = 2;", "h")
    cluster.ok("UPDATE gen SET a = 23 WHERE id = 2;")
    before = cluster.ok(GEN_ROWS)
    problems = []
    problems += differs(cluster, "conflicts('h'), where h and main both updated row 2, which has b = 0",
                        GEN_CONFLICTS.format(branch="h"), [["gen", '{"id": 2}']])
    refused = cluster.run("SELECT rowbranch.merge('h');")
    print(f"merge('h'): error {refused.error}, result {refused.rows}")
    if refused.error != "RB409":
        problems.append(f"merge('h') with that conflict: {refused.error or 'no error, result ' + str(refused.rows)}, expected RB409")
    problems += differs(cluster, "the rows of main after the refused merge('h'), against the rows before it", GEN_ROWS, before)
    return problems


def differs(cluster: "rb.Cluster", what: str, sql: str, wanted: list[list[str]]) -> list[str]:
    found = cluster.run(sql)
    print(f"{what}: error {found.error}, rows {found.rows}")
    if (found.error, found.rows) == (None, wanted):
        return []
    return [f"{what}: {found.error or found.rows}, expected {wanted}"]


TEMPORAL_SHAPES = {
    "a primary key WITHOUT OVERLAPS":
        "CREATE TABLE {t} (id int, room int4range, during daterange, who text, PRIMARY KEY (room, during WITHOUT OVERLAPS));\n",
    "a unique constraint WITHOUT OVERLAPS beside a primary key":
        "CREATE TABLE {t} (id int PRIMARY KEY, room int4range, during daterange, who text, UNIQUE (room, during WITHOUT OVERLAPS));\n",
}
TEMPORAL_ROWS = "INSERT INTO {t} VALUES (1, '[1,2)', '[2026-01-01,2026-02-01)', 'a'), (2, '[2,3)', '[2026-01-01,2026-02-01)', 'b');\n"
TEMPORAL_STATEMENTS = [
    "INSERT INTO {t} VALUES (3, '[1,2)', '[2026-01-15,2026-03-01)', 'x');",
    "INSERT INTO {t} VALUES (4, '[1,2)', '[2026-02-01,2026-03-01)', 'c');",
    "UPDATE {t} SET during = '[2026-01-10,2026-02-10)' WHERE who = 'b';",
    "UPDATE {t} SET during = '[2026-01-20,2026-02-20)' WHERE who = 'a';",
    "INSERT INTO {t} VALUES (5, '[1,2)', '[2026-02-10,2026-03-05)', 'e') ON CONFLICT DO NOTHING;",
    "DELETE FROM {t} WHERE who = 'c' RETURNING who;",
    "INSERT INTO {t} VALUES (6, '[1,2)', '[2026-02-01,2026-03-01)', 'd') ON CONFLICT DO NOTHING;",
    "INSERT INTO {t} VALUES (7, '[1,2)', 'empty', 'm');",
    "UPDATE {t} SET room = '[2,3)' WHERE who = 'a';",
    "SELECT id, room, during, who FROM {t} ORDER BY id;",
]
OVERLAPS = "SELECT count(*) FROM shop x JOIN shop y ON x.room = y.room AND x.during && y.during AND x.id < y.id;"


def check_temporal_keys(cluster: "rb.Cluster") -> None:
    differences: list[str] = []
    for number, (kind, definition) in enumerate(TEMPORAL_SHAPES.items(), 1):
        cluster.env["PGDATABASE"] = "postgres"
        cluster.ok(f"CREATE DATABASE shape{number};")
        cluster.env["PGDATABASE"] = f"shape{number}"
        found = temporal_differences(cluster, definition + TEMPORAL_ROWS)
        print(f"{kind}: {len(found)} differences")
        differences += [f"{kind}: {difference}" for difference in found]
    rb.expect(not differences, f"{len(differences)} differences from a plain table for tables with a key WITHOUT OVERLAPS (shop went through "
              "rowbranch.enable(); twin and fork are plain tables of the same definition): " + "; ".join(differences))


def temporal_differences(cluster: "rb.Cluster", setup: str) -> list[str]:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + "".join(setup.format(t=table) for table in ("shop", "twin", "fork")))
    enabled = cluster.run("SELECT rowbranch.enable('shop');")
    print(f"enable(): error {enabled.error}")
    differences: list[str] = []
    if not enabled.error:
        cluster.ok("SELECT rowbranch.create_branch('f');")
    for branch, plain in ((None, "twin"),) if enabled.error else ((None, "twin"), ("f", "fork")):
        for statement in TEMPORAL_STATEMENTS:
            same_as_plain(cluster, differences, statement, plain, branch)
    if enabled.error:
        return differences
    cluster.ok("INSERT INTO shop VALUES (8, '[5,6)', '[2026-05-01,2026-06-01)', 'fside');", "f")
    cluster.ok("INSERT INTO shop VALUES (9, '[5,6)', '[2026-05-15,2026-06-15)', 'mainside');")
    merged = cluster.run("SELECT rowbranch.merge('f');")
    overlapping = cluster.ok(OVERLAPS)
    print(f"merge('f'): error {merged.error}, result {merged.rows}; overlapping pairs on main afterwards: {overlapping}")
    if merged.error != "23P01" or overlapping != [["0"]]:
        differences.append("`SELECT rowbranch.merge('f')` where f and main each inserted a row for the same room with overlapping ranges: "
                           f"{merged.error or 'no error, result ' + str(merged.rows)}, and main then holds {overlapping[0][0]} pair(s) of rows "
                           "with the same room and overlapping ranges; expected 23P01 and no such pair")
    return differences


def same_as_plain(cluster: "rb.Cluster", differences: list[str], statement: str, plain: str, branch: str | None) -> None:
    expected = cluster.run(statement.format(t=plain))
    actual = cluster.run(statement.format(t="shop"), branch)
    if (expected.error, expected.rows) != (actual.error, actual.rows):
        differences.append(f"`{statement.format(t='shop')}` on {branch or 'main'}: a plain table gives {expected.error or expected.rows!r}, "
                           f"shop {actual.error or actual.rows!r}")


CHECKS = {
    "branch_calls_by_role": check_branch_calls_by_role,
    "merge_with_failing_virtual": check_merge_with_failing_virtual,
    "temporal_keys": check_temporal_keys,
}


if __name__ == "__main__":
    sys.exit(main())
