#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22m.py unique_move
