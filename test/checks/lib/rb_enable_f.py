import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_flat_twin as flat_twin


PLAIN = os.environ.get("RB_PLAIN") == "1"


def enable(cluster: "rb.Cluster", tables: list[str]) -> None:
    if PLAIN:
        cluster.ok("CREATE EXTENSION pg_rowbranch;\nSELECT rowbranch.create_branch('f');")
        return
    flat_twin.enable(cluster, tables, ["f"])
