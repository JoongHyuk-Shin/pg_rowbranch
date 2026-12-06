#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_index_concurrently.py index_concurrently
