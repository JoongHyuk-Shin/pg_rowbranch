#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_cascade_delete.py cascade_delete_cost
