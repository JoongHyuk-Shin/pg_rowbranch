#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_mon.py fkey_not_valid
