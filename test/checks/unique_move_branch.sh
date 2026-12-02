#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w25.py unique_move_branch
