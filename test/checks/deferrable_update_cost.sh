#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_deferrable_update.py deferrable_update_cost
