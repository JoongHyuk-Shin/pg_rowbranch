#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_win5.py add_column_names
