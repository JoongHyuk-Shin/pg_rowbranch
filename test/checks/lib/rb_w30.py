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


w22 = load("rb_w22")
w22n = load("rb_w22n")
w21 = w22.w21
rb = w22.rb
PLAIN = w22.PLAIN
FAILURES = (rb.JudgeFailure, w22n.w22g.rb.JudgeFailure)

ONCE_KINDS = {"": "", "_x": ", EXCLUDE USING btree (code WITH =)", "_u": ", UNIQUE (code)"}
ONCE = "".join(f"CREATE TABLE {{t}}{kind} (id int PRIMARY KEY, code int{constraint});\n"
               f"INSERT INTO {{t}}{kind} VALUES (1, 1), (2, 2), (3, 3);\n" for kind, constraint in ONCE_KINDS.items()) + "CREATE SEQUENCE {t}_s;\n"
ONCE_ON_F = "".join(f"UPDATE shop{kind} SET code = code + 10 WHERE id = 1;\n" for kind in ONCE_KINDS)
ONCE_ROWS = [(1, " RETURNING code", 100), (2, " RETURNING code", 200), (1, "", 300), (3, "", 400)]
ONCE_STATEMENTS = [f"ALTER SEQUENCE {{t}}_s RESTART WITH {start}; UPDATE {{t}}{kind} SET code = nextval('{{t}}_s') WHERE id = {row}{returning}; "
                   f"SELECT last_value FROM {{t}}_s; SELECT code FROM {{t}}{kind} WHERE id = {row};"
                   for kind in ONCE_KINDS for row, returning, start in ONCE_ROWS]
ONCE_STATEMENTS += [f"ALTER SEQUENCE {{t}}_s RESTART WITH 500; UPDATE {{t}}{kind} SET code = nextval('{{t}}_s'); "
                    f"SELECT last_value FROM {{t}}_s; SELECT count(*), min(code), max(code) FROM {{t}}{kind};" for kind in ONCE_KINDS]

REPLACED = ("CREATE TABLE {t} (id int PRIMARY KEY, val text);\n"
            "INSERT INTO {t} SELECT k, 'v' FROM generate_series(1, 65) k;\n")
REPLACED_ON_F = "UPDATE shop SET val = val WHERE id >= 43;"
REPLACED_FIRST = "DELETE FROM {t} WHERE id = {k}; INSERT INTO {t} VALUES ({k}, 'n');"
REPLACED_LATE = {
    "an UPDATE of the range": "UPDATE {t} SET val = val || 'B' WHERE id BETWEEN {k} - 2 AND {k} + 2;",
    "a DELETE of the range": "DELETE FROM {t} WHERE id BETWEEN {k} - 2 AND {k} + 2;",
    "an UPDATE by key": "UPDATE {t} SET val = val || 'B' WHERE id = {k};",
    "a locking read of the range": "SELECT id, val FROM {t} WHERE id BETWEEN {k} - 2 AND {k} + 2 ORDER BY id FOR UPDATE;",
}
REPLACED_READ = "SELECT id, val FROM {t} WHERE id BETWEEN {k} - 2 AND {k} + 2 ORDER BY id;"
REPLACED_GROUPS = [("main", 5, "a row of main"), ("f", 25, "a row f inherits"), ("f", 45, "a row f wrote before")]

BY_NAME_CASES = [case for case in w22n.ALTERS if case != "temporal"]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w30.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    w22.sun2.PLAIN = PLAIN
    w21.PLAIN = PLAIN
    cluster = rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[name](cluster)
    except FAILURES as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_volatile_set_once(cluster: "rb.Cluster") -> None:
    differences = w22.side_by_side(cluster, ONCE, list(ONCE_KINDS), ONCE_STATEMENTS, ONCE_ON_F)
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {2 * len(ONCE_STATEMENTS)} statements that set a column to "
              "nextval() of a sequence restarted just before, with and without RETURNING, then read the sequence's last_value and the rows "
              "written (shop has no constraint on code, shop_x an exclusion constraint USING btree (code WITH =), shop_u a unique "
              "constraint; the statements run in this order on main and then on f, where f wrote row 1 before and inherits rows 2 and 3 "
              "until a statement here writes them): " + "; ".join(differences))


def check_replaced_row_then_write(cluster: "rb.Cluster") -> None:
    cluster.ok(REPLACED.format(t="shop") + REPLACED.format(t="twin"))
    w21.enable(cluster, ["shop"])
    if not PLAIN:
        cluster.ok(REPLACED_ON_F, "f")
    differences: list[str] = []
    for branch, base, what in REPLACED_GROUPS:
        for number, (kind, late) in enumerate(REPLACED_LATE.items()):
            w22.pair(cluster, differences, branch, f"{kind}, {what}", str(base + 5 * number), REPLACED_FIRST, late, REPLACED_READ)
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {len(REPLACED_GROUPS) * len(REPLACED_LATE)} pairs of "
              "sessions at READ COMMITTED: the first deletes a row and inserts a row of the same key in one transaction, the second starts "
              "a statement that reaches that key while the first is uncommitted, then the first commits (compared: whether the second "
              "waited, what it returned, its SQLSTATE and the rows of the range afterwards): " + "; ".join(differences))


def check_alter_by_database_name_beside_enable(cluster: "rb.Cluster") -> None:
    differences = by_database_name(cluster, "dbenable", w22n.ENABLE, "", BY_NAME_CASES)
    rb.expect(not differences, f"{len(differences)} differences from a plain table for a statement that changes shop's definition, names it "
              "as <database>.public.shop and " + when("enable", "an enabled table") + "; twin is a plain table of the same definition, "
              "named the same way): " + "; ".join(differences))


def check_alter_by_database_name_beside_disable(cluster: "rb.Cluster") -> None:
    differences = by_database_name(cluster, "dbdisable", w22n.DISABLE, w22n.ENABLE, BY_NAME_CASES)
    rb.expect(not differences, f"{len(differences)} differences from a plain table for a statement that changes shop's definition, names it "
              "as <database>.public.shop and " + when("disable", "a plain table again") + "; twin is a plain table of the same definition, "
              "named the same way): " + "; ".join(differences))


def when(call: str, afterwards: str) -> str:
    if w22n.NO_RACE:
        return f"started after rowbranch.{call}('shop') had committed (RB_NO_RACE=1"
    return (f"started while another session's rowbranch.{call}('shop') was uncommitted (that session committed {w22n.CALL_HOLD_SECONDS} s "
            f"later, so shop was {afterwards} when the statement went on")


def by_database_name(cluster: "rb.Cluster", name: str, call: str, before: str, cases: list[str]) -> list[str]:
    unqualified = dict(w22n.ALTERS)
    qualified: dict[str, tuple[str, list[str]]] = {}
    for case in cases:
        alter, after = unqualified[case]
        database = f"{name}_{case}"
        changed = alter.replace("TABLE {t} ", f"TABLE {database}.public.{{t}} ").replace(" ON {t} (", f" ON {database}.public.{{t}} (")
        rb.expect(changed != alter, f"the statement of case {case} names no table to qualify: {alter}")
        qualified[case] = (changed, after)
    w22n.ALTERS = qualified
    try:
        return w22n.alter_beside(cluster, name, call, before, cases)
    finally:
        w22n.ALTERS = unqualified


CHECKS = {
    "volatile_set_once": check_volatile_set_once,
    "replaced_row_then_write": check_replaced_row_then_write,
    "alter_by_database_name_beside_enable": check_alter_by_database_name_beside_enable,
    "alter_by_database_name_beside_disable": check_alter_by_database_name_beside_disable,
}


if __name__ == "__main__":
    sys.exit(main())
