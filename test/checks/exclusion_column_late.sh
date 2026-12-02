#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22k.py exclusion_column_late
