import json
import random
import re
import statistics
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import model as model_module
import rb

TIME_LINE = re.compile(r"^Time: ([0-9.]+) ms")


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_gaps.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    cluster = rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[name](cluster)
    except rb.CheckFailure as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_walk(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [])
    for seed in (11, 12, 13):
        walk = Walk(seed)
        walk.plan()
        observed = one_session(cluster, walk.script)
        walk.compare(observed)
        for child in [row[0] for row in cluster.ok("SELECT name FROM rowbranch.branches() WHERE parent = 'main';")]:
            rb.drop_tree(cluster, child)
        cluster.ok("DELETE FROM items;")
        print(f"seed {seed}: " + ", ".join(f"{name} {count}" for name, count in sorted(walk.outcomes.items())))


def one_session(cluster: "rb.Cluster", script: str) -> dict[str, tuple[str, list[str]]]:
    path = cluster.root / f"session-{time.monotonic_ns()}.sql"
    path.write_text(script)
    done = subprocess.run(["psql", "-X", "-q", "-A", "-t", "-F", "\t", "-f", str(path)], stdin=subprocess.DEVNULL,
                          env=cluster.env, capture_output=True, text=True, timeout=900)
    rb.expect(done.returncode == 0, f"the one-session script ended with exit code {done.returncode}: {done.stderr[-1500:]}{cluster.server_log()}")
    observed: dict[str, tuple[str, list[str]]] = {}
    tag, lines = None, []
    for line in done.stdout.splitlines():
        if line.startswith("@@BEGIN "):
            tag, lines = line.split(" ")[1], []
        elif line.startswith("@@END ") and tag is not None:
            observed[tag] = (line.split(" ")[2], lines)
            tag = None
        elif tag is not None and line != "":
            lines.append(line)
    return observed


class Walk:
    def __init__(self, seed: int) -> None:
        self.seed = seed
        self.rng = random.Random(seed)
        self.model = model_module.Model()
        self.session_branch: str | None = "main"
        self.script = ("PREPARE ins(int, text) AS INSERT INTO items VALUES ($1, $2);\n"
                       "PREPARE upd(int, text) AS UPDATE items SET val = $2 WHERE id = $1;\n"
                       "PREPARE del(int) AS DELETE FROM items WHERE id = $1;\n"
                       "PREPARE rekey(int, int) AS UPDATE items SET id = $2 WHERE id = $1;\n"
                       "PREPARE rd AS SELECT id, val FROM items ORDER BY id;\n"
                       "CREATE FUNCTION pg_temp.rd() RETURNS TABLE (id int, val text) LANGUAGE plpgsql AS "
                       "$$ BEGIN RETURN QUERY SELECT i.id, i.val FROM items i ORDER BY i.id; END $$;\n")
        self.expected: dict[str, tuple[str, object, str]] = {}
        self.outcomes: dict[str, int] = {}
        self.created = 0

    def plan(self) -> None:
        for step in range(150):
            names = sorted(self.model.branches)
            op = self.rng.choices(["insert", "update", "delete", "rekey", "create", "merge", "drop"], [26, 22, 12, 8, 10, 16, 6])[0]
            branch = self.rng.choice(names)
            key, other_key, value = self.rng.randint(1, 8), self.rng.randint(1, 8), self.rng.choice("abc")
            context = f"seed {self.seed} step {step}: {op} on {branch} (key {key})"
            if op in ("insert", "update", "delete", "rekey"):
                self.write(step, op, branch, key, other_key, value, context)
            else:
                self.structural(step, op, branch, context)
            if op in ("create", "merge", "drop") or step % 10 == 9:
                self.checkpoint(step, context)

    def write(self, step: int, op: str, branch: str, key: int, other_key: int, value: str, context: str) -> None:
        prepared = self.rng.random() < 0.5
        if op == "insert":
            sql = f"EXECUTE ins({key}, '{value}');" if prepared else f"INSERT INTO items VALUES ({key}, '{value}');"
            call = lambda: self.model.insert(branch, key, value)
        elif op == "update":
            sql = f"EXECUTE upd({key}, '{value}');" if prepared else f"UPDATE items SET val = '{value}' WHERE id = {key};"
            call = lambda: self.model.update(branch, key, value)
        elif op == "delete":
            sql = f"EXECUTE del({key});" if prepared else f"DELETE FROM items WHERE id = {key};"
            call = lambda: self.model.delete(branch, key)
        else:
            sql = f"EXECUTE rekey({key}, {other_key});" if prepared else f"UPDATE items SET id = {other_key} WHERE id = {key};"
            call = lambda: self.rekey(branch, key, other_key)
        code = self.outcome(op, call)
        tag = f"w{step}"
        if self.rng.random() < 0.3:
            setting = "" if branch == "main" and self.rng.random() < 0.5 else branch
            local = (f"SET LOCAL rowbranch.branch = '{setting}';" if self.rng.random() < 0.5
                     else f"SELECT set_config('rowbranch.branch', '{setting}', true);")
            self.script += f"BEGIN;\n{local}\n\\echo @@BEGIN {tag}\n{sql}\n\\echo @@END {tag} :SQLSTATE\nCOMMIT;\n"
        else:
            self.switch(branch)
            self.script += f"\\echo @@BEGIN {tag}\n{sql}\n\\echo @@END {tag} :SQLSTATE\n"
        self.expected[tag] = (code, None, f"{context}, {'prepared' if prepared else 'literal'} statement")

    def rekey(self, branch: str, old: int, new: int) -> None:
        rows = self.model.rows_of(branch)
        if old not in rows or old == new:
            return
        if new in rows:
            raise model_module.BranchError("23505")
        rows[new] = rows.pop(old)

    def structural(self, step: int, op: str, branch: str, context: str) -> None:
        if self.session_branch is None:
            self.switch("main")
        tag = f"s{step}"
        rows: object = None
        if op == "create":
            self.created += 1
            new_name = f"w{self.seed}_{self.created}"
            sql = f"SELECT rowbranch.create_branch('{new_name}', '{branch}');"
            code = self.outcome(op, lambda: self.model.create_branch(new_name, branch))
        elif op == "merge":
            sql = f"SELECT rowbranch.merge('{branch}');"
            returned: list[int] = []
            code = self.outcome(op, lambda: returned.append(self.model.merge(branch)))
            rows = [str(returned[0])] if returned else None
        else:
            sql = f"SELECT rowbranch.drop_branch('{branch}');"
            code = self.outcome(op, lambda: self.model.drop_branch(branch))
            if code == "00000" and self.session_branch == branch:
                self.session_branch = None
        self.script += f"\\echo @@BEGIN {tag}\n{sql}\n\\echo @@END {tag} :SQLSTATE\n"
        self.expected[tag] = (code, rows, f"{context}, called while the session is on {self.session_branch or 'the dropped branch'}")

    def outcome(self, op: str, call: object) -> str:
        code = "00000"
        try:
            call()
        except model_module.BranchError as error:
            code = error.code
        name = f"{op} {'ok' if code == '00000' else code}"
        self.outcomes[name] = self.outcomes.get(name, 0) + 1
        return code

    def switch(self, branch: str) -> None:
        if self.session_branch == branch and self.rng.random() < 0.7:
            return
        if branch == "main":
            form = self.rng.choice(["RESET rowbranch.branch;", "SET rowbranch.branch = '';", "SET rowbranch.branch = 'main';",
                                    "SET rowbranch.branch TO DEFAULT;", "SELECT set_config('rowbranch.branch', '', false);"])
        else:
            form = self.rng.choice([f"SET rowbranch.branch = '{branch}';", f"SET rowbranch.branch TO '{branch}';",
                                    f"SELECT set_config('rowbranch.branch', '{branch}', false);"])
        self.script += form + "\n"
        self.session_branch = branch

    def checkpoint(self, step: int, context: str) -> None:
        for name in sorted(self.model.branches):
            self.switch(name)
            read = self.rng.choice(["SELECT id, val FROM items ORDER BY id;", "EXECUTE rd;", "SELECT * FROM pg_temp.rd();"])
            tag = f"r{step}_{name}"
            self.script += f"\\echo @@BEGIN {tag}\n{read}\n\\echo @@END {tag} :SQLSTATE\n"
            expected_rows = [f"{key}\t{value}" for key, value in self.model.contents(name)]
            self.expected[tag] = ("00000", expected_rows, f"{context}, rows of {name} read with `{read}`")
        for name in sorted(self.model.branches) + ["nope"]:
            self.observe_changes(step, name, context)
        tag = f"b{step}"
        self.script += f"\\echo @@BEGIN {tag}\nSELECT name FROM rowbranch.branches() ORDER BY name;\n\\echo @@END {tag} :SQLSTATE\n"
        self.expected[tag] = ("00000", sorted(self.model.branches), f"{context}, branch list")

    def observe_changes(self, step: int, name: str, context: str) -> None:
        diff_tag, conflict_tag = f"d{step}_{name}", f"c{step}_{name}"
        self.script += (f"\\echo @@BEGIN {diff_tag}\n"
                        f"SELECT jsonb_build_array(tbl::text, pk, op, old_row, new_row) FROM rowbranch.diff('{name}') ORDER BY (pk ->> 'id')::int;\n"
                        f"\\echo @@END {diff_tag} :SQLSTATE\n\\echo @@BEGIN {conflict_tag}\n"
                        f"SELECT jsonb_build_array(tbl::text, pk, base_row, branch_row, parent_row) FROM rowbranch.conflicts('{name}') "
                        f"ORDER BY (pk ->> 'id')::int;\n\\echo @@END {conflict_tag} :SQLSTATE\n")
        if name not in self.model.branches:
            self.expected[diff_tag] = ("RB404", None, f"{context}, diff of unknown branch {name}")
            self.expected[conflict_tag] = ("RB404", None, f"{context}, conflicts of unknown branch {name}")
            return
        branch = self.model.branches[name]
        if branch.parent is None:
            self.expected[diff_tag] = ("RB400", None, f"{context}, diff of {name}")
            self.expected[conflict_tag] = ("RB400", None, f"{context}, conflicts of {name}")
            return
        diff = [["items", {"id": key}, op, as_row(key, old), as_row(key, new)] for key, op, old, new in self.model.diff(name)]
        parent = self.model.branches[branch.parent]
        absent = model_module.ABSENT
        conflicts = []
        for key in sorted(set(branch.rows) | set(parent.rows) | set(branch.base)):
            base, mine, theirs = branch.base.get(key, absent), branch.rows.get(key, absent), parent.rows.get(key, absent)
            if mine != base and theirs != base and mine != theirs:
                conflicts.append(["items", {"id": key}] + [as_row(key, None if side is absent else side) for side in (base, mine, theirs)])
        self.expected[diff_tag] = ("00000", diff, f"{context}, diff of {name}")
        self.expected[conflict_tag] = ("00000", conflicts, f"{context}, conflicts of {name}")

    def compare(self, observed: dict[str, tuple[str, list[str]]]) -> None:
        for tag, (code, rows, what) in self.expected.items():
            rb.expect(tag in observed, f"{what}: the session printed nothing for this statement")
            seen_code, seen_rows = observed[tag]
            rb.expect_equal(seen_code, code, f"{what}, SQLSTATE")
            if rows is None:
                continue
            if tag[0] in "dc":
                rb.expect_equal([json.loads(line) for line in seen_rows], rows, what)
            else:
                rb.expect_equal(seen_rows, rows, what)


def as_row(key: int, value: str | None) -> dict | None:
    return None if value is None else {"id": key, "val": value}


def wait_for(cluster: "rb.Cluster", condition: str, what: str, seconds: float = 60.0) -> bool:
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if cluster.ok(f"SELECT count(*) FROM pg_stat_activity WHERE {condition};") != [["0"]]:
            return True
        time.sleep(0.05)
    return False


def must_wait_for(cluster: "rb.Cluster", condition: str, what: str) -> None:
    rb.expect(wait_for(cluster, condition, what), f"timed out waiting for {what}")


def parked(tag: str) -> str:
    return f"application_name = '{tag}' AND wait_event = 'PgSleep'"


def tagged(tag: str, sql: str) -> str:
    return f"SET application_name = '{tag}';\n{sql}"


def release(cluster: "rb.Cluster", sessions: tuple, tag: str) -> None:
    gate, holder = sessions
    cluster.ok(f"SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE application_name = 'gate-{tag}';")
    gate.communicate(timeout=60)
    _, errors = holder.communicate(timeout=60)
    rb.expect(holder.returncode == 0, f"the session {tag} failed: {errors[-500:]}")


def check_write_strict(cluster: "rb.Cluster") -> None:
    rb.setup_items(cluster, [])
    cluster.ok("INSERT INTO items SELECT g, 'v' || g FROM generate_series(1, 20000) g;\n"
               "CREATE TABLE plain (id int PRIMARY KEY, val text NOT NULL);\n"
               "INSERT INTO plain SELECT g, 'v' || g FROM generate_series(1, 20000) g;\n"
               "SELECT rowbranch.create_branch('warm'); VACUUM ANALYZE;")
    rounds = 5
    script = ("SET rowbranch.branch = 'warm';\nUPDATE items SET val = val || 'w' WHERE id <= 100;\nUPDATE items SET val = val || 'w' WHERE id <= 100;\n"
              "UPDATE plain SET val = val WHERE id <= 100;\n")
    for number in range(rounds):
        script += (f"SELECT rowbranch.create_branch('r{number}');\nSET rowbranch.branch = 'r{number}';\n\\timing on\n"
                   f"\\echo @@BEGIN plain{number}\nBEGIN;\nUPDATE plain SET val = val || 'x';\nCOMMIT;\n\\echo @@END plain{number} :SQLSTATE\n"
                   f"\\echo @@BEGIN first{number}\nBEGIN;\nUPDATE items SET val = val || 'x';\nCOMMIT;\n\\echo @@END first{number} :SQLSTATE\n"
                   f"\\echo @@BEGIN again{number}\nBEGIN;\nUPDATE items SET val = val || 'y';\nCOMMIT;\n\\echo @@END again{number} :SQLSTATE\n"
                   "\\timing off\n")
    observed = one_session(cluster, script)
    timings: dict[str, list[float]] = {"plain": [], "first": [], "again": []}
    for number in range(rounds):
        for kind in timings:
            code, lines = observed.get(f"{kind}{number}", ("missing", []))
            rb.expect_equal(code, "00000", f"round {number}: SQLSTATE of the timed {kind} update and its commit")
            spent = [float(match.group(1)) for match in map(TIME_LINE.match, lines) if match]
            rb.expect_equal(len(spent), 3, f"round {number}: timed statements of the {kind} update (BEGIN, UPDATE, COMMIT)")
            timings[kind].append(sum(spent))
        rb.expect_equal(cluster.ok("SELECT count(*) FROM items WHERE val = 'v' || id || 'xy';", f"r{number}"), [["20000"]],
                        f"round {number}: rows of r{number} holding both updates, read by another session")
    rb.expect_equal(cluster.ok("SELECT count(*) FROM items WHERE val = 'v' || id;"), [["20000"]], "rows of main, which no round wrote to")
    plain, first, again = (statistics.median(timings[kind]) for kind in ("plain", "first", "again"))
    rb.expect_time(first <= 3 * plain, f"the first update of 20,000 rows on a new branch, through COMMIT, took {first:.1f} ms against {plain:.1f} ms "
                                  f"on a plain table (target: at most 3 times)")
    rb.expect_time(again <= 3 * plain, f"a repeated update of 20,000 rows on a branch, through COMMIT, took {again:.1f} ms against {plain:.1f} ms "
                                  f"on a plain table (target: at most 3 times)")


CHECKS = {
    "walk": check_walk,
    "write_strict": check_write_strict,
}


if __name__ == "__main__":
    sys.exit(main())
