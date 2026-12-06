#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_unique_index_cost.py unique_index_cost
