#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w8b.py deferrable_exclusion
