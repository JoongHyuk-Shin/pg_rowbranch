#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22h.py deferred_child_waits
