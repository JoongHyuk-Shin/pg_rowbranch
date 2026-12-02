#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_next.py upsert_shapes
