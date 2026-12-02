#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22e.py old_calls_after_merge_from
