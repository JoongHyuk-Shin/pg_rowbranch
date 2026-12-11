import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb


MEASURED = ("the tree of 2026-11-26 on PostgreSQL 18 (REL_18_STABLE, 8 kB pages, built with --enable-debug --enable-cassert) "
            "under WSL2 on an Intel Core Ultra 7 255H; the same bytes in every run there")
AIM = "README.md, Performance: storage does not get worse than it was on 2026-11-26"
STATES = {
    "built": "20,000 rows, branch f made",
    "updated": "three updates of every row on f and on the plain table",
    "branches": "twenty more branches, each with 100 rows updated",
    "written": "2,000 rows inserted and 2,000 deleted on one of them",
    "merged": "f merged into main",
    "dropped": "every branch dropped",
}
BRANCHED_BYTES = {"built": 3244032, "updated": 6684672, "branches": 6971392, "written": 7561216, "merged": 10272768, "dropped": 8888320}
PLAIN_BYTES = {"built": 1400832, "updated": 4579328, "branches": 4579328, "written": 4579328, "merged": 4579328, "dropped": 4579328}
TABLE = "CREATE TABLE {name} (id int PRIMARY KEY, val text NOT NULL);\n"
BRANCHED = "c.oid >= 16384 AND c.relkind IN ('r', 'm', 'S', 'p') AND c.oid <> 'public.plain'::regclass"
SIZES = ("SELECT 'S', '{state}', (SELECT sum(pg_total_relation_size(c.oid)) FROM pg_class c WHERE " + BRANCHED + "), "
         "pg_total_relation_size('public.plain');\n")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_storage_size.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    cluster = rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[name](cluster)
    except rb.CheckFailure as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_storage_size(cluster: "rb.Cluster") -> None:
    cluster.ok("ALTER SYSTEM SET autovacuum = off;\nSELECT pg_reload_conf();")
    found = {row[1]: (int(row[2]), int(row[3])) for row in cluster.ok(history()) if row[0] == "S"}
    rb.expect_equal(sorted(found), sorted(STATES), "the states whose sizes were read")
    print(f"storage limit ({AIM}): in each state every relation the extension and enable() keep for the table, by "
          f"pg_total_relation_size, against a plain table that received the same rows, at most the ratio of {MEASURED}")
    worse = []
    for state, what in STATES.items():
        branched, plain = found[state]
        limit = BRANCHED_BYTES[state] / PLAIN_BYTES[state]
        print(f"{state} ({what}): {branched} bytes against {plain} bytes of the plain table, {branched / plain:.4f} times; "
              f"limit {limit:.4f} times ({BRANCHED_BYTES[state]} against {PLAIN_BYTES[state]} bytes)")
        if branched * PLAIN_BYTES[state] > BRANCHED_BYTES[state] * plain:
            worse.append(f"{state}: {branched / plain:.4f} times the plain table ({branched} against {plain} bytes), limit {limit:.4f}")
    rb.expect(not worse, "the branched table takes more room against a plain table than it did on 2026-11-26: " + "; ".join(worse))


def history() -> str:
    script = ("CREATE EXTENSION pg_rowbranch;\n" + TABLE.format(name="items") + "SELECT rowbranch.enable('items');\n"
              "INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 20000) g;\n" + TABLE.format(name="plain")
              + "INSERT INTO plain SELECT g, 'v' || g FROM generate_series(1, 20000) g;\n"
              "SELECT rowbranch.create_branch('f');\nVACUUM ANALYZE;\n" + SIZES.format(state="built"))
    for _ in range(3):
        script += "SET rowbranch.branch = 'f';\nUPDATE items SET val = val || 'x';\nRESET rowbranch.branch;\nUPDATE plain SET val = val || 'x';\n"
    script += "VACUUM ANALYZE;\n" + SIZES.format(state="updated")
    for k in range(20):
        script += (f"SELECT rowbranch.create_branch('b{k}');\nSET rowbranch.branch = 'b{k}';\n"
                   "UPDATE items SET val = val || 'y' WHERE id <= 100;\nRESET rowbranch.branch;\n")
    script += "VACUUM ANALYZE;\n" + SIZES.format(state="branches")
    script += ("SET rowbranch.branch = 'b0';\nINSERT INTO items SELECT g, 'n' || g FROM generate_series(20001, 22000) g;\n"
               "DELETE FROM items WHERE id BETWEEN 18001 AND 20000;\nRESET rowbranch.branch;\n"
               "VACUUM ANALYZE;\n" + SIZES.format(state="written"))
    script += "SELECT 'M', rowbranch.merge('f');\nVACUUM ANALYZE;\n" + SIZES.format(state="merged")
    script += "".join(f"SELECT rowbranch.drop_branch('b{k}');\n" for k in range(20))
    script += "SELECT rowbranch.drop_branch('f');\nVACUUM ANALYZE;\n" + SIZES.format(state="dropped")
    return script


CHECKS = {
    "storage_size": check_storage_size,
}


if __name__ == "__main__":
    sys.exit(main())
