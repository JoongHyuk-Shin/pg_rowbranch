import shutil
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb_timing as timing

LEVELS = 3
MODES = {
    "write_to_three_below": "the first update of 20,000 rows on a new branch one, two and three branches below main (b1, g1, k1); "
                            "the later updates of the sequence are read and printed, not judged",
}


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in MODES:
        print(f"usage: rb_write_to_three_below.py <{'|'.join(MODES)}>", file=sys.stderr)
        return 2
    mode = sys.argv[1]
    sys.stdout.reconfigure(line_buffering=True)
    started = time.monotonic()
    print(f"write limit (decision 295), {MODES[mode]}: each judged update at most {timing.LIMIT} times the update of its plain twin "
          f"timed next to it; median over {timing.ROUNDS} rounds with at most {timing.GATE_CPUS} CPUs of other work, as timed and at top speed")
    server = timing.Server(timing.install(), timing.PORT)
    problems: list[str] = []
    try:
        server.start()
        server.template()
        plan = timing.Plan(LEVELS, "depth")
        result = timing.read_limit(server, plan, started)
        print(result["text"])
        if result["values"]:
            timing.show(result["values"], plan)
        if result["verdict"] == "over":
            problems.append(f"a first update of 20,000 rows on a branch at most {LEVELS} branches below main is over the limit "
                            f"({', '.join(plan.decides)} judged)")
            print("FAIL: " + problems[-1])
        elif result["verdict"] == "load":
            problems.append("LOAD")
    finally:
        server.stop()
        shutil.rmtree(timing.ROOT, ignore_errors=True)
    if not problems:
        print(f"PASS write limit, {mode}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
