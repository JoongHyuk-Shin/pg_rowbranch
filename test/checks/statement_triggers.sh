#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_sat.py statement_triggers
