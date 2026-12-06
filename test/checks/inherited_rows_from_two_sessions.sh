#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_inherited_rows.py inherited_rows_from_two_sessions
