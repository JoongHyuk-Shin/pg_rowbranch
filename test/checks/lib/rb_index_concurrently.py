import statistics
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_apps as apps
import rb_inserts as inserts
import rb_twins as twins


outcome = apps.outcome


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
HOLD_SECONDS = 6
LOOKUPS = ("DO $$ DECLARE n bigint; BEGIN FOR k IN 1..20 LOOP SELECT count(*) INTO n FROM items WHERE val = 'v' || (k * 4001); "
           "END LOOP; END $$")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_index_concurrently.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_index_concurrently(cluster: "rb.Cluster") -> None:
    names = ("shelf", "shelf_m", "shelf_f_plain", "shelf_m_plain", "busy", "busy_plain")
    cluster.ok("CREATE EXTENSION pg_rowbranch;\nCREATE ROLE keeper;\nCREATE ROLE other;\nGRANT USAGE ON SCHEMA rowbranch TO keeper;\n"
               "GRANT CREATE ON SCHEMA public TO keeper;\n"
               + "".join(SHELF.format(t=name) for name in names)
               + "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, code text);\n"
               "INSERT INTO items SELECT g, 'v' || g, 'c' || g FROM generate_series(1, 100000) g;\n")
    inserts.enable_all(cluster, ("shelf", "shelf_m", "busy", "items"))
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
    "index_concurrently": check_index_concurrently,
}

if __name__ == "__main__":
    sys.exit(main())
