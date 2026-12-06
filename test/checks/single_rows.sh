#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_single_rows.py single_rows
