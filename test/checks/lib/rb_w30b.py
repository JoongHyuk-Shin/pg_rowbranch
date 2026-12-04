import importlib.util
import shutil
import sys
import time
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent
LEVELS = 3
MODES = {
    "write_to_three_below": "the first update of 20,000 rows on a new branch one, two and three branches below main (b1, g1, k1); "
                            "the later updates of the sequence are read and printed, not judged",
}


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


w22j = load("rb_w22j")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in MODES:
        print(f"usage: rb_w30b.py <{'|'.join(MODES)}>", file=sys.stderr)
        return 2
    mode = sys.argv[1]
    sys.stdout.reconfigure(line_buffering=True)
    started = time.monotonic()
    print(f"write limit (decision 295), {MODES[mode]}: each judged update at most {w22j.LIMIT} times the update of its plain twin "
          f"timed next to it; median over {w22j.ROUNDS} rounds with at most {w22j.GATE_CPUS} CPUs of other work, as timed and at top speed")
    server = w22j.Server(w22j.install(), w22j.PORT)
    problems: list[str] = []
    try:
        server.start()
        server.template()
        plan = w22j.Plan(LEVELS, "depth")
        result = w22j.read_limit(server, plan, started)
        print(result["text"])
        if result["values"]:
            w22j.show(result["values"], plan)
        if result["verdict"] == "over":
            problems.append(f"a first update of 20,000 rows on a branch at most {LEVELS} branches below main is over the limit "
                            f"({', '.join(plan.decides)} judged)")
            print("FAIL: " + problems[-1])
        elif result["verdict"] == "load":
            problems.append("LOAD")
    finally:
        server.stop()
        shutil.rmtree(w22j.ROOT, ignore_errors=True)
    if not problems:
        print(f"PASS write limit, {mode}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
