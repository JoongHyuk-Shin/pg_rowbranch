#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w14.py trigger_before_conflict
