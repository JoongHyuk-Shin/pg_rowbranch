#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w30.py replaced_row_then_write
