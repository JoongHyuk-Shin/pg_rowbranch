import json
import os
import random
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb
import rb_enable_f as enable_f
import rb_flat_twin as flat_twin
import rb_pairs as pairs


PLAIN = os.environ.get("RB_PLAIN") == "1"

KEYS = range(1, 13)
VALUES = ("a", "b", "c")
LABEL_OFFSET = 100
OLD_SEEDS = (41, 42)
PAIR_SEEDS = (51, 52, 53, 54, 55, 56)
STEPS = 110
MOST_BRANCHES = 6
TABLES = ("CREATE EXTENSION pg_rowbranch;\n"
          "CREATE TABLE items (id int PRIMARY KEY, val text);\n"
          "CREATE TABLE labels (id int PRIMARY KEY, val text);\n"
          "SELECT rowbranch.enable('items');\nSELECT rowbranch.enable('labels');\n")
MODES = {
    "old": {"merge_from": 0, "merge_old": 14, "conflicts_from": False, "old_reads": True},
    "merge_from": {"merge_from": 22, "merge_old": 0, "conflicts_from": False, "old_reads": False},
    "conflicts_from": {"merge_from": 22, "merge_old": 0, "conflicts_from": True, "old_reads": False},
    "old_calls_after_merge_from": {"merge_from": 14, "merge_old": 12, "conflicts_from": False, "old_reads": True},
}


class Refused(Exception):
    def __init__(self, code: str) -> None:
        super().__init__(code)
        self.code = code


class OneBase:
    def __init__(self) -> None:
        self.source: dict[str, str | None] = {"main": None}
        self.data: dict[str, dict[int, str]] = {"main": {}}
        self.base: dict[str, dict[int, str]] = {"main": {}}

    def write(self, branch: str, op: str, key: int, value: str) -> None:
        rows = self.data[branch]
        if op == "insert":
            if key in rows:
                raise Refused("23505")
            self.data[branch] = {**rows, key: value}
        elif op == "update":
            if key in rows:
                self.data[branch] = {**rows, key: value}
        elif key in rows:
            self.data[branch] = {k: v for k, v in rows.items() if k != key}

    def create(self, name: str, source: str) -> None:
        if source not in self.source:
            raise Refused("RB404")
        if name in self.source:
            raise Refused("RB400")
        self.data[name] = dict(self.data[source])
        self.base[name] = dict(self.data[source])
        self.source[name] = source

    def drop(self, name: str) -> None:
        if name == "main":
            raise Refused("RB400")
        if name not in self.source:
            raise Refused("RB404")
        if any(parent == name for parent in self.source.values()):
            raise Refused("RB400")
        for table in (self.data, self.base, self.source):
            del table[name]

    def child_of_pair(self, session: str, other: str) -> str:
        if session not in self.source or other not in self.source:
            raise Refused("RB404")
        if session == other:
            raise Refused("RB400")
        if self.source[session] == other:
            return session
        if self.source[other] == session:
            return other
        raise Refused("RB400")

    def three_way(self, base: dict[int, str], ours: dict[int, str], theirs: dict[int, str]) -> tuple[dict[int, str], dict[int, tuple]]:
        merged: dict[int, str] = {}
        conflicts: dict[int, tuple] = {}
        for key in set(base) | set(ours) | set(theirs):
            was, mine, other = base.get(key), ours.get(key), theirs.get(key)
            if mine == other or other == was:
                value = mine
            elif mine == was:
                value = other
            else:
                conflicts[key] = (was, mine, other)
                continue
            if value is not None:
                merged[key] = value
        return merged, conflicts

    def conflicts_from(self, session: str, other: str) -> dict[int, tuple]:
        child = self.child_of_pair(session, other)
        return self.three_way(self.base[child], self.data[session], self.data[other])[1]

    def merge_from(self, session: str, other: str) -> int:
        child = self.child_of_pair(session, other)
        merged, conflicts = self.three_way(self.base[child], self.data[session], self.data[other])
        if conflicts:
            raise Refused("RB409")
        before = self.data[session]
        self.data[session] = merged
        self.base[child] = dict(self.data[other])
        return sum(1 for key in set(before) | set(merged) if before.get(key) != merged.get(key))

    def parent_of(self, branch: str) -> str:
        if branch not in self.source:
            raise Refused("RB404")
        parent = self.source[branch]
        if parent is None:
            raise Refused("RB400")
        return parent

    def conflicts_old(self, branch: str) -> dict[int, tuple]:
        parent = self.parent_of(branch)
        return self.three_way(self.base[branch], self.data[parent], self.data[branch])[1]

    def merge_old(self, branch: str) -> int:
        parent = self.parent_of(branch)
        base, mine = self.base[branch], self.data[branch]
        applied = sum(1 for key in set(base) | set(mine) if base.get(key) != mine.get(key))
        merged, conflicts = self.three_way(base, self.data[parent], mine)
        if conflicts:
            raise Refused("RB409")
        self.data[parent] = merged
        self.data[branch] = dict(merged)
        self.base[branch] = dict(merged)
        return applied

    def diff(self, branch: str) -> dict[int, tuple]:
        base, mine = self.base[branch], self.data[branch]
        return {key: (base.get(key), mine.get(key)) for key in set(base) | set(mine) if base.get(key) != mine.get(key)}


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_merge_from.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    if name == "mix":
        return print_mix()
    flat_twin.PLAIN = PLAIN
    enable_f.PLAIN = PLAIN
    pairs.PLAIN = PLAIN
    cluster = rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[name](cluster)
    except rb.JudgeFailure as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_merge_from(cluster: "rb.Cluster") -> None:
    histories(cluster, "merge_from")


def check_conflicts_from(cluster: "rb.Cluster") -> None:
    histories(cluster, "conflicts_from")


def check_old_calls_after_merge_from(cluster: "rb.Cluster") -> None:
    histories(cluster, "old_calls_after_merge_from")


def histories(cluster: "rb.Cluster", mode: str) -> None:
    cluster.ok(TABLES)
    for seed in OLD_SEEDS:
        outcomes = run_history(cluster, seed, "old")
        print(f"seed {seed}, today's calls only: " + ", ".join(f"{name} {count}" for name, count in sorted(outcomes.items())))
    for seed in PAIR_SEEDS:
        outcomes = run_history(cluster, seed, mode)
        print(f"seed {seed}, {mode}: " + ", ".join(f"{name} {count}" for name, count in sorted(outcomes.items())))


def run_history(cluster: "rb.Cluster | None", seed: int, mode: str) -> dict[str, int]:
    settings = MODES[mode]
    rng = random.Random(seed)
    model = OneBase()
    counter = [0]
    outcomes: dict[str, int] = {}
    if cluster is not None:
        for child in [row[0] for row in cluster.ok("SELECT name FROM rowbranch.branches() WHERE parent = 'main';")]:
            rb.drop_tree(cluster, child)
        cluster.ok("DELETE FROM items; DELETE FROM labels;")
    context = f"seed {seed}, before the first step"
    for step in range(STEPS):
        op = next_op(rng, model, counter, f"s{seed}_", settings["merge_from"], settings["merge_old"])
        session = session_of(op, step)
        context = f"seed {seed} step {step}: `{sql_of(op).strip()}` in a session on {session or 'no branch (main)'}"
        if cluster is not None and op[0] == "merge_from" and settings["conflicts_from"]:
            compare_conflicts_from(cluster, model, op[1], op[2], session, context)
        if cluster is not None and op[0] == "merge_old" and settings["old_reads"]:
            compare_conflicts_old(cluster, model, op[1], context)
        expected_error, expected_rows = None, None
        try:
            returned = apply(model, op)
            if returned is not None:
                expected_rows = [[str(2 * returned)]]
        except Refused as refused:
            expected_error = refused.code
        outcome = f"{op[0]} {expected_error or 'ok'}"
        outcomes[outcome] = outcomes.get(outcome, 0) + 1
        if cluster is None:
            continue
        statement = cluster.run(sql_of(op), session)
        rb.expect_equal(statement.error, expected_error, f"{context}, SQLSTATE")
        if expected_rows is not None:
            rb.expect_equal(statement.rows, expected_rows, f"{context}, the number the call returns (two tables, the same rows in each)")
        if op[0] == "merge_from" and settings["conflicts_from"]:
            compare_conflicts_from(cluster, model, op[1], op[2], session, context + ", then conflicts_from again")
        if op[0] in ("create", "merge_from", "merge_old", "drop") or step % 8 == 7:
            compare_state(cluster, model, context, settings["old_reads"])
    if cluster is not None:
        compare_state(cluster, model, context, settings["old_reads"])
    return outcomes


def next_op(rng: random.Random, model: OneBase, counter: list[int], prefix: str, merge_from_weight: int, merge_old_weight: int) -> tuple:
    names = sorted(model.source)
    kind = rng.choices(["insert", "update", "delete", "create", "merge_from", "merge_old", "drop"],
                       [22, 20, 14, 12, merge_from_weight, merge_old_weight, 5])[0]
    branch = rng.choice(names)
    write = (rng.choice(["insert", "update", "delete"]), branch, rng.choice(KEYS), rng.choice(VALUES))
    if kind in ("insert", "update", "delete"):
        return (kind,) + write[1:]
    if kind == "create":
        if len(names) >= MOST_BRANCHES:
            return write
        counter[0] += 1
        return ("create", f"{prefix}{counter[0]}", branch)
    if kind in ("merge_old", "drop"):
        return (kind, branch)
    others = [name for name in names if name != "main"]
    if not others:
        return write
    if rng.random() < 0.85:
        child = rng.choice(others)
        pair = (child, model.source[child])
        return ("merge_from",) + (pair if rng.random() < 0.5 else pair[::-1])
    return ("merge_from", branch, rng.choice(names + ["nope"]))


def apply(model: OneBase, op: tuple) -> int | None:
    if op[0] in ("insert", "update", "delete"):
        model.write(op[1], op[0], op[2], op[3])
        return None
    if op[0] == "create":
        model.create(op[1], op[2])
        return None
    if op[0] == "drop":
        model.drop(op[1])
        return None
    if op[0] == "merge_old":
        return model.merge_old(op[1])
    return model.merge_from(op[1], op[2])


def session_of(op: tuple, step: int) -> str | None:
    if op[0] in ("create", "drop", "merge_old"):
        return None
    if op[1] == "main" and step % 2 == 0:
        return None
    return op[1]


def sql_of(op: tuple) -> str:
    if op[0] == "insert":
        return f"INSERT INTO items VALUES ({op[2]}, '{op[3]}'); INSERT INTO labels VALUES ({op[2] + LABEL_OFFSET}, '{op[3]}');"
    if op[0] == "update":
        return f"UPDATE items SET val = '{op[3]}' WHERE id = {op[2]}; UPDATE labels SET val = '{op[3]}' WHERE id = {op[2] + LABEL_OFFSET};"
    if op[0] == "delete":
        return f"DELETE FROM items WHERE id = {op[2]}; DELETE FROM labels WHERE id = {op[2] + LABEL_OFFSET};"
    if op[0] == "create":
        return f"SELECT rowbranch.create_branch('{op[1]}', '{op[2]}');"
    if op[0] == "drop":
        return f"SELECT rowbranch.drop_branch('{op[1]}');"
    if op[0] == "merge_old":
        return f"SELECT rowbranch.merge('{op[1]}');"
    return f"SELECT rowbranch.merge_from('{op[2]}');"


def compare_conflicts_from(cluster: "rb.Cluster", model: OneBase, session_branch: str, other: str, session: str | None, context: str) -> None:
    call = f"SELECT * FROM rowbranch.conflicts_from('{other}')"
    try:
        expected = expected_conflicts(model.conflicts_from(session_branch, other))
    except Refused as refused:
        rb.expect_equal(cluster.run(call + ";", session).error, refused.code, f"{context}; before it, SQLSTATE of `{call}` in the same session")
        return
    found = conflict_rows(cluster, f"conflicts_from('{other}')", "session_row", "branch_row", session)
    rb.expect_equal(found, expected, f"{context}; before it, `{call}` in the same session, as (table, key, val at the last common point, "
                    "val on the session's branch, val on the other branch)")


def compare_conflicts_old(cluster: "rb.Cluster", model: OneBase, branch: str, context: str) -> None:
    call = f"SELECT * FROM rowbranch.conflicts('{branch}')"
    try:
        expected = expected_conflicts(model.conflicts_old(branch))
    except Refused as refused:
        rb.expect_equal(cluster.run(call + ";").error, refused.code, f"{context}; before it, SQLSTATE of `{call}`")
        return
    found = conflict_rows(cluster, f"conflicts('{branch}')", "parent_row", "branch_row", None)
    rb.expect_equal(found, expected, f"{context}; before it, `{call}`, as (table, key, val at the last common point, val on the source, "
                    "val on the branch)")


def expected_conflicts(conflicts: dict[int, tuple]) -> list[tuple]:
    return sorted([("items", key) + values for key, values in conflicts.items()]
                  + [("labels", key + LABEL_OFFSET) + values for key, values in conflicts.items()])


def conflict_rows(cluster: "rb.Cluster", call: str, ours: str, theirs: str, session: str | None) -> list[tuple]:
    rows = cluster.ok(f"SELECT tbl::text, coalesce(base_row::text, 'null'), coalesce({ours}::text, 'null'), coalesce({theirs}::text, 'null') "
                      f"FROM rowbranch.{call};", session)
    found = []
    for table, *versions in rows:
        loaded = [json.loads(version) for version in versions]
        key = next(version["id"] for version in loaded if version is not None)
        found.append((table, key) + tuple(None if version is None else version["val"] for version in loaded))
    return sorted(found)


def compare_state(cluster: "rb.Cluster", model: OneBase, context: str, with_diff: bool) -> None:
    rb.expect_equal(sorted(rb.existing_branches(cluster)), sorted(model.source), f"after {context}, the branch list")
    for name in sorted(model.source):
        expected = sorted(model.data[name].items())
        rb.expect_equal(cluster.items(name), expected, f"after {context}, the rows of items on {name}")
        labels = [(int(row[0]), row[1]) for row in cluster.ok(f"SELECT id - {LABEL_OFFSET}, val FROM labels ORDER BY id;", name)]
        rb.expect_equal(labels, expected, f"after {context}, the rows of labels on {name} (ids less {LABEL_OFFSET})")
        if with_diff and name != "main":
            rb.expect_equal(rb.diff_rows(cluster, name), expected_diff(model.diff(name)), f"after {context}, rowbranch.diff('{name}')")


def expected_diff(changes: dict[int, tuple]) -> list[tuple]:
    rows = []
    for key, (was, now) in changes.items():
        op = "insert" if was is None else "delete" if now is None else "update"
        for table, offset in (("items", 0), ("labels", LABEL_OFFSET)):
            rows.append((table, key + offset, op, None if was is None else {"id": key + offset, "val": was},
                         None if now is None else {"id": key + offset, "val": now}))
    return sorted(rows, key=lambda row: (row[0], row[1]))


def print_mix() -> int:
    for mode in MODES:
        total: dict[str, int] = {}
        for seed in OLD_SEEDS if mode == "old" else PAIR_SEEDS:
            for name, count in run_history(None, seed, mode).items():
                total[name] = total.get(name, 0) + count
        print(f"{mode}: " + ", ".join(f"{name} {count}" for name, count in sorted(total.items())))
    return 0


CHECKS = {
    "merge_from": check_merge_from,
    "conflicts_from": check_conflicts_from,
    "old_calls_after_merge_from": check_old_calls_after_merge_from,
}


if __name__ == "__main__":
    sys.exit(main())
