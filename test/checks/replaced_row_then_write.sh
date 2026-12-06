#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_replaced_row.py replaced_row_then_write
