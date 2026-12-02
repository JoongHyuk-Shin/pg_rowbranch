#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_last.py lost_update_unique
