import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_apps as apps


outcome = apps.outcome


def twin_differences(cluster: "rb.Cluster", statements: list[str], pairs: tuple[tuple[str, str, str | None], ...]) -> list[str]:
    differences: list[str] = []
    for table, plain, branch in pairs:
        for statement in statements:
            expected = cluster.run(statement.format(t=plain))
            actual = cluster.run(statement.format(t=table), branch)
            if (expected.error, sorted(expected.rows)) != (actual.error, sorted(actual.rows)):
                differences.append(f"`{statement.format(t=table)}` on {branch or 'main'}: a plain table gives {outcome(expected)}, "
                                   f"the enabled table {outcome(actual)}")
    return differences
