#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_sat.py trigger_switches
