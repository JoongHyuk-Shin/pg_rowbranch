#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w30c.py inherited_rows_from_two_sessions
