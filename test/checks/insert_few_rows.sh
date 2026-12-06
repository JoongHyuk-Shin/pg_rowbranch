#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_inserts.py insert_few_rows
