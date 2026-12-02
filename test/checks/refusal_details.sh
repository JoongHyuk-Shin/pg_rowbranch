#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22c.py refusal_details
