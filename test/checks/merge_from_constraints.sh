#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22h.py merge_from_constraints
