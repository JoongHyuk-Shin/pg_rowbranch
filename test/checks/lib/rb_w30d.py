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
w21 = w22.w21
rb = w22.rb
sun2 = w22.sun2
PLAIN = w22.PLAIN

COLUMN_TYPES = ("CREATE DOMAIN {t}_pos AS int CHECK (VALUE > 0);\n"
                "CREATE TYPE {t}_mood AS ENUM ('ok', 'sad');\n"
                "CREATE COLLATION {t}_ci (provider = icu, locale = 'und-u-ks-level2', deterministic = false);\n"
                "CREATE SCHEMA {t}_side;\nCREATE DOMAIN {t}_side.tag AS text;\n"
                "CREATE TABLE {t} (id int PRIMARY KEY, note text, qty {t}_pos);\n"
                "INSERT INTO {t} VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3);\n"
                "CREATE TABLE {t}_mooded (id int PRIMARY KEY, note text, mood {t}_mood);\n"
                "INSERT INTO {t}_mooded VALUES (1, 'a', 'ok'), (2, 'b', 'sad'), (3, 'c', 'ok');\n"
                "CREATE TABLE {t}_named (id int PRIMARY KEY, note text, name text COLLATE {t}_ci);\n"
                "INSERT INTO {t}_named VALUES (1, 'a', 'Ann'), (2, 'b', 'Bob'), (3, 'c', 'Cy');\n"
                "CREATE TABLE {t}_tagged (id int PRIMARY KEY, note text, tag {t}_side.tag);\n"
                "INSERT INTO {t}_tagged VALUES (1, 'a', 'x'), (2, 'b', 'y'), (3, 'c', 'z');\n")
COLUMN_TABLES = ["", "_mooded", "_named", "_tagged"]
COLUMN_TYPE_DROPS = [
    (None, "ALTER TABLE {t} ADD COLUMN extra {t}_pos;"),
    (None, "UPDATE {t} SET extra = 7 WHERE id = 1 RETURNING id;"),
    ("f", "UPDATE {t} SET qty = 9 WHERE id = 2 RETURNING id;"),
    (None, "DROP DOMAIN {t}_pos;"),
    (None, "DROP DOMAIN {t}_pos CASCADE;"),
    (None, "SELECT * FROM {t} ORDER BY id;"),
    ("f", "SELECT * FROM {t} ORDER BY id;"),
    ("f", "INSERT INTO {t} VALUES (4, 'd') RETURNING id;"),
    (None, "UPDATE {t} SET note = 'A' WHERE id = 1 RETURNING id, note;"),
    ("f", "UPDATE {t}_mooded SET mood = 'sad' WHERE id = 1 RETURNING id;"),
    (None, "DROP TYPE {t}_mood CASCADE;"),
    (None, "SELECT * FROM {t}_mooded ORDER BY id;"),
    ("f", "SELECT * FROM {t}_mooded ORDER BY id;"),
    ("f", "INSERT INTO {t}_mooded VALUES (4, 'd') RETURNING id;"),
    (None, "DROP COLLATION {t}_ci CASCADE;"),
    (None, "SELECT * FROM {t}_named ORDER BY id;"),
    ("f", "UPDATE {t}_named SET note = 'N' WHERE id = 2 RETURNING id, note;"),
    (None, "DROP SCHEMA {t}_side CASCADE;"),
    (None, "SELECT * FROM {t}_tagged ORDER BY id;"),
    ("f", "DELETE FROM {t}_tagged WHERE id = 3 RETURNING id;"),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w30d.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_cascade_to_own_column(cluster: "rb.Cluster") -> None:
    on_f = len([branch for branch, _ in COLUMN_TYPE_DROPS if branch == "f"])
    sun2.flat_twin(cluster, "", COLUMN_TYPES, COLUMN_TABLES, COLUMN_TYPE_DROPS, on_f,
                   "statements around four DROP ... CASCADE statements that take a column away from a plain table: DROP DOMAIN of the domain of "
                   "two columns of shop (qty from before rowbranch.enable(), extra added after it), DROP TYPE of the enum of shop_mooded.mood, "
                   "DROP COLLATION of the collation of shop_named.name, and DROP SCHEMA of the schema that holds the domain of shop_tagged.tag")


CHECKS = {
    "cascade_to_own_column": check_cascade_to_own_column,
}


if __name__ == "__main__":
    sys.exit(main())
