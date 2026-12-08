import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_single_rows as single_rows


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
        print(f"usage: rb_current_of.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_current_of(cluster: "rb.Cluster") -> None:
    family = single_rows.Family(cluster, ["jobs"], JOBS, JOB_ROWS)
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


CHECKS = {
    "current_of": check_current_of,
}


if __name__ == "__main__":
    sys.exit(main())
