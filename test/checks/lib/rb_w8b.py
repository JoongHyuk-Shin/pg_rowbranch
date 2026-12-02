import importlib.util
import subprocess
import sys
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


w8 = load("rb_w8")
sun3 = w8.sun3
sun2 = w8.sun2
last = w8.last
rb = w8.rb
apps = w8.apps
shop = sun3.shop

KEEPER = sun2.KEEPER
READER = sun2.READER

LINKED = ("CREATE TABLE teams{x} (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text NOT NULL);\n"
          "CREATE TABLE members{x} (id int PRIMARY KEY, team_id int, team_code int, name text NOT NULL, "
          "CONSTRAINT members{x}_team_fk FOREIGN KEY (team_id) REFERENCES teams{x} ON DELETE CASCADE, "
          "CONSTRAINT members{x}_code_fk FOREIGN KEY (team_code) REFERENCES teams{x} (code) ON UPDATE CASCADE ON DELETE SET NULL);\n")
LINKED_ROWS = ("INSERT INTO teams{x} SELECT k, k * 10, 'team' || k FROM generate_series(1, 6) k;\n"
               "INSERT INTO members{x} VALUES (10, 1, 10, 'a'), (20, 2, 20, 'b'), (30, 3, 30, 'c'), (40, 4, 40, 'd');\n")

MIXED = ("CREATE TABLE {t}_towns (id int PRIMARY KEY, name text);\n"
         "INSERT INTO {t}_towns SELECT k, 'town' || k FROM generate_series(1, 5) k;\n"
         "CREATE TABLE {t} (id int PRIMARY KEY, code int NOT NULL UNIQUE, town_id int, val text);\n"
         "INSERT INTO {t} SELECT k, k * 10, k % 5 + 1, 'v' || k FROM generate_series(1, 8) k;\n"
         "CREATE TABLE {t}_notes (id int PRIMARY KEY, ref int REFERENCES {t} (code), body text);\n"
         "INSERT INTO {t}_notes VALUES (1, 10, 'n1'), (2, 20, 'n2');\n")
PLAIN_KEY_COLUMNS = [
    (None, "ALTER TABLE {t} RENAME COLUMN code TO number;"),
    (None, "INSERT INTO {t}_notes VALUES (3, 999, 'orphan');"),
    (None, "INSERT INTO {t}_notes VALUES (3, 30, 'n3') RETURNING id;"),
    (None, "DELETE FROM {t} WHERE number = 30;"),
    ("f", "DELETE FROM {t} WHERE number = 20;"),
    ("f", "UPDATE {t} SET number = 45 WHERE id = 4 RETURNING number;"),
    (None, "ALTER TABLE {t} ADD CONSTRAINT {t}_town_fk FOREIGN KEY (town_id) REFERENCES {t}_towns;"),
    (None, "ALTER TABLE {t} RENAME COLUMN town_id TO town;"),
    (None, "INSERT INTO {t} (id, number, town, val) VALUES (20, 200, 99, 'x');"),
    ("f", "INSERT INTO {t} (id, number, town, val) VALUES (1001, 10010, 99, 'f');"),
    ("f", "INSERT INTO {t} (id, number, town, val) VALUES (1001, 10010, 2, 'f') RETURNING town;"),
    (None, "DELETE FROM {t}_towns WHERE id = 3;"),
    (None, "ALTER TABLE {t}_towns RENAME COLUMN id TO town_no;"),
    (None, "INSERT INTO {t} (id, number, town, val) VALUES (21, 210, 98, 'x');"),
    (None, "DELETE FROM {t}_towns WHERE town_no = 4;"),
    (None, "ALTER TABLE {t}_notes RENAME COLUMN ref TO number_ref;"),
    (None, "INSERT INTO {t}_notes (id, number_ref, body) VALUES (4, 998, 'orphan');"),
    (None, "UPDATE {t} SET number = 11 WHERE id = 1;"),
    ("f", "DELETE FROM {t} WHERE id = 1;"),
    (None, "ALTER TABLE {t} DROP CONSTRAINT {t}_town_fk;"),
    (None, "INSERT INTO {t} (id, number, town, val) VALUES (22, 220, 97, 'free') RETURNING id;"),
    (None, "SELECT id, number_ref FROM {t}_notes ORDER BY id;"),
    (None, "SELECT count(*) FROM {t}_towns;"),
]

LOOSE_TOWNS = ("CREATE TABLE IF NOT EXISTS towns (id int PRIMARY KEY, name text);\n"
               "INSERT INTO towns SELECT k, 't' || k FROM generate_series(1, 5) k ON CONFLICT DO NOTHING;\n"
               "CREATE TABLE members{x} (id int PRIMARY KEY, town_id int, name text NOT NULL);\n"
               "ALTER TABLE members{x} ADD CONSTRAINT members{x}_town_fk FOREIGN KEY (town_id) REFERENCES towns NOT VALID;\n")
LOOSE_ROWS = ("SET session_replication_role = replica;\n"
              "INSERT INTO members{x} VALUES (10, 1, 'a'), (20, 2, 'b'), (30, 99, 'stray'), (40, 98, 'stray');\n"
              "SET session_replication_role = origin;\n")
VALIDATE_TOWN = "ALTER TABLE members{x} VALIDATE CONSTRAINT members{x}_town_fk;"

PENDING_PAIRS = ("CREATE TABLE {t} (id int PRIMARY KEY, pos int NOT NULL, who text NOT NULL, "
                 "CONSTRAINT {t}_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED);\n"
                 "INSERT INTO {t} SELECT k, k, 'w' || k FROM generate_series(1, 8) k;\n"
                 "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int, "
                 "CONSTRAINT {t}_kids_fk FOREIGN KEY (pid) REFERENCES {t} DEFERRABLE INITIALLY DEFERRED);\n"
                 "INSERT INTO {t}_kids VALUES (10, 1), (20, 2);\n"
                 "CREATE TABLE {t}_b (id int PRIMARY KEY, name text);\n"
                 "INSERT INTO {t}_b VALUES (1, 'b1'), (2, 'b2');\n"
                 "CREATE TABLE {t}_b_kids (id int PRIMARY KEY, pid int, "
                 "CONSTRAINT {t}_b_kids_fk FOREIGN KEY (pid) REFERENCES {t}_b DEFERRABLE INITIALLY DEFERRED);\n"
                 "INSERT INTO {t}_b_kids VALUES (10, 1);\n")
PENDING_UNIQUE = [
    (None, "BEGIN; UPDATE {t} SET pos = 2 WHERE id = 1; ALTER TABLE {t} RENAME CONSTRAINT {t}_pos_key TO {t}_pos_uq; "
           "UPDATE {t} SET pos = 1 WHERE id = 2; COMMIT; SELECT id, pos FROM {t} WHERE id IN (1, 2) ORDER BY id;"),
    (None, "BEGIN; UPDATE {t} SET pos = 4 WHERE id = 3; ALTER TABLE {t} RENAME CONSTRAINT {t}_pos_uq TO {t}_pos_third; COMMIT;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_pos_uq IMMEDIATE; UPDATE {t} SET pos = 4 WHERE id = 3; COMMIT;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_pos_third IMMEDIATE; COMMIT;"),
    ("f", "BEGIN; UPDATE {t} SET pos = 6 WHERE id = 5; ALTER TABLE {t} RENAME CONSTRAINT {t}_pos_uq TO {t}_pos_f; "
          "UPDATE {t} SET pos = 5 WHERE id = 6; COMMIT; SELECT id, pos FROM {t} WHERE id IN (5, 6) ORDER BY id;"),
    ("f", "BEGIN; SET CONSTRAINTS {t}_pos_f IMMEDIATE; UPDATE {t} SET pos = 5 WHERE id = 5; COMMIT;"),
    (None, "ALTER TABLE {t} ADD CONSTRAINT {t}_who_key UNIQUE (who) DEFERRABLE;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_who_key DEFERRED; UPDATE {t} SET who = 'w8' WHERE id = 7; "
           "ALTER TABLE {t} RENAME CONSTRAINT {t}_who_key TO {t}_who_uq; UPDATE {t} SET who = 'w7' WHERE id = 8; COMMIT; "
           "SELECT id, who FROM {t} WHERE id IN (7, 8) ORDER BY id;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_who_uq DEFERRED; UPDATE {t} SET who = 'w1' WHERE id = 2; "
           "ALTER TABLE {t} RENAME CONSTRAINT {t}_who_uq TO {t}_who_late; COMMIT;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_who_uq IMMEDIATE; COMMIT; SELECT 'the rename was rolled back';"),
    (None, "BEGIN; INSERT INTO {t}_b_kids VALUES (50, 50); ALTER TABLE {t}_kids ALTER CONSTRAINT {t}_kids_fk NOT DEFERRABLE; "
           "INSERT INTO {t}_b VALUES (50, 'late'); COMMIT; SELECT count(*) FROM {t}_b_kids WHERE id = 50;"),
    (None, "INSERT INTO {t}_kids VALUES (30, 77);"),
    (None, "BEGIN; INSERT INTO {t}_b_kids VALUES (51, 51); ALTER TABLE {t} RENAME CONSTRAINT {t}_pos_f TO {t}_pos_g; "
           "INSERT INTO {t}_b VALUES (51, 'late'); COMMIT; SELECT count(*) FROM {t}_b_kids WHERE id = 51;"),
    ("f", "BEGIN; INSERT INTO {t}_b_kids VALUES (1050, 1050); UPDATE {t} SET pos = 5 WHERE id = 5; "
          "ALTER TABLE {t} RENAME CONSTRAINT {t}_pos_g TO {t}_pos_h; UPDATE {t} SET pos = 6 WHERE id = 6; "
          "INSERT INTO {t}_b VALUES (1050, 'late'); COMMIT; SELECT id, pos FROM {t} WHERE id IN (5, 6) ORDER BY id;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_pos_h IMMEDIATE; UPDATE {t} SET pos = 4 WHERE id = 3; COMMIT;"),
]

NAMED = ("CREATE TABLE {t} (id int PRIMARY KEY, val text NOT NULL, n int);\n"
         "INSERT INTO {t} SELECT k, 'v' || k, k FROM generate_series(1, 8) k;\n"
         "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int, note text);\n"
         "INSERT INTO {t}_kids VALUES (10, 1, 'a'), (20, 2, 'b');\n")
STORAGE_KEY_NAMES = [
    (None, "ALTER TABLE {t}_kids ADD CONSTRAINT {t}_kids_rb_seq_not_null FOREIGN KEY (pid) REFERENCES {t};"),
    (None, "INSERT INTO {t}_kids VALUES (30, 99, 'orphan');"),
    ("f", "INSERT INTO {t}_kids VALUES (1030, 98, 'orphan');"),
    ("f", "INSERT INTO {t}_kids VALUES (1031, 3, 'f') RETURNING id;"),
    (None, "DELETE FROM {t} WHERE id = 2;"),
    (None, "ALTER TABLE {t} ADD COLUMN x int CONSTRAINT {t}_rb_branch_not_null CHECK (x > 0);"),
    (None, "INSERT INTO {t} (id, val, n, x) VALUES (20, 'x', 20, 0);"),
    ("f", "INSERT INTO {t} (id, val, n, x) VALUES (1001, 'f', 1001, -1);"),
    ("f", "INSERT INTO {t} (id, val, n, x) VALUES (1001, 'f', 1001, 5) RETURNING x;"),
    (None, "ALTER TABLE {t} ADD COLUMN y int CONSTRAINT {t}_rb_dead_not_null NOT NULL DEFAULT 7;"),
    (None, "INSERT INTO {t} (id, val, n, x, y) VALUES (21, 'x', 21, 1, NULL);"),
    (None, "ALTER TABLE {t} ADD COLUMN z int CONSTRAINT {t}_rb_seq_not_null UNIQUE;"),
    (None, "INSERT INTO {t} (id, val, n, x, y, z) VALUES (22, 'x', 22, 1, 1, 5) RETURNING id;"),
    ("f", "INSERT INTO {t} (id, val, n, x, y, z) VALUES (1002, 'f', 1002, 1, 1, 6) RETURNING id;"),
    ("f", "INSERT INTO {t} (id, val, n, x, y, z) VALUES (1003, 'f', 1003, 1, 1, 6);"),
    (None, "ALTER TABLE {t} DROP CONSTRAINT {t}_rb_branch_not_null;"),
    (None, "INSERT INTO {t} (id, val, n, x, y, z) VALUES (23, 'x', 23, 0, 1, 9) RETURNING id;"),
    (None, "ALTER TABLE {t}_kids DROP CONSTRAINT {t}_kids_rb_seq_not_null;"),
    (None, "INSERT INTO {t}_kids VALUES (31, 97, 'free') RETURNING id;"),
    (None, "ALTER TABLE {t} DROP CONSTRAINT {t}_rb_seq_not_null;"),
    (None, "INSERT INTO {t} (id, val, n, x, y, z) VALUES (24, 'x', 24, 1, 1, 9) RETURNING id;"),
    (None, "ALTER TABLE {t} ALTER COLUMN y DROP NOT NULL;"),
    (None, "INSERT INTO {t} (id, val, n, x, y, z) VALUES (25, 'x', 25, 1, NULL, 1) RETURNING id;"),
]

OWNED_BY_READER = w8.OWNED_BY_READER
OWNER_EXCLUSION = [
    (None, READER + "ALTER TABLE {t} ADD CONSTRAINT {t}_n_excl EXCLUDE (n WITH =);"),
    (None, READER + "INSERT INTO {t} VALUES (20, 'x', 1) RETURNING id;"),
    ("f", READER + "INSERT INTO {t} VALUES (1001, 'f', 2) RETURNING id;"),
    (None, READER + "ALTER TABLE {t} ADD CONSTRAINT {t}_n_part EXCLUDE (n WITH =) WHERE (n > 100);"),
    (None, READER + "ALTER TABLE {t} ADD CONSTRAINT {t}_val_hash EXCLUDE USING hash (val WITH =);"),
    (None, READER + "ALTER TABLE {t} ADD COLUMN during int4range, ADD CONSTRAINT {t}_during_excl EXCLUDE USING gist (during WITH &&);"),
    (None, READER + "SELECT count(*) FROM {t} WHERE n = 1;"),
    (None, "GRANT CREATE ON SCHEMA public TO reader;"),
    (None, READER + "ALTER TABLE {t} ADD CONSTRAINT {t}_val_excl EXCLUDE (lower(val) WITH =);"),
    (None, READER + "INSERT INTO {t} VALUES (21, 'V1', 50);"),
    ("f", READER + "INSERT INTO {t} VALUES (1002, 'V2', 51);"),
    (None, "REVOKE CREATE ON SCHEMA public FROM reader;"),
    (None, READER + "ALTER TABLE {t} DROP CONSTRAINT {t}_val_excl;"),
    (None, READER + "ALTER TABLE {t} ADD CONSTRAINT {t}_n_excl2 EXCLUDE (n WITH =);"),
    (None, READER + "INSERT INTO {t} VALUES (22, 'V3', 3) RETURNING id;"),
]

SLOTS = ("CREATE TABLE items{x} (id int PRIMARY KEY, during int4range NOT NULL, note text, "
         "CONSTRAINT items{x}_no_overlap EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);\n")
SLOT_ROWS = "INSERT INTO items{x} VALUES (1, '[1,5)', 'a'), (2, '[10,20)', 'b'), (3, '[30,40)', 'c');\n"

RATES = ("CREATE TABLE items{x} (id int PRIMARY KEY, email text NOT NULL, slot int NOT NULL, per int NOT NULL);\n"
         "CREATE UNIQUE INDEX items{x}_rate ON items{x} ((100 / per)) WHERE per <> 0;\n")
RATE_ROWS = "INSERT INTO items{x} VALUES (1, 'a@x', 1, 1), (2, 'b@x', 2, 2), (3, 'c@x', 3, 0), (4, 'd@x', 4, 0);\n"
NO_INDEX_SCANS = "SET enable_indexscan = off; SET enable_bitmapscan = off; SET enable_indexonlyscan = off; "

FULL = ("CREATE TABLE clubs{x} (id int PRIMARY KEY, zone int NOT NULL DEFAULT 1, name text NOT NULL, UNIQUE (id, zone));\n"
        "CREATE TABLE shirts{x} (id int PRIMARY KEY, club_id int, zone int, label text, "
        "CONSTRAINT shirts{x}_club_fk FOREIGN KEY (club_id, zone) REFERENCES clubs{x} (id, zone) MATCH FULL ON DELETE SET NULL);\n")
FULL_ROWS = ("INSERT INTO clubs{x} SELECT k, 1, 'club' || k FROM generate_series(1, 6) k;\n"
             "INSERT INTO shirts{x} VALUES (1000, 5, 1, 's1'), (1001, 5, 1, 's2'), (1002, NULL, NULL, 's3');\n")

ROUND = (
    "CREATE DOMAIN shop.lowmail AS text CHECK (VALUE = lower(VALUE));\n"
    "CREATE UNIQUE INDEX customers_low ON shop.customers ((email::shop.lowmail));\n"
    "ALTER TABLE shop.orders ADD COLUMN during int4range;\n"
    "ALTER TABLE shop.orders ADD CONSTRAINT orders_live EXCLUDE USING gist (during WITH &&) WHERE (qty < 1000);\n"
    "ALTER TABLE shop.orders ADD CONSTRAINT orders_tag_hash EXCLUDE USING hash (tag WITH =) WHERE (tag <> 'none');\n"
    "ALTER TABLE shop.lines ADD CONSTRAINT lines_note_low EXCLUDE (lower(note) WITH =);\n"
    "ALTER TABLE shop.lines ADD COLUMN customer_id int;\n"
    "ALTER TABLE shop.lines ADD CONSTRAINT lines_customer_fk FOREIGN KEY (customer_id) REFERENCES shop.customers "
    "ON UPDATE SET NULL ON DELETE SET NULL (customer_id);\n"
    "ALTER TABLE shop.lines RENAME COLUMN order_id TO order_no;\n"
    "ALTER TABLE shop.lines RENAME CONSTRAINT lines_order_fk TO lines_order_ref;\n"
    "ALTER TABLE shop.orders ADD CONSTRAINT orders_rb_seq_not_null CHECK (qty <> 13);\n"
    "ALTER TABLE shop.orders ALTER COLUMN qty SET DEFAULT 3, ADD CONSTRAINT orders_qty_small CHECK (qty < 100000) NOT VALID;\n")
ROUND_CUSTOMERS = "SELECT id, email FROM shop.customers ORDER BY id;"
ROUND_ORDERS = "SELECT id, qty, tag, coalesce(during::text, '-') FROM shop.orders ORDER BY id;"
ROUND_LINES = "SELECT id, order_no, coalesce(customer_id, 0), coalesce(note, '-') FROM shop.lines ORDER BY id;"
ROUND_STATEMENTS = (
    [(branch, sql) for sql in (ROUND_CUSTOMERS, ROUND_ORDERS, ROUND_LINES) for branch in (None, "f", "g")]
    + [(None, "INSERT INTO shop.customers VALUES (40, 'A@x.org', 'a');"),
       ("f", "INSERT INTO shop.customers VALUES (41, 'New@x.org', 'a');"),
       ("f", "INSERT INTO shop.customers VALUES (41, 'new@x.org', 'a') RETURNING id;"),
       (None, "INSERT INTO shop.orders (id, customer_id, qty, code, during) VALUES (90, 1, 1, 'c90', '[1,5)') RETURNING id;"),
       (None, "INSERT INTO shop.orders (id, customer_id, qty, code, during) VALUES (91, 1, 1, 'c91', '[3,8)');"),
       (None, "INSERT INTO shop.orders (id, customer_id, qty, code, during) VALUES (91, 1, 2000, 'c91', '[3,8)') RETURNING id;"),
       ("f", "INSERT INTO shop.orders (id, customer_id, qty, code, tag) VALUES (92, 1, 1, 'c92', 'red') RETURNING id;"),
       ("f", "INSERT INTO shop.orders (id, customer_id, qty, code, tag) VALUES (93, 1, 1, 'c93', 'red');"),
       ("g", "INSERT INTO shop.lines (id, order_no, note) VALUES (60, 1, 'L1');"),
       ("g", "INSERT INTO shop.lines (id, order_no, note, customer_id) VALUES (61, 1, 'new', 3) RETURNING id;"),
       ("g", "DELETE FROM shop.customers WHERE id = 3 RETURNING id;"),
       ("g", "SELECT id, coalesce(customer_id, 0) FROM shop.lines WHERE id = 61;"),
       (None, "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (94, 1, 13, 'c94');"),
       (None, "ALTER TABLE shop.orders DROP CONSTRAINT orders_rb_seq_not_null;"),
       (None, "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (94, 1, 13, 'c94') RETURNING qty;"),
       (None, "BEGIN; INSERT INTO shop.lines (id, order_no, note) VALUES (62, 999, 'late'); "
              "ALTER TABLE shop.lines RENAME CONSTRAINT lines_order_ref TO lines_order_third; COMMIT;"),
       (None, "BEGIN; SET CONSTRAINTS shop.lines_order_ref IMMEDIATE; INSERT INTO shop.lines (id, order_no, note) VALUES (63, 998, 'now'); COMMIT;"),
       (None, "INSERT INTO shop.orders (id, customer_id, code) VALUES (95, 1, 'c95') RETURNING qty;"),
       (None, "ALTER TABLE shop.orders VALIDATE CONSTRAINT orders_qty_small;"),
       (None, "ALTER TABLE shop.orders DROP CONSTRAINT orders_tag_hash;"),
       ("f", "INSERT INTO shop.orders (id, customer_id, qty, code, tag) VALUES (93, 1, 1, 'c93', 'red') RETURNING id;"),
       (None, "ALTER TABLE shop.lines DROP CONSTRAINT lines_note_low;"),
       (None, "ALTER TABLE shop.lines RENAME COLUMN order_no TO order_id;"),
       (None, "INSERT INTO shop.lines (id, order_id, note) VALUES (64, 997, 'orphan');"),
       (None, "DROP INDEX shop.customers_low;"),
       ("g", "INSERT INTO shop.customers VALUES (42, 'Up@x.org', 'a') RETURNING id;")]
    + [(branch, sql) for sql in (ROUND_CUSTOMERS, ROUND_ORDERS) for branch in (None, "f", "g")]
    + [(None, "SELECT tbl::text, pk::text, op FROM rowbranch.diff('f') ORDER BY 1, 2;"),
       (None, "SELECT tbl::text, pk::text, op FROM rowbranch.diff('g') ORDER BY 1, 2;")])


COUNTED = ("CREATE TABLE {t} (id int GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY, val text NOT NULL, n int, grp int, "
           "ticket int GENERATED ALWAYS AS IDENTITY (START WITH 100 INCREMENT BY 5));\n"
           "INSERT INTO {t} (val, n, grp) SELECT 'v' || k, k, k % 3 FROM generate_series(1, 8) k;\n")
COPIED_STATISTICS = ("SELECT s.stxname, s.stxkind::text, coalesce(obj_description(s.oid, 'pg_statistic_ext'), '-') "
                     "FROM pg_statistic_ext s WHERE s.stxrelid = '{t}_{copy}'::regclass ORDER BY 1;")
COPIED_IDENTITY = "SELECT attname, attidentity FROM pg_attribute WHERE attrelid = '{t}_{copy}'::regclass AND attidentity <> '' ORDER BY 1;"
STATISTICS_LIKE = [
    (None, "CREATE STATISTICS {t}_stats (dependencies, ndistinct) ON n, grp FROM {t};"),
    (None, "ANALYZE {t};"),
    (None, "SELECT s.stxname, s.stxkind::text, d.stxdndistinct IS NOT NULL FROM pg_statistic_ext s "
           "LEFT JOIN pg_statistic_ext_data d ON d.stxoid = s.oid WHERE s.stxname = '{t}_stats';"),
    (None, "COMMENT ON STATISTICS {t}_stats IS 'pairs';"),
    (None, "ALTER STATISTICS {t}_stats SET STATISTICS 50;"),
    (None, "CREATE STATISTICS {t}_expr ON (n % 2), grp FROM {t};"),
    (None, "CREATE TABLE {t}_copy (LIKE {t} INCLUDING ALL);"),
    (None, "INSERT INTO {t}_copy (val) VALUES ('a'), ('b') RETURNING id, ticket;"),
    (None, "INSERT INTO {t}_copy (val, ticket) VALUES ('c', 1);"),
    (None, "INSERT INTO {t}_copy (id, val) VALUES (50, 'd') RETURNING id, ticket;"),
    (None, COPIED_IDENTITY.replace("{copy}", "copy")),
    (None, COPIED_STATISTICS.replace("{copy}", "copy")),
    (None, "CREATE TABLE {t}_bare (LIKE {t} INCLUDING IDENTITY);"),
    (None, "INSERT INTO {t}_bare (val) VALUES ('b') RETURNING id, ticket;"),
    (None, COPIED_IDENTITY.replace("{copy}", "bare")),
    (None, COPIED_STATISTICS.replace("{copy}", "bare")),
    (None, "CREATE TABLE {t}_stat (LIKE {t} INCLUDING STATISTICS);"),
    (None, "INSERT INTO {t}_stat (val) VALUES ('no identity here');"),
    (None, COPIED_IDENTITY.replace("{copy}", "stat")),
    (None, COPIED_STATISTICS.replace("{copy}", "stat")),
    (None, "CREATE TEMP TABLE {t}_temp (LIKE {t} INCLUDING ALL); INSERT INTO {t}_temp (val) VALUES ('t') RETURNING id, ticket;"),
    ("f", "INSERT INTO {t} (val, n, grp) VALUES ('f', 100, 1) RETURNING id, ticket;"),
    ("f", "CREATE TABLE {t}_on_f (LIKE {t} INCLUDING ALL); INSERT INTO {t}_on_f (val) VALUES ('made on f') RETURNING id, ticket;"),
    (None, "INSERT INTO {t} (val, n, grp) VALUES ('m', 101, 2) RETURNING id, ticket;"),
    (None, "CREATE STATISTICS {t}_stats ON n, grp FROM {t};"),
    (None, "CREATE STATISTICS IF NOT EXISTS {t}_stats ON n, grp FROM {t};"),
    (None, "DROP STATISTICS {t}_stats;"),
    (None, "SELECT count(*) FROM pg_statistic_ext WHERE stxname = '{t}_stats';"),
    (None, "CREATE STATISTICS {t}_bad ON nosuch, grp FROM {t};"),
    (None, "ANALYZE {t};"),
    (None, "SELECT count(*) FROM pg_statistic_ext s JOIN pg_statistic_ext_data d ON d.stxoid = s.oid WHERE s.stxname = '{t}_expr';"),
    (None, "CREATE TABLE {t}_last (LIKE {t} INCLUDING STATISTICS);"),
    (None, COPIED_STATISTICS.replace("{copy}", "last")),
    (None, "DROP TABLE {t}_copy, {t}_bare, {t}_stat, {t}_on_f, {t}_last;"),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w8b.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_key_column_type(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["teams", "members"], LINKED, LINKED_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "UPDATE members{x} SET name = 'f' WHERE id = 10 RETURNING id;")
    family.write("g", "INSERT INTO teams{x} VALUES (7, 70, 'g') RETURNING id;")
    w8.with_bases(family, "ALTER TABLE members{x} ALTER COLUMN team_id TYPE bigint;")
    family.write("f", "INSERT INTO members{x} VALUES (50, 99, NULL, 'orphan');")
    family.write("f", "INSERT INTO members{x} VALUES (50, 5, 50, 'f') RETURNING pg_typeof(team_id);")
    family.write("g", "INSERT INTO members{x} VALUES (51, 7, 70, 'g') RETURNING id;")
    w8.with_bases(family, "ALTER TABLE teams{x} ALTER COLUMN id TYPE bigint;")
    family.write("main", "INSERT INTO teams{x} VALUES (3000000000, 80, 'big') RETURNING id;")
    family.write("main", "INSERT INTO members{x} VALUES (60, 3000000000, 80, 'big') RETURNING team_id;")
    family.write("g", "DELETE FROM teams{x} WHERE id = 3 RETURNING id;")
    family.write("g", "SELECT id, team_id, team_code FROM members{x} ORDER BY id;")
    w8.with_bases(family, "ALTER TABLE teams{x} ALTER COLUMN code TYPE bigint;")
    w8.with_bases(family, "ALTER TABLE members{x} ALTER COLUMN team_code TYPE bigint;")
    family.write("f", "UPDATE teams{x} SET code = 5000000000 WHERE id = 2 RETURNING code;")
    family.write("f", "SELECT id, team_code FROM members{x} ORDER BY id;")
    family.write("main", "DELETE FROM teams{x} WHERE code = 40 RETURNING id;")
    family.write("main", "SELECT id, team_id, team_code FROM members{x} ORDER BY id;")
    family.ddl("ALTER TABLE members{x} ALTER COLUMN team_code TYPE text;")
    family.write("g", "INSERT INTO members{x} VALUES (52, 999, NULL, 'orphan');")
    family.write("g", "INSERT INTO members{x} VALUES (52, NULL, 999, 'orphan');")
    family.compare("after the types of the referencing and of the referenced columns of two foreign keys between enabled tables were changed")
    family.branch("k", "f")
    family.write("k", "UPDATE teams{x} SET code = code + 1 WHERE id = 5 RETURNING code;")
    family.write("k", "DELETE FROM teams{x} WHERE id = 1 RETURNING id;")
    family.write("k", "SELECT id, team_id, team_code FROM members{x} ORDER BY id;")
    family.branch("m")
    family.write("m", "INSERT INTO teams{x} VALUES (9, 90, 'm') RETURNING id;")
    family.write("m", "INSERT INTO members{x} VALUES (61, 9, 90, 'm') RETURNING id;")
    family.merge("m")
    family.compare("after a branch made from f and a branch made from main at the end, the second merged")
    family.finish("ALTER COLUMN ... TYPE of the referencing and of the referenced columns of foreign keys between enabled tables")


def check_key_column_drop(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["teams", "members"], LINKED, LINKED_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "UPDATE members{x} SET name = 'f' WHERE id = 10 RETURNING id;")
    family.write("g", "INSERT INTO teams{x} VALUES (7, 70, 'g') RETURNING id;")
    family.ddl("ALTER TABLE teams{x} DROP COLUMN code;")
    family.write("f", "INSERT INTO members{x} VALUES (49, 5, 999, 'orphan');")
    w8.with_bases(family, "ALTER TABLE teams{x} DROP COLUMN code CASCADE;")
    family.write("f", "INSERT INTO members{x} VALUES (50, 5, 999, 'no key on team_code any more') RETURNING team_code;")
    family.ddl("ALTER TABLE members{x} DROP CONSTRAINT members{x}_code_fk;")
    family.write("main", "INSERT INTO teams{x} VALUES (8, 'new') RETURNING id;")
    family.write("g", "DELETE FROM teams{x} WHERE id = 3 RETURNING id;")
    family.write("g", "SELECT id, team_id, team_code FROM members{x} ORDER BY id;")
    family.write("g", "INSERT INTO members{x} VALUES (51, 99, 1, 'orphan');")
    w8.with_bases(family, "ALTER TABLE members{x} DROP COLUMN team_id;")
    family.write("f", "DELETE FROM teams{x} WHERE id = 1 RETURNING id;")
    family.write("f", "SELECT id, team_code, name FROM members{x} ORDER BY id;")
    family.write("main", "INSERT INTO members{x} VALUES (60, 60, 'free') RETURNING id;")
    family.ddl("ALTER TABLE members{x} DROP CONSTRAINT members{x}_team_fk;")
    family.compare("after the referenced column of one foreign key between enabled tables was dropped with CASCADE and the referencing column of another")
    family.branch("k", "f")
    family.write("k", "DELETE FROM teams{x} WHERE id = 2 RETURNING id;")
    family.write("k", "INSERT INTO members{x} VALUES (52, 7, 'k') RETURNING id;")
    family.branch("m")
    family.write("m", "INSERT INTO teams{x} VALUES (9, 'm') RETURNING id;")
    family.write("m", "INSERT INTO members{x} VALUES (61, 9, 'm') RETURNING id;")
    family.merge("m")
    family.compare("after a branch made from f and a branch made from main at the end, the second merged")
    family.finish("DROP COLUMN of the referenced column (with CASCADE) and of the referencing column of foreign keys between enabled tables")


def check_plain_key_columns(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", MIXED, [""], PLAIN_KEY_COLUMNS, 5,
                   "statements that rename the columns of foreign keys between an enabled table and plain tables, and writes against those keys")


def check_validate_plain_key(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["members"], LOOSE_TOWNS, LOOSE_ROWS)
    family.branch("f")
    family.branch("g")
    family.ddl(VALIDATE_TOWN)
    family.write("main", "INSERT INTO members{x} VALUES (50, 97, 'new stray');")
    family.write("main", "UPDATE members{x} SET name = 'still stray' WHERE id = 30 RETURNING id;")
    family.write("main", "DELETE FROM members{x} WHERE id = 30 RETURNING id;")
    family.write("main", "UPDATE members{x} SET town_id = 3 WHERE id = 40 RETURNING id;")
    family.ddl(VALIDATE_TOWN)
    family.write("f", "UPDATE members{x} SET name = 'stray on f' WHERE id = 30 RETURNING id;")
    family.write("f", "DELETE FROM members{x} WHERE id IN (30, 40) RETURNING id;")
    family.ddl(VALIDATE_TOWN)
    family.write("g", "UPDATE members{x} SET town_id = NULL WHERE id = 30 RETURNING id;")
    family.write("g", "UPDATE members{x} SET town_id = 4 WHERE id = 40 RETURNING id;")
    family.ddl(VALIDATE_TOWN)
    family.ddl(VALIDATE_TOWN)
    family.write("g", "INSERT INTO members{x} VALUES (51, 96, 'stray');")
    family.write("g", "INSERT INTO members{x} VALUES (51, 5, 'fine') RETURNING id;")
    family.compare("after a foreign key to a plain table, made NOT VALID before enable(), was validated")
    family.branch("m")
    family.write("m", "INSERT INTO members{x} VALUES (52, 95, 'stray');")
    family.write("m", "INSERT INTO members{x} VALUES (52, 1, 'm') RETURNING id;")
    family.merge("m")
    family.ddl("ALTER TABLE members{x} DROP CONSTRAINT members{x}_town_fk;")
    family.write("f", "INSERT INTO members{x} VALUES (53, 94, 'no key any more') RETURNING id;")
    family.compare("after a branch made from main at the end was merged and the key was dropped")
    family.finish("VALIDATE CONSTRAINT of a foreign key to a plain table that was NOT VALID before enable()")


def check_pending_unique(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", PENDING_PAIRS, ["", "_kids", "_b", "_b_kids"], PENDING_UNIQUE, 3,
                   "transactions that rename a DEFERRABLE unique constraint while a deferred check of it is pending, "
                   "or alter or rename a constraint while only a check of another table is pending")


def check_storage_key_names(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", NAMED, ["", "_kids"], STORAGE_KEY_NAMES, 6,
                   "statements that give a foreign key or a new column's constraint the name <table>_rb_seq_not_null, "
                   "<table>_rb_branch_not_null or <table>_rb_dead_not_null")


def check_owner_exclusion(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, sun2.ROLES, OWNED_BY_READER, [""], OWNER_EXCLUSION, 2,
                   "statements that add exclusion constraints, by a table owner with and without CREATE on the table's schema")


def check_deferrable_exclusion(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["items"], SLOTS, SLOT_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "BEGIN; UPDATE items{x} SET during = '[10,20)' WHERE id = 1; UPDATE items{x} SET during = '[1,5)' WHERE id = 2; COMMIT; "
                      "SELECT id, during FROM items{x} ORDER BY id;")
    family.write("f", "INSERT INTO items{x} VALUES (4, '[32,34)', 'd');")
    family.write("g", "BEGIN; INSERT INTO items{x} VALUES (5, '[12,14)', 'e'); DELETE FROM items{x} WHERE id = 2; COMMIT; "
                      "SELECT count(*) FROM items{x};")
    family.write("g", "BEGIN; SET CONSTRAINTS items{x}_no_overlap IMMEDIATE; INSERT INTO items{x} VALUES (6, '[31,32)', 'f'); COMMIT;")
    family.write("main", "BEGIN; INSERT INTO items{x} VALUES (7, '[3,4)', 'g'); SET CONSTRAINTS ALL IMMEDIATE; COMMIT;")
    family.write("main", "INSERT INTO items{x} VALUES (7, '[50,60)', 'g') RETURNING id;")
    family.ddl("ALTER TABLE items{x} ADD CONSTRAINT items{x}_note_excl EXCLUDE (note WITH =) DEFERRABLE;")
    family.write("main", "UPDATE items{x} SET note = CASE note WHEN 'a' THEN 'b' ELSE 'a' END WHERE id IN (1, 2) RETURNING id;")
    family.write("f", "INSERT INTO items{x} VALUES (8, '[70,71)', 'a');")
    family.write("g", "BEGIN; SET CONSTRAINTS items{x}_note_excl DEFERRED; INSERT INTO items{x} VALUES (8, '[70,71)', 'c'); "
                      "UPDATE items{x} SET note = 'c2' WHERE id = 3; COMMIT; SELECT id, note FROM items{x} ORDER BY id;")
    family.write("g", "BEGIN; SET CONSTRAINTS ALL DEFERRED; INSERT INTO items{x} VALUES (9, '[72,73)', 'c2'); COMMIT;")
    family.compare("after writes under DEFERRABLE exclusion constraints, one made before enable() and one after")
    family.ddl("ALTER TABLE items{x} DROP CONSTRAINT items{x}_no_overlap;")
    family.write("f", "INSERT INTO items{x} VALUES (9, '[2,3)', 'z') RETURNING id;")
    family.branch("k", "g")
    family.write("k", "INSERT INTO items{x} VALUES (10, '[80,81)', 'e');")
    family.write("k", "INSERT INTO items{x} VALUES (10, '[80,81)', 'k') RETURNING id;")
    family.branch("m")
    family.write("m", "INSERT INTO items{x} VALUES (11, '[90,91)', 'm') RETURNING id;")
    family.merge("m")
    family.compare("after one constraint was dropped, a branch was made from g and a branch made from main at the end was merged")
    family.finish("DEFERRABLE exclusion constraints, one the table had before enable() and one added after it")


def check_guarded_expression(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["items"], RATES, RATE_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "INSERT INTO items{x} VALUES (5, 'e@x', 5, 0) RETURNING id;")
    family.write("f", "INSERT INTO items{x} VALUES (6, 'f@x', 6, 4) RETURNING id;")
    family.write("f", NO_INDEX_SCANS + "INSERT INTO items{x} VALUES (7, 'g@x', 7, 5) RETURNING id;")
    family.write("f", "INSERT INTO items{x} VALUES (8, 'h@x', 8, 1);")
    family.write("f", NO_INDEX_SCANS + "UPDATE items{x} SET per = 10 WHERE id = 3 RETURNING id;")
    family.write("g", "INSERT INTO items{x} VALUES (9, 'i@x', 9, 0) ON CONFLICT ((100 / per)) WHERE per <> 0 DO NOTHING RETURNING id;")
    family.write("g", "INSERT INTO items{x} VALUES (10, 'j@x', 10, 2) ON CONFLICT ((100 / per)) WHERE per <> 0 "
                      "DO UPDATE SET email = 'dup@x' RETURNING id, email;")
    family.write("g", NO_INDEX_SCANS + "INSERT INTO items{x} VALUES (13, 'm@x', 13, 0) ON CONFLICT ((100 / per)) WHERE per <> 0 "
                      "DO UPDATE SET email = 'never@x' RETURNING id;")
    family.write("main", "UPDATE items{x} SET per = 0 WHERE id = 2 RETURNING id;")
    family.write("main", NO_INDEX_SCANS + "INSERT INTO items{x} VALUES (11, 'k@x', 11, 2) RETURNING id;")
    family.ddl("CREATE UNIQUE INDEX items{x}_pair ON items{x} ((slot / per), email) WHERE per <> 0;")
    family.write("g", "UPDATE items{x} SET per = 0 WHERE id = 1 RETURNING id;")
    family.write("g", "UPDATE items{x} SET per = 1 WHERE id = 3 RETURNING id;")
    family.write("g", "UPDATE items{x} SET per = 1 WHERE id = 4;")
    family.write("g", NO_INDEX_SCANS + "INSERT INTO items{x} VALUES (14, 'c@x', 3, 1);")
    family.compare("after writes under unique indexes whose expression divides by a column that is 0 on rows outside the index's WHERE")
    family.branch("k", "f")
    family.write("k", NO_INDEX_SCANS + "INSERT INTO items{x} VALUES (12, 'l@x', 12, 0) RETURNING id;")
    family.write("k", NO_INDEX_SCANS + "UPDATE items{x} SET per = per * 2 WHERE id = 6 RETURNING per;")
    family.write("k", NO_INDEX_SCANS + "UPDATE items{x} SET per = 1 WHERE id = 5;")
    family.branch("m")
    family.write("m", NO_INDEX_SCANS + "INSERT INTO items{x} VALUES (15, 'o@x', 15, 0) RETURNING id;")
    family.write("m", NO_INDEX_SCANS + "INSERT INTO items{x} VALUES (16, 'p@x', 16, 3) RETURNING id;")
    family.merge("m")
    family.compare("after a branch made from f and a branch made from main at the end, the second merged")
    family.finish("partial unique indexes whose expression fails on rows outside the index's WHERE")


def check_match_full(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["clubs", "shirts"], FULL, FULL_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "INSERT INTO shirts{x} VALUES (1003, 3, NULL, 'half');")
    family.write("f", "INSERT INTO shirts{x} VALUES (1003, NULL, 1, 'half');")
    family.write("f", "INSERT INTO shirts{x} VALUES (1003, NULL, NULL, 'none') RETURNING id;")
    family.write("f", "INSERT INTO shirts{x} VALUES (1004, 3, 1, 'full') RETURNING id;")
    family.write("f", "INSERT INTO shirts{x} VALUES (1005, 9, 1, 'orphan');")
    family.write("g", "UPDATE shirts{x} SET zone = NULL WHERE id = 1000;")
    family.write("g", "DELETE FROM clubs{x} WHERE id = 5 RETURNING id;")
    family.write("g", "SELECT id, club_id, zone FROM shirts{x} ORDER BY id;")
    family.write("main", "UPDATE clubs{x} SET zone = 2 WHERE id = 5;")
    family.write("main", "UPDATE clubs{x} SET zone = 2 WHERE id = 4 RETURNING id;")
    family.ddl("ALTER TABLE shirts{x} DROP CONSTRAINT shirts{x}_club_fk;")
    family.write("main", "INSERT INTO shirts{x} VALUES (1007, 9, NULL, 'half and unknown') RETURNING id;")
    late = ("ALTER TABLE shirts{x} ADD CONSTRAINT shirts{x}_club_late FOREIGN KEY (club_id, zone) REFERENCES clubs{x} (id, zone) "
            "MATCH FULL ON UPDATE CASCADE ON DELETE CASCADE;")
    family.ddl(late)
    family.write("main", "DELETE FROM shirts{x} WHERE id = 1007 RETURNING id;")
    family.ddl(late)
    family.write("f", "UPDATE clubs{x} SET zone = 3 WHERE id = 3 RETURNING id;")
    family.write("f", "INSERT INTO shirts{x} VALUES (1006, 2, NULL, 'half');")
    family.write("f", "DELETE FROM clubs{x} WHERE id = 5 RETURNING id;")
    family.write("f", "SELECT id, club_id, zone FROM shirts{x} ORDER BY id;")
    family.write("main", "UPDATE shirts{x} SET club_id = NULL WHERE id = 1000;")
    family.compare("after writes under a MATCH FULL foreign key made before enable() and one added after it")
    family.branch("m")
    family.write("m", "INSERT INTO shirts{x} VALUES (1008, 1, 7, 'unknown zone');")
    family.write("m", "INSERT INTO shirts{x} VALUES (1008, 1, 1, 'm') RETURNING id;")
    family.write("m", "DELETE FROM clubs{x} WHERE id = 6 RETURNING id;")
    family.merge("m")
    family.compare("after a branch made from main at the end was merged")
    family.finish("MATCH FULL foreign keys between enabled tables")


def check_statistics_like(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", COUNTED, [""], STATISTICS_LIKE, 2,
                   "statements that make, change and drop statistics objects of a table and copy the table with LIKE ... INCLUDING ALL, IDENTITY or STATISTICS")


def check_restored_round(cluster: "rb.Cluster") -> None:
    cluster.ok(shop.SHOP)
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["3"]], "enabled tables")
    cluster.ok(shop.SHOP_LATER)
    cluster.ok(ROUND)
    archive = str(cluster.root / "round.dump")
    cluster.tool("pg_dump", "-Fc", "-f", archive)
    copies = {"copy_plain": "pg_dump | psql", "copy_custom": "pg_dump -Fc, then pg_restore"}
    cluster.tool("createdb", "copy_plain")
    cluster.tool("createdb", "copy_custom")
    restored = subprocess.run(["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", "copy_plain", "-f", "-"],
                              input=cluster.tool("pg_dump"), env=cluster.env, capture_output=True, text=True, timeout=600)
    rb.expect(restored.returncode == 0, f"restoring the output of pg_dump into a new database failed: {restored.stderr[-1500:]}")
    restored = subprocess.run(["pg_restore", "--exit-on-error", "-d", "copy_custom", archive], env=cluster.env, capture_output=True, text=True, timeout=600)
    rb.expect(restored.returncode == 0, f"pg_restore of a custom-format dump into a new database failed: {restored.stderr[-1500:]}")
    differences: list[str] = []
    for branch, statement in ROUND_STATEMENTS:
        original = cluster.run(statement, branch)
        for name, how in copies.items():
            cluster.env["PGDATABASE"] = name
            try:
                copied = cluster.run(statement, branch)
            finally:
                cluster.env["PGDATABASE"] = "postgres"
            if (original.error, sorted(original.rows)) != (copied.error, sorted(copied.rows)):
                differences.append(f"`{statement}` on {branch or 'main'} in the copy made by {how}: "
                                   f"the original gives {apps.outcome(original)}, the copy {apps.outcome(copied)}")
    rb.expect(not differences, f"{len(differences)} of {2 * len(ROUND_STATEMENTS)} statements give something else in a restored database "
              "than in the one that was dumped: " + "; ".join(differences))


CHECKS = {
    "key_column_type": check_key_column_type,
    "key_column_drop": check_key_column_drop,
    "plain_key_columns": check_plain_key_columns,
    "validate_plain_key": check_validate_plain_key,
    "pending_unique": check_pending_unique,
    "storage_key_names": check_storage_key_names,
    "owner_exclusion": check_owner_exclusion,
    "deferrable_exclusion": check_deferrable_exclusion,
    "guarded_expression": check_guarded_expression,
    "match_full": check_match_full,
    "statistics_like": check_statistics_like,
    "restored_round": check_restored_round,
}

if __name__ == "__main__":
    sys.exit(main())
