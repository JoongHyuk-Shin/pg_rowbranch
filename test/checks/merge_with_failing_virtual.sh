#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22g.py merge_with_failing_virtual
