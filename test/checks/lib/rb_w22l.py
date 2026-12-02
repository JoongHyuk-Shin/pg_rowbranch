import importlib.util
import re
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


w22 = load("rb_w22")
mon = load("rb_mon")
w22k = load("rb_w22k")
rb = w22.rb
win5 = mon.win5
w22g = w22k.w22g

QUALIFIED = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int, note text);\n"
             "INSERT INTO {t} SELECT k, k, 'n' || k FROM generate_series(1, 60) k;\n")
QUALIFIED_STATEMENTS = [
    "UPDATE public.{t} SET note = public.{t}.note || 'q' WHERE id = 1 OR id = 2;",
    "UPDATE public.{t} SET qty = public.{t}.qty + 1 WHERE public.{t}.id = 3 RETURNING public.{t}.id, public.{t}.qty;",
    "UPDATE {t} SET note = {t}.note || 'r' WHERE {t}.id = 5 RETURNING {t}.note;",
    "DELETE FROM public.{t} WHERE public.{t}.id = 4 RETURNING public.{t}.note;",
    "INSERT INTO public.{t} VALUES (70, 1, 'new') RETURNING public.{t}.id, public.{t}.note;",
    "INSERT INTO public.{t} VALUES (6, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = public.{t}.qty + EXCLUDED.qty RETURNING qty;",
    "UPDATE public.{t} SET qty = v.x FROM (VALUES (7, 70)) v(k, x) WHERE public.{t}.id = v.k RETURNING public.{t}.qty;",
    "DELETE FROM public.{t} USING (VALUES (8)) v(k) WHERE public.{t}.id = v.k RETURNING public.{t}.id;",
    "MERGE INTO public.{t} USING (VALUES (9, 1)) v(k, x) ON public.{t}.id = v.k WHEN MATCHED THEN UPDATE SET qty = public.{t}.qty + v.x;",
    "SELECT public.{t}.id, public.{t}.note FROM public.{t} WHERE public.{t}.id < 4 ORDER BY 1;",
    "SELECT id, qty, note FROM {t} WHERE id < 12 OR id > 59 ORDER BY id;",
]

SLICE = 300
FIRST_KEY = 501
KEYED_DELETE_LIMIT = 6.0
TOTALS = re.compile(r"^(?:totals|summary): (\d+)", re.M)


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w22l.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    library, check = CHECKS[name]
    w22.sun2.PLAIN = w22.PLAIN
    w22.w21.PLAIN = w22.PLAIN
    w22k.w22d.sun2.PLAIN = w22k.PLAIN
    w22k.w22d.w21.PLAIN = w22k.PLAIN
    cluster = library.Cluster(with_extension=True)
    try:
        cluster.open()
        check(cluster)
    except (rb.JudgeFailure, win5.rb.JudgeFailure, w22g.rb.JudgeFailure) as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_qualified_names(cluster: "rb.Cluster") -> None:
    differences = w22.side_by_side(cluster, QUALIFIED, [""], QUALIFIED_STATEMENTS, "")
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {2 * len(QUALIFIED_STATEMENTS)} statements that name "
              "a column through the name of the table (public.shop.note or shop.note; shop is the enabled table, each statement runs on "
              "main and on branch f): " + "; ".join(differences))


def check_deferred_plain_child(cluster: "w22g.rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + w22k.DEFERRED.format(t="shop") + w22k.DEFERRED.format(t="twin")
               + ("" if w22k.PLAIN else "SELECT rowbranch.enable('shop');\n"))
    differences: list[str] = []
    for statement in w22k.deferred_scripts(10):
        w22g.same_as_plain(cluster, differences, statement, "twin", None)
    alone = len(differences)
    cluster.ok("SELECT rowbranch.create_branch('f');")
    for statement in beside_branch_scripts(40):
        w22g.same_as_plain(cluster, differences, statement, "twin", None)
    print(f"{alone} differences while main is the only branch, {len(differences) - alone} with branch f beside it")
    w22g.rb.expect(not differences, f"{len(differences)} differences from plain tables in transactions on main (shop is enabled; the plain "
                   "table shop_kids has pid int REFERENCES shop DEFERRABLE INITIALLY DEFERRED and one row for each row of shop; twin and "
                   f"twin_kids are plain tables of the same definition; the first {alone} are from before branch f was made, the others "
                   "from statements on main with f beside it, in which every row of shop_kids ends on a key that main and f both hold): "
                   + "; ".join(differences))


def beside_branch_scripts(base: int) -> list[str]:
    scripts = w22k.deferred_scripts(base)
    moved, late, other, spare = base + 3, base + 4, base + 7, base + 8
    scripts[2] = (f"BEGIN; DELETE FROM {{t}} WHERE id = {moved} RETURNING id; "
                  f"UPDATE {{t}}_kids SET pid = {other} WHERE id = {moved} RETURNING pid; COMMIT;")
    scripts[3] = (f"BEGIN; INSERT INTO {{t}}_kids VALUES ({late + 300}, 999) RETURNING id; "
                  f"UPDATE {{t}}_kids SET pid = {spare} WHERE id = {late + 300} RETURNING pid; COMMIT;")
    return scripts


def check_keyed_delete_work(cluster: "win5.rb.Cluster") -> None:
    win5.prepare(cluster)
    database = cluster.ok("SELECT current_database();")[0][0]
    cluster.tool("pg_ctl", "-D", str(cluster.data_dir), "-m", "fast", "-w", "stop")
    try:
        counts = {name: instructions(cluster, database, name, table) for name, table in (("plain", "items_p"), ("main", "items"))}
    finally:
        cluster.start()
    left = f"SELECT count(*) FROM {{table}} WHERE id BETWEEN {FIRST_KEY} AND {FIRST_KEY + SLICE - 1};"
    for table, branch, expected, what in (("items_p", None, "0", "the plain table"), ("items", None, "0", "main"), ("items", "f", str(SLICE), "f")):
        win5.rb.expect_equal(cluster.ok(left.format(table=table), branch), [[expected]], f"rows left on {what} with the keys of the counted statements")
    ratio = counts["main"] / counts["plain"]
    print(f"{SLICE} DELETE statements by primary key in one single-user backend, table of {win5.ROWS} rows right after VACUUM ANALYZE, "
          f"instructions inside exec_simple_query by callgrind: main {counts['main']}, plain table {counts['plain']}, {ratio:.3f} times")
    win5.rb.expect(ratio <= KEYED_DELETE_LIMIT,
                   f"{SLICE} DELETE statements by primary key on main, each of a row nobody wrote since branch f was made, run "
                   f"{counts['main']} instructions inside exec_simple_query against {counts['plain']} for the same statements on a plain "
                   f"table ({ratio:.3f} times; at most {KEYED_DELETE_LIMIT} times)")


def instructions(cluster: "win5.rb.Cluster", database: str, name: str, table: str) -> int:
    out = cluster.root / f"callgrind-{name}.out"
    script = "".join(f"DELETE FROM {table} WHERE id = {key};\n\n" for key in range(FIRST_KEY, FIRST_KEY + SLICE))
    done = subprocess.run(["valgrind", "--tool=callgrind", "--toggle-collect=exec_simple_query", f"--callgrind-out-file={out}",
                           "postgres", "--single", "-j", "-D", str(cluster.data_dir), database],
                          input=script, env=cluster.env, capture_output=True, text=True, timeout=1200)
    text = done.stdout + done.stderr
    win5.rb.expect(done.returncode == 0 and "ERROR:" not in text and "FATAL:" not in text,
                   f"callgrind run of the statements on {name} failed: {text[-1500:]}")
    found = TOTALS.findall(out.read_text())
    win5.rb.expect(bool(found), f"callgrind wrote no total for the statements on {name}")
    return int(found[-1])


CHECKS = {
    "qualified_names": (rb, check_qualified_names),
    "keyed_delete_work": (win5.rb, check_keyed_delete_work),
    "deferred_plain_child": (w22g.rb, check_deferred_plain_child),
}


if __name__ == "__main__":
    sys.exit(main())
