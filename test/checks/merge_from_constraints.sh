#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_merge_from_constraints.py merge_from_constraints
