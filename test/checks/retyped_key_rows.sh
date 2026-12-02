#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w14.py retyped_key_rows
