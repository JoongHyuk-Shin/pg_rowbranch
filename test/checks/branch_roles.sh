#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_ops.py branch_roles
