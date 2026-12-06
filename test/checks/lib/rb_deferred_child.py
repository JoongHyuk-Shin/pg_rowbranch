import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_enable_f as enable_f
import rb_flat_twin as flat_twin
import rb_plain_compare as plain_compare


PLAIN = os.environ.get("RB_PLAIN") == "1"


DEFERRED = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int);\n"
            "INSERT INTO {t} SELECT k, 5 FROM generate_series(1, 100) k;\n"
            "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t} DEFERRABLE INITIALLY DEFERRED);\n"
            "INSERT INTO {t}_kids SELECT k, k FROM generate_series(1, 100) k;\n")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_deferred_child.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    lib, check = CHECKS[name]
    flat_twin.PLAIN = PLAIN
    enable_f.PLAIN = PLAIN
    cluster = lib.Cluster(with_extension=True)
    try:
        cluster.open()
        check(cluster)
    except rb.JudgeFailure as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def deferred_scripts(base: int) -> list[str]:
    gone, kept, moved, late, now, then = (base + offset for offset in range(1, 7))
    return [
        f"BEGIN; DELETE FROM {{t}} WHERE id = {gone} RETURNING id; DELETE FROM {{t}}_kids WHERE id = {gone} RETURNING id; COMMIT;",
        f"BEGIN; DELETE FROM {{t}} WHERE id = {kept} RETURNING id; COMMIT;",
        f"BEGIN; UPDATE {{t}} SET id = {moved + 500} WHERE id = {moved} RETURNING id; "
        f"UPDATE {{t}}_kids SET pid = {moved + 500} WHERE id = {moved} RETURNING pid; COMMIT;",
        f"BEGIN; INSERT INTO {{t}}_kids VALUES ({late + 300}, {late + 300}) RETURNING id; "
        f"INSERT INTO {{t}} VALUES ({late + 300}, 5) RETURNING id; COMMIT;",
        f"BEGIN; SET CONSTRAINTS ALL IMMEDIATE; DELETE FROM {{t}} WHERE id = {now} RETURNING id; COMMIT;",
        f"BEGIN; DELETE FROM {{t}} WHERE id = {then} RETURNING id; SET CONSTRAINTS ALL IMMEDIATE; COMMIT;",
        "SELECT id FROM {t} ORDER BY id;",
        "SELECT id, pid FROM {t}_kids ORDER BY id;",
    ]


def check_deferred_plain_child(cluster: "rb.Cluster") -> None:
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + DEFERRED.format(t="shop") + DEFERRED.format(t="twin")
               + ("" if PLAIN else "SELECT rowbranch.enable('shop');\n"))
    differences: list[str] = []
    for statement in deferred_scripts(10):
        plain_compare.same_as_plain(cluster, differences, statement, "twin", None)
    alone = len(differences)
    cluster.ok("SELECT rowbranch.create_branch('f');")
    for statement in deferred_scripts(40):
        plain_compare.same_as_plain(cluster, differences, statement, "twin", None)
    print(f"{alone} differences while main is the only branch, {len(differences) - alone} with branch f beside it")
    rb.expect(not differences, f"{len(differences)} differences from plain tables in transactions on main (shop is enabled; the plain "
                   "table shop_kids has pid int REFERENCES shop DEFERRABLE INITIALLY DEFERRED and one row for each row of shop; twin and "
                   f"twin_kids are plain tables of the same definition; the first {alone} are from before branch f was made, the others "
                   "from statements on main with f beside it): " + "; ".join(differences))


CHECKS = {
    "deferred_plain_child": (rb, check_deferred_plain_child),
}


if __name__ == "__main__":
    sys.exit(main())
