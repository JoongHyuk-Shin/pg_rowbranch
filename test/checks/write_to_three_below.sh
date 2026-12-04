#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w30b.py write_to_three_below
