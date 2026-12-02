#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_ops.py create_index
