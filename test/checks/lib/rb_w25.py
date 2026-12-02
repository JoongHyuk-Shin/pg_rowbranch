import importlib.util
import shutil
import sys
import time
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent
MODES = {
    "unique_move_branch": "updates that move the 20,000 values of a UNIQUE column, as the first and the second write on a new branch f "
                          "of main (u1, u2); the updates on main with f beside it are read and printed, not judged",
    "unique_move_main": "the update that moves the 20,000 values of a UNIQUE column on main with a branch f beside it (m1); "
                        "the updates on f are read and printed, not judged",
}
DECIDES = {"unique_move_branch": ("u1", "u2"), "unique_move_main": ("m1",)}


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


w22m = load("rb_w22m")
w22j = w22m.w22j


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in MODES:
        print(f"usage: rb_w25.py <{'|'.join(MODES)}>", file=sys.stderr)
        return 2
    mode = sys.argv[1]
    sys.stdout.reconfigure(line_buffering=True)
    started = time.monotonic()
    print(f"write limit (decision 295), {MODES[mode]}: each judged update at most {w22j.LIMIT} times the update of its plain twin "
          f"timed next to it; median over {w22j.ROUNDS} rounds with at most {w22j.GATE_CPUS} CPUs of other work, as timed and at top speed"
          + ("; RB_PLAIN=1, so shop is a plain table too" if w22m.PLAIN else ""))
    server = w22m.MoveServer(w22j.install(), w22j.PORT)
    problems: list[str] = []
    try:
        server.start()
        server.template()
        plan = PartPlan(DECIDES[mode])
        result = w22j.read_limit(server, plan, started)
        print(result["text"])
        if result["values"]:
            w22j.show(result["values"], plan)
        if result["verdict"] == "over":
            problems.append(f"an update of 20,000 rows that moves the values of a UNIQUE column is over the limit ({', '.join(plan.decides)} judged)")
            print("FAIL: " + problems[-1])
        elif result["verdict"] == "load":
            problems.append("LOAD")
    finally:
        server.stop()
        shutil.rmtree(w22j.ROOT, ignore_errors=True)
    if not problems:
        print(f"PASS write limit, {mode}")
    return 1 if problems else 0


class PartPlan(w22m.MovePlan):
    def __init__(self, decides: tuple[str, ...]) -> None:
        super().__init__()
        self.decides = decides


if __name__ == "__main__":
    sys.exit(main())
