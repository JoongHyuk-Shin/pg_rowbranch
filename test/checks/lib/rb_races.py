import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_gaps as gaps
import rb_tables as tables


def compare_race(cluster: "rb.Cluster", differences: list[str], branch: str, table: str, plain: str, first: str, second: str, read: str) -> None:
    expected = raced(cluster, "main", first.replace("{t}", plain), second.replace("{t}", plain), read.replace("{t}", plain))
    actual = raced(cluster, branch, first.replace("{t}", table), second.replace("{t}", table), read.replace("{t}", table))
    if expected != actual:
        differences.append(f"first `{first.replace('{t}', table)}`, then `{second.replace('{t}', table)}` on {branch}: "
                           f"a plain table gives {expected!r}, the enabled table {actual!r}")


def raced(cluster: "rb.Cluster", branch: str, first: str, second: str, read: str) -> dict[str, object]:
    sessions, tag = tables.hold(cluster, branch, first)
    waiter = cluster.background(gaps.tagged(f"second-{tag}", f"\\set VERBOSITY sqlstate\n{second}\n"), branch)
    waiting = f"SELECT count(*) FROM pg_stat_activity WHERE application_name = 'second-{tag}' AND wait_event_type = 'Lock';"
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline and waiter.poll() is None:
        if cluster.ok(waiting) != [["0"]]:
            time.sleep(0.5)
            break
        time.sleep(0.05)
    ended = waiter.poll() is not None
    gaps.release(cluster, sessions, tag)
    output, errors = waiter.communicate(timeout=60)
    code = rb.ERROR_CODE.search(errors)
    return {"the second ended before the first committed": ended, "the second returned": sorted(line for line in output.splitlines() if line),
            "the second's SQLSTATE": code.group(1) if code else None, "rows afterwards": cluster.ok(read, branch)}
