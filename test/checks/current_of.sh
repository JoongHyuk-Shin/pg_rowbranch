#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_current_of.py current_of
