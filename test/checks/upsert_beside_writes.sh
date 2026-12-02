#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22d.py upsert_beside_writes
