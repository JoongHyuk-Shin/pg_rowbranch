#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22e.py code_set_waits
