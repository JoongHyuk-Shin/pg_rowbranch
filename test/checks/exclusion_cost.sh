#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_exclusion_cost.py exclusion_cost
