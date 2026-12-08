import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_races as races


PLAIN = os.environ.get("RB_PLAIN") == "1"


def pair(cluster: "rb.Cluster", differences: list[str], branch: str, kind: str, key: str, first: str, late: str, read: str) -> None:
    before = len(differences)
    first, late, read = (text.replace("{k}", key) for text in (first, late, read))
    try:
        races.compare_race(cluster, differences, branch, "shop", "twin", first, late, read)
    except rb.CheckFailure as failure:
        differences.append(f"first `{first.replace('{t}', 'shop')}`, then `{late.replace('{t}', 'shop')}` on {branch}: {str(failure)[:300]}")
    if len(differences) > before:
        differences[-1] = f"{kind}: {differences[-1]}"
