#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w30d.py cascade_to_own_column
