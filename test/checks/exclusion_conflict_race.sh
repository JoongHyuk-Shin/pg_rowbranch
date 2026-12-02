#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w12.py exclusion_conflict_race
