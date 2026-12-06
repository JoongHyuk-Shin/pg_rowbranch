import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_gaps as gaps


def hold(cluster: "rb.Cluster", branch: str, sql: str) -> tuple[tuple, str]:
    tag = f"held-{time.monotonic_ns()}"
    gate = cluster.background(gaps.tagged(f"gate-{tag}", "SELECT pg_advisory_lock(1);\nSELECT pg_sleep(600);\n"), "main")
    gaps.must_wait_for(cluster, gaps.parked(f"gate-{tag}"), "the gate session")
    holder = cluster.background(gaps.tagged(tag, f"BEGIN;\n{sql}\nSELECT pg_advisory_lock(1);\nCOMMIT;\n"), branch)
    gaps.must_wait_for(cluster, in_place(tag), f"the session on {branch} to hold `{sql}` uncommitted")
    return (gate, holder), tag


def in_place(tag: str) -> str:
    return f"application_name = '{tag}' AND wait_event_type = 'Lock' AND wait_event = 'advisory'"


def as_role(role: str, sql: str) -> str:
    return f"SET SESSION AUTHORIZATION {role};\n{sql}"
