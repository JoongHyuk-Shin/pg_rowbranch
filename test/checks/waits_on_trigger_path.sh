#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w21.py waits_on_trigger_path
