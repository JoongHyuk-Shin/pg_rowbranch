import importlib.util
import statistics
import sys
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


tables = load("rb_tables")
rb = tables.rb

ROUNDS = 5
FULL = "a full scan of 200,000 rows"
KEYED = "2,000 lookups by primary key"
INDEXED = "200 lookups through an index made before enable()"
RANGE = "a range of 10,001 keys"
SHAPES = {
    FULL: "SELECT count(*), sum(length(val)) FROM {t}",
    KEYED: "DO $$ DECLARE v text; BEGIN FOR k IN 1..2000 LOOP SELECT val INTO v FROM {t} WHERE id = k * 97; END LOOP; END $$",
    INDEXED: "DO $$ DECLARE n bigint; BEGIN FOR k IN 1..200 LOOP SELECT sum(length(val)) INTO n FROM {t} WHERE grp = k; END LOOP; END $$",
    RANGE: "SELECT sum(length(val)) FROM {t} WHERE id BETWEEN 50000 AND 60000",
}
ANSWERS = (
    "SELECT count(*), sum(length(val)), sum(id::bigint), md5(string_agg(val, ',' ORDER BY id)) FROM {t};",
    "SELECT id, val, grp FROM {t} WHERE id IN (97, 100, 101, 102, 150, 194000, 199999, 200500, 300007) ORDER BY id;",
    "SELECT count(*), sum(length(val)), min(id), max(id) FROM {t} WHERE grp = 100;",
    "SELECT count(*), sum(length(val)) FROM {t} WHERE id BETWEEN 50000 AND 60000;",
)
MAIN_LIMITS = {FULL: 6.0, KEYED: 8.0, INDEXED: 4.0, RANGE: 4.0}
BRANCH_LIMITS = {FULL: 12.0, KEYED: 15.0, INDEXED: 8.0, RANGE: 6.0}


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_reads.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_read_main(cluster: "rb.Cluster") -> None:
    setup_reads(cluster)
    same_answers(cluster, None, "plain_main")
    same_answers(cluster, "f", "plain_f")
    within(cluster, None, "plain_main", MAIN_LIMITS)


def check_read_branch(cluster: "rb.Cluster") -> None:
    setup_reads(cluster)
    same_answers(cluster, None, "plain_main")
    same_answers(cluster, "f", "plain_f")
    same_answers(cluster, "h", "plain_h")
    within(cluster, None, "plain_main", MAIN_LIMITS)
    within(cluster, "f", "plain_f", BRANCH_LIMITS)
    within(cluster, "h", "plain_h", {})


def setup_reads(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n"
               "CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, grp int NOT NULL);\n"
               "CREATE INDEX items_grp ON items (grp);\n"
               "INSERT INTO items SELECT g, 'v' || g, g % 1000 FROM generate_series(1, 200000) g;\n"
               + plain_copy("plain_main", "items") +
               "SELECT rowbranch.enable('items');\nSELECT rowbranch.create_branch('f');\n" + plain_copy("plain_f", "plain_main"))
    write(cluster, "f", "plain_f", "UPDATE {t} SET val = val || '-f' WHERE id % 10 = 0;\n"
                                   "DELETE FROM {t} WHERE id BETWEEN 100 AND 1099 AND id % 10 = 1;\n"
                                   "INSERT INTO {t} SELECT g, 'new' || g, g % 1000 FROM generate_series(200001, 201000) g;")
    write(cluster, None, "plain_main", "UPDATE {t} SET val = val || '-m' WHERE id % 20 = 2;\n"
                                       "DELETE FROM {t} WHERE id BETWEEN 190000 AND 199999 AND id % 10 = 3;\n"
                                       "INSERT INTO {t} SELECT g, 'main' || g, g % 1000 FROM generate_series(300001, 301000) g;")
    cluster.ok("SELECT rowbranch.create_branch('g', 'f');\nSELECT rowbranch.create_branch('h', 'g');\n" + plain_copy("plain_h", "plain_f"))
    cluster.ok("UPDATE items SET val = val || '-g' WHERE id % 10 = 4; DELETE FROM items WHERE id % 1000 = 150;", "g")
    write(cluster, "h", "plain_h", "UPDATE {t} SET val = val || '-h' WHERE id % 50 = 5;\nDELETE FROM {t} WHERE id BETWEEN 2000 AND 2999 AND id % 10 = 6;\n"
                                   "INSERT INTO {t} SELECT g, 'h' || g, g % 1000 FROM generate_series(400001, 400500) g;")
    cluster.ok("VACUUM ANALYZE;")


def plain_copy(name: str, source: str) -> str:
    return (f"CREATE TABLE {name} (id int PRIMARY KEY, val text NOT NULL, grp int NOT NULL);\n"
            f"INSERT INTO {name} SELECT id, val, grp FROM {source};\nCREATE INDEX {name}_grp ON {name} (grp);\n")


def write(cluster: "rb.Cluster", branch: str | None, mirror: str, sql: str) -> None:
    cluster.ok(sql.format(t="items"), branch)
    cluster.ok(sql.format(t=mirror))


def same_answers(cluster: "rb.Cluster", branch: str | None, mirror: str) -> None:
    for query in ANSWERS:
        rb.expect_equal(cluster.ok(query.format(t="items"), branch), cluster.ok(query.format(t=mirror)),
                        f"`{query.format(t='items')}` on {branch or 'main'}, compared with a plain table holding the same rows")


def within(cluster: "rb.Cluster", branch: str | None, mirror: str, limits: dict[str, float]) -> None:
    where = branch or "main"
    slow = []
    for shape, sql in SHAPES.items():
        plain_times, branch_times = [], []
        for _ in range(ROUNDS):
            plain_times.append(rb.timed(cluster, sql.format(t=mirror)))
            branch_times.append(rb.timed(cluster, sql.format(t="items"), branch))
        plain, branched = statistics.median(plain_times), statistics.median(branch_times)
        limit = limits.get(shape)
        print(f"{where}: {shape}: {branched:.1f} ms against {plain:.1f} ms on a plain table ({branched / plain:.1f} times, "
              + (f"limit {limit:g})" if limit else "no limit set)"))
        if limit and branched > limit * plain:
            slow.append(f"{shape} took {branched:.1f} ms against {plain:.1f} ms on a plain table holding the same rows "
                        f"(target: at most {limit:g} times)")
    rb.expect_time(not slow, f"reads on {where}: " + "; ".join(slow))


CHECKS = {
    "read_main": check_read_main,
    "read_branch": check_read_branch,
}


if __name__ == "__main__":
    sys.exit(main())
