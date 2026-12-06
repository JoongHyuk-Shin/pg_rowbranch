#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_unique_move.py unique_move
