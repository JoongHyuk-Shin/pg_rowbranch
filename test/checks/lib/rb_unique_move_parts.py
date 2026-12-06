import shutil
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb_timing as timing
import rb_unique_move as unique_move

MODES = {
    "unique_move_branch": "updates that move the 20,000 values of a UNIQUE column, as the first and the second write on a new branch f "
                          "of main (u1, u2); the updates on main with f beside it are read and printed, not judged",
    "unique_move_main": "the update that moves the 20,000 values of a UNIQUE column on main with a branch f beside it (m1); "
                        "the updates on f are read and printed, not judged",
}
DECIDES = {"unique_move_branch": ("u1", "u2"), "unique_move_main": ("m1",)}


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in MODES:
        print(f"usage: rb_unique_move_parts.py <{'|'.join(MODES)}>", file=sys.stderr)
        return 2
    mode = sys.argv[1]
    sys.stdout.reconfigure(line_buffering=True)
    started = time.monotonic()
    print(f"write limit (decision 295), {MODES[mode]}: each judged update at most {timing.LIMIT} times the update of its plain twin "
          f"timed next to it; median over {timing.ROUNDS} rounds with at most {timing.GATE_CPUS} CPUs of other work, as timed and at top speed"
          + ("; RB_PLAIN=1, so shop is a plain table too" if unique_move.PLAIN else ""))
    server = unique_move.MoveServer(timing.install(), timing.PORT)
    problems: list[str] = []
    try:
        server.start()
        server.template()
        plan = PartPlan(DECIDES[mode])
        result = timing.read_limit(server, plan, started)
        print(result["text"])
        if result["values"]:
            timing.show(result["values"], plan)
        if result["verdict"] == "over":
            problems.append(f"an update of 20,000 rows that moves the values of a UNIQUE column is over the limit ({', '.join(plan.decides)} judged)")
            print("FAIL: " + problems[-1])
        elif result["verdict"] == "load":
            problems.append("LOAD")
    finally:
        server.stop()
        shutil.rmtree(timing.ROOT, ignore_errors=True)
    if not problems:
        print(f"PASS write limit, {mode}")
    return 1 if problems else 0


class PartPlan(unique_move.MovePlan):
    def __init__(self, decides: tuple[str, ...]) -> None:
        super().__init__()
        self.decides = decides


if __name__ == "__main__":
    sys.exit(main())
