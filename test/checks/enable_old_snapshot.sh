#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22n.py enable_old_snapshot
