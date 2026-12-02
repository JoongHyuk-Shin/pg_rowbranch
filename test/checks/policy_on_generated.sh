#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w13.py policy_on_generated
