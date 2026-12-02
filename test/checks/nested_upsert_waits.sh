#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w21.py nested_upsert_waits
