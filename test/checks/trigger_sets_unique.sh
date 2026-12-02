#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w12.py trigger_sets_unique
