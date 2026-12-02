#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22g.py branch_calls_by_role
