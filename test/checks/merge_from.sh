#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_merge_from.py merge_from
