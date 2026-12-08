import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_deferred_child as deferred_child
import rb_enable_f as enable_f
import rb_flat_twin as flat_twin
import rb_inserts as inserts


SLICE = 300
FIRST_KEY = 501
KEYED_DELETE_LIMIT = 6.0
TOTALS = re.compile(r"^(?:totals|summary): (\d+)", re.M)


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_keyed_delete_work.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    library, check = CHECKS[name]
    flat_twin.PLAIN = deferred_child.PLAIN
    enable_f.PLAIN = deferred_child.PLAIN
    cluster = library.Cluster(with_extension=True)
    try:
        cluster.open()
        check(cluster)
    except rb.CheckFailure as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_keyed_delete_work(cluster: "rb.Cluster") -> None:
    inserts.prepare(cluster)
    database = cluster.ok("SELECT current_database();")[0][0]
    cluster.tool("pg_ctl", "-D", str(cluster.data_dir), "-m", "fast", "-w", "stop")
    try:
        counts = {name: instructions(cluster, database, name, table) for name, table in (("plain", "items_p"), ("main", "items"))}
    finally:
        cluster.start()
    left = f"SELECT count(*) FROM {{table}} WHERE id BETWEEN {FIRST_KEY} AND {FIRST_KEY + SLICE - 1};"
    for table, branch, expected, what in (("items_p", None, "0", "the plain table"), ("items", None, "0", "main"), ("items", "f", str(SLICE), "f")):
        rb.expect_equal(cluster.ok(left.format(table=table), branch), [[expected]], f"rows left on {what} with the keys of the counted statements")
    ratio = counts["main"] / counts["plain"]
    print(f"{SLICE} DELETE statements by primary key in one single-user backend, table of {inserts.ROWS} rows right after VACUUM ANALYZE, "
          f"instructions inside exec_simple_query by callgrind: main {counts['main']}, plain table {counts['plain']}, {ratio:.3f} times")
    rb.expect(ratio <= KEYED_DELETE_LIMIT,
                   f"{SLICE} DELETE statements by primary key on main, each of a row nobody wrote since branch f was made, run "
                   f"{counts['main']} instructions inside exec_simple_query against {counts['plain']} for the same statements on a plain "
                   f"table ({ratio:.3f} times; at most {KEYED_DELETE_LIMIT} times)")


def instructions(cluster: "rb.Cluster", database: str, name: str, table: str) -> int:
    out = cluster.root / f"callgrind-{name}.out"
    script = "".join(f"DELETE FROM {table} WHERE id = {key};\n\n" for key in range(FIRST_KEY, FIRST_KEY + SLICE))
    done = subprocess.run(["valgrind", "--tool=callgrind", "--toggle-collect=exec_simple_query",
                           "--toggle-collect=exec_simple_query.lto_priv.?", f"--callgrind-out-file={out}",
                           "postgres", "--single", "-j", "-D", str(cluster.data_dir), database],
                          input=script, env=cluster.env, capture_output=True, text=True, timeout=1200)
    text = done.stdout + done.stderr
    rb.expect(done.returncode == 0 and "ERROR:" not in text and "FATAL:" not in text,
                   f"callgrind run of the statements on {name} failed: {text[-1500:]}")
    found = TOTALS.findall(out.read_text())
    rb.expect(bool(found), f"callgrind wrote no total for the statements on {name}")
    return int(found[-1])


CHECKS = {
    "keyed_delete_work": (rb, check_keyed_delete_work),
}


if __name__ == "__main__":
    sys.exit(main())
