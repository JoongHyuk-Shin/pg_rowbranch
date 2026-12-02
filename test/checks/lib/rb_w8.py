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


sun3 = load("rb_sun3")
sun2 = sun3.sun2
last = sun3.last
rb = sun3.rb
apps = sun3.apps

KEEPER = sun2.KEEPER
READER = sun2.READER

OWNED = ("CREATE TABLE {t} (id int PRIMARY KEY, val text, n int, m int);\n"
         "INSERT INTO {t} SELECT k, 'v' || k, k, k FROM generate_series(1, 12) k;\nALTER TABLE {t} OWNER TO keeper;\n")
OWNER_NOT_NULL = [
    (None, KEEPER + "DELETE FROM {t} WHERE id = 12 RETURNING id;"),
    (None, KEEPER + "ALTER TABLE {t} ALTER COLUMN n SET NOT NULL;"),
    (None, KEEPER + "INSERT INTO {t} VALUES (20, 'x', NULL, 1);"),
    ("f", KEEPER + "INSERT INTO {t} VALUES (1001, 'f', NULL, 1);"),
    ("f", KEEPER + "INSERT INTO {t} VALUES (1002, 'f', 5, NULL) RETURNING id;"),
    (None, KEEPER + "ALTER TABLE {t} ALTER COLUMN m SET NOT NULL;"),
    ("f", KEEPER + "UPDATE {t} SET m = 7 WHERE id = 1002 RETURNING id;"),
    (None, KEEPER + "ALTER TABLE {t} ALTER COLUMN m SET NOT NULL;"),
    (None, KEEPER + "INSERT INTO {t} VALUES (20, 'x', 1, NULL);"),
    (None, KEEPER + "ALTER TABLE {t} ALTER COLUMN n DROP NOT NULL;"),
    ("f", KEEPER + "INSERT INTO {t} VALUES (1003, 'f', NULL, 1) RETURNING id;"),
    (None, KEEPER + "ALTER TABLE {t} ADD CONSTRAINT {t}_val_nn NOT NULL val;"),
    (None, KEEPER + "INSERT INTO {t} VALUES (21, NULL, 1, 1);"),
    (None, KEEPER + "ALTER TABLE {t} ALTER COLUMN m TYPE bigint;"),
    (None, KEEPER + "ALTER TABLE {t} ADD CONSTRAINT {t}_n_nn NOT NULL n NOT VALID;"),
    (None, KEEPER + "ALTER TABLE {t} VALIDATE CONSTRAINT {t}_n_nn;"),
    ("f", KEEPER + "DELETE FROM {t} WHERE id = 1003 RETURNING id;"),
    (None, KEEPER + "ALTER TABLE {t} VALIDATE CONSTRAINT {t}_n_nn;"),
    (None, READER + "ALTER TABLE {t} ALTER COLUMN val DROP NOT NULL;"),
    (None, KEEPER + "INSERT INTO {t} VALUES (22, 'ok', 2, 2) RETURNING *;"),
    (None, KEEPER + "INSERT INTO {t} VALUES (23, 'no', NULL, 2);"),
    ("f", KEEPER + "INSERT INTO {t} VALUES (1004, 'ok', 2, 2) RETURNING *;"),
    ("f", KEEPER + "INSERT INTO {t} VALUES (1005, 'no', 2, NULL);"),
]

STORED = ("CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int);\n"
          "INSERT INTO {t} SELECT k, 'v' || k, k FROM generate_series(1, 8) k;\n")
STORAGE_NAMES = [
    (None, "ALTER TABLE {t} DROP CONSTRAINT {t}_rb_seq_not_null;"),
    (None, "ALTER TABLE {t} DROP CONSTRAINT {t}_rb_branch_not_null;"),
    (None, "ALTER TABLE {t} DROP CONSTRAINT {t}_rb_dead_not_null;"),
    (None, "ALTER TABLE {t} DROP CONSTRAINT IF EXISTS {t}_rb_seq_not_null;"),
    (None, "ALTER TABLE {t} VALIDATE CONSTRAINT {t}_rb_seq_not_null;"),
    (None, "ALTER TABLE {t} RENAME CONSTRAINT {t}_rb_dead_not_null TO {t}_other;"),
    (None, "COMMENT ON CONSTRAINT {t}_rb_branch_not_null ON {t} IS 'nothing';"),
    (None, "ALTER TABLE {t} ALTER CONSTRAINT {t}_rb_seq_not_null NO INHERIT;"),
    (None, "INSERT INTO {t} VALUES (10, 'a', 10) RETURNING id;"),
    ("f", "INSERT INTO {t} VALUES (1001, 'f', 1001) RETURNING id;"),
    (None, "ALTER TABLE {t} ADD CONSTRAINT {t}_rb_dead_not_null CHECK (n > 0);"),
    (None, "ALTER TABLE {t} ADD CONSTRAINT {t}_rb_seq_not_null NOT NULL n;"),
    (None, "ALTER TABLE {t} ADD CONSTRAINT {t}_rb_branch_not_null UNIQUE (n);"),
    (None, "INSERT INTO {t} VALUES (20, 'x', 0);"),
    (None, "INSERT INTO {t} VALUES (21, 'x', NULL);"),
    (None, "INSERT INTO {t} VALUES (22, 'x', 1);"),
    ("f", "INSERT INTO {t} VALUES (1002, 'f', 0);"),
    ("f", "INSERT INTO {t} VALUES (1003, 'f', NULL);"),
    ("f", "INSERT INTO {t} VALUES (1004, 'f', 1001);"),
    ("f", "INSERT INTO {t} VALUES (1005, 'f', 1005) RETURNING id;"),
    (None, "ALTER TABLE {t} RENAME CONSTRAINT {t}_rb_dead_not_null TO {t}_n_pos;"),
    (None, "ALTER TABLE {t} DROP CONSTRAINT {t}_n_pos;"),
    (None, "ALTER TABLE {t} DROP CONSTRAINT {t}_rb_seq_not_null;"),
    (None, "ALTER TABLE {t} DROP CONSTRAINT {t}_rb_branch_not_null;"),
    (None, "INSERT INTO {t} VALUES (23, 'x', 0) RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (24, 'x', NULL) RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (25, 'x', 1) RETURNING id;"),
    ("f", "INSERT INTO {t} VALUES (1006, 'f', NULL) RETURNING id;"),
    (None, "UPDATE {t} SET val = val || '!' WHERE id = 3 RETURNING val;"),
    (None, "DELETE FROM {t} WHERE id = 4 RETURNING id;"),
]

BARE_CLUBS = ("CREATE TABLE clubs{x} (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, name text NOT NULL, UNIQUE (id, zone));\n"
              "CREATE TABLE players{x} (id int PRIMARY KEY, club_id int, name text NOT NULL);\n"
              "CREATE TABLE kits{x} (id int PRIMARY KEY, club_id int DEFAULT 6, label text);\n"
              "CREATE TABLE shirts{x} (id int PRIMARY KEY, club_id int, zone int DEFAULT 1, label text);\n"
              "CREATE TABLE caps{x} (id int PRIMARY KEY, club_id int DEFAULT 6, zone int DEFAULT 1, label text);\n")
LATE_KEYS = [
    "ALTER TABLE players{x} ADD CONSTRAINT players{x}_club_fk FOREIGN KEY (club_id) REFERENCES clubs{x} ON UPDATE SET NULL ON DELETE SET NULL;",
    "ALTER TABLE kits{x} ADD CONSTRAINT kits{x}_club_fk FOREIGN KEY (club_id) REFERENCES clubs{x} ON UPDATE SET DEFAULT ON DELETE SET DEFAULT;",
    "ALTER TABLE shirts{x} ADD CONSTRAINT shirts{x}_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs{x} (id, zone) ON DELETE SET NULL (club_id);",
    "ALTER TABLE caps{x} ADD CONSTRAINT caps{x}_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs{x} (id, zone) ON DELETE SET DEFAULT (club_id);",
]

TOWNS = ("CREATE TABLE IF NOT EXISTS towns (id int PRIMARY KEY, name text);\n"
         "INSERT INTO towns SELECT k, 't' || k FROM generate_series(1, 5) k ON CONFLICT DO NOTHING;\n"
         "CREATE TABLE members{x} (id int PRIMARY KEY, town_id int, name text NOT NULL, "
         "CONSTRAINT members{x}_town_fk FOREIGN KEY (town_id) REFERENCES towns);\n")
TOWN_ROWS = "INSERT INTO members{x} VALUES (10, 1, 'a'), (20, 2, 'b'), (30, 3, 'c');\n"

PENDING = ("CREATE TABLE {t} (id int PRIMARY KEY, name text);\n"
           "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int, CONSTRAINT {t}_kids_fk FOREIGN KEY (pid) REFERENCES {t} DEFERRABLE INITIALLY DEFERRED);\n"
           "INSERT INTO {t} SELECT k, 'p' || k FROM generate_series(1, 5) k;\nINSERT INTO {t}_kids VALUES (10, 1), (20, 2);\n")
RENAME_PENDING = [
    (None, "BEGIN; INSERT INTO {t}_kids VALUES (50, 50); ALTER TABLE {t}_kids RENAME CONSTRAINT {t}_kids_fk TO {t}_kids_ref; "
           "INSERT INTO {t} VALUES (50, 'late'); COMMIT; SELECT count(*) FROM {t}_kids WHERE id = 50;"),
    (None, "BEGIN; INSERT INTO {t}_kids VALUES (51, 51); COMMIT;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_kids_ref IMMEDIATE; INSERT INTO {t}_kids VALUES (52, 52); COMMIT;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_kids_fk IMMEDIATE; COMMIT;"),
    (None, "BEGIN; INSERT INTO {t}_kids VALUES (53, 53); ALTER TABLE {t}_kids RENAME CONSTRAINT {t}_kids_ref TO {t}_kids_third; COMMIT;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_kids_ref IMMEDIATE; COMMIT; SELECT 'the rename was rolled back';"),
    ("f", "BEGIN; INSERT INTO {t}_kids VALUES (1050, 1050); ALTER TABLE {t}_kids RENAME CONSTRAINT {t}_kids_ref TO {t}_kids_f; "
          "INSERT INTO {t} VALUES (1050, 'late'); COMMIT; SELECT count(*) FROM {t}_kids WHERE id = 1050;"),
    ("f", "BEGIN; SET CONSTRAINTS {t}_kids_f IMMEDIATE; INSERT INTO {t}_kids VALUES (1051, 1051); COMMIT;"),
    (None, "BEGIN; INSERT INTO {t}_kids VALUES (54, 54); INSERT INTO {t}_kids VALUES (55, 5); "
           "ALTER TABLE {t}_kids RENAME CONSTRAINT {t}_kids_f TO {t}_kids_g; DELETE FROM {t}_kids WHERE id = 54; COMMIT; "
           "SELECT id FROM {t}_kids WHERE id IN (54, 55);"),
    (None, "BEGIN; UPDATE {t}_kids SET pid = 3 WHERE id = 20; ALTER TABLE {t}_kids RENAME CONSTRAINT {t}_kids_g TO {t}_kids_h; "
           "ALTER TABLE {t}_kids RENAME CONSTRAINT {t}_kids_h TO {t}_kids_i; COMMIT; SELECT pid FROM {t}_kids WHERE id = 20;"),
    (None, "BEGIN; INSERT INTO {t}_kids VALUES (56, 56); ALTER TABLE {t}_kids ALTER CONSTRAINT {t}_kids_i NOT DEFERRABLE; COMMIT;"),
    (None, "BEGIN; INSERT INTO {t}_kids VALUES (57, 57); ALTER TABLE {t}_kids RENAME CONSTRAINT {t}_kids_i TO {t}_kids_pkey; COMMIT;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_kids_i IMMEDIATE; INSERT INTO {t}_kids VALUES (58, 58); COMMIT;"),
    (None, "ALTER TABLE {t}_kids DROP CONSTRAINT {t}_kids_i;"),
    (None, "INSERT INTO {t}_kids VALUES (59, 59) RETURNING id;"),
]

DOMAINS = ("DO $$ BEGIN CREATE DOMAIN lowtext AS text CHECK (VALUE = lower(VALUE)); EXCEPTION WHEN duplicate_object THEN NULL; END $$;\n"
           "DO $$ BEGIN CREATE DOMAIN posint AS int CHECK (VALUE > 0); EXCEPTION WHEN duplicate_object THEN NULL; END $$;\n"
           "CREATE TABLE items{x} (id int PRIMARY KEY, email text NOT NULL, gone boolean NOT NULL DEFAULT false, slot int);\n"
           "CREATE UNIQUE INDEX items{x}_email ON items{x} ((lower(email)::lowtext));\n"
           "CREATE UNIQUE INDEX items{x}_slot ON items{x} ((slot::posint)) WHERE NOT gone;\n")

OWNED_BY_READER = ("CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int);\n"
                   "INSERT INTO {t} SELECT k, 'v' || k, k FROM generate_series(1, 8) k;\nALTER TABLE {t} OWNER TO reader;\n")
OWNER_INDEX = [
    (None, READER + "CREATE UNIQUE INDEX {t}_n_u ON {t} (n);"),
    (None, READER + "CREATE INDEX {t}_n_i ON {t} (n);"),
    (None, READER + "CREATE INDEX CONCURRENTLY {t}_n_c ON {t} (n);"),
    (None, READER + "CREATE UNIQUE INDEX CONCURRENTLY {t}_n_uc ON {t} (n);"),
    (None, READER + "CREATE UNIQUE INDEX IF NOT EXISTS {t}_n_e ON {t} (lower(val)) WHERE n > 0;"),
    (None, READER + "INSERT INTO {t} VALUES (20, 'x', 1) RETURNING id;"),
    ("f", READER + "INSERT INTO {t} VALUES (1001, 'f', 1) RETURNING id;"),
    (None, READER + "INSERT INTO {t} VALUES (21, 'X', 2) RETURNING id;"),
    (None, READER + "ALTER TABLE {t} ADD CONSTRAINT {t}_val_key UNIQUE (val);"),
    (None, READER + "INSERT INTO {t} VALUES (22, 'v1', 5);"),
    (None, READER + "ALTER TABLE {t} DROP CONSTRAINT {t}_val_key;"),
    (None, KEEPER + "CREATE INDEX {t}_k ON {t} (n);"),
    (None, "GRANT CREATE ON SCHEMA public TO reader;"),
    (None, READER + "CREATE UNIQUE INDEX {t}_val_u ON {t} (lower(val), n);"),
    (None, READER + "INSERT INTO {t} VALUES (23, 'V2', 2);"),
    ("f", READER + "INSERT INTO {t} VALUES (1002, 'F', 1);"),
    (None, READER + "DROP INDEX {t}_val_u;"),
    (None, READER + "INSERT INTO {t} VALUES (24, 'V2', 2) RETURNING id;"),
    (None, "REVOKE CREATE ON SCHEMA public FROM reader;"),
    (None, READER + "CREATE INDEX {t}_n_z ON {t} (n);"),
]

SQUAD = ("CREATE TABLE teams{x} (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text NOT NULL);\n"
         "CREATE TABLE members{x} (id int PRIMARY KEY, team_code int, name text NOT NULL, "
         "CONSTRAINT members{x}_team_fk FOREIGN KEY (team_code) REFERENCES teams{x} (code) ON UPDATE CASCADE ON DELETE SET NULL);\n")
SQUAD_ROWS = ("INSERT INTO teams{x} SELECT k, k * 10, 'team' || k FROM generate_series(1, 6) k;\n"
              "INSERT INTO members{x} VALUES (10, 10, 'a'), (20, 20, 'b'), (30, 30, 'c'), (40, 40, 'd');\n")

PLAIN_PAIR = ("DO $$ BEGIN CREATE ROLE keeper; EXCEPTION WHEN duplicate_object THEN NULL; END $$;\n"
              "CREATE TABLE teams{x} (id int PRIMARY KEY, name text, during int4range);\n"
              "CREATE TABLE members{x} (id int PRIMARY KEY, team_id int, name text, qty int);\n")
PLAIN_PAIR_ROWS = ("INSERT INTO teams{x} SELECT k, 'team' || k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 5) k;\n"
                   "INSERT INTO members{x} VALUES (10, 1, 'a', 1), (20, 2, 'b', 2), (30, 3, 'c', 3);\n")

BOOKINGS = "CREATE TABLE items{x} (id int PRIMARY KEY, during int4range NOT NULL, gone boolean NOT NULL DEFAULT false, note text);\n"
BOOKING_ROWS = "INSERT INTO items{x} VALUES (1, '[1,5)', false, 'a'), (2, '[10,20)', false, 'b'), (3, '[30,40)', true, 'c'), (4, '[32,34)', true, 'd');\n"


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w8.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_owner_not_null(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, sun2.ROLES, OWNED, [""], OWNER_NOT_NULL, 7,
                   "statements that set, drop, add and validate NOT NULL, by a table owner who is not a superuser")


def check_storage_names(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", STORED, [""], STORAGE_NAMES, 6,
                   "statements that name constraints <table>_rb_seq_not_null, <table>_rb_branch_not_null and <table>_rb_dead_not_null")


def check_late_actions(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, sun3.CLUB_TABLES, BARE_CLUBS, sun3.CLUB_ROWS)
    family.branch("f")
    family.branch("g")
    for statement in LATE_KEYS:
        family.ddl(statement)
    family.write("f", "UPDATE clubs{x} SET id = 30 WHERE id = 3 RETURNING id;")
    family.write("f", sun3.REFERENCES)
    family.write("main", "UPDATE clubs{x} SET id = 40 WHERE id = 4 RETURNING id;")
    family.write("g", "DELETE FROM clubs{x} WHERE id = 5 RETURNING id;")
    family.write("g", sun3.REFERENCES)
    family.write("g", "UPDATE clubs{x} SET id = id + 100 WHERE id IN (1, 2) RETURNING id;")
    family.write("g", "DELETE FROM clubs{x} WHERE id = 6;")
    family.write("g", "UPDATE clubs{x} SET id = 60 WHERE id = 6;")
    family.write("f", "INSERT INTO players{x} VALUES (60, 30, 'new') RETURNING club_id;")
    family.write("f", "INSERT INTO players{x} VALUES (61, 3, 'old key');")
    family.write("f", "UPDATE clubs{x} SET id = 31 WHERE id = 30 RETURNING id;")
    family.write("f", "INSERT INTO shirts{x} VALUES (1003, 31, 1, 'f') RETURNING id;")
    family.write("f", "UPDATE clubs{x} SET zone = 2 WHERE id = 31;")
    family.write("main", "DELETE FROM clubs{x} WHERE id = 2 RETURNING id;")
    family.write("main", sun3.REFERENCES)
    family.compare("after foreign keys with ON UPDATE SET NULL, ON UPDATE SET DEFAULT and a column list were added after enable()")
    family.branch("k", "f")
    family.write("k", "UPDATE clubs{x} SET id = id + 200 WHERE id IN (1, 2) RETURNING id;")
    family.write("k", "DELETE FROM clubs{x} WHERE id = 31;")
    family.write("k", "DELETE FROM shirts{x} WHERE id = 1003 RETURNING id;")
    family.write("k", "DELETE FROM clubs{x} WHERE id = 31 RETURNING id;")
    family.write("k", sun3.REFERENCES)
    family.compare("after a branch made from f changed and deleted clubs")
    family.ddl("ALTER TABLE kits{x} DROP CONSTRAINT kits{x}_club_fk;")
    family.write("g", "INSERT INTO kits{x} VALUES (500, 999, 'no key any more') RETURNING id;")
    family.branch("m")
    family.write("m", "UPDATE clubs{x} SET id = 10 WHERE id = 1 RETURNING id;")
    family.write("m", "DELETE FROM clubs{x} WHERE id = 5 RETURNING id;")
    family.write("m", sun3.REFERENCES)
    family.merge("m")
    family.compare("after one key was dropped and a branch made from main at the end was merged")
    family.finish("foreign keys with ON UPDATE SET NULL, ON UPDATE SET DEFAULT, and ON DELETE SET NULL or SET DEFAULT with a column list, "
                  "added with ALTER TABLE after enable()")


def check_drop_plain_key(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["members"], TOWNS, TOWN_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "INSERT INTO members{x} VALUES (40, 99, 'orphan');")
    family.ddl("ALTER TABLE members{x} VALIDATE CONSTRAINT members{x}_town_fk;")
    family.ddl("ALTER TABLE members{x} DROP CONSTRAINT members{x}_town_fk;")
    family.write("f", "INSERT INTO members{x} VALUES (40, 99, 'orphan') RETURNING id;")
    family.write("main", "INSERT INTO members{x} VALUES (41, 98, 'orphan') RETURNING id;")
    family.write("g", "UPDATE members{x} SET town_id = 77 WHERE id = 10 RETURNING id;")
    family.ddl("ALTER TABLE members{x} DROP CONSTRAINT members{x}_town_fk;")
    family.ddl("ALTER TABLE members{x} DROP CONSTRAINT IF EXISTS members{x}_town_fk;")
    family.compare("after a foreign key to a plain table, made before enable(), was dropped")
    family.branch("m")
    family.write("m", "INSERT INTO members{x} VALUES (42, 97, 'orphan') RETURNING id;")
    family.merge("m")
    family.merge("g")
    family.compare("after a branch made from main at the end and g were merged")
    family.finish("DROP CONSTRAINT of a foreign key to a plain table that the table had before enable()")


def check_rename_pending(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", PENDING, ["", "_kids"], RENAME_PENDING, 2,
                   "transactions that rename or alter a DEFERRABLE foreign key while a deferred check of it is pending")


def check_domain_index(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["items"], DOMAINS, last.PARTIAL_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "INSERT INTO items{x} VALUES (5, 'ANN@X', false, 5);")
    family.write("f", "INSERT INTO items{x} VALUES (5, 'eve@x', false, 1);")
    family.write("f", "INSERT INTO items{x} VALUES (5, 'eve@x', true, 1) RETURNING id;")
    family.write("f", "INSERT INTO items{x} VALUES (6, 'fay@x', false, 0);")
    family.write("f", "INSERT INTO items{x} VALUES (6, 'fay@x', true, -1) RETURNING id;")
    family.write("f", "UPDATE items{x} SET gone = false WHERE id = 6;")
    family.write("g", "UPDATE items{x} SET email = 'BOB@X' WHERE id = 1;")
    family.write("g", "DELETE FROM items{x} WHERE id = 2 RETURNING id;")
    family.write("g", "INSERT INTO items{x} VALUES (7, 'Bob@X', false, 2) RETURNING id;")
    family.write("g", "INSERT INTO items{x} VALUES (20, 'CY@x', false, NULL) ON CONFLICT ((lower(email)::lowtext)) DO UPDATE SET slot = 77 RETURNING id, slot;")
    family.write("g", "INSERT INTO items{x} VALUES (21, 'new@x', false, 2) ON CONFLICT ((slot::posint)) WHERE NOT gone DO NOTHING RETURNING id;")
    family.write("main", "INSERT INTO items{x} VALUES (10, 'ANN@x', false, 8);")
    family.write("main", "INSERT INTO items{x} VALUES (10, 'gus@x', false, 9) RETURNING id;")
    family.write("main", "UPDATE items{x} SET slot = 2 WHERE id = 4;")
    family.compare("after writes against unique indexes whose expressions coerce to a domain, both made before enable()")
    family.ddl("CREATE UNIQUE INDEX items{x}_low ON items{x} ((email::lowtext));")
    family.ddl("CREATE UNIQUE INDEX items{x}_num ON items{x} (((id + 100)::posint));")
    family.write("main", "INSERT INTO items{x} VALUES (-200, 'neg@x', true, NULL);")
    family.write("f", "INSERT INTO items{x} VALUES (-100, 'neg@x', true, NULL);")
    family.write("f", "INSERT INTO items{x} VALUES (-50, 'neg@x', true, NULL) RETURNING id;")
    family.branch("k", "f")
    family.write("k", "INSERT INTO items{x} VALUES (14, 'EVE@x', false, 25);")
    family.write("k", "INSERT INTO items{x} VALUES (14, 'lee@x', false, 25) RETURNING id;")
    family.write("k", "UPDATE items{x} SET id = -150 WHERE id = 14;")
    family.compare("after CREATE UNIQUE INDEX with a coercion to a domain after enable(), and a branch made after it")
    family.merge("g")
    family.compare("after merging g")
    family.merge("f")
    family.compare("after merging f")
    family.finish("unique indexes whose expressions coerce to a domain")


def check_owner_index(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, sun2.ROLES, OWNED_BY_READER, [""], OWNER_INDEX, 2,
                   "statements that make indexes, by a table owner with and without CREATE on the table's schema")


def with_bases(family: "last.Family", sql: str) -> None:
    family.ddl(sql)
    for side in (family.expected, family.actual):
        if isinstance(side, last.PlainSide):
            for branch in family.branches[1:]:
                side.cluster.ok(sql.replace("{x}", f"{side.mark}base_of_{branch}"))


def check_key_columns(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["teams", "members"], SQUAD, SQUAD_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "UPDATE members{x} SET name = 'f' WHERE id = 10 RETURNING id;")
    family.write("g", "INSERT INTO teams{x} VALUES (7, 70, 'g') RETURNING id;")
    with_bases(family, "ALTER TABLE members{x} RENAME COLUMN team_code TO team;")
    family.write("f", "INSERT INTO members{x} (id, team, name) VALUES (50, 999, 'orphan');")
    family.write("f", "INSERT INTO members{x} (id, team, name) VALUES (50, 50, 'f') RETURNING team;")
    family.write("g", "INSERT INTO members{x} (id, team, name) VALUES (51, 70, 'g') RETURNING team;")
    family.write("main", "UPDATE teams{x} SET code = 15 WHERE id = 1 RETURNING code;")
    family.write("main", "SELECT id, team FROM members{x} ORDER BY id;")
    with_bases(family, "ALTER TABLE teams{x} RENAME COLUMN code TO number;")
    family.write("f", "UPDATE teams{x} SET number = 25 WHERE id = 2 RETURNING number;")
    family.write("f", "SELECT id, team FROM members{x} ORDER BY id;")
    family.write("g", "DELETE FROM teams{x} WHERE number = 30 RETURNING id;")
    family.write("g", "SELECT id, team FROM members{x} ORDER BY id;")
    family.write("g", "INSERT INTO members{x} (id, team, name) VALUES (52, 30, 'gone');")
    family.write("main", "INSERT INTO teams{x} (id, number, name) VALUES (8, 40, 'dup');")
    family.write("main", "SELECT team_code FROM members{x};")
    family.write("main", "SELECT code FROM teams{x};")
    family.compare("after the referencing and the referenced column of a foreign key between enabled tables were renamed")
    family.branch("k", "f")
    family.write("k", "UPDATE teams{x} SET number = 45 WHERE id = 4 RETURNING number;")
    family.write("k", "DELETE FROM teams{x} WHERE id = 5 RETURNING id;")
    family.write("k", "SELECT id, team FROM members{x} ORDER BY id;")
    family.branch("m")
    family.write("m", "UPDATE teams{x} SET number = 65 WHERE id = 6 RETURNING number;")
    family.write("m", "INSERT INTO members{x} (id, team, name) VALUES (53, 65, 'm') RETURNING id;")
    family.merge("m")
    family.compare("after a branch made from f and a branch made from main at the end, the second merged")
    family.finish("RENAME COLUMN of the referencing and of the referenced column of a foreign key between enabled tables")


def check_mixed_actions(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["teams", "members"], PLAIN_PAIR, PLAIN_PAIR_ROWS)
    family.branch("f")
    family.branch("g")
    family.ddl("ALTER TABLE members{x} ALTER COLUMN name SET DEFAULT 'anon', "
               "ADD CONSTRAINT members{x}_team_fk FOREIGN KEY (team_id) REFERENCES teams{x} ON DELETE CASCADE;")
    family.write("f", "INSERT INTO members{x} (id, team_id, qty) VALUES (40, 99, 1);")
    family.write("f", "INSERT INTO members{x} (id, team_id, qty) VALUES (40, 4, 1) RETURNING name;")
    family.write("g", "DELETE FROM teams{x} WHERE id = 3 RETURNING id;")
    family.ddl("ALTER TABLE members{x} ADD CONSTRAINT members{x}_qty_pos CHECK (qty > 0) NOT VALID, ALTER COLUMN qty SET DEFAULT 5;")
    family.write("g", "INSERT INTO members{x} (id, team_id) VALUES (41, 1) RETURNING qty;")
    family.write("g", "INSERT INTO members{x} VALUES (42, 1, 'zero', 0);")
    family.ddl("ALTER TABLE members{x} VALIDATE CONSTRAINT members{x}_qty_pos, ALTER COLUMN name SET NOT NULL;")
    family.write("main", "INSERT INTO members{x} VALUES (43, 1, NULL, 1);")
    family.ddl("ALTER TABLE teams{x} ADD CONSTRAINT teams{x}_no_overlap EXCLUDE USING gist (during WITH &&), ALTER COLUMN name SET DEFAULT 'team';")
    family.write("main", "INSERT INTO teams{x} (id, during) VALUES (9, '[12,13)');")
    family.write("main", "INSERT INTO teams{x} (id, during) VALUES (9, '[100,101)') RETURNING name;")
    family.ddl("ALTER TABLE members{x} DISABLE TRIGGER USER, ALTER COLUMN qty SET DEFAULT 6;")
    family.ddl("ALTER TABLE members{x} ENABLE TRIGGER USER, ALTER COLUMN qty SET DEFAULT 7;")
    family.write("f", "INSERT INTO members{x} (id, team_id) VALUES (44, 1) RETURNING qty;")
    family.ddl("ALTER TABLE members{x} OWNER TO keeper, ALTER COLUMN qty SET DEFAULT 8;")
    family.write("f", "SET ROLE keeper; INSERT INTO members{x} (id, team_id) VALUES (45, NULL) RETURNING qty;")
    family.ddl("ALTER TABLE members{x} DROP CONSTRAINT members{x}_team_fk, "
               "ADD CONSTRAINT members{x}_team_ref FOREIGN KEY (team_id) REFERENCES teams{x}, ALTER COLUMN name DROP NOT NULL;")
    family.write("f", "DELETE FROM teams{x} WHERE id = 4;")
    family.write("f", "INSERT INTO members{x} VALUES (46, 1, NULL, 1) RETURNING id;")
    family.ddl("ALTER TABLE members{x} DROP CONSTRAINT members{x}_qty_pos, DROP CONSTRAINT members{x}_team_ref, ALTER COLUMN qty DROP DEFAULT;")
    family.write("g", "INSERT INTO members{x} (id, team_id) VALUES (47, 99) RETURNING qty;")
    family.compare("after ALTER TABLE statements that add, validate and drop constraints beside other actions")
    family.branch("m")
    family.write("m", "INSERT INTO members{x} VALUES (48, 98, 'm', 0) RETURNING id;")
    family.merge("m")
    family.compare("after a branch made from main at the end was merged")
    family.finish("ALTER TABLE statements with several actions, one of them a foreign key, VALIDATE CONSTRAINT, an exclusion constraint, "
                  "ENABLE or DISABLE TRIGGER or OWNER TO")


def check_exclusion_kinds(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["items"], BOOKINGS, BOOKING_ROWS)
    family.branch("f")
    family.branch("g")
    family.ddl("ALTER TABLE items{x} ADD CONSTRAINT items{x}_live EXCLUDE USING gist (during WITH &&) WHERE (NOT gone);")
    family.write("f", "INSERT INTO items{x} VALUES (5, '[3,8)', false, 'e');")
    family.write("f", "INSERT INTO items{x} VALUES (5, '[3,8)', true, 'e') RETURNING id;")
    family.write("f", "UPDATE items{x} SET gone = false WHERE id = 5;")
    family.write("f", "UPDATE items{x} SET gone = true WHERE id = 1 RETURNING id;")
    family.write("f", "UPDATE items{x} SET gone = false WHERE id = 5 RETURNING id;")
    family.write("g", "UPDATE items{x} SET gone = false WHERE id = 3 RETURNING id;")
    family.write("g", "UPDATE items{x} SET gone = false WHERE id = 4;")
    family.write("main", "INSERT INTO items{x} VALUES (6, '[15,16)', false, 'f');")
    family.write("main", "INSERT INTO items{x} VALUES (6, '[50,60)', false, 'f') RETURNING id;")
    family.ddl("ALTER TABLE items{x} ADD CONSTRAINT items{x}_note EXCLUDE USING hash (note WITH =);")
    family.write("main", "INSERT INTO items{x} VALUES (7, '[70,71)', false, 'a');")
    family.write("f", "INSERT INTO items{x} VALUES (7, '[70,71)', true, 'f');")
    family.write("g", "INSERT INTO items{x} VALUES (7, '[70,71)', true, 'g') RETURNING id;")
    family.ddl("ALTER TABLE items{x} ADD CONSTRAINT items{x}_low EXCLUDE (lower(note) WITH =);")
    family.write("g", "INSERT INTO items{x} VALUES (8, '[80,81)', true, 'G');")
    family.write("g", "INSERT INTO items{x} VALUES (8, '[80,81)', true, 'H') RETURNING id;")
    family.write("main", "UPDATE items{x} SET note = 'B' WHERE id = 1;")
    family.compare("after a partial exclusion constraint, one USING hash and one on an expression were added")
    family.branch("k", "g")
    family.write("k", "INSERT INTO items{x} VALUES (9, '[31,33)', false, 'k');")
    family.write("k", "INSERT INTO items{x} VALUES (9, '[90,91)', false, 'h');")
    family.write("k", "INSERT INTO items{x} VALUES (9, '[90,91)', false, 'k') RETURNING id;")
    family.ddl("ALTER TABLE items{x} DROP CONSTRAINT items{x}_note;")
    family.write("k", "INSERT INTO items{x} VALUES (11, '[95,96)', true, 'K');")
    family.ddl("ALTER TABLE items{x} DROP CONSTRAINT items{x}_low;")
    family.write("k", "INSERT INTO items{x} VALUES (11, '[95,96)', true, 'K') RETURNING id;")
    family.branch("m")
    family.write("m", "INSERT INTO items{x} VALUES (12, '[200,210)', false, 'm') RETURNING id;")
    family.write("m", "INSERT INTO items{x} VALUES (13, '[205,206)', false, 'n');")
    family.merge("m")
    family.compare("after two of the constraints were dropped and a branch made from main at the end was merged")
    family.finish("exclusion constraints that are partial, USING hash or on an expression, added after enable()")


CHECKS = {
    "owner_not_null": check_owner_not_null,
    "storage_names": check_storage_names,
    "late_actions": check_late_actions,
    "drop_plain_key": check_drop_plain_key,
    "rename_pending": check_rename_pending,
    "domain_index": check_domain_index,
    "owner_index": check_owner_index,
    "key_columns": check_key_columns,
    "mixed_actions": check_mixed_actions,
    "exclusion_kinds": check_exclusion_kinds,
}

if __name__ == "__main__":
    sys.exit(main())
