#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_merge_cost.py merge_cost
