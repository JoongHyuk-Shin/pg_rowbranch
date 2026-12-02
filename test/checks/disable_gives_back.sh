#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22.py disable_gives_back
