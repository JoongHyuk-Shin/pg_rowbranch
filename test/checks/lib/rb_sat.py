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


last = load("rb_last")
rb = last.rb
apps = last.apps

SHOP = (
    "CREATE EXTENSION pg_rowbranch;\n"
    "CREATE ROLE reader LOGIN;\n"
    "CREATE SCHEMA shop;\n"
    "CREATE TABLE shop.customers (id int PRIMARY KEY, email text NOT NULL, team text NOT NULL DEFAULT 'a', gone boolean NOT NULL DEFAULT false);\n"
    "CREATE UNIQUE INDEX customers_email ON shop.customers (lower(email)) WHERE NOT gone;\n"
    "CREATE TABLE shop.orders (id int PRIMARY KEY, customer_id int REFERENCES shop.customers (id) ON DELETE CASCADE, qty int NOT NULL, "
    "total int GENERATED ALWAYS AS (qty * 10) STORED, code text UNIQUE, n int GENERATED ALWAYS AS IDENTITY);\n"
    "CREATE TABLE shop.lines (id int PRIMARY KEY, order_id int NOT NULL, note text, "
    "CONSTRAINT lines_order_fk FOREIGN KEY (order_id) REFERENCES shop.orders (id) DEFERRABLE INITIALLY DEFERRED);\n"
    "CREATE TABLE audit (op text, id int);\n"
    "CREATE TABLE notes (id serial PRIMARY KEY, order_id int REFERENCES shop.orders (id), body text);\n"
    "CREATE FUNCTION log_change() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
    "INSERT INTO audit VALUES (TG_NAME || ' ' || TG_OP, coalesce(NEW.id, OLD.id)); RETURN NULL; END $$;\n"
    "CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON shop.orders FOR EACH ROW EXECUTE FUNCTION log_change();\n"
    "CREATE TRIGGER big_only AFTER UPDATE OF qty ON shop.orders FOR EACH ROW WHEN (NEW.qty > 100) EXECUTE FUNCTION log_change();\n"
    "INSERT INTO shop.customers VALUES (1, 'a@x.org', 'a', false), (2, 'b@x.org', 'a', false), (3, 'c@x.org', 'a', false), "
    "(4, 'd@x.org', 'b', false), (5, 'e@x.org', 'b', true);\n"
    "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (1, 1, 1, 'c1'), (2, 1, 2, 'c2'), (3, 2, 3, 'c3'), (4, 3, 4, 'c4'), (5, 4, 5, NULL);\n"
    "INSERT INTO shop.lines VALUES (1, 1, 'l1'), (2, 1, 'l2'), (3, 2, 'l3'), (4, 3, NULL), (5, 5, NULL);\n"
    "INSERT INTO notes (order_id, body) VALUES (2, 'n1');\n"
    "GRANT USAGE ON SCHEMA shop TO reader;\n"
    "GRANT SELECT, INSERT, UPDATE, DELETE ON shop.customers TO reader;\n"
    "ALTER TABLE shop.customers ENABLE ROW LEVEL SECURITY;\n"
    "CREATE POLICY team_a ON shop.customers TO reader USING (team = 'a') WITH CHECK (team = 'a');\n"
    "SELECT rowbranch.enable('shop.customers');\nSELECT rowbranch.enable('shop.orders');\nSELECT rowbranch.enable('shop.lines');\n")
SHOP_LATER = (
    "ALTER TABLE shop.orders ADD COLUMN tag text DEFAULT 'none';\n"
    "ALTER TABLE shop.orders ADD CONSTRAINT qty_pos CHECK (qty > 0);\n"
    "CREATE INDEX orders_qty ON shop.orders (qty);\n"
    "CREATE TRIGGER late AFTER DELETE ON shop.lines FOR EACH ROW EXECUTE FUNCTION log_change();\n"
    "COMMENT ON TABLE shop.orders IS 'orders of the shop';\n"
    "ALTER TABLE shop.lines ADD CONSTRAINT lines_note_key UNIQUE (note);\n"
    "SELECT rowbranch.create_branch('f');\n"
    "SET rowbranch.branch = 'f';\n"
    "UPDATE shop.orders SET qty = 20 WHERE id = 2;\n"
    "INSERT INTO shop.customers VALUES (6, 'f@x.org');\n"
    "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (6, 6, 6, 'c6');\n"
    "DELETE FROM shop.lines WHERE id = 4;\n"
    "RESET rowbranch.branch;\n"
    "SELECT rowbranch.create_branch('g', 'f');\n"
    "SET rowbranch.branch = 'g';\n"
    "UPDATE shop.customers SET gone = true WHERE id = 2;\n"
    "INSERT INTO shop.lines VALUES (7, 6, 'g7');\n"
    "RESET rowbranch.branch;\n"
    "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (8, 1, 8, 'c8');\n"
    "UPDATE shop.orders SET qty = 30 WHERE id = 3;\n")
CUSTOMERS = "SELECT id, email, team, gone FROM shop.customers ORDER BY id;"
ORDERS = "SELECT id, customer_id, qty, total, code, n, tag FROM shop.orders ORDER BY id;"
LINES = "SELECT id, order_id, coalesce(note, '-') FROM shop.lines ORDER BY id;"
AUDIT = "SELECT op, id, count(*) FROM audit GROUP BY op, id ORDER BY 1, 2;"
AS_READER = "SET ROLE reader;\n"
SHOP_STATEMENTS = (
    [(branch, sql) for sql in (CUSTOMERS, ORDERS, LINES) for branch in (None, "f", "g")]
    + [(None, "SELECT tbl::text, pk::text, op FROM rowbranch.diff('f') ORDER BY 1, 2;"),
       (None, "SELECT tbl::text, pk::text, op FROM rowbranch.diff('g') ORDER BY 1, 2;"),
       (None, "SELECT name, coalesce(parent, '-') FROM rowbranch.branches() ORDER BY 1;"),
       (None, AUDIT),
       (None, "SELECT coalesce(obj_description('shop.orders'::regclass, 'pg_class'), '-');"),
       ("f", "INSERT INTO shop.customers VALUES (20, 'A@x.org', 'a');"),
       ("g", "INSERT INTO shop.customers VALUES (20, 'B@x.org', 'a') RETURNING id;"),
       ("f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (30, 999, 1, 'c30');"),
       ("f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (31, 1, 0, 'c31');"),
       ("f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (32, 1, 5, 'c1');"),
       ("f", "INSERT INTO shop.orders (id, customer_id, qty, code, n) VALUES (33, 1, 5, 'c33', 7);"),
       ("f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (34, 1, 5, 'c34') RETURNING id, total, n, tag;"),
       (None, "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (35, 1, 5, 'c35') RETURNING id, total, n, tag;"),
       ("f", "UPDATE shop.orders SET qty = 500 WHERE id = 2 RETURNING id, total;"),
       ("g", "UPDATE shop.orders SET qty = 50 WHERE id = 1 RETURNING id, total;"),
       (None, AUDIT),
       ("f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (2, 1, 9, 'x') "
             "ON CONFLICT ON CONSTRAINT orders_pkey DO UPDATE SET qty = EXCLUDED.qty RETURNING id, qty, total;"),
       ("f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (70, 1, 9, 'c3') ON CONFLICT (code) DO UPDATE SET qty = 77 RETURNING id, qty;"),
       ("f", "INSERT INTO shop.customers VALUES (22, 'B@x.org', 'a') ON CONFLICT (lower(email)) WHERE NOT gone DO UPDATE SET team = 'b' RETURNING id, team;"),
       ("g", "INSERT INTO shop.customers VALUES (23, 'c@X.org', 'a') ON CONFLICT (lower(email)) WHERE NOT gone DO NOTHING RETURNING id;"),
       ("f", "BEGIN;\nINSERT INTO shop.lines VALUES (50, 60, 'early');\nINSERT INTO shop.orders (id, customer_id, qty, code) VALUES (60, 1, 1, 'c60');\n"
             "COMMIT;\nSELECT count(*) FROM shop.lines;"),
       ("f", "BEGIN;\nINSERT INTO shop.lines VALUES (51, 61, 'orphan');\nCOMMIT;"),
       ("g", "BEGIN;\nSET CONSTRAINTS ALL IMMEDIATE;\nINSERT INTO shop.lines VALUES (52, 62, 'orphan at once');\nCOMMIT;"),
       ("g", "INSERT INTO shop.lines VALUES (53, 1, 'l1');"),
       (None, "INSERT INTO notes (order_id, body) VALUES (1, 'ok') RETURNING id;"),
       (None, "INSERT INTO notes (order_id, body) VALUES (999, 'bad');"),
       ("f", "DELETE FROM shop.orders WHERE id = 2;"),
       ("g", "DELETE FROM shop.customers WHERE id = 4 RETURNING id;"),
       ("g", "SELECT id FROM shop.orders ORDER BY id;"),
       (None, AS_READER + "SELECT id FROM shop.customers ORDER BY id;"),
       ("g", AS_READER + "SELECT id FROM shop.customers ORDER BY id;"),
       ("f", AS_READER + "INSERT INTO shop.customers VALUES (21, 'r@x.org', 'b');"),
       ("f", AS_READER + "UPDATE shop.customers SET email = email || '.r' RETURNING id;"),
       ("f", AS_READER + "SELECT count(*) FROM shop.orders;"),
       (None, "ALTER TABLE shop.orders ADD COLUMN extra int DEFAULT 5;"),
       (None, "ALTER TABLE shop.orders ALTER COLUMN tag TYPE varchar(20);"),
       (None, "ALTER TABLE shop.orders DROP CONSTRAINT qty_pos;"),
       ("f", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (36, 1, 0, 'c36') RETURNING id, extra, tag;"),
       (None, "ALTER TABLE shop.orders ADD CONSTRAINT qty_small CHECK (qty < 100000);"),
       ("g", "UPDATE shop.orders SET qty = 100000 WHERE id = 3;"),
       (None, "CREATE UNIQUE INDEX customers_team_one ON shop.customers (team) WHERE gone;"),
       ("g", "UPDATE shop.customers SET gone = true WHERE team = 'a' AND id IN (1, 3);"),
       (None, "DROP INDEX shop.orders_qty;"),
       (None, "DROP INDEX shop.orders_qty;"),
       (None, "CREATE TRIGGER later AFTER INSERT ON shop.lines FOR EACH ROW EXECUTE FUNCTION log_change();"),
       (None, "ALTER TABLE shop.lines DISABLE TRIGGER late;"),
       (None, "DROP TRIGGER big_only ON shop.orders;"),
       ("f", "INSERT INTO shop.lines VALUES (54, 1, 'logged by later');\nDELETE FROM shop.lines WHERE id = 1 RETURNING id;\n"
             "UPDATE shop.orders SET qty = 900 WHERE id = 1 RETURNING id;"),
       (None, AUDIT),
       (None, "ALTER TABLE shop.lines DROP CONSTRAINT lines_order_fk;"),
       ("g", "INSERT INTO shop.lines VALUES (55, 404, 'free') RETURNING id;"),
       (None, "ALTER TABLE shop.lines ADD CONSTRAINT lines_order_again FOREIGN KEY (order_id) REFERENCES shop.orders (id);"),
       ("g", "DELETE FROM shop.lines WHERE id = 55 RETURNING id;"),
       (None, "ALTER TABLE shop.lines ADD CONSTRAINT lines_order_again FOREIGN KEY (order_id) REFERENCES shop.orders (id);"),
       ("f", "INSERT INTO shop.lines VALUES (56, 405, 'refused');"),
       (None, "ALTER TABLE shop.lines DROP CONSTRAINT lines_note_key;"),
       ("f", "INSERT INTO shop.lines VALUES (57, 1, 'l2') RETURNING id;"),
       (None, "CREATE POLICY all_teams ON shop.customers FOR SELECT TO reader USING (true);"),
       ("g", AS_READER + "SELECT count(*) FROM shop.customers;"),
       (None, "DROP POLICY team_a ON shop.customers;"),
       ("f", AS_READER + "UPDATE shop.customers SET email = email || '.s' RETURNING id;"),
       (None, "ALTER TABLE shop.customers DISABLE ROW LEVEL SECURITY;"),
       ("f", AS_READER + "UPDATE shop.customers SET email = email || '.t' WHERE id = 4 RETURNING id;"),
       (None, "ALTER TABLE shop.orders RENAME COLUMN extra TO more;"),
       (None, "CREATE TABLE shop.orders_like (LIKE shop.orders INCLUDING ALL);"),
       (None, "SELECT a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull FROM pg_attribute a "
              "WHERE a.attrelid = 'shop.orders_like'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;"),
       (None, "SELECT count(*) FROM pg_index WHERE indrelid = 'shop.orders_like'::regclass;"),
       (None, "SELECT rowbranch.create_branch('h', 'g');"),
       ("h", "INSERT INTO shop.customers VALUES (40, 'h@x.org', 'c') RETURNING id;"),
       ("h", "INSERT INTO shop.orders (id, customer_id, qty, code) VALUES (41, 40, 4, 'c41') RETURNING id, n, more;"),
       ("h", "TRUNCATE shop.lines;"),
       ("h", "SELECT count(*) FROM shop.lines;"),
       (None, "SELECT tbl::text, pk::text, op FROM rowbranch.diff('h') ORDER BY 1, 2;"),
       (None, "SELECT tbl::text, pk::text FROM rowbranch.conflicts('g') ORDER BY 1, 2;"),
       (None, "SELECT rowbranch.merge('h');"),
       (None, "SELECT rowbranch.merge('g');"),
       (None, "SELECT rowbranch.merge('f');"),
       (None, "SELECT rowbranch.drop_branch('h');"),
       (None, "SELECT rowbranch.drop_branch('f');")]
    + [(branch, sql) for sql in (CUSTOMERS.replace("gone", "gone, 0"), ORDERS.replace("tag", "tag, more"), LINES) for branch in (None, "f", "g")]
    + [(None, "SELECT rowbranch.disable('shop.lines');"),
       (None, "DROP TABLE shop.lines;"),
       (None, "DROP TABLE shop.orders;"),
       (None, "DROP TABLE shop.orders CASCADE;"),
       (None, "SELECT count(*) FROM notes;"),
       (None, "INSERT INTO notes (order_id, body) VALUES (999, 'free now') RETURNING id;"),
       ("g", CUSTOMERS)])

SHELTER = ("CREATE TABLE owners{x} (id int PRIMARY KEY, name text NOT NULL);\n"
           "CREATE TABLE pets{x} (id int PRIMARY KEY, owner_id int, name text NOT NULL);\n"
           "CREATE TABLE toys{x} (id int PRIMARY KEY, pet_id int, name text NOT NULL);\n"
           "CREATE TABLE tags{x} (id int PRIMARY KEY, owner_id int DEFAULT 6, label text NOT NULL);\n")
SHELTER_ROWS = ("INSERT INTO owners{x} SELECT k, 'owner' || k FROM generate_series(1, 6) k;\n"
                "INSERT INTO pets{x} VALUES (1, 1, 'p1'), (2, 2, 'p2'), (3, 3, 'p3'), (4, NULL, 'stray'), (5, 5, 'p5'), (6, 5, 'p6');\n"
                "INSERT INTO toys{x} VALUES (1, 1, 't1'), (2, 2, 't2'), (3, 3, 't3'), (4, 5, 't4'), (5, 6, 't5'), (6, NULL, 'lost');\n"
                "INSERT INTO tags{x} VALUES (1, 1, 'a'), (2, 2, 'b'), (3, 3, 'c'), (4, 4, 'd'), (5, NULL, 'e');\n")
PETS_KEY = ("ALTER TABLE pets{x} ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners{x} (id) "
            "ON DELETE CASCADE ON UPDATE CASCADE;")
TOYS_KEY = "ALTER TABLE toys{x} ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets{x} (id) ON DELETE SET NULL;"
TAGS_KEY = "ALTER TABLE tags{x} ADD FOREIGN KEY (owner_id) REFERENCES owners{x} (id) ON DELETE SET DEFAULT ON UPDATE CASCADE;"
SHELTER_COUNTS = ("SELECT (SELECT count(*) FROM owners{x}), (SELECT count(*) FROM pets{x}), (SELECT count(*) FROM toys{x} WHERE pet_id IS NULL), "
                  "(SELECT count(*) FROM tags{x} WHERE owner_id = 6);")
PETS_DEFERRED = ("ALTER TABLE pets{x} ADD CONSTRAINT pets_owner_fk FOREIGN KEY (owner_id) REFERENCES owners{x} (id) "
                 "DEFERRABLE INITIALLY DEFERRED;")
TOYS_DEFERRABLE = ("ALTER TABLE toys{x} ADD CONSTRAINT toys_pet_fk FOREIGN KEY (pet_id) REFERENCES pets{x} (id) "
                   "DEFERRABLE INITIALLY IMMEDIATE;")

PARTS = "CREATE TABLE parts{x} (id int PRIMARY KEY, code varchar(8) NOT NULL UNIQUE, val text NOT NULL, n smallint);\n"
PART_ROWS = "INSERT INTO parts{x} SELECT k, 'c' || k, 'v' || k, k FROM generate_series(1, 6) k;\n"
BIG = 3000000000

DOCS = ("CREATE TABLE docs{x} (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);\n"
        "CREATE TABLE audit{x} (op text, id int, body text);\n"
        "CREATE TRIGGER early AFTER INSERT ON docs{x} FOR EACH ROW EXECUTE FUNCTION log_row('audit{x}');\n")
DOC_ROWS = "INSERT INTO docs{x} (id, body) SELECT k, 'b' || k FROM generate_series(1, 6) k;\n"
DOC_FUNCTIONS = (
    "CREATE FUNCTION bump() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.rev := OLD.rev + 1; RETURN NEW; END $$;\n"
    "CREATE FUNCTION log_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
    "EXECUTE format('INSERT INTO %I VALUES ($1, $2, $3)', TG_ARGV[0]) USING TG_NAME || ' ' || TG_OP, coalesce(NEW.id, OLD.id), "
    "coalesce(NEW.body, OLD.body); RETURN NULL; END $$;\n")
KENNEL = ("CREATE TABLE owners{x} (id int PRIMARY KEY, name text NOT NULL);\n"
          "CREATE TABLE pets{x} (id int PRIMARY KEY, owner_id int REFERENCES owners{x} (id), name text NOT NULL);\n")
KENNEL_ROWS = ("INSERT INTO owners{x} SELECT k, 'owner' || k FROM generate_series(1, 6) k;\n"
               "INSERT INTO pets{x} VALUES (1, 1, 'p1'), (2, 2, 'p2'), (3, 3, 'p3'), (4, NULL, 'stray'), (5, 5, 'p5');\n")

STOCK = "CREATE TABLE stock{x} (id int PRIMARY KEY, code text NOT NULL UNIQUE, qty int NOT NULL, CONSTRAINT qty_pos CHECK (qty > 0));\n"
STOCK_ROWS = "INSERT INTO stock{x} SELECT k, 'c' || k, k FROM generate_series(1, 6) k;\n"
REFUSED_BY = ("CREATE FUNCTION refused_by(statement text) RETURNS text LANGUAGE plpgsql AS $$ DECLARE name text; BEGIN EXECUTE statement; "
              "RETURN 'accepted'; EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS name = CONSTRAINT_NAME; RETURN SQLSTATE || ' ' || name; END $$;")

JOBS = "CREATE TABLE jobs{x} (id int PRIMARY KEY, val text NOT NULL, n int);\n"
JOB_ROWS = "INSERT INTO jobs{x} SELECT k, 'v' || k, k FROM generate_series(1, 8) k;\n"
WALK = ("BEGIN;\nDECLARE c CURSOR FOR SELECT * FROM jobs{x} WHERE id >= 2 ORDER BY id FOR UPDATE;\nFETCH 1 FROM c;\n"
        "UPDATE jobs{x} SET val = val || '+cur' WHERE CURRENT OF c RETURNING id, val;\nFETCH 2 FROM c;\n"
        "DELETE FROM jobs{x} WHERE CURRENT OF c RETURNING id;\nCOMMIT;\nSELECT id, val FROM jobs{x} ORDER BY id;")
ONE_ROW = ("BEGIN;\nDECLARE c CURSOR FOR SELECT * FROM jobs{x} WHERE id = 6;\nFETCH c;\n"
           "UPDATE jobs{x} SET n = n + 100 WHERE CURRENT OF c RETURNING id, n;\nCOMMIT;")
LOOP = ("DO $$ DECLARE c CURSOR FOR SELECT * FROM jobs{x} WHERE n >= 5 ORDER BY id FOR UPDATE; r record; BEGIN "
        "FOR r IN c LOOP UPDATE jobs{x} SET n = r.n * 10, val = 'looped' WHERE CURRENT OF c; END LOOP; END $$;\n"
        "SELECT id, val, n FROM jobs{x} ORDER BY id;")
NOT_FETCHED = "BEGIN;\nDECLARE c CURSOR FOR SELECT * FROM jobs{x} WHERE id = 7 FOR UPDATE;\nUPDATE jobs{x} SET val = 'early' WHERE CURRENT OF c;\nCOMMIT;"
PAST_END = ("BEGIN;\nDECLARE c CURSOR FOR SELECT * FROM jobs{x} WHERE id = 7 FOR UPDATE;\nFETCH ALL FROM c;\nFETCH 1 FROM c;\n"
            "DELETE FROM jobs{x} WHERE CURRENT OF c;\nCOMMIT;")
NO_CURSOR = "UPDATE jobs{x} SET val = 'none' WHERE CURRENT OF nosuch;"
BACK = ("BEGIN;\nDECLARE c SCROLL CURSOR FOR SELECT id FROM jobs{x} WHERE id IN (7, 8) ORDER BY id FOR UPDATE;\nFETCH 2 FROM c;\n"
        "UPDATE jobs{x} SET val = 'last' WHERE CURRENT OF c RETURNING id;\nCOMMIT;")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_sat.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_restored_family(cluster: "rb.Cluster") -> None:
    cluster.ok(SHOP)
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["3"]], "enabled tables")
    cluster.ok(SHOP_LATER)
    archive = str(cluster.root / "shop.dump")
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
    for branch, statement in SHOP_STATEMENTS:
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
    rb.expect(not differences, f"{len(differences)} of {2 * len(SHOP_STATEMENTS)} statements give something else in a restored database "
              "than in the one that was dumped: " + "; ".join(differences))


def check_late_fkey_actions(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["owners", "pets", "toys", "tags"], SHELTER, SHELTER_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "INSERT INTO pets{x} VALUES (10, 99, 'no owner') RETURNING id;")
    family.ddl(PETS_KEY)
    family.write("f", "DELETE FROM pets{x} WHERE id = 10 RETURNING id;")
    family.ddl(PETS_KEY)
    family.ddl(PETS_KEY)
    family.ddl(TOYS_KEY)
    family.ddl(TAGS_KEY)
    for branch, first in (("main", 20), ("f", 30), ("g", 40)):
        family.write(branch, f"INSERT INTO pets{{x}} VALUES ({first}, 77, 'bad') RETURNING id;")
        family.write(branch, f"INSERT INTO pets{{x}} VALUES ({first + 1}, 5, 'good') RETURNING id;")
        family.write(branch, f"INSERT INTO toys{{x}} VALUES ({first}, {first + 1}, 'toy') RETURNING id;")
        family.write(branch, f"INSERT INTO tags{{x}} VALUES ({first}, 78, 'bad') RETURNING id;")
    family.write("f", "DELETE FROM owners{x} WHERE id = 5 RETURNING id;")
    family.write("f", SHELTER_COUNTS)
    family.write("f", "SELECT id, pet_id FROM toys{x} ORDER BY id;")
    family.write("g", "UPDATE owners{x} SET id = 50 WHERE id = 5 RETURNING id;")
    family.write("g", "SELECT id, owner_id FROM pets{x} WHERE owner_id = 50 ORDER BY id;")
    family.write("g", "DELETE FROM owners{x} WHERE id = 4 RETURNING id;")
    family.write("g", "SELECT id, owner_id FROM tags{x} ORDER BY id;")
    family.write("g", "DELETE FROM owners{x} WHERE id = 6;")
    family.write("main", "UPDATE owners{x} SET id = 20 WHERE id = 2 RETURNING id;")
    family.write("main", "SELECT (SELECT owner_id FROM pets{x} WHERE id = 2), (SELECT owner_id FROM tags{x} WHERE id = 2);")
    family.write("main", "DELETE FROM pets{x} WHERE id = 3 RETURNING id;")
    family.write("main", "SELECT id, pet_id FROM toys{x} ORDER BY id;")
    family.compare("after foreign keys with actions were made on enabled tables that have branches")
    family.branch("k", "f")
    family.write("k", "DELETE FROM owners{x} WHERE id IN (1, 2) RETURNING id;")
    family.write("k", SHELTER_COUNTS)
    family.compare("after a branch made from f deleted two owners")
    family.branch("m")
    family.write("m", "INSERT INTO pets{x} VALUES (90, 1, 'm pet') RETURNING id;")
    family.write("main", "DELETE FROM owners{x} WHERE id = 1 RETURNING id;")
    family.merge("m", "23503")
    family.compare("after a merge of m was refused, because main deleted the owner of the pet that m added")
    family.ddl("ALTER TABLE toys{x} DROP CONSTRAINT toys_pet_fk;")
    family.write("g", "DELETE FROM pets{x} WHERE id = 1 RETURNING id;")
    family.write("g", "SELECT id, pet_id FROM toys{x} WHERE id = 1;")
    family.branch("n")
    family.write("n", "INSERT INTO owners{x} VALUES (70, 'n owner') RETURNING id;")
    family.write("n", "INSERT INTO pets{x} VALUES (71, 70, 'n pet') RETURNING id;")
    family.write("n", "DELETE FROM owners{x} WHERE id = 3 RETURNING id;")
    family.merge("n")
    family.compare("after merging a branch made from main at the end")
    family.finish("foreign keys with ON DELETE CASCADE, ON DELETE SET NULL, ON DELETE SET DEFAULT and ON UPDATE CASCADE made after enable()")


def check_late_deferrable_fkeys(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["owners", "pets", "toys", "tags"], SHELTER, SHELTER_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("g", "INSERT INTO toys{x} VALUES (10, 99, 'no pet') RETURNING id;")
    family.ddl(PETS_DEFERRED)
    family.ddl(TOYS_DEFERRABLE)
    family.write("g", "DELETE FROM toys{x} WHERE id = 10 RETURNING id;")
    family.ddl(TOYS_DEFERRABLE)
    family.ddl(PETS_DEFERRED)
    for branch, first in (("main", 100), ("f", 200), ("g", 300)):
        family.write(branch, f"BEGIN;\nINSERT INTO pets{{x}} VALUES ({first}, {first + 1}, 'before its owner');\n"
                             f"INSERT INTO owners{{x}} VALUES ({first + 1}, 'late owner');\nCOMMIT;\nSELECT count(*) FROM pets{{x}};")
        family.write(branch, f"BEGIN;\nINSERT INTO pets{{x}} VALUES ({first + 2}, 404, 'orphan');\nCOMMIT;")
        family.write(branch, f"BEGIN;\nINSERT INTO pets{{x}} VALUES ({first + 3}, 405, 'pending');\nSET CONSTRAINTS ALL IMMEDIATE;\nCOMMIT;")
        family.write(branch, f"BEGIN;\nSET CONSTRAINTS pets_owner_fk IMMEDIATE;\nINSERT INTO pets{{x}} VALUES ({first + 4}, 406, 'at once');\nCOMMIT;")
        family.write(branch, f"INSERT INTO toys{{x}} VALUES ({first}, 407, 'bad');")
        family.write(branch, f"BEGIN;\nSET CONSTRAINTS toys_pet_fk DEFERRED;\nINSERT INTO toys{{x}} VALUES ({first + 5}, {first + 6}, 'before its pet');\n"
                             f"INSERT INTO pets{{x}} VALUES ({first + 6}, NULL, 'late pet');\nCOMMIT;\nSELECT count(*) FROM toys{{x}};")
        family.write(branch, f"BEGIN;\nDELETE FROM owners{{x}} WHERE id = 1;\nUPDATE pets{{x}} SET owner_id = 2 WHERE owner_id = 1;\nCOMMIT;\n"
                             "SELECT count(*) FROM owners{x};")
        family.write(branch, "BEGIN;\nDELETE FROM owners{x} WHERE id = 3;\nCOMMIT;")
        family.write(branch, f"BEGIN;\nSAVEPOINT s;\nINSERT INTO pets{{x}} VALUES ({first + 7}, 408, 'rolled back');\nROLLBACK TO s;\n"
                             f"INSERT INTO pets{{x}} VALUES ({first + 8}, 2, 'kept');\nCOMMIT;\nSELECT count(*) FROM pets{{x}};")
    family.compare("after deferrable foreign keys were made on enabled tables that have branches")
    family.branch("k", "f")
    family.write("k", "BEGIN;\nINSERT INTO pets{x} VALUES (500, 501, 'k pet');\nINSERT INTO owners{x} VALUES (501, 'k owner');\nCOMMIT;")
    family.write("k", "BEGIN;\nINSERT INTO pets{x} VALUES (502, 409, 'k orphan');\nCOMMIT;")
    family.branch("m")
    family.write("m", "BEGIN;\nINSERT INTO pets{x} VALUES (600, 601, 'm pet');\nINSERT INTO owners{x} VALUES (601, 'm owner');\nCOMMIT;")
    family.merge("m")
    family.compare("after merging a branch made from main at the end")
    family.ddl("ALTER TABLE pets{x} DROP CONSTRAINT pets_owner_fk;")
    family.write("g", "INSERT INTO pets{x} VALUES (700, 410, 'free again') RETURNING id;")
    family.compare("after DROP CONSTRAINT")
    family.finish("deferrable foreign keys made after enable()")


def check_key_type_change(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["parts"], PARTS, PART_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "UPDATE parts{x} SET val = 'f2' WHERE id = 2 RETURNING id;")
    family.write("g", "DELETE FROM parts{x} WHERE id = 3 RETURNING id;")
    family.write("g", "INSERT INTO parts{x} VALUES (7, 'c7', 'g7', 7) RETURNING id;")
    family.ddl("ALTER TABLE parts{x} ALTER COLUMN id TYPE bigint, ALTER COLUMN n TYPE int;")
    for branch in ("main", "f", "g"):
        family.write(branch, f"INSERT INTO parts{{x}} VALUES ({BIG}, 'big', 'big', 100000) RETURNING id, n;")
        family.write(branch, f"SELECT pg_typeof(id)::text, id, n FROM parts{{x}} WHERE id = {BIG};")
        family.write(branch, f"UPDATE parts{{x}} SET val = val || '!' WHERE id = {BIG} RETURNING id, val;")
        family.write(branch, f"UPDATE parts{{x}} SET id = id + 1 WHERE id = {BIG} RETURNING id;")
        family.write(branch, f"DELETE FROM parts{{x}} WHERE id = {BIG + 1} RETURNING id;")
        family.write(branch, "INSERT INTO parts{x} VALUES (1, 'dup', 'dup', 1);")
        family.write(branch, "INSERT INTO parts{x} VALUES (2, 'x', 'up', 1) ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val;")
        family.write(branch, "SELECT id, val FROM parts{x} WHERE id = 4;")
    family.compare("after the primary key column became bigint")
    family.ddl("ALTER TABLE parts{x} ALTER COLUMN code TYPE varchar(1) USING left(code, 1);")
    family.ddl("ALTER TABLE parts{x} ALTER COLUMN code TYPE text;")
    for branch in ("main", "f", "g"):
        family.write(branch, "INSERT INTO parts{x} VALUES (20, 'c1', 'dup code', 1);")
        family.write(branch, "INSERT INTO parts{x} VALUES (21, 'a-long-code-value', 'long', 1) RETURNING code;")
        family.write(branch, "INSERT INTO parts{x} VALUES (22, 'c22', 'x', 1) ON CONFLICT (code) DO NOTHING RETURNING id;")
        family.write(branch, "INSERT INTO parts{x} VALUES (23, 'c22', 'y', 1) ON CONFLICT (code) DO UPDATE SET val = 'again' RETURNING id, val;")
        family.write(branch, "SELECT pg_typeof(code)::text FROM parts{x} WHERE id = 1;")
    family.ddl("ALTER TABLE parts{x} ALTER COLUMN id TYPE smallint USING (id * 100000)::smallint;")
    family.ddl("ALTER TABLE parts{x} ALTER COLUMN code TYPE varchar(40), ALTER COLUMN id TYPE int;")
    family.write("f", f"INSERT INTO parts{{x}} VALUES ({BIG}, 'big', 'big', 1);")
    family.write("f", "SELECT pg_typeof(id)::text, pg_typeof(code)::text FROM parts{x} WHERE id = 1;")
    family.compare("after the unique column changed its type and the primary key column went back to int")
    family.branch("k")
    family.write("k", "INSERT INTO parts{x} VALUES (30, 'k30', 'k', 1) RETURNING id;")
    family.write("k", "UPDATE parts{x} SET code = 'k1' WHERE id = 1 RETURNING id;")
    family.merge("k")
    family.compare("after merging a branch made from main at the end")
    family.finish("ALTER COLUMN ... TYPE of a primary key column and of a column of a unique constraint")


def check_trigger_switches(cluster: "rb.Cluster") -> None:
    cluster.ok(DOC_FUNCTIONS)
    family = last.Family(cluster, ["docs"], DOCS, DOC_ROWS, log="audit")
    family.branch("f")
    family.branch("g")
    family.ddl("CREATE TRIGGER bump BEFORE UPDATE ON docs{x} FOR EACH ROW EXECUTE FUNCTION bump();")
    family.ddl("CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON docs{x} FOR EACH ROW EXECUTE FUNCTION log_row('audit{x}');")
    doc_writes(family, 10, "with every trigger enabled")
    family.ddl("ALTER TABLE docs{x} DISABLE TRIGGER USER;")
    doc_writes(family, 20, "after DISABLE TRIGGER USER")
    family.ddl("ALTER TABLE docs{x} ENABLE TRIGGER logged;")
    doc_writes(family, 30, "after ENABLE TRIGGER logged")
    family.ddl("ALTER TABLE docs{x} ENABLE TRIGGER USER;")
    doc_writes(family, 40, "after ENABLE TRIGGER USER")
    family.ddl("ALTER TABLE docs{x} DISABLE TRIGGER ALL;")
    doc_writes(family, 50, "after DISABLE TRIGGER ALL")
    family.branch("k", "f")
    family.write("k", "UPDATE docs{x} SET body = 'k quiet' WHERE id = 2 RETURNING body, rev;")
    family.ddl("ALTER TABLE docs{x} ENABLE TRIGGER ALL;")
    family.write("k", "UPDATE docs{x} SET body = 'k loud' WHERE id = 2 RETURNING body, rev;")
    doc_writes(family, 60, "after ENABLE TRIGGER ALL")
    family.ddl("ALTER TRIGGER logged ON docs{x} RENAME TO audited;")
    family.ddl("ALTER TRIGGER logged ON docs{x} RENAME TO again;")
    family.ddl("ALTER TRIGGER audited ON docs{x} RENAME TO bump;")
    doc_writes(family, 70, "after ALTER TRIGGER ... RENAME")
    family.ddl("ALTER TABLE docs{x} DISABLE TRIGGER logged;")
    family.ddl("ALTER TABLE docs{x} DISABLE TRIGGER audited;")
    doc_writes(family, 80, "after DISABLE TRIGGER by the new name")
    family.ddl("ALTER TABLE docs{x} ENABLE ALWAYS TRIGGER audited;")
    family.ddl("ALTER TABLE docs{x} ENABLE REPLICA TRIGGER bump;")
    doc_writes(family, 90, "after ENABLE ALWAYS TRIGGER and ENABLE REPLICA TRIGGER")
    family.ddl("ALTER TABLE docs{x} ENABLE TRIGGER bump;")
    family.ddl("DROP TRIGGER audited ON docs{x};")
    family.branch("m")
    family.write("m", "UPDATE docs{x} SET body = 'm' WHERE id = 3 RETURNING body, rev;")
    family.write("m", "INSERT INTO docs{x} (id, body) VALUES (99, 'm99') RETURNING rev;")
    family.compare("at the end")
    family.finish("ENABLE and DISABLE TRIGGER USER and ALL, ENABLE ALWAYS and ENABLE REPLICA TRIGGER, and ALTER TRIGGER ... RENAME")


def doc_writes(family: "last.Family", first: int, when: str) -> None:
    for number, branch in enumerate(("main", "f", "g")):
        key = first + number
        family.write(branch, f"INSERT INTO docs{{x}} (id, body) VALUES ({key}, 'new {key}') RETURNING rev;")
        family.write(branch, f"UPDATE docs{{x}} SET body = body || '+' WHERE id IN (1, {key}) RETURNING id, rev;")
        family.write(branch, f"DELETE FROM docs{{x}} WHERE id = {key} RETURNING id;")
    family.compare(when)


def check_trigger_keys(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["owners", "pets"], KENNEL, KENNEL_ROWS)
    family.branch("f")
    family.ddl("ALTER TABLE pets{x} DISABLE TRIGGER ALL;")
    family.write("main", "INSERT INTO pets{x} VALUES (20, 404, 'orphan on main') RETURNING id;")
    family.write("f", "INSERT INTO pets{x} VALUES (21, 405, 'orphan on f') RETURNING id;")
    family.write("f", "UPDATE pets{x} SET owner_id = 406 WHERE id = 2 RETURNING id;")
    family.write("f", "DELETE FROM owners{x} WHERE id = 1 RETURNING id;")
    family.ddl("ALTER TABLE owners{x} DISABLE TRIGGER ALL;")
    family.write("f", "DELETE FROM owners{x} WHERE id = 1 RETURNING id;")
    family.write("main", "UPDATE owners{x} SET id = 30 WHERE id = 3 RETURNING id;")
    family.ddl("ALTER TABLE pets{x} ENABLE TRIGGER ALL;")
    family.ddl("ALTER TABLE owners{x} ENABLE TRIGGER ALL;")
    for branch, first in (("main", 40), ("f", 50)):
        family.write(branch, f"INSERT INTO pets{{x}} VALUES ({first}, 407, 'checked again');")
        family.write(branch, f"INSERT INTO pets{{x}} VALUES ({first + 1}, 5, 'good') RETURNING id;")
        family.write(branch, "DELETE FROM owners{x} WHERE id = 5;")
        family.write(branch, "UPDATE pets{x} SET name = name || '!' WHERE id IN (20, 21) RETURNING id;")
        family.write(branch, "DELETE FROM owners{x} WHERE id = 6 RETURNING id;")
    family.ddl("ALTER TABLE pets{x} DISABLE TRIGGER USER;")
    family.write("f", "INSERT INTO pets{x} VALUES (60, 408, 'still checked');")
    family.compare("after DISABLE TRIGGER ALL and ENABLE TRIGGER ALL on both tables of a foreign key")
    family.finish("ENABLE and DISABLE TRIGGER ALL on enabled tables in a foreign key")


def check_rename_constraint(cluster: "rb.Cluster") -> None:
    cluster.ok(REFUSED_BY)
    family = last.Family(cluster, ["stock"], STOCK, STOCK_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "UPDATE stock{x} SET qty = 20 WHERE id = 2 RETURNING id;")
    family.ddl("ALTER TABLE stock{x} RENAME CONSTRAINT qty_pos TO qty_positive;")
    family.ddl("ALTER TABLE stock{x} RENAME CONSTRAINT qty_pos TO other;")
    family.ddl("ALTER TABLE stock{x} RENAME CONSTRAINT stock{x}_code_key TO stock{x}_code_uniq;")
    family.ddl("ALTER TABLE stock{x} RENAME CONSTRAINT stock{x}_pkey TO stock{x}_pk;")
    family.ddl("ALTER TABLE stock{x} RENAME CONSTRAINT qty_positive TO stock{x}_pk;")
    family.ddl("ALTER TABLE stock{x} ADD CONSTRAINT qty_pos CHECK (qty < 1000);")
    for branch, first in (("main", 10), ("f", 20), ("g", 30)):
        for statement in (f"INSERT INTO stock{{x}} VALUES ({first}, 'c1', 1)", f"INSERT INTO stock{{x}} VALUES ({first}, 'n{first}', 0)",
                          f"INSERT INTO stock{{x}} VALUES (1, 'n{first}', 1)", f"INSERT INTO stock{{x}} VALUES ({first}, 'n{first}', 5000)",
                          "UPDATE stock{x} SET code = 'c3' WHERE id = 4", f"INSERT INTO stock{{x}} VALUES ({first}, 'n{first}', 7)"):
            family.write(branch, f"SELECT replace(refused_by($q${statement}$q$), 'stock{{x}}', 'stock');")
        family.write(branch, "INSERT INTO stock{x} VALUES (1, 'x', 5) ON CONFLICT ON CONSTRAINT stock{x}_pk DO UPDATE SET qty = EXCLUDED.qty RETURNING id, qty;")
        family.write(branch, f"INSERT INTO stock{{x}} VALUES ({first + 1}, 'c2', 5) ON CONFLICT ON CONSTRAINT stock{{x}}_code_uniq DO NOTHING RETURNING id;")
        family.write(branch, f"INSERT INTO stock{{x}} VALUES ({first + 2}, 'm{first}', 5) ON CONFLICT ON CONSTRAINT stock{{x}}_code_key DO NOTHING;")
        family.write(branch, f"INSERT INTO stock{{x}} VALUES ({first + 3}, 'm{first}', 5) ON CONFLICT ON CONSTRAINT stock{{x}}_pkey DO NOTHING;")
    family.compare("after RENAME CONSTRAINT of a CHECK, a UNIQUE and the primary key constraint")
    family.branch("k", "f")
    family.write("k", "SELECT replace(refused_by($q$INSERT INTO stock{x} VALUES (40, 'c1', 0)$q$), 'stock{x}', 'stock');")
    family.write("k", "SELECT replace(refused_by($q$INSERT INTO stock{x} VALUES (40, 'c1', 1)$q$), 'stock{x}', 'stock');")
    family.ddl("ALTER TABLE stock{x} DROP CONSTRAINT stock{x}_code_key;")
    family.ddl("ALTER TABLE stock{x} DROP CONSTRAINT qty_positive;")
    family.ddl("ALTER TABLE stock{x} DROP CONSTRAINT stock{x}_code_uniq;")
    for branch, first in (("main", 50), ("f", 60), ("g", 70), ("k", 80)):
        family.write(branch, f"INSERT INTO stock{{x}} VALUES ({first}, 'c1', 0) RETURNING id;")
    family.ddl("ALTER TABLE stock{x} RENAME CONSTRAINT stock{x}_pk TO stock{x}_pkey;")
    family.write("g", "SELECT replace(refused_by($q$INSERT INTO stock{x} VALUES (1, 'again', 1)$q$), 'stock{x}', 'stock');")
    family.branch("m")
    family.write("m", "INSERT INTO stock{x} VALUES (90, 'm90', 1) ON CONFLICT ON CONSTRAINT stock{x}_pkey DO NOTHING RETURNING id;")
    family.merge("m")
    family.compare("after the renamed constraints were dropped and a branch made from main at the end was merged")
    family.finish("ALTER TABLE ... RENAME CONSTRAINT")


def check_current_of(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["jobs"], JOBS, JOB_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "UPDATE jobs{x} SET val = 'f2' WHERE id = 2 RETURNING id;")
    family.write("f", "DELETE FROM jobs{x} WHERE id = 3 RETURNING id;")
    for branch in ("main", "f", "g"):
        for script in (WALK, ONE_ROW, NOT_FETCHED, PAST_END, NO_CURSOR, BACK):
            family.write(branch, script)
    family.compare("after UPDATE and DELETE ... WHERE CURRENT OF on main and on two branches")
    family.branch("k", "f")
    family.write("k", LOOP)
    family.write("f", ONE_ROW)
    family.compare("after a PL/pgSQL loop over a cursor on a branch made from f")
    family.branch("m")
    family.write("m", LOOP)
    family.write("m", WALK)
    family.merge("m")
    family.compare("after merging a branch made from main at the end")
    family.finish("UPDATE and DELETE ... WHERE CURRENT OF")


def check_rename_table(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["jobs"], JOBS + "CREATE SCHEMA IF NOT EXISTS other;\n", JOB_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "UPDATE jobs{x} SET val = 'f2' WHERE id = 2 RETURNING id;")
    family.write("g", "DELETE FROM jobs{x} WHERE id = 3 RETURNING id;")
    family.ddl("ALTER TABLE jobs{x} RENAME TO tasks{x};")
    family.ddl("ALTER TABLE jobs{x} RENAME TO tasks{x};")
    for branch, first in (("main", 10), ("f", 20), ("g", 30)):
        renamed_writes(family, branch, first, "tasks{x}")
    family.ddl("CREATE INDEX tasks{x}_n ON tasks{x} (n);")
    family.ddl("ALTER TABLE tasks{x} ADD CONSTRAINT n_not_negative CHECK (n >= 0);")
    family.ddl("ALTER TABLE tasks{x} SET SCHEMA other;")
    for branch, first in (("main", 40), ("f", 50), ("g", 60)):
        renamed_writes(family, branch, first, "other.tasks{x}")
        family.write(branch, "SELECT count(*) FROM tasks{x};")
        family.write(branch, f"INSERT INTO other.tasks{{x}} VALUES ({first + 5}, 'neg', -1);")
    family.ddl("ALTER TABLE other.tasks{x} RENAME TO jobs{x};")
    family.ddl("ALTER TABLE other.jobs{x} SET SCHEMA public;")
    family.ddl("DROP INDEX tasks{x}_n;")
    family.compare("after the table was renamed, moved to another schema and brought back")
    family.branch("k", "f")
    family.write("k", "UPDATE jobs{x} SET val = 'k' WHERE id IN (1, 20) RETURNING id;")
    family.write("k", "INSERT INTO jobs{x} VALUES (70, 'neg', -1);")
    family.branch("m")
    family.write("m", "INSERT INTO jobs{x} VALUES (80, 'm', 1) RETURNING id;")
    family.write("m", "DELETE FROM jobs{x} WHERE id = 1 RETURNING id;")
    family.merge("m")
    family.compare("after merging a branch made from main at the end")
    family.finish("ALTER TABLE ... RENAME TO and SET SCHEMA")


def renamed_writes(family: "last.Family", branch: str, first: int, name: str) -> None:
    family.write(branch, f"SELECT id, val, n FROM {name} ORDER BY id;")
    family.write(branch, "SELECT count(*) FROM jobs{x};")
    family.write(branch, f"INSERT INTO {name} VALUES ({first}, 'new', 1) RETURNING id;")
    family.write(branch, f"UPDATE {name} SET val = val || '!' WHERE id IN (1, {first}) RETURNING id, val;")
    family.write(branch, f"INSERT INTO {name} VALUES ({first}, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;")
    family.write(branch, f"INSERT INTO {name} VALUES ({first + 1}, 'x', 1) ON CONFLICT ON CONSTRAINT jobs{{x}}_pkey DO NOTHING RETURNING id;")
    family.write(branch, f"DELETE FROM {name} WHERE id = 8 RETURNING id;")
    family.write(branch, f"SELECT id FROM {name} WHERE id = 7 FOR UPDATE;")
    family.write(branch, f"UPDATE {name} t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n;")


MERGES = [
    "MERGE INTO jobs{x} t USING (VALUES (1, 'm1'), ({k}, 'm-new')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val "
    "WHEN NOT MATCHED THEN INSERT (id, val, n) VALUES (s.id, s.val, 0) RETURNING merge_action(), t.id, t.val;",
    "MERGE INTO jobs{x} t USING (VALUES (2), (3), ({k})) s(id) ON t.id = s.id WHEN MATCHED AND t.n >= 3 THEN DELETE "
    "WHEN MATCHED THEN UPDATE SET n = t.n + 100 WHEN NOT MATCHED BY SOURCE AND t.id >= 7 THEN UPDATE SET val = 'unsourced' "
    "RETURNING merge_action(), old.val, new.val, t.id;",
    "MERGE INTO jobs{x} t USING (SELECT id, n FROM jobs{x} WHERE n > 100) s ON t.id = s.id + 4 WHEN MATCHED THEN DO NOTHING "
    "WHEN NOT MATCHED THEN INSERT VALUES (s.id + 4, 'self', s.n);",
    "WITH m AS (MERGE INTO jobs{x} t USING (VALUES (5, 'cte')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val RETURNING t.id) "
    "SELECT count(*) FROM m;",
    "MERGE INTO jobs{x} t USING (VALUES (6), (6)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0;",
    "MERGE INTO jobs{x} t USING (VALUES (4, 'x')) s(id, val) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id, s.val) "
    "WHEN MATCHED THEN DELETE RETURNING merge_action(), old.id;",
    "MERGE INTO jobs{x} t USING (VALUES ({k})) s(id) ON false WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'dup', 1);",
    "SELECT id, val, n FROM jobs{x} ORDER BY id;",
]
MERGE_REST = ("MERGE INTO jobs{x} t USING (VALUES (5)) s(id) ON t.id = s.id WHEN NOT MATCHED BY SOURCE THEN DELETE "
              "WHEN MATCHED THEN UPDATE SET val = 'only';\nSELECT id, val, n FROM jobs{x} ORDER BY id;")


def check_merge_shapes(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["jobs"], JOBS, JOB_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "UPDATE jobs{x} SET val = 'f2' WHERE id = 2 RETURNING id;")
    family.write("f", "DELETE FROM jobs{x} WHERE id = 3 RETURNING id;")
    for branch, key in (("main", 20), ("f", 30), ("g", 40)):
        for statement in MERGES:
            family.write(branch, statement.replace("{k}", str(key)))
    family.compare("after MERGE statements on main and on two branches")
    family.write("g", MERGE_REST)
    family.branch("m")
    family.write("m", MERGES[0].replace("{k}", "50"))
    family.write("m", MERGES[1].replace("{k}", "50"))
    family.merge("m")
    family.compare("after merging a branch made from main at the end")
    family.finish("MERGE statements")


COPIES = [
    "COPY jobs{x} (id, val, n) FROM STDIN;\n{k}0\tcopied\t1\n{k}1\tcopied\t\\N\n\\.\nSELECT id, val, n FROM jobs{x} WHERE id >= {k}0 ORDER BY id;",
    "COPY jobs{x} FROM STDIN (FORMAT csv, HEADER);\nid,val,n\n{k}2,\"quoted, text\",3\n\\.\nSELECT val FROM jobs{x} WHERE id = {k}2;",
    "COPY jobs{x} FROM STDIN WHERE id > {k}3;\n{k}3\tskipped\t1\n{k}4\tkept\t1\n\\.\nSELECT count(*) FROM jobs{x};",
    "COPY jobs{x} FROM STDIN;\n{k}5\tfine\t1\n1\tdup\t1\n\\.\n",
    "SELECT count(*) FROM jobs{x} WHERE id = {k}5;",
    "COPY jobs{x} (id, val) FROM STDIN (ON_ERROR ignore);\n{k}6\tok\nbad\tx\n\\.\nSELECT count(*) FROM jobs{x};",
    "COPY jobs{x} (id, n) FROM STDIN;\n{k}7\t1\n\\.\n",
    "BEGIN;\nCOPY jobs{x} FROM STDIN;\n{k}8\trolled back\t1\n\\.\nROLLBACK;\nSELECT count(*) FROM jobs{x} WHERE id = {k}8;",
    "COPY jobs{x} TO STDOUT;",
    "COPY (SELECT id, val FROM jobs{x} WHERE id < 3 ORDER BY id) TO STDOUT (FORMAT csv);",
]


def check_copy_from(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["jobs"], JOBS, JOB_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "UPDATE jobs{x} SET val = 'f2' WHERE id = 2 RETURNING id;")
    family.write("f", "DELETE FROM jobs{x} WHERE id = 1 RETURNING id;")
    for branch, key in (("main", 2), ("f", 3), ("g", 4)):
        for statement in COPIES:
            family.write(branch, statement.replace("{k}", str(key)))
    family.compare("after COPY ... FROM on main and on two branches")
    family.branch("m")
    family.write("m", COPIES[0].replace("{k}", "5"))
    family.merge("m")
    family.compare("after merging a branch made from main at the end")
    family.finish("COPY ... FROM")


QUOTED ='CREATE TABLE odd{x} (id int PRIMARY KEY, "Select" text, "a b" int DEFAULT 7, "x""y" int, "ünï" text, "order" int, "ID" int);\n'
QUOTED_ROWS = 'INSERT INTO odd{x} (id, "Select", "x""y", "ünï", "order", "ID") SELECT k, \'s\' || k, k, \'ü\' || k, k, k FROM generate_series(1, 6) k;\n'


def check_quoted_columns(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["odd"], QUOTED, QUOTED_ROWS)
    family.branch("f")
    family.branch("g")
    for branch, key in (("main", 20), ("f", 30), ("g", 40)):
        for statement in ODD_WRITES[:5]:
            family.write(branch, statement.replace("{k}", str(key)))
    family.ddl('ALTER TABLE odd{x} ADD CONSTRAINT "a b positive" CHECK ("a b" > 0);')
    family.ddl('CREATE UNIQUE INDEX "odd{x} x y" ON odd{x} ("x""y");')
    for branch, key in (("main", 50), ("f", 60), ("g", 70)):
        family.write(branch, f'INSERT INTO odd{{x}} (id, "a b") VALUES ({key}, 0);')
        family.write(branch, f'INSERT INTO odd{{x}} (id, "x""y") VALUES ({key}, 1);')
    family.compare("after writes to columns with quoted names")
    family.branch("m")
    family.write("m", ODD_WRITES[0].replace("{k}", "80"))
    family.merge("m")
    family.compare("after merging a branch made from main at the end")
    family.finish("columns with quoted names")
ODD_WRITES = [
    'INSERT INTO odd{x} (id, "Select", "x""y") VALUES ({k}, \'new\', {k}) RETURNING *;',
    'UPDATE odd{x} SET "a b" = "a b" + "order", "ünï" = upper("ünï") WHERE "ID" IN (1, 2) RETURNING id, "a b", "ünï";',
    'INSERT INTO odd{x} (id, "a b") VALUES (3, 1) ON CONFLICT (id) DO UPDATE SET "a b" = EXCLUDED."a b" + odd{x}."a b" RETURNING id, "a b";',
    'DELETE FROM odd{x} WHERE "order" = 4 RETURNING "Select", "x""y";',
    'SELECT "Select", "a b", "x""y" FROM odd{x} WHERE "order" > 2 OR "order" IS NULL ORDER BY id;',
    "INSERT INTO clash{x} (id, rb_branch, rb_seq) VALUES ({k}, {k}, 'new') RETURNING *;",
    "UPDATE clash{x} SET rb_seq = rb_seq || '!', rb_dead = true, rb_until = rb_new + rb_old WHERE rb_branch IN (1, 2) RETURNING id, rb_seq, rb_dead, rb_until;",
    "INSERT INTO clash{x} (id, rb_seq) VALUES (3, 'up') ON CONFLICT (id) DO UPDATE SET rb_seq = EXCLUDED.rb_seq, rb_branch = clash{x}.rb_branch + 1 RETURNING *;",
    "DELETE FROM clash{x} WHERE rb_new = 4 RETURNING rb_branch, rb_seq;",
    "SELECT rb_branch, rb_seq, rb_dead FROM clash{x} WHERE NOT rb_dead ORDER BY id;",
]


OWNED = ("CREATE TABLE owners{x} (id int PRIMARY KEY, code text NOT NULL UNIQUE, name text NOT NULL);\n"
         "CREATE TABLE pets{x} (id int PRIMARY KEY, owner_code text, kind_id int, name text NOT NULL);\n"
         "CREATE TABLE IF NOT EXISTS kinds (id int PRIMARY KEY, label text NOT NULL);\n"
         "INSERT INTO kinds VALUES (1, 'cat'), (2, 'dog'), (3, 'bird') ON CONFLICT DO NOTHING;\n")
OWNED_ROWS = ("INSERT INTO owners{x} SELECT k, 'o' || k, 'owner' || k FROM generate_series(1, 6) k;\n"
              "INSERT INTO pets{x} VALUES (1, 'o1', 1, 'p1'), (2, 'o2', 2, 'p2'), (3, 'o3', 3, 'p3'), (4, NULL, NULL, 'stray'), (5, 'o5', 1, 'p5');\n")
KIND_KEY = "ALTER TABLE pets{x} ADD CONSTRAINT pets_kind_fk FOREIGN KEY (kind_id) REFERENCES kinds (id);"
CODE_KEY = "ALTER TABLE pets{x} ADD CONSTRAINT pets_owner_code_fk FOREIGN KEY (owner_code) REFERENCES owners{x} (code);"


def check_late_key_targets(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["owners", "pets"], OWNED, OWNED_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "INSERT INTO pets{x} VALUES (10, 'o99', 9, 'bad both') RETURNING id;")
    family.ddl(KIND_KEY)
    family.ddl(CODE_KEY)
    family.write("f", "DELETE FROM pets{x} WHERE id = 10 RETURNING id;")
    family.ddl(KIND_KEY)
    family.ddl(CODE_KEY)
    family.ddl(CODE_KEY)
    for branch, first in (("main", 20), ("f", 30), ("g", 40)):
        family.write(branch, f"INSERT INTO pets{{x}} VALUES ({first}, 'o1', 9, 'bad kind');")
        family.write(branch, f"INSERT INTO pets{{x}} VALUES ({first}, 'o77', 1, 'bad owner');")
        family.write(branch, f"INSERT INTO pets{{x}} VALUES ({first}, 'o6', 2, 'good') RETURNING id;")
        family.write(branch, "UPDATE pets{x} SET kind_id = 8 WHERE id = 1;")
        family.write(branch, "UPDATE pets{x} SET owner_code = 'o78' WHERE id = 2;")
        family.write(branch, "DELETE FROM owners{x} WHERE id = 5;")
        family.write(branch, "UPDATE owners{x} SET code = 'x3' WHERE id = 3;")
        family.write(branch, "UPDATE owners{x} SET code = 'x4', name = 'renamed' WHERE id = 4 RETURNING code;")
        family.write(branch, f"INSERT INTO pets{{x}} VALUES ({first + 1}, 'x4', 3, 'new code') RETURNING id;")
        family.write(branch, f"INSERT INTO owners{{x}} VALUES ({first}, 'o1', 'dup code');")
    family.compare("after a key to a plain table and a key to a unique constraint were made on an enabled table that has branches")
    family.branch("k")
    family.write("k", "INSERT INTO pets{x} VALUES (90, 'o2', 1, 'k pet') RETURNING id;")
    family.write("main", "UPDATE pets{x} SET owner_code = NULL WHERE id = 2 RETURNING id;")
    family.write("main", "DELETE FROM owners{x} WHERE id = 2 RETURNING id;")
    family.merge("k", "23503")
    family.branch("m")
    family.write("m", "INSERT INTO owners{x} VALUES (95, 'o95', 'm owner') RETURNING id;")
    family.write("m", "INSERT INTO pets{x} VALUES (96, 'o95', 2, 'm pet') RETURNING id;")
    family.merge("m")
    family.compare("after a refused merge and the merge of a branch made from main at the end")
    family.ddl("ALTER TABLE pets{x} DROP CONSTRAINT pets_kind_fk;")
    family.ddl("ALTER TABLE pets{x} DROP CONSTRAINT pets_owner_code_fk;")
    family.write("g", "INSERT INTO pets{x} VALUES (99, 'o404', 404, 'free again') RETURNING id;")
    family.compare("after DROP CONSTRAINT")
    family.finish("foreign keys from an enabled table to a plain table and to a unique constraint of an enabled table, made after enable()")


TABLE_FUNCTIONS = (
    "CREATE FUNCTION log_tables() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE added int := 0; removed int := 0; seen text := ''; BEGIN "
    "IF TG_OP <> 'DELETE' THEN SELECT count(*), coalesce(string_agg(id || ':' || body, ',' ORDER BY id), '') INTO added, seen FROM new_rows; END IF; "
    "IF TG_OP <> 'INSERT' THEN SELECT count(*), seen || ' <- ' || coalesce(string_agg(id || ':' || body, ',' ORDER BY id), '') INTO removed, seen FROM old_rows; END IF; "
    "EXECUTE format('INSERT INTO %I VALUES ($1, $2, $3)', TG_ARGV[0]) USING TG_NAME || ' ' || TG_OP || ' ' || TG_LEVEL, added * 100 + removed, seen; "
    "RETURN NULL; END $$;\n"
    "CREATE FUNCTION log_statement() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
    "EXECUTE format('INSERT INTO %I VALUES ($1, $2, $3)', TG_ARGV[0]) USING TG_NAME || ' ' || TG_OP, 0, TG_WHEN || ' ' || TG_LEVEL; RETURN NULL; END $$;\n")
PAPERS = ("CREATE TABLE docs{x} (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);\n"
          "CREATE TABLE audit{x} (op text, id int, body text);\n")
TABLE_TRIGGERS = [
    "CREATE TRIGGER ins_rows AFTER INSERT ON docs{x} REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit{x}');",
    "CREATE TRIGGER upd_rows AFTER UPDATE ON docs{x} REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT "
    "EXECUTE FUNCTION log_tables('audit{x}');",
    "CREATE TRIGGER del_rows AFTER DELETE ON docs{x} REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit{x}');",
    "CREATE TRIGGER upd_each AFTER UPDATE ON docs{x} REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH ROW "
    "EXECUTE FUNCTION log_tables('audit{x}');",
]
TABLE_WRITES = [
    "INSERT INTO docs{x} (id, body) VALUES ({k}, 'a'), ({k} + 1, 'b'), ({k} + 2, 'c') RETURNING id;",
    "UPDATE docs{x} SET body = body || '+' WHERE id IN (1, 2, {k}) RETURNING id;",
    "UPDATE docs{x} SET body = 'none' WHERE id = 999;",
    "DELETE FROM docs{x} WHERE id IN (3, {k} + 1) RETURNING id;",
    "INSERT INTO docs{x} (id, body) VALUES (4, 'up'), ({k} + 5, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, body;",
    "DELETE FROM docs{x} WHERE id = 998;",
]
EARLY_HEAD = "CREATE TABLE {t} (id int PRIMARY KEY, body text NOT NULL);\nCREATE TABLE {t}_log (op text, id int, body text);\n"
EARLY_ROWS_TRIGGER = ("CREATE TRIGGER memo_rows AFTER INSERT ON {t} REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT "
                      "EXECUTE FUNCTION log_tables('{t}_log');\n")
EARLY_STATEMENT_TRIGGERS = (
    "CREATE TRIGGER memo_wiped AFTER TRUNCATE ON {t} FOR EACH STATEMENT EXECUTE FUNCTION log_statement('{t}_log');\n"
    "CREATE TRIGGER memo_top AFTER INSERT ON {t} FOR EACH STATEMENT WHEN (pg_trigger_depth() < 1) EXECUTE FUNCTION log_statement('{t}_log');\n"
    "CREATE TRIGGER memo_body BEFORE UPDATE OF body ON {t} FOR EACH STATEMENT EXECUTE FUNCTION log_statement('{t}_log');\n")
EARLY_WRITES = ("INSERT INTO {t} VALUES (1, 'a'), (2, 'b');\nUPDATE {t} SET body = 'c' WHERE id = 1;\nTRUNCATE {t};\n"
                "SELECT op, id, body FROM {t}_log ORDER BY 1, 3;")


def check_transition_tables(cluster: "rb.Cluster") -> None:
    cluster.ok(TABLE_FUNCTIONS)
    family = last.Family(cluster, ["docs"], PAPERS, DOC_ROWS, log="audit")
    early_enabled(cluster, family, EARLY_ROWS_TRIGGER, 1, "a statement trigger that has a transition table")
    family.branch("f")
    family.branch("g")
    family.write("f", "UPDATE docs{x} SET body = 'f2' WHERE id = 2 RETURNING id;")
    for trigger in TABLE_TRIGGERS:
        family.ddl(trigger)
    for branch, key in (("main", 20), ("f", 30), ("g", 40)):
        for statement in TABLE_WRITES:
            family.write(branch, statement.replace("{k}", str(key)))
    family.compare("after writes under triggers with transition tables, made after enable()")
    family.branch("k", "f")
    for statement in TABLE_WRITES:
        family.write("k", statement.replace("{k}", "50"))
    family.ddl("DROP TRIGGER upd_each ON docs{x};")
    family.ddl("ALTER TABLE docs{x} DISABLE TRIGGER del_rows;")
    for statement in TABLE_WRITES:
        family.write("g", statement.replace("{k}", "60"))
    family.compare("after a branch made later, DROP TRIGGER and DISABLE TRIGGER")
    family.finish("triggers with REFERENCING OLD TABLE and NEW TABLE")


def early_enabled(cluster: "rb.Cluster", family: "last.Family", triggers: str, logged: int, what: str) -> None:
    if not isinstance(family.actual, last.EnabledSide):
        return
    cluster.ok((EARLY_HEAD + triggers).format(t="memos") + (EARLY_HEAD + triggers).format(t="memos_plain"))
    expected = cluster.ok(EARLY_WRITES.format(t="memos_plain"))
    rb.expect_equal(len(expected), logged, f"rows logged for a plain table with {what}")
    enabled = cluster.run("SELECT rowbranch.enable('memos');")
    if enabled.error:
        family.differences.append(f"enable() of a table with {what}: {enabled.error}")
        return
    wrote = cluster.run(EARLY_WRITES.format(t="memos"))
    if wrote.error or wrote.rows != expected:
        family.differences.append(f"rows logged for a table enabled with {what}: expected {expected!r}, got {apps.outcome(wrote)}")


STATEMENT_TRIGGERS = [
    "CREATE TRIGGER wiped BEFORE TRUNCATE ON docs{x} FOR EACH STATEMENT EXECUTE FUNCTION log_statement('audit{x}');",
    "CREATE TRIGGER wiped_after AFTER TRUNCATE ON docs{x} FOR EACH STATEMENT EXECUTE FUNCTION log_statement('audit{x}');",
    "CREATE TRIGGER top_update AFTER UPDATE ON docs{x} FOR EACH STATEMENT WHEN (pg_trigger_depth() < 1) EXECUTE FUNCTION log_statement('audit{x}');",
    "CREATE TRIGGER never AFTER INSERT OR DELETE ON docs{x} FOR EACH STATEMENT WHEN (false) EXECUTE FUNCTION log_statement('audit{x}');",
    "CREATE TRIGGER body_update BEFORE UPDATE OF body ON docs{x} FOR EACH STATEMENT EXECUTE FUNCTION log_statement('audit{x}');",
]
STATEMENT_WRITES = [
    "INSERT INTO docs{x} (id, body) VALUES ({k}, 'a') RETURNING id;",
    "UPDATE docs{x} SET rev = rev + 1 WHERE id IN (1, {k}) RETURNING id, rev;",
    "UPDATE docs{x} SET body = body || '+' WHERE id = 2 RETURNING id;",
    "UPDATE docs{x} SET body = 'none', rev = 5 WHERE id = 999;",
    "INSERT INTO docs{x} (id, body) VALUES (3, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id;",
    "DELETE FROM docs{x} WHERE id = {k} RETURNING id;",
]


def check_statement_triggers(cluster: "rb.Cluster") -> None:
    cluster.ok(TABLE_FUNCTIONS)
    family = last.Family(cluster, ["docs"], PAPERS, DOC_ROWS, log="audit")
    early_enabled(cluster, family, EARLY_STATEMENT_TRIGGERS, 3, "a TRUNCATE trigger and statement triggers with WHEN and UPDATE OF")
    family.branch("f")
    family.branch("g")
    family.write("f", "UPDATE docs{x} SET body = 'f2' WHERE id = 2 RETURNING id;")
    for trigger in STATEMENT_TRIGGERS:
        family.ddl(trigger)
    for branch, key in (("main", 20), ("f", 30), ("g", 40)):
        for statement in STATEMENT_WRITES:
            family.write(branch, statement.replace("{k}", str(key)))
    family.compare("after writes under statement triggers with WHEN and UPDATE OF, made after enable()")
    family.write("f", "TRUNCATE docs{x};")
    family.write("f", "SELECT count(*) FROM docs{x};")
    family.write("g", "BEGIN;\nTRUNCATE docs{x};\nROLLBACK;\nSELECT count(*) FROM docs{x};")
    family.compare("after TRUNCATE on f and a TRUNCATE rolled back on g")
    family.branch("k", "f")
    family.write("k", "INSERT INTO docs{x} (id, body) VALUES (1, 'k1') RETURNING id;")
    family.write("k", "TRUNCATE docs{x};")
    family.ddl("ALTER TABLE docs{x} DISABLE TRIGGER wiped;")
    family.ddl("DROP TRIGGER top_update ON docs{x};")
    family.write("g", "TRUNCATE docs{x};")
    family.write("main", "UPDATE docs{x} SET body = body || '!' WHERE id = 1 RETURNING id;")
    family.compare("after a branch made later, DISABLE TRIGGER and DROP TRIGGER")
    family.finish("TRUNCATE triggers and statement triggers with WHEN or UPDATE OF")


CHECKS = {
    "rename_table": check_rename_table,
    "merge_shapes": check_merge_shapes,
    "copy_from": check_copy_from,
    "quoted_columns": check_quoted_columns,
    "late_key_targets": check_late_key_targets,
    "transition_tables": check_transition_tables,
    "statement_triggers": check_statement_triggers,
    "restored_family": check_restored_family,
    "late_fkey_actions": check_late_fkey_actions,
    "late_deferrable_fkeys": check_late_deferrable_fkeys,
    "key_type_change": check_key_type_change,
    "trigger_switches": check_trigger_switches,
    "trigger_keys": check_trigger_keys,
    "rename_constraint": check_rename_constraint,
    "current_of": check_current_of,
}


if __name__ == "__main__":
    sys.exit(main())
