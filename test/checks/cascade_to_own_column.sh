#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_cascade_to_own_column.py cascade_to_own_column
