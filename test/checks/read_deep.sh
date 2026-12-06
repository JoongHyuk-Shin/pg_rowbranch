#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_unique_inserts.py read_deep
