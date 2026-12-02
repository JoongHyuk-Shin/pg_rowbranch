#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w8c.py conflict_on_exclusion
