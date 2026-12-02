import importlib.util
import os
import re
import sys
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


w22 = load("rb_w22")
w21 = w22.w21
rb = w22.rb
sun2 = w22.sun2

PLAIN = os.environ.get("RB_PLAIN") == "1"
DATABASE = "postgres"

GUARDED = ("CREATE TABLE {t} (id int PRIMARY KEY, code text UNIQUE, note text);\n"
           "INSERT INTO {t} SELECT k, 'c' || k, 'n' || k FROM generate_series(1, 12) k;\n"
           "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t} ON DELETE RESTRICT ON UPDATE RESTRICT);\n"
           "INSERT INTO {t}_kids VALUES (1, 3), (2, 7), (3, 11);\n"
           "CREATE TABLE {t}_bin (id int PRIMARY KEY, note text);\n"
           "INSERT INTO {t}_bin SELECT k, 'n' || k FROM generate_series(1, 6) k;\n"
           "CREATE TABLE {t}_refs (id int PRIMARY KEY, bid int REFERENCES {t}_bin);\n"
           "INSERT INTO {t}_refs VALUES (1, 2), (2, 4);\n")
ROLES = ("CREATE ROLE blind;\nCREATE ROLE by_note;\nCREATE ROLE reader;\nCREATE ROLE by_column;\n")
GRANTS = ("GRANT DELETE ON {t} TO blind;\n"
          "GRANT DELETE, UPDATE (id), SELECT (note) ON {t} TO by_note;\n"
          "GRANT SELECT, DELETE, UPDATE ON {t} TO reader;\n"
          "GRANT DELETE, UPDATE (id), SELECT (id) ON {t} TO by_column;\n"
          "GRANT DELETE ON {t}_bin TO blind;\n"
          "GRANT DELETE, UPDATE (id), SELECT (note) ON {t}_bin TO by_note;\n"
          "GRANT SELECT, DELETE, UPDATE ON {t}_bin TO reader;\n")
REFUSED = [
    ("blind", "DELETE FROM {t};"),
    ("by_note", "DELETE FROM {t} WHERE note = 'n3';"),
    ("by_note", "UPDATE {t} SET id = 93 WHERE note = 'n7';"),
    ("reader", "DELETE FROM {t} WHERE id = 3;"),
    ("reader", "UPDATE {t} SET id = 97 WHERE id = 7;"),
    ("by_column", "DELETE FROM {t} WHERE id = 11;"),
    ("by_column", "UPDATE {t} SET id = 91 WHERE id = 11;"),
    ("blind", "DELETE FROM {t}_bin;"),
    ("by_note", "DELETE FROM {t}_bin WHERE note = 'n2';"),
    ("by_note", "UPDATE {t}_bin SET id = 95 WHERE note = 'n4';"),
    ("reader", "DELETE FROM {t}_bin WHERE id = 2;"),
    ("reader", "UPDATE {t}_bin SET id = 94 WHERE id = 4;"),
]
NAMED = "INSERT INTO {t} (id, code, note) VALUES ({k}, '{v}', 'x');"
STORAGE_NAMES = ("SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace "
                 "WHERE n.nspname = 'rowbranch' AND c.relkind = 'r' AND c.relname ~ '^(data|base)_[0-9]+$' ORDER BY 1;")
ROWS = "SELECT id, code, note FROM {t} ORDER BY id;"
BRANCH_KEY = re.compile(r"\(rb_branch, code\)=\(\d+, ")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w22c.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    sun2.PLAIN = PLAIN
    w21.PLAIN = PLAIN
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


def check_refusal_details(cluster: "rb.Cluster") -> None:
    cluster.ok(ROLES + GUARDED.format(t="shop") + GUARDED.format(t="twin"))
    w21.enable(cluster, ["shop", "shop_kids", "shop_bin", "shop_refs"])
    cluster.ok(GRANTS.format(t="shop") + GRANTS.format(t="twin"))
    differences: list[str] = []
    for branch in (None, "f"):
        for role, statement in REFUSED:
            told(cluster, differences, role, statement, branch)
    names = [row[0] for row in cluster.ok(STORAGE_NAMES)] or ["data_16384", "base_16384"]
    key = 100
    for name in names:
        for branch in (None, "f"):
            first = NAMED.format(t="{t}", k=key, v=name)
            again = NAMED.format(t="{t}", k=key + 1, v=name)
            cluster.ok(first.format(t="twin"))
            cluster.ok(first.format(t="shop"), branch)
            told(cluster, differences, None, again, branch)
            cluster.ok(f"DELETE FROM twin WHERE id = {key};")
            cluster.ok(f"DELETE FROM shop WHERE id = {key};", branch)
            key += 2
    for branch in (None, "f"):
        w22.compare(cluster, differences, ROWS, "twin", "shop", branch)
    rb.expect(not differences, f"{len(differences)} differences from plain tables in the error text of {2 * len(REFUSED)} refused statements "
              f"of four roles and {2 * len(names)} duplicate inserts, on main and on branch f (shop, shop_kids, shop_bin and shop_refs are "
              "enabled; shop_kids references shop.id ON DELETE RESTRICT ON UPDATE RESTRICT, shop_refs references shop_bin.id with no "
              "action; on shop and on shop_bin blind may only DELETE, by_note may DELETE, UPDATE id and SELECT note, reader may SELECT, "
              "DELETE and UPDATE, and on shop by_column may DELETE, UPDATE id and SELECT id; the duplicate inserts repeat a "
              "value of the unique column code that is the name of a table in the schema rowbranch; compared are the ERROR and DETAIL "
              "lines psql prints, and a DETAIL that names the key as (rb_branch, code)=(<number>, <value>) counts as the plain table's "
              "(code)=(<value>)): " + "; ".join(differences))


def told(cluster: "rb.Cluster", differences: list[str], role: str | None, statement: str, branch: str | None) -> None:
    lead = (f"SET rowbranch.branch = '{branch}'; " if branch else "") + (f"SET ROLE {role}; " if role else "")
    expected = message(cluster, lead + statement.format(t="twin")).replace("twin", "shop")
    actual = message(cluster, lead + statement.format(t="shop"))
    if expected != actual and expected != BRANCH_KEY.sub("(code)=(", actual):
        differences.append(f"`{statement.format(t='shop')}` as {role or 'the owner'} on {branch or 'main'}: a plain table says {expected!r}, "
                           f"the enabled table {actual!r}")


def message(cluster: "rb.Cluster", sql: str) -> str:
    code, output, errors = w21.said(cluster, DATABASE, sql)
    kept = [line.strip() for line in errors.splitlines() if line.startswith(("ERROR:", "DETAIL:"))]
    return " ".join(kept) if code else f"no error ({output})"


CHECKS = {
    "refusal_details": check_refusal_details,
}


if __name__ == "__main__":
    sys.exit(main())
