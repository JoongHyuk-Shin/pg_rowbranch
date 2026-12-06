import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb


OLD_CALL = os.environ.get("RB_OLD_CALL") == "1"


MERGED = ("CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, slot int4range, note text, EXCLUDE USING gist (slot WITH &&));\n"
          "CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop, note text);\n"
          "INSERT INTO shop SELECT k, k, int4range(k * 10, k * 10 + 5), 'n' FROM generate_series(1, 8) k;\n"
          "INSERT INTO shop_kids SELECT k, k, 'n' FROM generate_series(1, 4) k;\n"
          "CREATE EXTENSION pg_rowbranch;\nSELECT rowbranch.enable('shop');\nSELECT rowbranch.enable('shop_kids');\n"
          "SELECT rowbranch.create_branch('f');\n")
MERGED_ROWS = "SELECT 'shop', id, code, slot, note FROM shop ORDER BY id; SELECT 'shop_kids', id, pid, note FROM shop_kids ORDER BY id;"
MERGED_CASES = [
    ("the same value of a unique column inserted on both sides", "23505",
     "INSERT INTO shop VALUES (20, 100, int4range(200, 205), 'f');", "INSERT INTO shop VALUES (21, 100, int4range(210, 215), 'm');"),
    ("overlapping ranges under an exclusion constraint inserted on both sides", "23P01",
     "INSERT INTO shop VALUES (22, 122, int4range(300, 310), 'f');", "INSERT INTO shop VALUES (23, 123, int4range(305, 315), 'm');"),
    ("a referenced row deleted on f and a row that references it inserted on main", "23503",
     "DELETE FROM shop WHERE id = 5;", "INSERT INTO shop_kids VALUES (50, 5, 'm');"),
    ("a row that references shop 6 inserted on f and shop 6 deleted on main", "23503",
     "INSERT INTO shop_kids VALUES (60, 6, 'f');", "DELETE FROM shop WHERE id = 6;"),
    ("changes of different rows that break no constraint", None,
     "UPDATE shop SET note = 'f' WHERE id = 1; INSERT INTO shop_kids VALUES (70, 7, 'f');", "UPDATE shop SET note = 'm' WHERE id = 2;"),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_merge_from_constraints.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_merge_from_constraints(cluster: "rb.Cluster") -> None:
    problems: list[str] = []
    directions = [("main", "f")] if OLD_CALL else [("main", "f"), ("f", "main")]
    number = 0
    for what, wanted, on_f, on_main in MERGED_CASES:
        for session, other in directions:
            number += 1
            cluster.env["PGDATABASE"] = "postgres"
            cluster.ok(f"CREATE DATABASE merged{number};")
            cluster.env["PGDATABASE"] = f"merged{number}"
            cluster.ok(MERGED)
            cluster.ok(on_f, "f")
            cluster.ok(on_main, "main")
            problems += merged_case(cluster, what, wanted, session, other)
    print(f"{len(problems)} problem(s) in {number} merges")
    rb.expect(not problems, f"{len(problems)} problem(s) in {number} merges whose result would break a constraint or breaks none (shop has a "
              "primary key, a unique column code and an exclusion constraint on slot; shop_kids.pid references shop.id; both enabled; f is "
              "a branch of main):\n" + "\n".join(f"- {problem}" for problem in problems))


def merged_case(cluster: "rb.Cluster", what: str, wanted: str | None, session: str, other: str) -> list[str]:
    call = f"SELECT rowbranch.merge('{other}');" if OLD_CALL else f"SELECT rowbranch.merge_from('{other}');"
    where = f"{what}; a session on {session} runs `{call}`"
    before = {branch: cluster.ok(MERGED_ROWS, branch) for branch in ("main", "f")}
    merged = cluster.run(call, session)
    after = {branch: cluster.ok(MERGED_ROWS, branch) for branch in ("main", "f")}
    print(f"{where}: error {merged.error}, result {merged.rows}")
    if merged.error != wanted:
        return [f"{where}: SQLSTATE {merged.error}, expected {wanted or 'no error'}"]
    if wanted is not None:
        return [f"{where}: refused with {wanted}, but the rows of {branch} changed" for branch in ("main", "f") if after[branch] != before[branch]]
    found: list[str] = []
    union = sorted(set(map(tuple, before["main"])) | set(map(tuple, before["f"])))
    changed = [row for row in union if not (row[0] == "shop" and row[1] in ("1", "2") and row[4] == "n")]
    if sorted(map(tuple, after[session])) != changed:
        found.append(f"{where}: {session} then holds {after[session]!r}, expected the rows of both sides' changes, {changed!r}")
    if not OLD_CALL and after[other] != before[other]:
        found.append(f"{where}: the rows of {other}, the branch merged from, changed")
    return found


CHECKS = {
    "merge_from_constraints": check_merge_from_constraints,
}


if __name__ == "__main__":
    sys.exit(main())
