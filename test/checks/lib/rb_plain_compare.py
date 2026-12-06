import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb


def same_as_plain(cluster: "rb.Cluster", differences: list[str], statement: str, plain: str, branch: str | None) -> None:
    expected = cluster.run(statement.format(t=plain))
    actual = cluster.run(statement.format(t="shop"), branch)
    if (expected.error, expected.rows) != (actual.error, actual.rows):
        differences.append(f"`{statement.format(t='shop')}` on {branch or 'main'}: a plain table gives {expected.error or expected.rows!r}, "
                           f"shop {actual.error or actual.rows!r}")
