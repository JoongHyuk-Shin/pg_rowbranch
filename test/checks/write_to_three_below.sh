#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_write_to_three_below.py write_to_three_below
