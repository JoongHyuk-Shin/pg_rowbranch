#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_rest.py upsert_statements
