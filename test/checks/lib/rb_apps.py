import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rb


def outcome(result: "rb.Result") -> str:
    return result.error if result.error else repr(result.rows)
