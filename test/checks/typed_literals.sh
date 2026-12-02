#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_win4.py typed_literals
