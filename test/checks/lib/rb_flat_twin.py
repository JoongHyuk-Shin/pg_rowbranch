import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_apps as apps


PLAIN = False


def enable(cluster: "rb.Cluster", tables: list[str], branches: list[str]) -> None:
    if PLAIN:
        return
    cluster.ok("CREATE EXTENSION pg_rowbranch;\n" + "".join(f"SELECT rowbranch.enable('{table}');\n" for table in tables))
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [[str(len(tables))]], "enabled tables")
    cluster.ok("".join(f"SELECT rowbranch.create_branch('{branch}');\n" for branch in branches))


def flat_twin(cluster: "rb.Cluster", common: str, setup: str, suffixes: list[str], statements: list[tuple[str | None, str]], on_f: int, what: str) -> None:
    cluster.ok(common + setup.format(t="shop") + setup.format(t="twin"))
    enable(cluster, [f"shop{suffix}" for suffix in suffixes], ["f"])
    differences = []
    for branch, statement in statements:
        expected = cluster.run(statement.format(t="twin"))
        actual = cluster.run(statement.format(t="shop"), branch)
        wanted = [[cell.replace("twin", "shop") for cell in row] for row in expected.rows]
        if (expected.error, wanted) != (actual.error, actual.rows):
            differences.append(f"`{statement.format(t='shop')}` on {branch or 'main'}: a plain table gives {expected.error or wanted!r}, "
                               f"the enabled table {apps.outcome(actual)}")
    rb.expect_equal(len([branch for branch, _ in statements if branch == "f"]), on_f, "statements that ran on branch f")
    if not PLAIN:
        merged = cluster.run("SELECT rowbranch.merge('f');")
        if merged.error:
            differences.append(f"rowbranch.merge('f') at the end: {merged.error}")
    for suffix in suffixes:
        expected = cluster.ok(f"SELECT to_jsonb(r) FROM twin{suffix} r ORDER BY id;")
        actual = cluster.run(f"SELECT to_jsonb(r) FROM shop{suffix} r ORDER BY id;")
        wanted = [[cell.replace("twin", "shop") for cell in row] for row in expected]
        if actual.error or actual.rows != wanted:
            differences.append(f"rows of shop{suffix} on main after f was merged at the end: expected {wanted!r}, got {apps.outcome(actual)}")
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {len(statements)} {what} and the rows at the end (shop is the enabled "
              "table; statements marked f ran on branch f, which is merged into main before the last comparison): " + "; ".join(differences))
