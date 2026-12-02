#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22b.py virtual_fails_writes
