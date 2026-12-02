#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_win4b.py upsert_index_targets
