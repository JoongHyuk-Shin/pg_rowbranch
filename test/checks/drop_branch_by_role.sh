#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22i.py drop_branch_by_role
