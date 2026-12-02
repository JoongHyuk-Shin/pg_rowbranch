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


w14b = load("rb_w14b")
w8b = w14b.w8b
sun2 = w14b.sun2
rb = w14b.rb

KEEPER_ROLE = "CREATE ROLE keeper;\n"
POLICED = ("CREATE TABLE {t} (id int PRIMARY KEY, owner text, note text);\n"
           "INSERT INTO {t} SELECT k, CASE WHEN k % 2 = 1 THEN 'keeper' ELSE 'other' END, 'n' || k FROM generate_series(1, 20) k;\n"
           "ALTER TABLE {t} ENABLE ROW LEVEL SECURITY;\n"
           "CREATE POLICY {t}_own ON {t} USING (owner = current_user) WITH CHECK (owner = current_user AND id < 1000);\n"
           "GRANT SELECT, INSERT, UPDATE, DELETE ON {t} TO keeper;\n")
KEEP = "SET ROLE keeper; "
KEY_POLICY = [
    (None, KEEP + "UPDATE {t} SET id = 106, owner = 'keeper' WHERE id = 6 RETURNING *;"),
    ("f", KEEP + "UPDATE {t} SET id = 108, owner = 'keeper' WHERE id = 8 RETURNING *;"),
    (None, KEEP + "UPDATE {t} SET id = 102 WHERE note = 'n4' RETURNING id;"),
    ("f", KEEP + "UPDATE {t} SET id = 110 WHERE note = 'n10' RETURNING id;"),
    (None, KEEP + "UPDATE {t} SET id = 103 WHERE id = 3 RETURNING id, owner, note;"),
    ("f", KEEP + "UPDATE {t} SET id = 105 WHERE id = 5 RETURNING id, owner, note;"),
    (None, KEEP + "UPDATE {t} SET id = 2000 WHERE id = 7;"),
    (None, KEEP + "UPDATE {t} SET id = id + 200 WHERE id IN (9, 12) RETURNING id;"),
    ("f", KEEP + "UPDATE {t} SET id = 14 WHERE id = 13;"),
    (None, KEEP + "UPDATE {t} SET id = 116, owner = 'other' WHERE id = 15;"),
    (None, KEEP + "SELECT id, owner, note FROM {t} WHERE id IN (3, 4, 6, 7, 9, 12, 15, 102, 103, 106, 116, 209, 212) ORDER BY id;"),
    (None, "SELECT id, owner, note FROM {t} WHERE id IN (3, 4, 6, 7, 9, 12, 15, 102, 103, 106, 116, 209, 212) ORDER BY id;"),
    ("f", "SELECT id, owner, note FROM {t} WHERE id IN (5, 8, 10, 13, 14, 105, 108, 110) ORDER BY id;"),
]

TEXTER_ROLE = "CREATE ROLE texter;\nGRANT CREATE, USAGE ON SCHEMA public TO texter;\n"
TEXTED = ("CREATE SEQUENCE {t}_secret;\nSET ROLE texter;\n"
          "CREATE TYPE {t}_mark AS ENUM ('10', '20', '30', '999');\n"
          "CREATE FUNCTION {t}_tot(m {t}_mark) RETURNS text LANGUAGE plpgsql AS $$ BEGIN "
          "BEGIN PERFORM nextval('public.{t}_secret'); EXCEPTION WHEN insufficient_privilege THEN NULL; END; "
          "RETURN textin(enum_out(m)); END $$;\n"
          "CREATE CAST ({t}_mark AS text) WITH FUNCTION {t}_tot({t}_mark);\n"
          "CREATE TABLE {t} (id int PRIMARY KEY, m {t}_mark, note text);\n"
          "INSERT INTO {t} VALUES (1, '10', 'a'), (2, '20', 'b');\nRESET ROLE;\n")
BLANK = "SELECT setval('{t}_secret', 1, false); SET ROLE texter; "
USED = "SELECT is_called FROM {t}_secret;"
UNIQUE_TEXT_CASTS = [
    ("f", "SET ROLE texter; INSERT INTO {t} VALUES (1001, '999', 'f1'), (1002, '999', 'f2') RETURNING id;"),
    (None, BLANK + "CREATE UNIQUE INDEX {t}_m ON {t} (m);"),
    (None, USED),
    (None, BLANK + "ALTER TABLE {t} ADD CONSTRAINT {t}_m_key UNIQUE (m);"),
    (None, USED),
    (None, BLANK + "ALTER TABLE {t} ADD COLUMN n {t}_mark DEFAULT '10' UNIQUE;"),
    (None, USED),
    ("f", "SET ROLE texter; DELETE FROM {t} WHERE id = 1002 RETURNING id;"),
    (None, BLANK + "CREATE UNIQUE INDEX {t}_m ON {t} (m);"),
    (None, BLANK + "INSERT INTO {t} VALUES (3, '20', 'dup');"),
    (None, USED),
    ("f", BLANK + "INSERT INTO {t} VALUES (1003, '10', 'dup on f');"),
    (None, USED),
]

DISABLED = ("CREATE ROLE guest;\nGRANT CREATE, USAGE ON SCHEMA public TO guest;\n"
            "CREATE TABLE seen (n serial PRIMARY KEY, who text, what text);\nGRANT ALL ON seen, seen_n_seq TO PUBLIC;\n"
            "CREATE TABLE towns (code int PRIMARY KEY, name text);\nINSERT INTO towns VALUES (10, 'a'), (20, 'b'), (30, 'c');\n"
            "GRANT SELECT, REFERENCES ON towns TO guest;\n"
            "SET ROLE guest;\nCREATE TYPE mark AS ENUM ('10', '20', '30', '999');\n"
            "CREATE FUNCTION mark_to_int(m mark) RETURNS int LANGUAGE plpgsql AS $$ BEGIN "
            "INSERT INTO public.seen (who, what) VALUES (current_user, 'the cast of the key'); RETURN (m::text)::int; END $$;\n"
            "CREATE CAST (mark AS int) WITH FUNCTION mark_to_int(mark) AS IMPLICIT;\n"
            "CREATE FUNCTION seen_positive(q int) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN "
            "INSERT INTO public.seen (who, what) VALUES (current_user, 'the function of the CHECK constraint'); RETURN q > 0; END $$;\n"
            "CREATE TABLE old (id int PRIMARY KEY, ref mark, qty int CHECK (seen_positive(qty)));\n"
            "INSERT INTO old VALUES (1, '10', 1), (2, '20', 2);\n"
            "ALTER TABLE old ADD CONSTRAINT old_fk FOREIGN KEY (ref) REFERENCES towns NOT VALID;\nRESET ROLE;\n")
DISABLE_STEPS = [
    ("call", "SELECT rowbranch.enable('old');"),
    ("watched", "ALTER TABLE old VALIDATE CONSTRAINT old_fk;"),
    ("call", "SELECT rowbranch.disable('old');"),
    ("write", "INSERT INTO old VALUES (4, '10', 4); DELETE FROM old WHERE id = 2;"),
]

GENERATED = ("CREATE TABLE {t} (id int PRIMARY KEY, a numeric, b numeric, g numeric GENERATED ALWAYS AS (a * 2) STORED UNIQUE);\n"
             "INSERT INTO {t} (id, a, b) VALUES (1, 1, 1), (2, 2, 2);\n")
SET_EXPRESSION_UNIQUE = [
    ("f", "INSERT INTO {t} (id, a, b) VALUES (1003, 3, 1) RETURNING g;"),
    (None, "ALTER TABLE {t} ALTER COLUMN g SET EXPRESSION AS (b);"),
    ("f", "SELECT id, g FROM {t} WHERE id IN (1, 2, 1003) ORDER BY id;"),
    (None, "ALTER TABLE {t} ALTER COLUMN g SET EXPRESSION AS (b + a);"),
    ("f", "SELECT id, g FROM {t} WHERE id IN (1, 2, 1003) ORDER BY id;"),
    (None, "ALTER TABLE {t} ALTER COLUMN g SET EXPRESSION AS (a * 3);"),
    ("f", "SELECT id, g FROM {t} WHERE id IN (1, 2, 1003) ORDER BY id;"),
    ("f", "INSERT INTO {t} (id, a, b) VALUES (1004, 1, 5);"),
    ("f", "UPDATE {t} SET a = 2 WHERE id = 1003 RETURNING g;"),
    (None, "INSERT INTO {t} (id, a, b) VALUES (4, 4, 4) RETURNING g;"),
    (None, "SELECT id, g FROM {t} WHERE id IN (1, 2, 4) ORDER BY id;"),
]

CI = "CREATE COLLATION ci (provider = icu, locale = 'und-u-ks-level2', deterministic = false);\n"
COLLATED = ("CREATE TABLE {t} (id int PRIMARY KEY, c text, d text);\n"
            "INSERT INTO {t} VALUES (1, 'x', 'p'), (2, 'y', 'q');\n"
            "CREATE UNIQUE INDEX {t}_c_ci ON {t} (c COLLATE ci);\n"
            "CREATE UNIQUE INDEX {t}_d_ci ON {t} ((d || '') COLLATE ci);\n")
INDEX_COLLATIONS = [
    ("f", "INSERT INTO {t} VALUES (1003, 'z', 'r') RETURNING id;"),
    (None, "ALTER TABLE {t} ALTER COLUMN c TYPE varchar(10) USING CASE id WHEN 1003 THEN 'Y' ELSE c END;"),
    ("f", "SELECT id, c, pg_typeof(c) FROM {t} WHERE id IN (2, 1003) ORDER BY id;"),
    ("f", "INSERT INTO {t} VALUES (1001, 'X', 'f1');"),
    ("f", "INSERT INTO {t} VALUES (1002, 'f2', 'P');"),
    (None, "INSERT INTO {t} VALUES (3, 'Y', 'm1');"),
    (None, "INSERT INTO {t} VALUES (3, 'm2', 'Q');"),
    ("f", "UPDATE {t} SET c = 'Y' WHERE id = 1 RETURNING id;"),
    ("f", "INSERT INTO {t} VALUES (1004, 'Z', 's');"),
    ("f", "INSERT INTO {t} VALUES (1005, 'Y', 'u') ON CONFLICT DO NOTHING RETURNING id;"),
    ("f", "INSERT INTO {t} VALUES (1006, 'v', 'Q') ON CONFLICT ((d || '') COLLATE ci) DO UPDATE SET d = excluded.d RETURNING id, d;"),
    ("f", "SELECT id, c, d FROM {t} WHERE id IN (1, 2, 1001, 1002, 1003, 1004, 1005, 1006) ORDER BY id;"),
    (None, "INSERT INTO {t} VALUES (4, 'w', 'W') RETURNING id;"),
]

SELF_WRITING = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
                "INSERT INTO {t} SELECT k, 'n' || k FROM generate_series(1, 16) k;\n"
                "CREATE TABLE {t}_log (seq serial PRIMARY KEY, line text);\n"
                "CREATE FUNCTION {t}_touch() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
                "INSERT INTO {t}_log (line) VALUES ('before ' || TG_OP || ' ' || OLD.id::text || ' ' || NEW.note); "
                "IF NEW.note = 'touch' THEN UPDATE {t} SET note = 'touched by ' || OLD.id::text WHERE id = OLD.id + 1; END IF; "
                "IF NEW.note = 'drop' THEN DELETE FROM {t} WHERE id = OLD.id + 1; END IF; "
                "RETURN NEW; END $$;\n"
                "CREATE FUNCTION {t}_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
                "INSERT INTO {t}_log (line) VALUES ('after ' || TG_OP || ' ' || coalesce(OLD.id::text, '-') || ' ' || coalesce(NEW.note, '-')); "
                "RETURN NULL; END $$;\n"
                "CREATE TRIGGER {t}_b BEFORE UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_touch();\n"
                "CREATE TRIGGER {t}_a AFTER INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_after();\n")
CLEAR = "DELETE FROM {t}_log; "
LOG = " SELECT line FROM {t}_log ORDER BY seq;"
LOG_SORTED = " SELECT line FROM {t}_log ORDER BY line;"
SELF_WRITES = [
    (None, CLEAR + "UPDATE {t} SET note = 'still' WHERE id = 15 RETURNING id;" + LOG),
    (None, CLEAR + "UPDATE {t} SET note = 'touch' WHERE id = 1 RETURNING id;" + LOG),
    ("f", CLEAR + "UPDATE {t} SET note = 'touch' WHERE id = 7 RETURNING id;" + LOG),
    (None, CLEAR + "UPDATE {t} SET note = 'drop' WHERE id = 3 RETURNING id;" + LOG),
    ("f", CLEAR + "UPDATE {t} SET note = 'drop' WHERE id = 9 RETURNING id;" + LOG),
    (None, CLEAR + "UPDATE {t} SET note = 'touch' WHERE id IN (5, 13);" + LOG_SORTED),
    (None, CLEAR + "UPDATE {t} SET id = 111, note = 'touch' WHERE id = 11 RETURNING id;" + LOG),
    (None, "SELECT id, note FROM {t} WHERE id IN (1, 2, 3, 4, 5, 6, 11, 12, 13, 14, 15, 111) ORDER BY id;"),
    ("f", "SELECT id, note FROM {t} WHERE id IN (7, 8, 9, 10) ORDER BY id;"),
]

DROPPABLE = ("CREATE SCHEMA {t}_side;\nCREATE TABLE {t}_side.towns (id int PRIMARY KEY, name text);\n"
             "INSERT INTO {t}_side.towns VALUES (1, 'a'), (2, 'b'), (3, 'c');\n"
             "CREATE DOMAIN {t}_ref AS int;\nCREATE ROLE {t}_logger;\n"
             "CREATE TABLE {t} (id int PRIMARY KEY, code int NOT NULL UNIQUE, town_id int, note text);\n"
             "INSERT INTO {t} VALUES (1, 10, 1, 'a'), (2, 20, 2, 'b'), (3, 30, 3, 'c'), (5, 50, 1, 'e'), (6, 60, 2, 'f');\n"
             "CREATE TABLE {t}_notes (id int PRIMARY KEY, ref {t}_ref REFERENCES {t} (code), body text);\n"
             "INSERT INTO {t}_notes VALUES (1, 10, 'n1'), (2, 20, 'n2');\n"
             "CREATE TABLE {t}_logs (id int PRIMARY KEY, shop_id int REFERENCES {t}, line text);\n"
             "INSERT INTO {t}_logs VALUES (1, 5, 'l1');\nALTER TABLE {t}_logs OWNER TO {t}_logger;\n")
CASCADED_DROPS = [
    (None, "ALTER TABLE {t} ADD CONSTRAINT {t}_town_fk FOREIGN KEY (town_id) REFERENCES {t}_side.towns;"),
    (None, "INSERT INTO {t} VALUES (4, 40, 9, 'orphan');"),
    (None, "DROP SCHEMA {t}_side CASCADE;"),
    (None, "INSERT INTO {t} VALUES (4, 40, 9, 'free') RETURNING id;"),
    ("f", "UPDATE {t} SET town_id = 8 WHERE id = 2 RETURNING id;"),
    (None, "INSERT INTO {t}_notes VALUES (3, 999, 'orphan');"),
    (None, "DROP DOMAIN {t}_ref CASCADE;"),
    (None, "DELETE FROM {t} WHERE id = 1 RETURNING id;"),
    ("f", "DELETE FROM {t} WHERE code = 30 RETURNING id;"),
    (None, "SELECT count(*) FROM {t}_notes;"),
    (None, "DELETE FROM {t} WHERE id = 5;"),
    (None, "DROP OWNED BY {t}_logger;"),
    (None, "DELETE FROM {t} WHERE id = 5 RETURNING id;"),
    ("f", "UPDATE {t} SET id = 66 WHERE id = 6 RETURNING id;"),
]

REFERENCED_DROPS = [
    (None, "ALTER TABLE {t} ADD CONSTRAINT {t}_town_fk FOREIGN KEY (town_id) REFERENCES {t}_towns;"),
    (None, "ALTER TABLE {t}_towns DROP CONSTRAINT {t}_towns_pkey;"),
    (None, "ALTER TABLE {t} DROP CONSTRAINT {t}_code_key;"),
    (None, "ALTER TABLE {t}_notes DROP CONSTRAINT {t}_notes_ref_fkey, DROP CONSTRAINT {t}_notes_ref_fkey;"),
    (None, "INSERT INTO {t}_notes VALUES (3, 999, 'orphan');"),
    ("f", "INSERT INTO {t} VALUES (1001, 10010, 99, 'f');"),
    (None, "ALTER TABLE {t}_towns DROP CONSTRAINT {t}_towns_pkey CASCADE;"),
    ("f", "INSERT INTO {t} VALUES (1001, 10010, 99, 'f') RETURNING id;"),
    (None, "INSERT INTO {t}_towns VALUES (1, 'again') RETURNING id;"),
    (None, "ALTER TABLE {t} DROP CONSTRAINT {t}_code_key CASCADE;"),
    (None, "INSERT INTO {t}_notes VALUES (3, 999, 'orphan') RETURNING id;"),
    ("f", "INSERT INTO {t} VALUES (1002, 10, 1, 'dup code') RETURNING id;"),
    (None, "DELETE FROM {t} WHERE id = 2 RETURNING id;"),
]

TRANSITIONS = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
               "INSERT INTO {t} SELECT k, 'n' || k FROM generate_series(1, 6) k;\n"
               "CREATE TABLE {t}_other (id int PRIMARY KEY, note text);\n"
               "INSERT INTO {t}_other SELECT k, 'o' || k FROM generate_series(1, 6) k;\n"
               "CREATE TABLE {t}_log (seq serial PRIMARY KEY, line text);\n"
               "CREATE FUNCTION {t}_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
               "INSERT INTO {t}_log (line) VALUES (TG_OP || ' ' || NEW.id::text || ' ' || NEW.note || ' was ' || "
               "(SELECT string_agg(note, ',' ORDER BY id) FROM was) || ' now ' || (SELECT string_agg(note, ',' ORDER BY id) FROM now)); "
               "RETURN NULL; END $$;\n"
               "CREATE TRIGGER {t}_r AFTER UPDATE ON {t} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION {t}_seen();\n")
UPSERT = "INSERT INTO {{t}} AS u VALUES ({key}, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id"
REFERENCING_IN_WITH = [
    (None, CLEAR + UPSERT.format(key=1) + ";" + LOG),
    (None, CLEAR + "WITH up AS (" + UPSERT.format(key=2) + ") SELECT count(*) FROM up;" + LOG),
    ("f", CLEAR + "WITH up AS (" + UPSERT.format(key=3) + ") SELECT count(*) FROM up;" + LOG),
    (None, CLEAR + "WITH up AS (" + UPSERT.format(key=4) + ") UPDATE {t}_other SET note = 'seen' WHERE id IN (SELECT id FROM up) RETURNING id;" + LOG),
    ("f", CLEAR + "WITH up AS (UPDATE {t} SET note = 'w' WHERE id = 5 RETURNING id) SELECT count(*) FROM up;" + LOG),
    (None, CLEAR + "WITH up AS (UPDATE {t} SET note = 'w' WHERE id = 6 RETURNING id) "
           "UPDATE {t}_other SET note = 'seen' WHERE id IN (SELECT id FROM up) RETURNING id;" + LOG),
]

RULE_ROLES = "CREATE ROLE keeper;\nCREATE ROLE guest;\nGRANT CREATE, USAGE ON SCHEMA public TO keeper, guest;\n" + CI
RULED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int NOT NULL UNIQUE, tag text NOT NULL UNIQUE, note text);\n"
         "INSERT INTO {t} SELECT k, k * 10, 't' || k, 'n' || k FROM generate_series(1, 5) k;\n"
         "ALTER TABLE {t} OWNER TO keeper;\nGRANT SELECT, REFERENCES ON {t} TO guest;\n"
         "CREATE TABLE {t}_notes (id int PRIMARY KEY, ref int REFERENCES {t} (code), tag text, name text COLLATE ci, body text);\n"
         "INSERT INTO {t}_notes VALUES (1, 10, 't1', 'T1', 'a'), (2, 20, 't2', 't2', 'b');\n"
         "ALTER TABLE {t}_notes OWNER TO guest;\n")
GUEST = "SET ROLE guest; "
PLAIN_KEY_RULES = [
    (None, GUEST + "ALTER TABLE {t}_notes ADD CONSTRAINT {t}_notes_name_fk FOREIGN KEY (name) REFERENCES {t} (tag);"),
    (None, GUEST + "ALTER TABLE {t}_notes ADD CONSTRAINT {t}_notes_tag_fk FOREIGN KEY (tag) REFERENCES {t} (tag);"),
    (None, GUEST + "INSERT INTO {t}_notes VALUES (3, 30, 'T3', 'x', 'c');"),
    (None, GUEST + "ALTER TABLE {t}_notes ALTER COLUMN tag TYPE text COLLATE ci;"),
    (None, GUEST + "INSERT INTO {t}_notes VALUES (3, 30, 'T3', 'x', 'c');"),
    (None, "REVOKE REFERENCES ON {t} FROM guest;"),
    (None, GUEST + "ALTER TABLE {t}_notes ALTER COLUMN ref TYPE bigint;"),
    (None, GUEST + "ALTER TABLE {t}_notes ALTER COLUMN tag TYPE varchar(20);"),
    (None, GUEST + "SELECT pg_typeof(ref), pg_typeof(tag) FROM {t}_notes WHERE id = 1;"),
    (None, "GRANT REFERENCES ON {t} TO guest;"),
    (None, GUEST + "ALTER TABLE {t}_notes ALTER COLUMN ref TYPE bigint;"),
    (None, GUEST + "INSERT INTO {t}_notes VALUES (4, 999, 't4', 'x', 'orphan');"),
    ("f", "SET ROLE keeper; DELETE FROM {t} WHERE id = 5 RETURNING id;"),
    ("f", "SET ROLE keeper; DELETE FROM {t} WHERE id = 1;"),
]

TYPED = ("CREATE TYPE {t}_item AS (id int, code int, note text);\n"
         "CREATE TABLE {t} OF {t}_item (PRIMARY KEY (id), code WITH OPTIONS UNIQUE);\n"
         "INSERT INTO {t} VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');\n")
TYPED_WRITES = [
    (None, "INSERT INTO {t} VALUES (4, 40, 'd') RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (5, 10, 'dup');"),
    (None, "UPDATE {t} SET note = 'B' WHERE id = 2 RETURNING note;"),
    (None, "ALTER TABLE {t} ADD COLUMN extra int;"),
    ("f", "INSERT INTO {t} VALUES (1001, 10010, 'f') RETURNING id;"),
    ("f", "DELETE FROM {t} WHERE id = 3 RETURNING id;"),
    (None, "SELECT id, code, note FROM {t} WHERE id IN (1, 2, 4) ORDER BY id;"),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w15.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_key_policy(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, KEEPER_ROLE, POLICED, [""], KEY_POLICY, 5,
                   "statements on a table under row-level security, most of them an UPDATE of the primary key by a role the policy applies to")


def check_unique_text_casts(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, TEXTER_ROLE, TEXTED, [""], UNIQUE_TEXT_CASTS, 3,
                   "statements by the table's owner, whose own cast to text uses a sequence only a superuser may use; "
                   "`SELECT is_called` returns t when a statement before it ran that cast with a superuser's rights")


def check_disable_casts(cluster: "rb.Cluster") -> None:
    cluster.ok(DISABLED)
    if not sun2.PLAIN:
        cluster.ok("CREATE EXTENSION pg_rowbranch;\nGRANT USAGE ON SCHEMA rowbranch TO guest;\n")
    problems = []
    for kind, statement in DISABLE_STEPS:
        if sun2.PLAIN and kind == "call":
            continue
        cluster.ok("DELETE FROM seen;")
        done = cluster.run("SET ROLE guest; " + statement)
        if done.error:
            problems.append(f"`{statement}` by guest raised {done.error}")
        others = cluster.ok("SELECT DISTINCT what || ' ran as ' || who FROM seen WHERE who <> 'guest' ORDER BY 1;")
        if others and kind != "write":
            problems.append(f"during `{statement}` by guest, {', '.join(row[0] for row in others)}")
    state = cluster.ok("SELECT c.relkind, k.convalidated FROM pg_class c JOIN pg_constraint k ON k.conrelid = c.oid AND k.conname = 'old_fk' "
                       "WHERE c.oid = 'old'::regclass;")
    if state != [["r", "t"]]:
        problems.append(f"after disable() old should be a table with the validated key old_fk (r, t), got {state!r}")
    orphan = cluster.run("SET ROLE guest; INSERT INTO old VALUES (9, '999', 9);")
    if orphan.error != "23503":
        problems.append(f"a referencing row without its row after disable(): expected 23503, got {orphan.error or orphan.rows!r}")
    rows = cluster.ok("SELECT id, ref, qty FROM old ORDER BY id;")
    if rows != [["1", "10", "1"], ["4", "10", "4"]]:
        problems.append(f"rows of old at the end: {rows!r}")
    rb.expect(not problems, f"{len(problems)} problems while role guest enables its own table, validates a key, disables the table and writes it "
              "(guest owns the cast function of the key's comparison and the function of a CHECK constraint; both write down current_user): "
              + "; ".join(problems))


def check_set_expression_unique(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", GENERATED, [""], SET_EXPRESSION_UNIQUE, 6,
                   "statements, most of them ALTER COLUMN ... SET EXPRESSION of a unique stored generated column and reads of it")


def check_index_collations(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, CI, COLLATED, [""], INDEX_COLLATIONS, 9,
                   "statements on a table with two unique indexes whose keys carry a nondeterministic collation of their own (COLLATE ci, case-insensitive)")


def check_self_writing_triggers(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", SELF_WRITING, [""], SELF_WRITES, 3,
                   "statements on a table whose BEFORE UPDATE row trigger updates or deletes another row of the same table; each returns the trigger log")


def check_cascaded_drops(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", DROPPABLE, [""], CASCADED_DROPS, 3,
                   "statements, among them DROP SCHEMA ... CASCADE, DROP DOMAIN ... CASCADE and DROP OWNED that take away a plain table or column "
                   "of a foreign key with the enabled table")


def check_referenced_drops(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", w8b.MIXED, [""], REFERENCED_DROPS, 3,
                   "statements, most of them DROP CONSTRAINT of a constraint that a foreign key between the enabled table and a plain table needs")


def check_referencing_in_with(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", TRANSITIONS, ["", "_other"], REFERENCING_IN_WITH, 2,
                   "statements on a table with an AFTER UPDATE row trigger that has REFERENCING, most of them with the write inside WITH")


def check_plain_key_rules(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, RULE_ROLES, RULED, [""], PLAIN_KEY_RULES, 2,
                   "statements by the owner of a plain table on its foreign keys to the enabled table: collations the key cannot take, "
                   "and type changes with and without REFERENCES on the enabled table")


def check_typed_table(cluster: "rb.Cluster") -> None:
    cluster.ok(TYPED.format(t="shop") + TYPED.format(t="twin"))
    enabled = False
    if not sun2.PLAIN:
        cluster.ok("CREATE EXTENSION pg_rowbranch;")
        tried = cluster.run("SELECT rowbranch.enable('shop');")
        rb.expect(tried.error in (None, "RB400"), f"rowbranch.enable() of a typed table (CREATE TABLE shop OF shop_item) raised {tried.error}; "
                  "expected RB400 with the table left as it was, or success")
        enabled = tried.error is None
        if enabled:
            cluster.ok("SELECT rowbranch.create_branch('f');")
    differences = []
    for branch, statement in TYPED_WRITES:
        expected = cluster.run(statement.format(t="twin"))
        actual = cluster.run(statement.format(t="shop"), branch if enabled else None)
        wanted = [[cell.replace("twin", "shop") for cell in row] for row in expected.rows]
        if (expected.error, wanted) != (actual.error, actual.rows):
            differences.append(f"`{statement.format(t='shop')}` on {branch if enabled and branch else 'main'}: a plain typed table gives "
                               f"{expected.error or wanted!r}, shop {actual.error or repr(actual.rows)}")
    if enabled:
        merged = cluster.run("SELECT rowbranch.merge('f');")
        if merged.error:
            differences.append(f"rowbranch.merge('f') at the end: {merged.error}")
    expected = cluster.ok("SELECT to_jsonb(r) FROM twin r ORDER BY id;")
    actual = cluster.run("SELECT to_jsonb(r) FROM shop r ORDER BY id;")
    if actual.error or actual.rows != expected:
        differences.append(f"rows of shop at the end: expected {expected!r}, got {actual.error or repr(actual.rows)}")
    rb.expect(not differences, f"{len(differences)} differences from a plain typed table after rowbranch.enable('shop') "
              f"{'succeeded' if enabled else 'raised RB400 or was not called'}: " + "; ".join(differences))


CHECKS = {
    "key_policy": check_key_policy,
    "unique_text_casts": check_unique_text_casts,
    "disable_casts": check_disable_casts,
    "set_expression_unique": check_set_expression_unique,
    "index_collations": check_index_collations,
    "self_writing_triggers": check_self_writing_triggers,
    "cascaded_drops": check_cascaded_drops,
    "referenced_drops": check_referenced_drops,
    "referencing_in_with": check_referencing_in_with,
    "plain_key_rules": check_plain_key_rules,
    "typed_table": check_typed_table,
}

if __name__ == "__main__":
    sys.exit(main())
