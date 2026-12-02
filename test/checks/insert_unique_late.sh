#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_cost5.py insert_unique_late
