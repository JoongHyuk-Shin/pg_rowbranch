import os
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from rb import Cluster, JudgeFailure, expect

LIMIT_SECONDS = 1200
SHELL_DIR = Path("test") / "checks" / "shell"


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: shell.py <name of a script under test/checks/shell/>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    script = SHELL_DIR / f"{name}.sh"
    own_server = "initdb" in script.read_text(encoding="utf-8") if script.is_file() else False
    cluster = Cluster(with_extension=not own_server)
    try:
        expect(script.is_file(), f"there is no {script}")
        prepare(cluster, own_server)
        code = run_script(cluster, script)
        expect(code == 0, f"{script} exited with {code}")
    except JudgeFailure as failure:
        print(f"FAIL shell_{name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS shell_{name}")
    return 0


def prepare(cluster: Cluster, own_server: bool) -> None:
    source = os.environ.get("BURN_PG")
    expect(bool(source) and Path(source, "bin", "postgres").exists(), "BURN_PG must point at a PostgreSQL 18 install")
    cluster.pg = cluster.root / "pg"
    shutil.copytree(source, cluster.pg, symlinks=True)
    cluster.env.update({"PATH": f"{cluster.pg / 'bin'}:/usr/bin:/bin", "LD_LIBRARY_PATH": str(cluster.pg / "lib")})
    if not own_server:
        cluster.open()


def run_script(cluster: Cluster, script: Path) -> int:
    try:
        done = subprocess.run(["bash", str(script)], env=cluster.env, stdin=subprocess.DEVNULL, timeout=LIMIT_SECONDS)
    except subprocess.TimeoutExpired:
        raise JudgeFailure(f"{script} ran past {LIMIT_SECONDS} seconds") from None
    return done.returncode


if __name__ == "__main__":
    sys.exit(main())
