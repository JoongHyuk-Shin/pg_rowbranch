#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w21.py plain_side_snapshot
