#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_join_cost.py join_cost
