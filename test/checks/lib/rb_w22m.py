import importlib.util
import os
import shutil
import sys
import time
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent
PLAIN = os.environ.get("RB_PLAIN") == "1"
TABLE = "(id int PRIMARY KEY, code int NOT NULL UNIQUE, val text NOT NULL)"
FILL = "SELECT g, g, 'v' || g FROM generate_series(1, 20000) g"
MOVE = "UPDATE {t} SET code = code + 100000"
PLAIN_UPDATE = "UPDATE {t} SET val = val || 'x'"
MODES = {
    "unique_move": "updates that move the 20,000 values of a UNIQUE column, as the first and the second write on a new branch f of main "
                   "and on main with f beside it",
}


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


w22j = load("rb_w22j")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in MODES:
        print(f"usage: rb_w22m.py <{'|'.join(MODES)}>", file=sys.stderr)
        return 2
    mode = sys.argv[1]
    sys.stdout.reconfigure(line_buffering=True)
    started = time.monotonic()
    print(f"write limit (decision 295), {MODES[mode]}: each at most {w22j.LIMIT} times the update of its plain twin timed next to it; "
          f"median over {w22j.ROUNDS} rounds with at most {w22j.GATE_CPUS} CPUs of other work, as timed and at top speed"
          + ("; RB_PLAIN=1, so shop is a plain table too" if PLAIN else ""))
    server = MoveServer(w22j.install(), w22j.PORT)
    problems: list[str] = []
    try:
        server.start()
        server.template()
        plan = MovePlan()
        result = w22j.read_limit(server, plan, started)
        print(result["text"])
        if result["values"]:
            w22j.show(result["values"], plan)
        if result["verdict"] == "over":
            problems.append("an update of 20,000 rows that moves the values of a UNIQUE column is over the limit")
            print("FAIL: " + problems[-1])
        elif result["verdict"] == "load":
            problems.append("LOAD")
    finally:
        server.stop()
        shutil.rmtree(w22j.ROOT, ignore_errors=True)
    if not problems:
        print(f"PASS write limit, {mode}")
    return 1 if problems else 0


class MovePlan(w22j.Plan):
    def __init__(self) -> None:
        self.writes = {"p1": ("plain", None), "u1": ("shop", "f"), "p2": ("plain", None), "u2": ("shop", "f"),
                       "p3": ("plain", None), "v1": ("shop", "f"), "r1": ("plain_m", None), "m1": ("shop", None),
                       "r2": ("plain_m", None), "w1": ("shop", None)}
        self.statements = {"p1": MOVE, "u1": MOVE, "p2": MOVE, "u2": MOVE, "p3": PLAIN_UPDATE, "v1": PLAIN_UPDATE,
                           "r1": MOVE, "m1": MOVE, "r2": PLAIN_UPDATE, "w1": PLAIN_UPDATE}
        self.pairs = [("u1", "p1"), ("u2", "p2"), ("v1", "p3"), ("m1", "r1"), ("w1", "r2")]
        self.twins = ["plain", "plain_m"]
        self.steps = [("p1", "u1"), ("p2", "u2"), ("p3", "v1"), ("r1", "m1"), ("r2", "w1")]
        self.names = {"u1": "branch f of main, first write: SET code = code + 100000",
                      "u2": "f, second write: SET code = code + 100000",
                      "v1": "f, third write: SET val = val || 'x'",
                      "m1": "main with f beside it, first write: SET code = code + 100000",
                      "w1": "main with f beside it, second write: SET val = val || 'x'"}
        self.keys = tuple(top for top, _ in self.pairs)
        self.decides = ("u1", "u2", "m1")

    def allowed(self, key: str) -> float:
        return w22j.HISTORY_RESOLUTION

    def script(self, number: int) -> str:
        script = "SELECT rowbranch.create_branch('f');\nVACUUM ANALYZE;\n\\timing on\n" + w22j.timed("c1", w22j.CALIBRATION, None)
        for step in self.steps:
            for name in (step if number % 2 == 0 else step[::-1]):
                table, branch = self.writes[name]
                script += w22j.timed(name, self.statements[name].format(t=table), branch)
        return script + w22j.timed("c2", w22j.CALIBRATION, None) + "\\timing off\n"


class MoveServer(w22j.Server):
    def template(self) -> None:
        self.psql("CREATE DATABASE wt;")
        twins = "".join(f"CREATE TABLE {name} {TABLE};\nINSERT INTO {name} {FILL};\n" for name in MovePlan().twins)
        self.psql(f"CREATE EXTENSION pg_rowbranch;\nCREATE TABLE shop {TABLE};\n"
                  + ("" if PLAIN else "SELECT rowbranch.enable('shop');\n")
                  + f"INSERT INTO shop {FILL};\n" + twins + "VACUUM ANALYZE;\n", "wt")


if __name__ == "__main__":
    sys.exit(main())
