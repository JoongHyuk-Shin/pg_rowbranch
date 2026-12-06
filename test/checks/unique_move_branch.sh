#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_unique_move_parts.py unique_move_branch
