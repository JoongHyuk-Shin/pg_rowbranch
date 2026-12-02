#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_apps.py late_triggers
