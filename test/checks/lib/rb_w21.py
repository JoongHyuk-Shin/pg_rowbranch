import importlib.util
import os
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


w15b = load("rb_w15b")
w14 = w15b.w14
sun2 = w15b.sun2
rb = w15b.rb
nxt = w15b.nxt

PLAIN = os.environ.get("RB_PLAIN") == "1"

HELD = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int, note text);\n"
        "INSERT INTO {t} SELECT k, 5, 'n' FROM generate_series(1, 60) k;\n"
        "CREATE VIEW {t}_view AS SELECT id, qty, note FROM {t};\n")
HELD_FIRST = "UPDATE {t} SET qty = qty + 2, note = note || 'A' WHERE id = {k};"
HELD_READ = "SELECT id, qty, note FROM {t} WHERE id = {k};"
HELD_GROUPS = [("main", 0, "a row of main"), ("f", 20, "a row f inherits"), ("f", 40, "a row f wrote before")]
LATE_STATEMENTS = [
    "WITH u AS (UPDATE {t} SET qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty, note) SELECT * FROM u;",
    "WITH d AS (DELETE FROM {t} WHERE id = {k} AND qty = 5 RETURNING id) SELECT count(*) FROM d;",
    "MERGE INTO {t} t USING (VALUES ({k}, 3)) v(id, m) ON t.id = v.id WHEN MATCHED THEN UPDATE SET qty = t.qty * v.m, note = t.note || 'B' "
    "WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.m, 'new');",
    "UPDATE {t} SET qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING WITH (OLD AS o, NEW AS n) o.qty, n.qty;",
    "UPDATE {t}_view SET qty = qty * 3, note = note || 'B' WHERE id = {k} RETURNING id, qty;",
    "DELETE FROM {t}_view WHERE id = {k} AND qty = 5 RETURNING id;",
    "SELECT id, qty FROM {t}_view WHERE id = {k} FOR UPDATE;",
    "SELECT id, qty FROM {t}_view WHERE id = {k} FOR UPDATE NOWAIT;",
]

NESTED = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
          "INSERT INTO {t} SELECT k, 'n' || k FROM generate_series(1, 9) k;\n"
          "CREATE FUNCTION {t}_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NULL; END $$;\n"
          "CREATE TRIGGER {t}_r AFTER UPDATE ON {t} REFERENCING OLD TABLE AS was NEW TABLE AS now FOR EACH ROW EXECUTE FUNCTION {t}_seen();\n")
NESTED_UPSERT = ("WITH up AS (INSERT INTO {t} AS u VALUES ({k}, 'up') ON CONFLICT (id) DO UPDATE SET note = excluded.note || u.note RETURNING id) "
                 "SELECT count(*) FROM up;")
NESTED_READ = "SELECT id, note FROM {t} WHERE id = {k};"
NESTED_KEYS = [("main", 1, "an existing key on main"), ("main", 101, "a new key on main"), ("f", 2, "a key f inherits"),
               ("f", 3, "a key f wrote before"), ("f", 102, "a new key on f")]

SNAPSHOT_FIRST ="BEGIN ISOLATION LEVEL REPEATABLE READ; SELECT count(*) FROM {t} WHERE false; "

RESTRICTED = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
              "INSERT INTO {t} VALUES (1, 'a'), (2, 'b'), (3, 'c'), (4, 'd');\n"
              "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t} ON DELETE RESTRICT ON UPDATE RESTRICT);\n"
              "INSERT INTO {t}_kids VALUES (1, 1), (2, 2);\n"
              "CREATE TABLE {t}_stock (id int PRIMARY KEY, note text);\n"
              "INSERT INTO {t}_stock VALUES (1, 's'), (2, 's'), (3, 's');\n"
              "CREATE TABLE {t}_uses (id int PRIMARY KEY, sid int REFERENCES {t}_stock ON DELETE RESTRICT ON UPDATE RESTRICT);\n"
              "INSERT INTO {t}_uses VALUES (1, 1), (2, 2);\n"
              "CREATE TABLE {t}_notes (id int PRIMARY KEY, pid int REFERENCES {t} ON DELETE RESTRICT ON UPDATE RESTRICT);\n"
              "INSERT INTO {t}_notes VALUES (1, 3);\n")
RESTRICTS = [(branch, statement) for statement in (
    "DELETE FROM {t} WHERE id = 1;",
    "UPDATE {t} SET id = 91 WHERE id = 2;",
    "DELETE FROM {t} WHERE id = 3;",
    "UPDATE {t} SET id = 93 WHERE id = 3;",
    "DELETE FROM {t}_stock WHERE id = 1;",
    "UPDATE {t}_stock SET id = 92 WHERE id = 2;",
) for branch in (None, "f")]

SETTING = "shared_preload_libraries"
LOADED_READ = "SELECT id, note FROM shop ORDER BY id;"
UNLOADED = [
    ("other", "CREATE EXTENSION pg_rowbranch;"),
    ("postgres", "SELECT id, note FROM shop ORDER BY id;"),
    ("postgres", "SET rowbranch.branch = 'f'; SELECT id, note FROM shop ORDER BY id;"),
    ("postgres", "INSERT INTO shop VALUES (3, 'c');"),
    ("postgres", "UPDATE shop SET note = 'late' WHERE id = 1;"),
    ("postgres", "SET rowbranch.branch = 'f'; UPDATE shop SET note = 'late' WHERE id = 2;"),
    ("postgres", "DELETE FROM shop WHERE id = 2;"),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w21.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    sun2.PLAIN = PLAIN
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


def check_waits_on_trigger_path(cluster: "rb.Cluster") -> None:
    late_statements(cluster, range(1, 7))


def check_locks_through_view(cluster: "rb.Cluster") -> None:
    late_statements(cluster, range(7, 9))


def late_statements(cluster: "rb.Cluster", numbers: range) -> None:
    cluster.ok(HELD.format(t="shop") + HELD.format(t="twin"))
    enable(cluster, ["shop"])
    cluster.ok("UPDATE shop SET qty = qty WHERE id > 40;", "f")
    differences: list[str] = []
    pairs = 0
    for branch, base, kind in HELD_GROUPS:
        for number, late in enumerate(LATE_STATEMENTS, start=1):
            if number not in numbers:
                continue
            pairs += 1
            key = str(base + number)
            first, second, read = (text.replace("{k}", key) for text in (HELD_FIRST, late, HELD_READ))
            try:
                expected = nxt.raced(cluster, "main", first.replace("{t}", "twin"), second.replace("{t}", "twin"), read.replace("{t}", "twin"))
                actual = nxt.raced(cluster, branch, first.replace("{t}", "shop"), second.replace("{t}", "shop"), read.replace("{t}", "shop"))
            except rb.JudgeFailure as failure:
                differences.append(f"`{second.replace('{t}', 'shop')}` on {branch} ({kind}): {str(failure)[:300]}")
                continue
            refused = (actual["the second's SQLSTATE"] is not None and not actual["the second returned"]
                       and actual["rows afterwards"] == [[key, "7", "nA"]])
            if actual != expected and not refused:
                differences.append(f"`{second.replace('{t}', 'shop')}` on {branch} ({kind}): a plain table gives {expected!r}, "
                                   f"the enabled table {actual!r}")
    rb.expect(not differences, f"{len(differences)} of {pairs} second statements neither answer as on a plain table nor are refused with an "
              "SQLSTATE that leaves the first session's update in place (shop is the enabled table, shop_view a view made before enable(); "
              f"the first session ran `{HELD_FIRST.replace('{t}', 'shop')}` and committed while the second waited or after it ended): "
              + "; ".join(differences))


def check_nested_upsert_waits(cluster: "rb.Cluster") -> None:
    cluster.ok(NESTED.format(t="shop") + NESTED.format(t="twin"))
    enable(cluster, ["shop"])
    cluster.ok("UPDATE shop SET note = note WHERE id = 3;", "f")
    differences: list[str] = []
    for branch, key, kind in NESTED_KEYS:
        statement = NESTED_UPSERT.replace("{k}", str(key))
        before = len(differences)
        try:
            nxt.compare_race(cluster, differences, branch, "shop", "twin", statement, statement, NESTED_READ.replace("{k}", str(key)))
        except rb.JudgeFailure as failure:
            differences.append(f"`{statement.replace('{t}', 'shop')}` twice on {branch}: {str(failure)[:300]}")
        if len(differences) > before:
            differences[-1] = f"{kind}: {differences[-1]}"
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {len(NESTED_KEYS)} pairs of sessions that run the same upsert "
              "inside WITH on one key, the second while the first is uncommitted (shop is the enabled table; it has an AFTER UPDATE row "
              "trigger with REFERENCING whose function reads neither transition table): " + "; ".join(differences))


def check_plain_side_snapshot(cluster: "rb.Cluster") -> None:
    w13 = w14.w13
    cluster.ok(w13.SIDES.format(t="shop") + w13.SIDES.format(t="twin"))
    enable(cluster, ["shop"])
    differences: list[str] = []
    for branch, key in w13.SIDE_KEYS.items():
        for number, (first, second) in enumerate(w13.SIDE_PAIRS):
            read = w13.SIDE_READ.replace("{k}", key).replace("{n}", str(number))
            late = (SNAPSHOT_FIRST + second + " COMMIT;").replace("{k}", key)
            try:
                nxt.compare_race(cluster, differences, branch, "shop", "twin", first.replace("{k}", key), late, read)
            except rb.JudgeFailure as failure:
                differences.append(f"first `{first.replace('{k}', key).replace('{t}', 'shop')}`, then `{late.replace('{t}', 'shop')}` "
                                   f"on {branch}: {str(failure)[:300]}")
    rb.expect(not differences, f"{len(differences)} differences from plain tables in {len(w13.SIDE_PAIRS) * len(w13.SIDE_KEYS)} pairs of sessions "
              "that write the two sides of one foreign key, the second in a REPEATABLE READ transaction whose snapshot was taken while the "
              "first was uncommitted (shop is the enabled table; shop_kids, which references it, stays a plain table): " + "; ".join(differences))


def check_restrict_codes(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", RESTRICTED, ["", "_kids", "_uses"], RESTRICTS, 6,
                   "statements that a foreign key with ON DELETE RESTRICT ON UPDATE RESTRICT refuses (shop_kids references shop, both enabled; "
                   "shop_uses, enabled, references the plain table shop_stock; the plain table shop_notes references shop)")


def check_preload_needed(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE TABLE shop (id int PRIMARY KEY, note text);\nINSERT INTO shop VALUES (1, 'a'), (2, 'b');\n"
               "SELECT rowbranch.enable('shop');\nSELECT rowbranch.create_branch('f');\nCREATE DATABASE other;")
    cluster.ok("UPDATE shop SET note = 'on f' WHERE id = 1;", "f")
    before = (cluster.ok(LOADED_READ), cluster.ok(LOADED_READ, "f"))
    restart_with(cluster, f"{SETTING} = ''")
    code, output, errors = said(cluster, "postgres", f"SELECT current_setting('{SETTING}') = '';")
    rb.expect((code, output) == (0, "t"), f"the server did not restart without {SETTING}: {output!r} {errors[-300:]!r}")
    problems: list[str] = []
    for database, statement in UNLOADED:
        code, output, errors = said(cluster, database, statement)
        if code == 0:
            problems.append(f"`{statement}` in database {database} succeeded and returned {output!r}")
        elif SETTING not in errors:
            problems.append(f"`{statement}` in database {database} failed without naming the setting: {errors[-200:]!r}")
    restart_with(cluster, f"{SETTING} = 'pg_rowbranch'")
    after = (cluster.ok(LOADED_READ), cluster.ok(LOADED_READ, "f"))
    if after != before:
        problems.append(f"rows of shop on main and on f once the library is preloaded again: expected {before!r}, got {after!r}")
    rb.expect(not problems, f"{len(problems)} problems on a server restarted without {SETTING} = 'pg_rowbranch' (shop was enabled and branch f "
              f"made while the library was preloaded; every statement must raise an error whose message names {SETTING} and change "
              "nothing): " + "; ".join(problems))


def enable(cluster: "rb.Cluster", tables: list[str]) -> None:
    if PLAIN:
        cluster.ok("CREATE EXTENSION pg_rowbranch;\nSELECT rowbranch.create_branch('f');")
        return
    sun2.enable(cluster, tables, ["f"])


def restart_with(cluster: "rb.Cluster", line: str) -> None:
    with open(cluster.data_dir / "postgresql.conf", "a", encoding="utf-8") as conf:
        conf.write(line + "\n")
    cluster.tool("pg_ctl", "-D", str(cluster.data_dir), "-m", "fast", "-w", "stop")
    cluster.start()


def said(cluster: "rb.Cluster", database: str, sql: str) -> tuple[int, str, str]:
    done = subprocess.run(["psql", "-X", "-q", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-d", database, "-c", sql],
                          env=cluster.env, capture_output=True, text=True, timeout=120)
    return done.returncode, done.stdout.strip(), done.stderr.strip()


CHECKS = {
    "waits_on_trigger_path": check_waits_on_trigger_path,
    "locks_through_view": check_locks_through_view,
    "nested_upsert_waits": check_nested_upsert_waits,
    "plain_side_snapshot": check_plain_side_snapshot,
    "restrict_codes": check_restrict_codes,
    "preload_needed": check_preload_needed,
}


if __name__ == "__main__":
    sys.exit(main())
