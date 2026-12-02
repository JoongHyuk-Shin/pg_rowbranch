#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w14b.py cast_key_referenced
