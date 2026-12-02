#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_sun3.py enable_deferrable
