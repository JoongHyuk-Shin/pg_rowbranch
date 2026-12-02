#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w21.py locks_through_view
