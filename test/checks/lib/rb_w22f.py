import importlib.util
import os
import re
import subprocess
import sys
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent
SECTION = "## Not supported"
PSQL = ["psql", "-X", "-q", "-A", "-t", "-v", "VERBOSITY=sqlstate"]
ENABLE = "SELECT rowbranch.enable('{table}');\n"
ITEMS = "CREATE TABLE t (id int PRIMARY KEY, v text);\nINSERT INTO t VALUES (1, 'a'), (2, 'b');\n"


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


rb = load("rb")


class Probe:
    def __init__(self, name: str, pattern: str, before: str, table: str | None, statement: str) -> None:
        self.name = name
        self.pattern = re.compile(pattern)
        self.before = before
        self.table = table
        self.statement = statement

    def enabled_script(self) -> str:
        return self.before + (ENABLE.format(table=self.table) if self.table else "") + self.statement

    def plain_script(self) -> str:
        return self.before + (self.statement if self.table else "")


PROBES = [
    Probe("where_current_of", r"where current of", ITEMS, "t",
          "BEGIN;\nDECLARE c CURSOR FOR SELECT * FROM t FOR UPDATE;\nFETCH c;\nUPDATE t SET v = 'x' WHERE CURRENT OF c;\n"),
    Probe("tablesample", r"tablesample", ITEMS, "t", "SELECT count(*) FROM t TABLESAMPLE SYSTEM (100);\n"),
    Probe("ctid", r"\bctid\b", ITEMS, "t", "SELECT ctid FROM t WHERE id = 1;\n"),
    Probe("tableoid", r"\btableoid\b", ITEMS, "t", "SELECT tableoid::regclass FROM t WHERE id = 1;\n"),
    Probe("relkind", r"\brelkind\b", ITEMS, "t", "SELECT relkind FROM pg_class WHERE oid = 't'::regclass;\n"),
    Probe("relation_size", r"pg_(total_)?relation_size", ITEMS, "t", "SELECT pg_relation_size('t') > 0;\n"),
    Probe("inherits", r"inherits\s*\(", ITEMS, "t", "CREATE TABLE child () INHERITS (t);\n"),
    Probe("publication", r"create publication", ITEMS, "t", "CREATE PUBLICATION pub FOR TABLE t;\n"),
    Probe("attach_partition", r"attach partition",
          "CREATE TABLE parent (id int PRIMARY KEY, v text) PARTITION BY RANGE (id);\n" + ITEMS, "t",
          "ALTER TABLE parent ATTACH PARTITION t FOR VALUES FROM (0) TO (100);\n"),
    Probe("cascade_from_plain", r"on delete cascade",
          ITEMS + "CREATE TABLE child (id int PRIMARY KEY, tid int REFERENCES t ON DELETE CASCADE);\nINSERT INTO child VALUES (1, 1);\n", "t",
          "DELETE FROM t WHERE id = 1;\n"),
    Probe("alter_inherit", r"\binherit\b", ITEMS + "CREATE TABLE base (id int, v text);\n", "t", "ALTER TABLE t INHERIT base;\n"),
    Probe("enable_partitioned", r"partition by",
          "CREATE TABLE t (id int PRIMARY KEY, v text) PARTITION BY RANGE (id);\n", None, ENABLE.format(table="t")),
    Probe("enable_temporary", r"create temp(orary)? table",
          "CREATE TEMPORARY TABLE t (id int PRIMARY KEY, v text);\n", None, ENABLE.format(table="t")),
    Probe("enable_without_key", r"create table \w+ \(\s*v text\s*\)",
          "CREATE TABLE t (v text);\n", None, ENABLE.format(table="t")),
    Probe("enable_typed", r"create table \w+ of ",
          "CREATE TYPE pair AS (id int, v text);\nCREATE TABLE t OF pair (PRIMARY KEY (id));\n", None, ENABLE.format(table="t")),
    Probe("enable_inheritance_child", r"inherits\s*\(",
          "CREATE TABLE base (id int PRIMARY KEY, v text);\nCREATE TABLE t (PRIMARY KEY (id)) INHERITS (base);\n", None, ENABLE.format(table="t")),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w22f.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_not_supported_list(cluster: "rb.Cluster") -> None:
    entries = readme_entries(Path("README.md").read_text(encoding="utf-8"))
    problems = []
    for number, (block, stated) in enumerate(entries, 1):
        found = answer(cluster, f"entry_{number}", block)
        if found != stated:
            problems.append(f"entry {number} of the README's section does not answer as it says.\n  block:\n{indent(block)}\n"
                            f"  the README says:\n{indent(chr(10).join(stated))}\n  the server answers:\n{indent(chr(10).join(found))}")
    needed = 0
    for number, probe in enumerate(PROBES, 1):
        enabled = answer(cluster, f"probe_{number}_enabled", probe.enabled_script())
        plain = answer(cluster, f"probe_{number}_plain", probe.plain_script())
        print(f"{probe.name}: enabled {enabled[-1:]} plain {plain[-1:]}")
        if enabled == plain:
            continue
        needed += 1
        if not any(probe.pattern.search(flat(block)) and stated[-1:] == enabled[-1:] for block, stated in entries):
            problems.append(f"no entry for {probe.name}: the section has no sql block that matches /{probe.pattern.pattern}/ "
                            f"and whose stated answer ends with {enabled[-1:]}.\n  statement:\n{indent(probe.enabled_script())}\n"
                            f"  an enabled table answers:\n{indent(chr(10).join(enabled))}\n  a plain table answers:\n{indent(chr(10).join(plain))}")
    print(f"{len(entries)} entries with a block, {needed} of {len(PROBES)} probes answer differently from a plain table")
    rb.expect(not problems, f"{len(problems)} problem(s):\n" + "\n".join(problems))


OPTIONS = "SELECT reloptions FROM pg_class WHERE oid = '{t}'::regclass;"
KEYS_OF = "SELECT conname, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = '{t}'::regclass ORDER BY 1;"
KEYS_TO = "SELECT conname, conrelid::regclass, pg_get_constraintdef(oid) FROM pg_constraint WHERE confrelid = '{t}'::regclass ORDER BY 1;"
PLAIN_ITEMS = "CREATE TABLE {t} (id int PRIMARY KEY, pid int, v text);\nINSERT INTO {t} VALUES (1, 1, 'a'), (2, 2, 'b');\n"
BACK = [
    ("a table made with fillfactor = 50",
     "CREATE TABLE {t} (id int PRIMARY KEY, pid int, v text) WITH (fillfactor = 50);\nINSERT INTO {t} VALUES (1, 1, 'a');\n", "", [OPTIONS]),
    ("fillfactor set after enable()", PLAIN_ITEMS, "ALTER TABLE {t} SET (fillfactor = 60);", [OPTIONS]),
    ("a table made with autovacuum_enabled = false and toast_tuple_target = 256",
     "CREATE TABLE {t} (id int PRIMARY KEY, pid int, v text) WITH (autovacuum_enabled = false, toast_tuple_target = 256);\n", "", [OPTIONS]),
    ("a foreign key to a plain table made after enable()",
     "CREATE TABLE {t}_p (id int PRIMARY KEY);\nINSERT INTO {t}_p VALUES (1), (2);\n" + PLAIN_ITEMS,
     "ALTER TABLE {t} ADD FOREIGN KEY (pid) REFERENCES {t}_p;",
     [KEYS_OF, "INSERT INTO {t} VALUES (5, 99, 'x');", "DELETE FROM {t}_p WHERE id = 1;", "SELECT id, pid, v FROM {t} ORDER BY id;"]),
    ("a foreign key from a plain table made after enable()",
     PLAIN_ITEMS + "CREATE TABLE {t}_c (id int PRIMARY KEY, tid int);\nINSERT INTO {t}_c VALUES (1, 1);\n",
     "ALTER TABLE {t}_c ADD FOREIGN KEY (tid) REFERENCES {t};",
     [KEYS_TO, "INSERT INTO {t}_c VALUES (5, 99);", "DELETE FROM {t} WHERE id = 1;", "SELECT id, tid FROM {t}_c ORDER BY id;"]),
    ("a foreign key to the table itself made after enable()", PLAIN_ITEMS,
     "ALTER TABLE {t} ADD FOREIGN KEY (pid) REFERENCES {t};",
     [KEYS_OF, "INSERT INTO {t} VALUES (5, 99, 'x');", "DELETE FROM {t} WHERE id = 2;", "SELECT id, pid, v FROM {t} ORDER BY id;"]),
]


def check_disable_keeps(cluster: "rb.Cluster") -> None:
    plain = os.environ.get("RB_PLAIN") == "1"
    turn = "SELECT 1 WHERE false;" if plain else "SELECT rowbranch.{call}('{t}');"
    if not plain:
        cluster.ok("CREATE EXTENSION pg_rowbranch;")
    differences: list[str] = []
    for number, (kind, setup, later, reads) in enumerate(BACK):
        shop, twin = f"shop{number}", f"twin{number}"
        cluster.ok(setup.format(t=shop) + setup.format(t=twin))
        cluster.ok(turn.format(call="enable", t=shop))
        back = turn.format(call="disable", t=shop)
        for step in ([later] if later else []) + [back] + reads:
            expected = cluster.run("SELECT 1 WHERE false;" if step == back else step.format(t=twin))
            actual = cluster.run(step.format(t=shop))
            wanted = [[cell.replace(twin, shop) for cell in row] for row in expected.rows]
            found = [] if step == back else actual.rows
            if (expected.error, wanted) != (actual.error, found):
                differences.append(f"{kind}: `{step.format(t=shop)}`: a table that was never enabled gives "
                                   f"{expected.error or wanted!r}, this one {actual.error or found!r}")
                if step == back:
                    break
    print(f"{len(BACK)} tables, {len(differences)} differences")
    rb.expect(not differences, f"{len(differences)} differences between a table that went through rowbranch.enable() and rowbranch.disable() "
              f"and a twin that was never enabled, in {len(BACK)} tables: " + "; ".join(differences))


def readme_entries(readme: str) -> list[tuple[str, list[str]]]:
    blocks = fenced_blocks(section_lines(readme))
    entries = []
    for position, (language, text) in enumerate(blocks):
        if language != "sql":
            continue
        following = blocks[position + 1] if position + 1 < len(blocks) else None
        rb.expect(following is not None and following[0] in ("", "text"),
                  f"a sql block of the README's section is not followed by a block with its answer:\n{indent(text)}")
        entries.append((text, kept_lines(following[1])))
    return entries


def section_lines(readme: str) -> list[str]:
    lines = readme.splitlines()
    rb.expect(SECTION in lines, f"README.md has no line `{SECTION}`")
    section = []
    fenced = False
    for line in lines[lines.index(SECTION) + 1:]:
        if line.startswith("```"):
            fenced = not fenced
        if not fenced and line.startswith("## "):
            break
        section.append(line)
    return section


def fenced_blocks(lines: list[str]) -> list[tuple[str, str]]:
    blocks = []
    language = None
    body: list[str] = []
    for line in lines:
        if language is None and line.startswith("```"):
            language = line[3:].strip().lower()
            body = []
        elif language is not None and line.strip() == "```":
            blocks.append((language, "\n".join(body) + "\n"))
            language = None
        elif language is not None:
            body.append(line)
    return blocks


def answer(cluster: "rb.Cluster", database: str, script: str) -> list[str]:
    cluster.ok(f"CREATE DATABASE {database};")
    created = subprocess.run(PSQL + ["-d", database, "-c", "CREATE EXTENSION pg_rowbranch;"], env=cluster.env,
                             capture_output=True, text=True, timeout=120)
    rb.expect(created.returncode == 0, f"CREATE EXTENSION failed in a new database: {created.stderr[-800:]}")
    done = subprocess.run(PSQL + ["-d", database], input=script, env=cluster.env, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True, timeout=300)
    cluster.ok(f"DROP DATABASE {database} WITH (FORCE);")
    return kept_lines(done.stdout)


def kept_lines(text: str) -> list[str]:
    return [line.rstrip() for line in text.splitlines() if line.strip() != ""]


def flat(text: str) -> str:
    return " ".join(text.lower().split())


def indent(text: str) -> str:
    return "\n".join("    " + line for line in text.rstrip("\n").splitlines())


CHECKS = {
    "not_supported_list": check_not_supported_list,
    "disable_keeps": check_disable_keeps,
}


if __name__ == "__main__":
    sys.exit(main())
