import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOY = HERE / "toy"
SCRIPT = "pg_rowbranch--0.1.sql"
RB = HERE.parent / "lib" / "rb.py"

CORRECTNESS = ["isolation", "snapshot", "keys", "rollback", "recovery", "diff", "merge", "conflict", "lifecycle", "model"]
COST = ["create_cost", "write_cost"]

FAULTS = [
    ("reads ignore the session branch", "isolation", "feature after its own writes",
     "WHERE r.rel = v_rel AND r.branch = v_branch;", "WHERE r.rel = v_rel AND r.branch = 'main';"),
    ("an unknown branch reads as main", "isolation", "SQLSTATE of `SELECT * FROM items;` on branch nope",
     "  IF NOT EXISTS (SELECT 1 FROM rowbranch.branch_list b WHERE b.name = v_branch) THEN\n"
     "    RAISE EXCEPTION 'branch \"%\" does not exist', v_branch USING ERRCODE = 'RB404';\n  END IF;\n  RETURN v_branch;",
     "  RETURN v_branch;"),
    ("a new branch starts empty", "snapshot", "f1 does not see main changes made after it was created",
     "  INSERT INTO rowbranch.rows SELECT r.rel, v_new, r.pk, r.data FROM rowbranch.rows r WHERE r.branch = v_source;\n", ""),
    ("keys are unique only per value", "keys", "SQLSTATE of `INSERT INTO items VALUES (2, 'dup');` on branch f",
     "PRIMARY KEY (rel, branch, pk));\nCREATE TABLE rowbranch.bases", "PRIMARY KEY (rel, branch, pk, data));\nCREATE TABLE rowbranch.bases"),
    ("branch rows are lost in a crash", "recovery", "f after crash recovery", "CREATE TABLE rowbranch.rows", "CREATE UNLOGGED TABLE rowbranch.rows"),
    ("diff swaps inserts and deletes", "diff", "diff of f: expected",
     "CASE WHEN c.base IS NULL THEN 'insert' WHEN c.mine IS NULL THEN 'delete'",
     "CASE WHEN c.base IS NULL THEN 'delete' WHEN c.mine IS NULL THEN 'insert'"),
    ("merge leaves the old base behind", "merge", "diff of f right after the merge",
     "  DELETE FROM rowbranch.bases b WHERE b.branch = v_branch;\n"
     "  INSERT INTO rowbranch.bases SELECT r.rel, v_branch, r.pk, r.data FROM rowbranch.rows r WHERE r.branch = v_parent;\n", ""),
    ("merge ignores conflicts", "conflict", "SQLSTATE of `SELECT rowbranch.merge('f');` on branch main",
     "RAISE EXCEPTION 'merging \"%\" into \"%\" conflicts', v_branch, v_parent USING ERRCODE = 'RB409';", "NULL;"),
    ("main can be dropped", "lifecycle", "SQLSTATE of `SELECT rowbranch.drop_branch('main');` on branch main",
     "  IF v_branch = 'main' THEN\n    RAISE EXCEPTION 'main cannot be dropped' USING ERRCODE = 'RB400';\n  END IF;\n", ""),
    ("merge reports one row too few", "model", "merge result: expected",
     "SELECT count(*) INTO v_applied", "SELECT count(*) - 1 INTO v_applied"),
    ("merge skips deletes in the parent", "model", "contents of s1_",
     "  DELETE FROM rowbranch.rows r USING rowbranch.toy_changes(v_branch) c\n"
     "    WHERE r.branch = v_parent AND r.rel = c.rel AND r.pk = c.pk;\n"
     "  INSERT INTO rowbranch.rows SELECT c.rel, v_parent, c.pk, c.mine FROM rowbranch.toy_changes(v_branch) c WHERE c.mine IS NOT NULL;\n",
     "  DELETE FROM rowbranch.rows r USING rowbranch.toy_changes(v_branch) c\n"
     "    WHERE r.branch = v_parent AND r.rel = c.rel AND r.pk = c.pk AND c.mine IS NOT NULL;\n"
     "  INSERT INTO rowbranch.rows SELECT c.rel, v_parent, c.pk, c.mine FROM rowbranch.toy_changes(v_branch) c WHERE c.mine IS NOT NULL;\n"),
]


def main() -> int:
    mismatches = report("selftest passes with no implementation", bare_selftest(), expect_pass=True)
    toy_passes = set()
    for name in CORRECTNESS:
        missed = report(f"toy passes {name}", judge(name, TOY), expect_pass=True)
        mismatches += missed
        if not missed:
            toy_passes.add(name)
    for name in COST:
        mismatches += report(f"toy fails {name}", judge(name, TOY), expect_pass=False, reason="(target:")
    source = (TOY / SCRIPT).read_text()
    for title, name, caught_by, old, new in FAULTS:
        count = source.count(old)
        if count != 1:
            print(f"BROKEN fault '{title}': the text to replace occurs {count} times")
            mismatches += 1
            continue
        if name not in toy_passes:
            print(f"MISS {name} catches '{title}': the toy without this fault does not pass {name}, so its failure shows nothing")
            mismatches += 1
            continue
        with tempfile.TemporaryDirectory(prefix="rb-fault-") as faulty:
            shutil.copytree(TOY, faulty, dirs_exist_ok=True)
            Path(faulty, SCRIPT).write_text(source.replace(old, new))
            mismatches += report(f"{name} catches '{title}'", judge(name, Path(faulty)), expect_pass=False,
                                 reason=caught_by)
    print(f"selfcheck: {mismatches} mismatches")
    return 1 if mismatches else 0


def bare_selftest() -> subprocess.CompletedProcess:
    env = {key: value for key, value in os.environ.items() if key != "RB_IMPL"}
    with tempfile.TemporaryDirectory(prefix="rb-bare-") as repo_root:
        Path(repo_root, "rowbranch.conf").write_text("shared_preload_libraries = 'pg_rowbranch_not_installed'\n")
        return subprocess.run([sys.executable, "-I", str(RB), "selftest"], env=env, cwd=repo_root,
                              capture_output=True, text=True, timeout=600)


def judge(name: str, impl: Path) -> subprocess.CompletedProcess:
    env = dict(os.environ, RB_IMPL=f"toy:{impl}")
    return subprocess.run([sys.executable, "-I", str(RB), name], env=env, capture_output=True, text=True, timeout=1800)


def report(label: str, done: subprocess.CompletedProcess, expect_pass: bool, reason: str | None = None) -> int:
    verdict = next((line for line in done.stdout.splitlines() if line.startswith(("PASS ", "FAIL "))), "(no verdict line)")
    judged = (done.returncode, verdict.split(" ")[0]) in ((0, "PASS"), (1, "FAIL"))
    ok = judged and (done.returncode == 0) == expect_pass and (reason is None or reason in verdict)
    print(f"{'ok  ' if ok else 'MISS'} {label}: {verdict[:300]}")
    if not judged:
        print(f"     judge crashed (exit {done.returncode}): {done.stderr[-600:]}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
