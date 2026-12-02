import importlib.util
import statistics
import sys
import time
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


win5 = load("rb_win5")
twins = win5.twins
rb = twins.rb
outcome = twins.apps.outcome

GATE = ("CREATE TABLE {t} (id int PRIMARY KEY, owner text NOT NULL, team text, hidden boolean NOT NULL DEFAULT false, body text);\n"
        "INSERT INTO {t} VALUES (1, 'bob', 'red', false, 'b1'), (2, 'bob', 'red', true, 'b2'), (3, 'carol', 'blue', false, 'c1'), "
        "(4, 'carol', 'red', false, 'c2'), (5, 'alice', 'blue', false, 'a1');\n"
        "ALTER TABLE {t} OWNER TO alice;\nALTER TABLE {t} ENABLE ROW LEVEL SECURITY;\nCREATE POLICY own ON {t} USING (owner = current_user);\n"
        "GRANT SELECT, INSERT, UPDATE, DELETE ON {t} TO bob, carol;\n")
SEEN_BY = "SET ROLE {role}; SELECT id FROM {{t}} ORDER BY id;"
EVERYTHING = "SELECT id, owner, team, hidden, body FROM {t} ORDER BY id;"
GATE_ALTER = [
    SEEN_BY.format(role="bob"),
    "SET ROLE alice; ALTER POLICY own ON {t} USING (owner = current_user OR team = 'blue');",
    SEEN_BY.format(role="bob"),
    "SET ROLE bob; UPDATE {t} SET body = 'y' WHERE id = 3 RETURNING id;",
    "SET ROLE bob; UPDATE {t} SET team = 'green' WHERE id = 3 RETURNING id;",
    "SET ROLE alice; ALTER POLICY own ON {t} WITH CHECK (owner = current_user AND body <> 'no');",
    "SET ROLE bob; INSERT INTO {t} VALUES (12, 'bob', 'red', false, 'no');",
    "SET ROLE bob; INSERT INTO {t} VALUES (12, 'bob', 'red', false, 'yes') RETURNING id;",
    "SET ROLE bob; UPDATE {t} SET body = 'z' WHERE id = 3 RETURNING id;",
    "SET ROLE bob; INSERT INTO {t} VALUES (1, 'bob', 'red', false, 'again') ON CONFLICT (id) DO UPDATE SET body = 'no';",
    "SET ROLE bob; ALTER POLICY own ON {t} USING (true);",
    "SET ROLE alice; ALTER POLICY own ON {t} RENAME TO mine;",
    "SET ROLE alice; ALTER POLICY own ON {t} USING (true);",
    "SET ROLE alice; CREATE POLICY mine ON {t} USING (true);",
    "SET ROLE alice; ALTER POLICY mine ON {t} TO carol;",
    SEEN_BY.format(role="bob"),
    SEEN_BY.format(role="carol"),
    "SET ROLE carol; INSERT INTO {t} VALUES (13, 'carol', 'red', false, 'no');",
    "SET ROLE carol; UPDATE {t} SET body = 'c3' WHERE id = 5 RETURNING id;",
    "SET ROLE alice; ALTER POLICY mine ON {t} TO PUBLIC USING (owner = current_user);",
    SEEN_BY.format(role="bob"),
    "SET ROLE bob; UPDATE {t} SET body = 'no' WHERE id = 2 RETURNING id;",
    "SET ROLE alice; ALTER POLICY mine ON {t}_missing USING (true);",
]
GATE_FORCE = [
    "SET ROLE bob; ALTER TABLE {t} FORCE ROW LEVEL SECURITY;",
    SEEN_BY.format(role="alice"),
    "SET ROLE alice; ALTER TABLE {t} FORCE ROW LEVEL SECURITY;",
    SEEN_BY.format(role="alice"),
    "SET ROLE alice; UPDATE {t} SET body = 'z' WHERE id = 3 RETURNING id;",
    "SET ROLE alice; INSERT INTO {t} VALUES (14, 'bob', 'red', false, 'forced');",
    "SET ROLE alice; INSERT INTO {t} VALUES (14, 'alice', 'red', false, 'forced') RETURNING id;",
    "SET ROLE alice; DELETE FROM {t} WHERE id IN (1, 14) RETURNING id;",
    "SET ROLE alice; INSERT INTO {t} VALUES (5, 'alice', 'blue', false, 'no') ON CONFLICT (id) DO UPDATE SET body = 'no';",
    EVERYTHING,
    "SET ROLE alice; ALTER TABLE {t} DISABLE ROW LEVEL SECURITY;",
    SEEN_BY.format(role="bob"),
    "SET ROLE alice; ALTER TABLE {t} ENABLE ROW LEVEL SECURITY;",
    SEEN_BY.format(role="alice"),
    "SET ROLE alice; ALTER TABLE {t} NO FORCE ROW LEVEL SECURITY;",
    SEEN_BY.format(role="alice"),
    "SET ROLE alice; UPDATE {t} SET body = 'a2' WHERE id = 3 RETURNING id;",
    "SET ROLE alice; ALTER TABLE {t} FORCE ROW LEVEL SECURITY;",
]
GATE_NAMED = [
    "SET ROLE alice; CREATE POLICY named ON {t} FOR SELECT USING ({t}.team = 'red' AND NOT {t}.hidden);",
    SEEN_BY.format(role="bob"),
    SEEN_BY.format(role="alice"),
    "SET ROLE alice; ALTER POLICY named ON {t} USING ({t}.team = 'blue');",
    SEEN_BY.format(role="bob"),
    "SET ROLE bob; UPDATE {t} SET body = 'b9' WHERE id IN (2, 3) RETURNING id;",
    EVERYTHING,
]
GATE_LATER = [SEEN_BY.format(role="bob"), SEEN_BY.format(role="carol"), SEEN_BY.format(role="alice"),
              "SET ROLE bob; INSERT INTO {t} VALUES (20, 'bob', 'red', false, 'no');",
              "SET ROLE alice; INSERT INTO {t} VALUES (21, 'carol', 'red', false, 'x');", EVERYTHING]

SHELF = ("CREATE TABLE {t} (id int PRIMARY KEY, sku text NOT NULL, qty int);\n"
         "INSERT INTO {t} SELECT k, 'S' || k, k % 50 FROM generate_series(1, 300) k;\nALTER TABLE {t} OWNER TO keeper;\n")
SHELF_STATEMENTS = [
    "CREATE INDEX CONCURRENTLY {t}_qty_idx ON {t} (qty);",
    "CREATE INDEX CONCURRENTLY {t}_qty_idx ON {t} (qty);",
    "CREATE INDEX CONCURRENTLY IF NOT EXISTS {t}_qty_idx ON {t} (qty);",
    "BEGIN; CREATE INDEX CONCURRENTLY {t}_sku_idx ON {t} (sku); COMMIT;",
    "CREATE INDEX CONCURRENTLY ON {t} (sku);",
    "DROP INDEX {t}_sku_idx;",
    "CREATE INDEX CONCURRENTLY {t}_low_idx ON {t} (lower(sku)) WHERE qty > 10;",
    "SET ROLE other; CREATE INDEX CONCURRENTLY {t}_no_idx ON {t} (qty);",
    "SET ROLE keeper; CREATE INDEX CONCURRENTLY {t}_own_idx ON {t} (qty, sku);",
    "SET ROLE other; DROP INDEX CONCURRENTLY {t}_own_idx;",
    "SET ROLE keeper; DROP INDEX CONCURRENTLY {t}_own_idx;",
    "DROP INDEX CONCURRENTLY {t}_own_idx;",
    "DROP INDEX CONCURRENTLY IF EXISTS {t}_own_idx;",
    "BEGIN; DROP INDEX CONCURRENTLY {t}_low_idx; COMMIT;",
    "DROP INDEX CONCURRENTLY {t}_qty_idx, {t}_low_idx;",
    "DROP INDEX CONCURRENTLY {t}_qty_idx CASCADE;",
    "DROP INDEX CONCURRENTLY {t}_pkey;",
    "DROP INDEX CONCURRENTLY {t}_qty_idx;",
    "DROP INDEX {t}_qty_idx;",
    "DROP INDEX CONCURRENTLY {t}_low_idx;",
    "CREATE INDEX CONCURRENTLY {t}_qty_idx ON {t} (qty);",
    "INSERT INTO {t} VALUES (1000, 'New', 7) RETURNING id;",
    "UPDATE {t} SET qty = qty + 100 WHERE qty = 7 RETURNING id;",
    "SELECT id FROM {t} WHERE qty = 107 ORDER BY id;",
    "DROP INDEX {t}_qty_idx;",
    "SELECT id, sku, qty FROM {t} WHERE id IN (7, 57, 1000) ORDER BY id;",
]
STOCKED = ("CREATE TABLE {t} (id int PRIMARY KEY, sku text NOT NULL, qty int);\n"
           "INSERT INTO {t} VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', -3), (4, 'd', 4);\n")
ADD_NOT_VALID = "ALTER TABLE {t} ADD CONSTRAINT qty_pos CHECK (qty >= 0) NOT VALID;"
VALIDATE = "ALTER TABLE {t} VALIDATE CONSTRAINT qty_pos;"
HOLD_SECONDS = 6
LOOKUPS = ("DO $$ DECLARE n bigint; BEGIN FOR k IN 1..20 LOOP SELECT count(*) INTO n FROM items WHERE val = 'v' || (k * 4001); "
           "END LOOP; END $$")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_slot.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_policy_changes(cluster: "rb.Cluster") -> None:
    gate_differences(cluster, GATE_ALTER + GATE_FORCE + GATE_NAMED,
                     "ALTER POLICY, FORCE and NO FORCE ROW LEVEL SECURITY and policies whose expressions name their table")


def gate_differences(cluster: "rb.Cluster", statements: list[str], what: str) -> None:
    names = ("gate", "gate_m", "gate_f_plain", "gate_m_plain", "gate_start")
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE ROLE alice;\nCREATE ROLE bob;\nCREATE ROLE carol;\n" + "".join(GATE.format(t=name) for name in names))
    win5.enable_all(cluster, ("gate", "gate_m"))
    differences = twins.twin_differences(cluster, statements, (("gate", "gate_f_plain", "f"), ("gate_m", "gate_m_plain", None)))
    changed = cluster.ok(twins.CHANGED.format(now="gate_f_plain", start="gate_start"))
    rows_of_f = cluster.ok("SELECT to_jsonb(r) FROM gate_f_plain r ORDER BY id;")
    diff = cluster.run("SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'gate'::regclass ORDER BY (pk ->> 'id')::int;")
    if diff.error or diff.rows != changed:
        differences.append(f"diff of f for gate, called by a superuser after the statements: expected {changed!r}, got {outcome(diff)}")
    cluster.ok("SELECT rowbranch.create_branch('later', 'f');")
    for statement in GATE_LATER:
        expected = cluster.run(statement.format(t="gate_f_plain"))
        actual = cluster.run(statement.format(t="gate"), "later")
        if (expected.error, expected.rows) != (actual.error, actual.rows):
            differences.append(f"`{statement.format(t='gate')}` on a branch made from f after the statements: a plain table holding f's rows gives "
                               f"{outcome(expected)}, the enabled table {outcome(actual)}")
    merged = cluster.run("SELECT rowbranch.merge('f');")
    if merged.error or merged.rows != [[str(len(changed))]]:
        differences.append(f"merge of f by a superuser: expected {len(changed)} rows applied, got {outcome(merged)}")
    after = cluster.run("SELECT to_jsonb(r) FROM gate r ORDER BY id;")
    if after.error or after.rows != rows_of_f:
        differences.append(f"gate on main, read by a superuser after merging f: expected {rows_of_f!r}, got {outcome(after)}")
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {2 * len(statements) + len(GATE_LATER)} statements around {what}, "
              "run by the table's owner and read and written by two other roles, and in the diff and the merge of f by a superuser: "
              + "; ".join(differences))


def check_not_valid(cluster: "rb.Cluster") -> None:
    mirror = twins.apps.started(cluster, STOCKED)
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["1"]], "tables enabled before the statements run")
    mirror.write("f", "UPDATE {t} SET qty = -20 WHERE id = 2 RETURNING id;")
    mirror.ddl(ADD_NOT_VALID)
    mirror.ddl(ADD_NOT_VALID)
    for number, branch in enumerate(("main", "f", "g")):
        mirror.write(branch, f"INSERT INTO {{t}} VALUES ({10 + number}, 'neg', -1);")
        mirror.write(branch, "UPDATE {t} SET sku = sku || '!' WHERE id = 3 RETURNING id;")
        mirror.write(branch, f"INSERT INTO {{t}} VALUES ({20 + number}, 'pos', 5) RETURNING id;")
        mirror.write(branch, "INSERT INTO {t} VALUES (4, 'again', -4) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;")
    mirror.compare("after ADD CONSTRAINT ... NOT VALID and the writes it checks")
    mirror.ddl(VALIDATE)
    mirror.write("f", "UPDATE {t} SET qty = abs(qty) WHERE qty < 0 RETURNING id;")
    mirror.ddl(VALIDATE)
    mirror.merge("f")
    mirror.ddl(VALIDATE)
    mirror.write("g", "UPDATE {t} SET qty = 7 WHERE id = 3 RETURNING id;")
    mirror.ddl(VALIDATE)
    mirror.compare("before branch g is dropped")
    cluster.ok("SELECT rowbranch.drop_branch('g');")
    mirror.branches.remove("g")
    mirror.ddl(VALIDATE)
    mirror.ddl(VALIDATE)
    mirror.ddl("ALTER TABLE {t} VALIDATE CONSTRAINT no_such_check;")
    for branch in ("main", "f"):
        mirror.write(branch, "UPDATE {t} SET qty = -qty WHERE id = 1 RETURNING id;")
    mirror.branch("h", "f")
    mirror.write("h", "INSERT INTO {t} VALUES (30, 'h', -1);")
    mirror.write("h", "INSERT INTO {t} VALUES (31, 'h', 1) RETURNING id;")
    mirror.ddl("ALTER TABLE {t} DROP CONSTRAINT qty_pos;")
    mirror.write("h", "INSERT INTO {t} VALUES (32, 'h', -1) RETURNING id;")
    mirror.compare("at the end")
    mirror.finish("ADD CONSTRAINT ... CHECK ... NOT VALID, the writes it checks, VALIDATE CONSTRAINT while a branch or a base still breaks it and "
                  "after none does, and DROP CONSTRAINT")


def check_index_concurrently(cluster: "rb.Cluster") -> None:
    names = ("shelf", "shelf_m", "shelf_f_plain", "shelf_m_plain", "busy", "busy_plain")
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE ROLE keeper;\nCREATE ROLE other;\nGRANT USAGE ON SCHEMA rowbranch TO keeper;\n"
               "GRANT CREATE ON SCHEMA public TO keeper;\n"
               + "".join(SHELF.format(t=name) for name in names)
               + "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, code text);\n"
               "INSERT INTO items SELECT g, 'v' || g, 'c' || g FROM generate_series(1, 100000) g;\n")
    win5.enable_all(cluster, ("shelf", "shelf_m", "busy", "items"))
    cluster.ok("SELECT rowbranch.create_branch('g');")
    differences = twins.twin_differences(cluster, SHELF_STATEMENTS, (("shelf", "shelf_f_plain", "f"), ("shelf_m", "shelf_m_plain", None)))
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {2 * len(SHELF_STATEMENTS)} statements around CREATE INDEX "
              "CONCURRENTLY and DROP INDEX CONCURRENTLY: " + "; ".join(differences))

    cluster.ok("UPDATE items SET val = 'on-f' WHERE id = 500; INSERT INTO items VALUES (100001, 'new-f', 'cf');", "f")
    cluster.ok("VACUUM ANALYZE;")
    before = statistics.median(rb.timed(cluster, LOOKUPS, "f") for _ in range(3))
    cluster.ok("CREATE INDEX CONCURRENTLY items_val ON items (val);")
    cluster.ok("VACUUM ANALYZE;")
    after = statistics.median(rb.timed(cluster, LOOKUPS, "f") for _ in range(3))
    rb.expect_time(after * 5 <= before, f"20 lookups by val on f took {after:.1f} ms after CREATE INDEX CONCURRENTLY on that column against {before:.1f} ms "
                                   f"before (target: at most a fifth)")
    rb.expect_equal(cluster.ok("SELECT id FROM items WHERE val = 'on-f';", "f"), [["500"]], "a lookup on f through the index built concurrently")
    rb.expect_equal(cluster.ok("SELECT id FROM items WHERE val = 'on-f';"), [], "the same lookup on main")
    rb.expect_equal(cluster.ok("SELECT id FROM items WHERE val = 'v500';", "g"), [["500"]], "a lookup of the inherited value on g")
    cluster.ok("DROP INDEX CONCURRENTLY items_val;")
    rb.expect_equal(cluster.ok("SELECT id FROM items WHERE val = 'new-f';", "f"), [["100001"]], "a lookup on f after DROP INDEX CONCURRENTLY")

    expected = build_beside_writers(cluster, "busy_plain", "main")
    actual = build_beside_writers(cluster, "busy", "f")
    rb.expect_equal(actual, expected, "what three sessions saw on branch f (first the result of an INSERT sent while another session's open "
                    "transaction holds a row it inserted and CREATE INDEX CONCURRENTLY waits for it, with lock_timeout 2s; then whether the build was "
                    "still running when that INSERT returned; then how the build and the open transaction ended; then the rows), compared with a "
                    "plain table")


def build_beside_writers(cluster: "rb.Cluster", table: str, branch: str) -> list[str]:
    holder = cluster.background(f"BEGIN;\nINSERT INTO {table} VALUES (2000, 'held', 1);\nSELECT pg_sleep({HOLD_SECONDS});\nCOMMIT;\n", branch)
    time.sleep(1.5)
    builder = cluster.background(f"CREATE INDEX CONCURRENTLY {table}_busy_idx ON {table} (sku);\n", branch)
    time.sleep(1.5)
    writer = cluster.run(f"SET lock_timeout = '2s';\nINSERT INTO {table} VALUES (2001, 'free', 1) RETURNING id;", branch)
    building = builder.poll() is None
    built = builder.communicate(timeout=120)
    held = holder.communicate(timeout=120)
    rows = cluster.run(f"SELECT id FROM {table} WHERE sku IN ('held', 'free') ORDER BY id;", branch)
    dropped = cluster.run(f"DROP INDEX CONCURRENTLY {table}_busy_idx;", branch)
    return [f"writer: {outcome(writer)}", f"build still running: {building}", f"build exit {builder.returncode} {built[1].strip()[-200:]}",
            f"holder exit {holder.returncode} {held[1].strip()[-200:]}", f"rows: {outcome(rows)}", f"drop: {outcome(dropped)}"]


CHECKS = {
    "policy_changes": check_policy_changes,
    "index_concurrently": check_index_concurrently,
    "not_valid": check_not_valid,
}

if __name__ == "__main__":
    sys.exit(main())
