#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_win5.py insert_few_rows
