#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_slot.py index_concurrently
