#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_fanout.py change_cost
